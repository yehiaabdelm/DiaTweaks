#import "Patches/TreeTabs/TreeTabs.h"

// Dia tells the page a link or script opened a tab, but not which tab the new one is. So note the tab you
// were on, and pair it with a new tab listed alongside it, which is where Dia puts one. Either can come
// first: Dia sometimes lists the new tab before it reports the link, so new tabs wait a moment for theirs.
static NSMutableArray<NSArray *> *DPTTPending;  // @[parent tab ID, time]
static NSMutableArray<NSArray *> *DPTTFresh;    // @[new tab ID, time, its list's tab IDs]
static NSMutableSet<NSString *> *DPTTKnown;
static NSArray *DPTTLastReport;  // @[parent tab ID, time], matched or not.
static const CFTimeInterval DPTTPendingFor = 5, DPTTFreshFor = 3;
static const NSUInteger DPTTMostAtOnce = 3;  // More new tabs than that at once is Dia restoring a window.

static void DPTTForgetOld(void) {
    CFTimeInterval now = CACurrentMediaTime();
    [DPTTPending filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *pending, id _) {
        BOOL keep = now - [pending[1] doubleValue] < DPTTPendingFor;
        if (!keep) DPTTLog(@"  expired: no new tab came for opener %@", DPTTName(pending[0]));
        return keep;
    }]];
    [DPTTFresh filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *fresh, id _) {
        BOOL keep = now - [fresh[1] doubleValue] < DPTTFreshFor;
        if (!keep) DPTTLog(@"  settled: %@ stays top-level, no link reported for it", DPTTName(fresh[0]));
        return keep;
    }]];
}


// A link sent to a new tab can be reported twice, by Open Links as Child Tabs and by Dia; it's one child.
void DPTTExpectChildOf(NSString *parentID, NSString *why) {
    CFTimeInterval now = CACurrentMediaTime();
    NSArray *last = DPTTLastReport;
    if (!parentID) return DPTTLog(@"link: %@, but no front tab to be its parent", why);
    if ([last[0] isEqual:parentID] && now - [last[1] doubleValue] < 0.5) return DPTTLog(@"link: %@, same link again, ignored", why);
    DPTTLog(@"link: %@ from %@", why, DPTTName(parentID));
    DPTTLastReport = @[ parentID, @(now) ];
    DPTTForgetOld();
    for (NSArray *fresh in DPTTFresh.reverseObjectEnumerator) {
        if ([fresh[0] isEqual:parentID] || ![fresh[2] containsObject:parentID]) continue;
        NSString *child = fresh[0];  // Before the entry goes: the list holds the only reference to it.
        [DPTTFresh removeObject:fresh];
        DPTTSetParent(child, parentID);
        DPTTLog(@"  parent: %@ -> under %@ (tab was listed first)", DPTTName(child), DPTTName(parentID));
        return dispatch_async(dispatch_get_main_queue(), ^{ DPTTReveal(child); });
    }
    [DPTTPending addObject:@[ parentID, @(now) ]];
    DPTTLog(@"  waiting for its new tab (%lu waiting)", (unsigned long)DPTTPending.count);
}

static BOOL DPTTIsFresh(NSString *tabID) {
    for (NSArray *fresh in DPTTFresh)
        if ([fresh[0] isEqual:tabID]) return YES;
    return NO;
}

// Of several tabs at the opener's address, the one Dia put the new tab under: the closest above it.
static NSString *DPTTClosestAbove(NSArray<NSString *> *matches) {
    NSArray *fresh = DPTTFresh.lastObject;
    NSArray<NSString *> *listed = fresh[2];
    NSUInteger below = fresh ? [listed indexOfObject:fresh[0]] : NSNotFound;
    NSString *closest = nil;
    for (NSString *tabID in matches) {
        NSUInteger index = [listed indexOfObject:tabID];
        if (below != NSNotFound && index != NSNotFound && index < below && (!closest || index > [listed indexOfObject:closest])) closest = tabID;
    }
    return closest;
}

// The tab showing the page that opened the link. Dia may already have switched to the new tab by the time
// it reports the link, so the front tab only breaks ties before that; a tab that has only just appeared never counts.
static NSString *DPTTOpenerAt(NSString *address, NSWindow *window) {
    NSString *front = window ? DPActiveTabID(window) : nil;
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    for (id tab in address.length ? DPScriptTabs(DPScriptWindow(window)) : @[]) {
        NSString *tabID = DPTabID(tab);
        if (tabID && !DPTTIsFresh(tabID) && [[DPValueForKey(tab, @"URL") description] isEqual:address]) [matches addObject:tabID];
    }
    if (matches.count > 1) DPTTLog(@"  %lu tabs are at %@", (unsigned long)matches.count, address);
    if ([matches containsObject:front]) return front;
    if (matches.count > 1) return DPTTClosestAbove(matches) ?: matches.firstObject;
    return matches.firstObject ?: (DPTTIsFresh(front) ? nil : front);
}

// Dia is still making the tab while it reports it, so only the opener's address is read here; finding the
// opener among the tabs, and logging it, wait for the next turn, when Dia is done.
static void DPTT_WebContent_didCreate(id self, SEL _cmd, id webContents, id newContents, NSURL *url, NSInteger disposition) {
    DPCallOriginal(DPTT_WebContent_didCreate, self, webContents, newContents, url, disposition);
    if (!DPTreeTabs.on || disposition == 0) return;
    NSString *address = [DPValueForKey(webContents, @"url") description];
    if (disposition == DPBackgroundTab) DPTTOpenedInBackground(webContents, newContents);  // ⌘-click.
    NSString *why = [NSString stringWithFormat:@"Dia opened a tab (disposition %ld) for %@", (long)disposition, [url isKindOfClass:NSURL.class] ? url.host : @"?"];
    dispatch_async(dispatch_get_main_queue(), ^{
        DPTTExpectChildOf(DPTTOpenerAt(address, NSApp.keyWindow ?: NSApp.mainWindow), why);
    });
}

// One list's tabs, in order.
void DPTTNoteTabs(NSArray<NSString *> *tabIDs) {
    DPTTForgetOld();
    NSMutableArray<NSString *> *added = [NSMutableArray array];
    for (NSString *tab in tabIDs)
        if (![DPTTKnown containsObject:tab]) [added addObject:tab];
    [DPTTKnown addObjectsFromArray:added];
    if (added.count > DPTTMostAtOnce) DPTTLog(@"listed %lu tabs at once, taken as Dia restoring them", (unsigned long)added.count);
    for (NSString *tab in added) {
        if (added.count <= DPTTMostAtOnce) DPTTLog(@"new tab: %@ at row %lu of %lu", DPTTName(tab), (unsigned long)[tabIDs indexOfObject:tab] + 1, (unsigned long)tabIDs.count);
        if (DPTTParentOf(tab)) {
            if (added.count <= DPTTMostAtOnce) DPTTLog(@"  already has parent %@", DPTTName(DPTTParentOf(tab)));
            continue;
        }
        NSArray *match = nil;
        for (NSArray *pending in DPTTPending.reverseObjectEnumerator)  // The latest link is likeliest.
            if (![pending[0] isEqual:tab] && [tabIDs containsObject:pending[0]]) {
                match = pending;
                break;
            }
        if (added.count <= DPTTMostAtOnce) DPTTArrive(tab, match != nil);  // Not a whole window being restored.
        if (match) {
            DPTTSetParent(tab, match[0]);
            DPTTLog(@"  parent: %@ -> under %@ (%lu other openers waiting)", DPTTName(tab), DPTTName(match[0]), (unsigned long)DPTTPending.count - 1);
            [DPTTPending removeObject:match];
        } else if (added.count <= DPTTMostAtOnce) {
            DPTTLog(@"  no opener waiting in its list; holding it %.0f s for a late link", DPTTFreshFor);
            [DPTTFresh addObject:@[ tab, @(CACurrentMediaTime()), tabIDs ]];
        }
    }
}

void DPTTInstallOpeners(void) {
    DPTTPending = [NSMutableArray array];
    DPTTFresh = [NSMutableArray array];
    DPTTKnown = [NSMutableSet set];
    // A Swift class, so look it up once Dia has launched.
    DPOnLaunch(^{
        DPHook(DPDiaWebContent, @selector(webContents:didCreateNewWebContent:targetURL:disposition:), (IMP)DPTT_WebContent_didCreate);
    });
}
