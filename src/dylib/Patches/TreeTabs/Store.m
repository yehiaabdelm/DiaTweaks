#import "Patches/TreeTabs/TreeTabs.h"
#import "DevTools/DevTools.h"

// parents: child tab ID -> @[parent tab ID, day last seen]. A parent that closed stays listed for a while, so
// its children still sit under its own parent; entries nobody has seen for a month are dropped.
// collapsed: parents whose children are folded away.
static NSMutableDictionary<NSString *, NSArray *> *DPTTParents;
static NSMutableSet<NSString *> *DPTTCollapsed;
static BOOL DPTTSaving;
static const NSInteger DPTTKeepDays = 30;

static NSInteger DPTTToday(void) { return (NSInteger)(NSDate.date.timeIntervalSince1970 / 86400); }

static NSString *DPTTPath(void) { return DPBesideDylib(@"tab-tree.plist"); }

static void DPTTLoad(void) {
    if (DPTTParents) return;
    DPTTParents = [NSMutableDictionary dictionary];
    DPTTCollapsed = [NSMutableSet set];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:DPTTPath()];
    NSDictionary *parents = [saved[@"parents"] isKindOfClass:NSDictionary.class] ? saved[@"parents"] : nil;
    NSInteger today = DPTTToday();
    for (NSString *child in parents) {
        NSArray *entry = parents[child];
        if (![child isKindOfClass:NSString.class] || ![entry isKindOfClass:NSArray.class] || entry.count != 2) continue;
        if (![entry[0] isKindOfClass:NSString.class] || ![entry[1] isKindOfClass:NSNumber.class]) continue;
        if (today - [entry[1] integerValue] <= DPTTKeepDays) DPTTParents[child] = entry;
    }
    NSMutableSet *stillParents = [NSMutableSet set];
    for (NSArray *entry in DPTTParents.allValues) [stillParents addObject:entry[0]];
    for (NSString *tab in [saved[@"collapsed"] isKindOfClass:NSArray.class] ? saved[@"collapsed"] : @[])
        if ([stillParents containsObject:tab]) [DPTTCollapsed addObject:tab];
}

static void DPTTSaveSoon(void) {
    if (DPTTSaving) return;
    DPTTSaving = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DPTTSaving = NO;
        [@{ @"parents" : DPTTParents, @"collapsed" : DPTTCollapsed.allObjects } writeToFile:DPTTPath() atomically:YES];
    });
}

NSString *DPTTParentOf(NSString *tabID) {
    DPTTLoad();
    return tabID ? DPTTParents[tabID].firstObject : nil;
}

// A new child unfolds its parent, so it's never opened out of sight.
void DPTTSetParent(NSString *tabID, NSString *parentID) {
    DPTTLoad();
    if (!tabID || !parentID || [tabID isEqual:parentID] || [DPTTAncestors(parentID) containsObject:tabID]) return;
    DPTTParents[tabID] = @[ parentID, @(DPTTToday()) ];
    [DPTTCollapsed removeObject:parentID];
    DPTTSaveSoon();
}

BOOL DPTTIsCollapsed(NSString *tabID) {
    DPTTLoad();
    return tabID && [DPTTCollapsed containsObject:tabID];
}

void DPTTSetCollapsed(NSString *tabID, BOOL collapsed) {
    DPTTLoad();
    if (!tabID || collapsed == [DPTTCollapsed containsObject:tabID]) return;
    if (collapsed) [DPTTCollapsed addObject:tabID];
    else [DPTTCollapsed removeObject:tabID];
    DPTTSaveSoon();
}

// Walking up also marks each step as seen today.
NSSet<NSString *> *DPTTAncestors(NSString *tabID) {
    DPTTLoad();
    NSMutableSet *ancestors = [NSMutableSet set];
    NSInteger today = DPTTToday();
    for (NSString *tab = tabID; tab && ancestors.count < 64;) {
        NSArray *entry = DPTTParents[tab];
        if (!entry || [ancestors containsObject:entry[0]]) break;
        if ([entry[1] integerValue] != today) {
            DPTTParents[tab] = @[ entry[0], @(today) ];
            DPTTSaveSoon();
        }
        [ancestors addObject:entry[0]];
        tab = entry[0];
    }
    return ancestors;
}
