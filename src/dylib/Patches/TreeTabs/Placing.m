#import "Patches/TreeTabs/TreeTabs.h"
#import "Patches/CommandBar/CommandBarOverlay.h"

// Open New Tabs Next to Current can only move a new tab once a page loads in it, so the tab would show at the
// end of the list first. Its row stays hidden until it's moved, and it lands after the whole tree you're in
// rather than splitting it, or under your tab as a child with Open New Tabs as Child Tabs.
static NSMutableSet<NSString *> *DPTTPlacing;
static const NSTimeInterval DPTTPlacingLimit = 8;

BOOL DPTTIsPlacing(NSString *tabID) { return tabID && [DPTTPlacing containsObject:tabID]; }

// The bar you're typing in still has this tab open behind it.
static BOOL DPTTBarHolds(NSString *tabID) {
    for (NSWindow *window in NSApp.windows) {
        DPCommandBarOverlay *bar = DPGet(window, &DPOverlayKey);
        if (bar.superview && !bar.hidden && [DPTabID(bar.openedTab) isEqual:tabID]) return YES;
    }
    return NO;
}

static void DPTTGiveUpLater(NSString *tabID) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DPTTPlacingLimit * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (DPTTBarHolds(tabID)) DPTTGiveUpLater(tabID);
        else DPTTHideUntilPlaced(tabID, NO);
    });
}

void DPTTHideUntilPlaced(NSString *tabID, BOOL hide) {
    if (!DPTTPlacing) DPTTPlacing = [NSMutableSet set];
    if (!tabID || hide == [DPTTPlacing containsObject:tabID] || (hide && !DPTreeTabs.on)) return;
    DPTTLog(hide ? @"new tab %@ hidden until it's moved" : @"new tab %@ shown", DPTTName(tabID));
    if (hide) {
        [DPTTPlacing addObject:tabID];
        DPTTGiveUpLater(tabID);  // A move that never finishes mustn't leave the tab out of sight.
    } else [DPTTPlacing removeObject:tabID];
    // This can come from inside Dia's own layout, so ask for a new one on the next turn.
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSCollectionView *list in DPFindViews(DPDiaTabListCollection))
            if ([list isKindOfClass:NSCollectionView.class]) [list.collectionViewLayout invalidateLayout];
    });
}

// The tab a new one goes after: the last row of the tree you're in, or of your own tab's children.
NSString *DPTTPlaceAfter(NSArray<NSString *> *ids, NSString *fromID) {
    if (!DPTreeTabs.on || !fromID || ![ids containsObject:fromID]) return fromID;
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    NSString *top = fromID;
    for (NSString *tab in ids) {
        NSSet *ancestors = DPTTAncestors(tab);
        while (chain.count && ![ancestors containsObject:chain.lastObject]) [chain removeLastObject];
        [chain addObject:tab];
        if (![tab isEqual:fromID]) continue;
        top = DPTreeTabsNewChild.on ? fromID : chain.firstObject;
        break;
    }
    NSUInteger index = [ids indexOfObject:top];
    while (index + 1 < ids.count && [DPTTAncestors(ids[index + 1]) containsObject:top]) index++;
    DPTTLog(@"placing a new tab from %@: after %@ (%@)", DPTTName(fromID), DPTTName(ids[index]), DPTreeTabsNewChild.on ? @"as a child" : @"after the tree");
    return ids[index];
}

void DPTTAdoptNewTab(NSString *tabID, NSString *fromID) {
    if (DPTreeTabs.on && DPTreeTabsNewChild.on) DPTTSetParent(tabID, fromID);
}

DP_PATCH(DPTreeTabsNewChild) {
    .key = @"treeTabsNewTabsAsChildren",
    .order = 86,
    .title = @"Open New Tabs as Child Tabs",
    .detail = @"With Open New Tabs Next to Current, a tab you open with ⌘T or the New Tab button goes under the tab you're on as its child, instead of after its tree.",
    .symbol = @"plus.square.on.square",
    .tint = @"systemPinkColor",
    .requires = @"treeTabs",
    .section = @"Tabs",
};
