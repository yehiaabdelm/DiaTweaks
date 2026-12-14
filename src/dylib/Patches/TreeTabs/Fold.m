#import "Patches/TreeTabs/TreeTabs.h"

// Folding is drawn frame by frame, so rows, lines and the summary always move together. Folding: the tabs
// under fade where they are as "N collapsed tabs" fades in on the first one's spot, then the room the others
// took closes on a spring. Unfolding opens that room first, then fades the tabs back in.
typedef NS_ENUM(NSInteger, DPTTFoldPhase) { DPTTFading, DPTTSliding };
static NSString *DPTTFoldTab;
static BOOL DPTTFolding;
static DPTTFoldPhase DPTTPhase;
static CFTimeInterval DPTTPhaseStart;
static __weak NSCollectionView *DPTTFoldList;
static NSTimer *DPTTFoldTimer;
static const NSTimeInterval DPTTFadeFor = 0.14, DPTTSlideFor = 0.36;
static const CGFloat DPTTSpring = 16;

static CGFloat DPTTPhaseProgress(void) {
    CGFloat t = CACurrentMediaTime() - DPTTPhaseStart;
    if (DPTTPhase == DPTTFading) return MIN(1, t / DPTTFadeFor);
    return t >= DPTTSlideFor ? 1 : 1 - (1 + DPTTSpring * t) * exp(-DPTTSpring * t);  // Critically damped.
}

// The tabs under the folding tab hide only once they've faded.
BOOL DPTTFoldsNow(NSString *tabID) {
    return DPTTIsCollapsed(tabID) && !([tabID isEqual:DPTTFoldTab] && DPTTFolding && DPTTPhase == DPTTFading);
}

// How much of the room under a folded tab is closed: all of it, except while it's sliding.
CGFloat DPTTFoldFactor(NSString *tabID) {
    if (![tabID isEqual:DPTTFoldTab] || DPTTPhase != DPTTSliding) return 1;
    return DPTTFolding ? DPTTPhaseProgress() : 1 - DPTTPhaseProgress();
}

NSString *DPTTFadingFold(CGFloat *summaryAlpha) {
    if (!DPTTFoldTab || DPTTPhase != DPTTFading) return nil;
    if (summaryAlpha) *summaryAlpha = DPTTFolding ? DPTTPhaseProgress() : 1 - DPTTPhaseProgress();
    return DPTTFoldTab;
}

static NSArray<NSView *> *DPTTRowsUnder(NSCollectionView *list, NSString *tabID) {
    DPTTTree *tree = DPTTTreeOf(list.collectionViewLayout);
    NSMutableArray *rows = [NSMutableArray array];
    for (NSCollectionViewItem *item in list.visibleItems) {
        NSIndexPath *path = [list indexPathForItem:item];
        if (path && [DPTTAncestors(tree.tabs[path]) containsObject:tabID]) [rows addObject:item.view];
    }
    return rows;
}

static void DPTTRelayoutNow(NSCollectionView *list) {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0;
        context.allowsImplicitAnimation = NO;
        [list.collectionViewLayout invalidateLayout];
        [list layoutSubtreeIfNeeded];
    }];
}

static void DPTTFoldFinish(void) {
    NSCollectionView *list = DPTTFoldList;
    NSString *tab = DPTTFoldTab;
    [DPTTFoldTimer invalidate];
    DPTTFoldTimer = nil;
    DPTTFoldTab = nil;
    if (!DPTTFolding) DPTTSetCollapsed(tab, NO);
    // Views are reused for other tabs, so none is left see-through.
    NSArray *rows = list ? DPTTRowsUnder(list, tab) : @[];
    if (list) DPTTRelayoutNow(list);
    for (NSView *row in rows) row.alphaValue = 1;
    DPTTRedrawLines(list);
}

static void DPTTFoldTick(void) {
    NSCollectionView *list = DPTTFoldList;
    if (!list || !DPTTFoldTab) return DPTTFoldFinish();
    CGFloat p = DPTTPhaseProgress(), shown = 0;
    if (DPTTPhase == DPTTSliding) DPTTRelayoutNow(list);
    if (DPTTFadingFold(&shown))
        for (NSView *row in DPTTRowsUnder(list, DPTTFoldTab)) row.alphaValue = 1 - shown;
    DPTTRedrawLines(list);
    if (p < 1) return;
    BOOL fadeDone = DPTTPhase == DPTTFading;
    if (DPTTFolding == fadeDone) {  // Folding after its fade, or unfolding after its slide: the other half.
        NSArray *rows = DPTTRowsUnder(list, DPTTFoldTab);
        if (!DPTTFolding) DPTTSetCollapsed(DPTTFoldTab, NO);
        DPTTPhase = fadeDone ? DPTTSliding : DPTTFading;
        DPTTPhaseStart = CACurrentMediaTime();
        DPTTRelayoutNow(list);
        for (NSView *row in rows) row.alphaValue = 1;  // Now hidden; reused views stay opaque.
        if (!DPTTFolding) for (NSView *row in DPTTRowsUnder(list, DPTTFoldTab)) row.alphaValue = 0;
        return;
    }
    DPTTFolding = YES;  // Already applied; finishing changes nothing more.
    DPTTFoldFinish();
}

void DPTTFold(NSCollectionView *list, NSString *tabID, BOOL fold) {
    if (DPTTFoldTab) DPTTFoldFinish();
    DPTTFoldTab = tabID;
    DPTTFolding = fold;
    DPTTFoldList = list;
    DPTTPhase = fold ? DPTTFading : DPTTSliding;
    DPTTPhaseStart = CACurrentMediaTime();
    if (fold) DPTTSetCollapsed(tabID, YES);
    DPTTRelayoutNow(list);
    DPTTFoldTimer = [NSTimer timerWithTimeInterval:1.0 / 120 repeats:YES block:^(NSTimer *timer) { DPTTFoldTick(); }];
    [NSRunLoop.mainRunLoop addTimer:DPTTFoldTimer forMode:NSRunLoopCommonModes];
}
