#import "Patches/TreeTabs/TreeTabs.h"

// Pointing at a parent's icon swaps it for a chevron, and clicking that folds or unfolds the tabs under it.
@interface DPTTChevron : NSImageView
@property(copy) NSString *tab;
@property(weak) NSView *icon;
@end

@implementation DPTTChevron
- (NSView *)hitTest:(NSPoint)point { return nil; }  // The click is taken before Dia sees it, below.
@end

static char DPTTChevronKey;
static NSHashTable<NSCollectionView *> *DPTTLists;
static id DPTTClickMonitor;

static void DPTTHide(DPTTChevron *chevron) {
    if (!chevron || chevron.hidden) return;
    chevron.hidden = YES;
    chevron.icon.alphaValue = 1;
    chevron.icon = nil;
    chevron.tab = nil;
}

void DPTTHover(NSCollectionView *list, NSPoint point) {
    DPTTChevron *chevron = DPGet(list, &DPTTChevronKey);
    DPTTTree *tree = DPTTTreeOf(list.collectionViewLayout);
    NSIndexPath *path = tree ? [list indexPathForItemAtPoint:point] : nil;
    NSString *tab = path ? tree.parents[path] : nil;
    NSView *icon = tab ? DPTTIconView([list itemAtIndexPath:path].view) : nil;
    NSRect spot = icon ? [icon convertRect:icon.bounds toView:list] : NSZeroRect;
    if (!icon || !NSPointInRect(point, NSInsetRect(spot, -4, -4))) return DPTTHide(chevron);
    if (!chevron) {
        chevron = [DPTTChevron new];
        chevron.imageScaling = NSImageScaleProportionallyDown;
        chevron.contentTintColor = NSColor.secondaryLabelColor;
        DPSet(list, &DPTTChevronKey, chevron);
    }
    if (chevron.superview != list) [list addSubview:chevron positioned:NSWindowAbove relativeTo:nil];
    if (chevron.icon != icon) chevron.icon.alphaValue = 1;
    [DPTTLists addObject:list];
    chevron.tab = tab;
    chevron.icon = icon;
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightSemibold];
    NSString *symbol = DPTTIsCollapsed(tab) ? @"chevron.right" : @"chevron.down";
    chevron.image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"Fold tabs"] imageWithSymbolConfiguration:config];
    chevron.frame = spot;
    chevron.hidden = NO;
    icon.alphaValue = 0;
}

void DPTTTrackList(NSCollectionView *list) {
    if (!DPTTLists) DPTTLists = [NSHashTable weakObjectsHashTable];
    if (list) [DPTTLists addObject:list];
}

// The chevron folds or unfolds; a folded tab's summary line unfolds it.
static NSEvent *DPTTClick(NSEvent *event) {
    for (NSCollectionView *list in DPTTLists.allObjects) {
        if (list.window != event.window || !DPTTTreeOf(list.collectionViewLayout)) continue;
        DPTTChevron *chevron = DPGet(list, &DPTTChevronKey);
        NSPoint point = [list convertPoint:event.locationInWindow fromView:nil];
        BOOL onChevron = chevron && !chevron.hidden && chevron.tab && NSPointInRect(point, NSInsetRect(chevron.frame, -4, -4));
        NSString *tab = onChevron ? chevron.tab : DPTTSummaryAt(list, point);
        if (!tab) continue;
        BOOL fold = onChevron && !DPTTIsCollapsed(tab);
        DPTTLog(@"%@ %@ from its %@", fold ? @"folding" : @"unfolding", DPTTName(tab), onChevron ? @"chevron" : @"summary");
        DPTTFold(list, tab, fold);
        DPTTHover(list, point);
        return nil;
    }
    return event;
}

void DPTTWatchToggles(BOOL on) {
    if (!DPTTLists) DPTTLists = [NSHashTable weakObjectsHashTable];
    DPSyncMonitor(&DPTTClickMonitor, on, NSEventMaskLeftMouseDown, ^NSEvent *(NSEvent *event) { return DPTTClick(event); });
    if (on) return;
    for (NSCollectionView *list in DPTTLists.allObjects) DPTTHide(DPGet(list, &DPTTChevronKey));
}
