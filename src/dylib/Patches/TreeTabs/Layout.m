#import "Patches/TreeTabs/TreeTabs.h"

static char DPTTTreeKey, DPTTPreparedKey;
static const CGFloat DPTTStep = 18, DPTTNarrowest = 110;

DPTTTree *DPTTTreeOf(NSCollectionViewLayout *layout) { return DPTreeTabs.on ? DPGet(layout, &DPTTTreeKey) : nil; }

// Deep trees in a narrow sidebar step in less, so every row keeps room for its title.
static CGFloat DPTTStepIn(NSCollectionViewLayout *layout, DPTTTree *tree) {
    if (!tree.deepest) return 0;
    CGFloat room = NSWidth(layout.collectionView.bounds) - DPTTNarrowest;
    return MAX(6, MIN(DPTTStep, room / tree.deepest));
}

static NSCollectionViewLayoutAttributes *DPTTPlaced(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes) {
    DPTTTree *tree = DPTTTreeOf(layout);
    NSIndexPath *path = attributes.indexPath;
    if (!tree || !attributes || attributes.representedElementCategory != NSCollectionElementCategoryItem) return attributes;
    NSInteger depth = [tree.depths[path] integerValue];
    CGFloat raise = [tree.raise[path] doubleValue], shift = depth * DPTTStepIn(layout, tree);
    BOOL hidden = [tree.hidden containsObject:path], arriving = [tree.arriving containsObject:path];
    if (!depth && !raise && !hidden && !arriving) return attributes;
    attributes = [attributes copy];
    NSRect frame = attributes.frame;
    attributes.frame = NSMakeRect(NSMinX(frame) + shift, NSMinY(frame) - raise, MAX(24, NSWidth(frame) - shift), hidden ? 0 : NSHeight(frame));
    if (hidden) attributes.hidden = YES, attributes.alpha = 0;
    else if (arriving) attributes.hidden = YES;  // Holds its place, unseen, until it shows itself (Arrive.m); Dia's rows ignore alpha.
    return attributes;
}

// How far each row moves up: the room every hidden row above it took, gap included. The first tab under a
// fold keeps its spot for "N collapsed tabs", so folding one tab moves nothing; the others' room closes as
// far as the fold has (Fold.m).
static void DPTTMeasureFolds(NSCollectionViewLayout *layout, DPTTTree *tree, NSCollectionView *list) {
    NSMutableDictionary *raise = [NSMutableDictionary dictionary];
    NSMutableArray *summaries = [NSMutableArray array];
    CGFloat folded = 0;
    for (NSInteger section = 0; section < list.numberOfSections; section++) {
        NSIndexPath *above = nil;
        for (NSInteger item = 0, count = [list numberOfItemsInSection:section]; item < count; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
            if (folded) raise[path] = @(folded);
            if (![tree.hidden containsObject:path]) {
                above = path;
                continue;
            }
            NSRect frame = [layout layoutAttributesForItemAtIndexPath:path].frame;
            BOOL waiting = [tree.placing containsObject:path];
            NSRect next = item + 1 < count ? [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:item + 1 inSection:section]].frame : NSZeroRect;
            CGFloat room = item + 1 < count ? NSMinY(next) - NSMinY(frame) : NSHeight(frame);
            NSMutableDictionary *summary = summaries.lastObject;
            if (waiting) {
                folded += room;  // A new tab on its way elsewhere says nothing about the tab above it.
            } else if ([summary[@"path"] isEqual:above]) {
                summary[@"count"] = @([summary[@"count"] integerValue] + 1);
                folded += room * DPTTFoldFactor(tree.tabs[above]);
            } else if (above) {
                CGFloat indent = [tree.depths[path] integerValue] * DPTTStepIn(layout, tree);
                [summaries addObject:[@{ @"path" : above, @"top" : @(NSMinY(frame) - folded), @"height" : @(NSHeight(frame)),
                                         @"x" : @(NSMinX(frame) + indent), @"count" : @1 } mutableCopy]];
            } else folded += room;
        }
    }
    tree.raise = raise;
    tree.folded = folded;
    tree.summaries = summaries;
}

static void DPTT_prepare(NSCollectionViewLayout *self, SEL _cmd) {
    DPCallOriginal(DPTT_prepare, self);
    NSCollectionView *list = self.collectionView;
    DPSet(self, &DPTTTreeKey, nil);  // Measure Dia's own frames.
    DPTTTree *tree = DPTreeTabs.on && list.window ? DPTTBuild(list) : nil;
    if (tree.hidden.count) DPTTMeasureFolds(self, tree, list);
    DPSet(self, &DPTTTreeKey, tree);
    DPSet(self, &DPTTPreparedKey, @(DPTreeTabs.on));
    DPTTShowLines(list, tree);
}

static NSArray *DPTT_elements(NSCollectionViewLayout *self, SEL _cmd, NSRect rect) {
    DPTTTree *tree = DPTTTreeOf(self);
    if (!tree.depths.count && !tree.hidden.count && !tree.arriving.count) return DPCallOriginal(DPTT_elements, self, rect);
    // Rows below hidden ones move up into view, so ask for as much further down.
    NSArray *all = DPCallOriginal(DPTT_elements, self, NSMakeRect(NSMinX(rect), NSMinY(rect), NSWidth(rect), NSHeight(rect) + tree.folded));
    NSMutableArray *placed = [NSMutableArray arrayWithCapacity:all.count];
    for (NSCollectionViewLayoutAttributes *each in all) {
        NSCollectionViewLayoutAttributes *moved = DPTTPlaced(self, each);
        if (!moved.hidden && (moved.representedElementCategory != NSCollectionElementCategoryItem || NSIntersectsRect(moved.frame, rect))) [placed addObject:moved];
    }
    return placed;
}

static NSCollectionViewLayoutAttributes *DPTT_item(NSCollectionViewLayout *self, SEL _cmd, NSIndexPath *path) {
    return DPTTPlaced(self, DPCallOriginal(DPTT_item, self, path));
}

static NSCollectionViewLayoutAttributes *DPTT_appearing(NSCollectionViewLayout *self, SEL _cmd, NSIndexPath *path) {
    return DPTTPlaced(self, DPCallOriginal(DPTT_appearing, self, path));
}

static NSSize DPTT_size(NSCollectionViewLayout *self, SEL _cmd) {
    NSSize size = DPCallOriginal(DPTT_size, self);
    return NSMakeSize(size.width, MAX(0, size.height - DPTTTreeOf(self).folded));
}

void DPTTInstallLayout(void) {
    DPHook(DPDiaTabListLayout, @selector(prepareLayout), (IMP)DPTT_prepare);
    DPHook(DPDiaTabListLayout, @selector(layoutAttributesForElementsInRect:), (IMP)DPTT_elements);
    DPHook(DPDiaTabListLayout, @selector(layoutAttributesForItemAtIndexPath:), (IMP)DPTT_item);
    DPHook(DPDiaTabListLayout, @selector(initialLayoutAttributesForAppearingItemAtIndexPath:), (IMP)DPTT_appearing);
    DPHook(DPDiaTabListLayout, @selector(collectionViewContentSize), (IMP)DPTT_size);
}

void DPTTRelayout(void) {
    for (NSCollectionView *list in DPFindViews(DPDiaTabListCollection)) {
        if (![list isKindOfClass:NSCollectionView.class]) continue;
        [list.collectionViewLayout invalidateLayout];
        [list layoutSubtreeIfNeeded];
    }
}

// Every sidebar list has laid out since the switch changed, and lines show only with the tweak on.
NSString *DPTTVerify(BOOL on) {
    for (NSCollectionView *list in DPFindViews(DPDiaTabListCollection)) {
        if (![list isKindOfClass:NSCollectionView.class] || !list.window) continue;
        NSNumber *prepared = DPGet(list.collectionViewLayout, &DPTTPreparedKey);
        if (prepared && prepared.boolValue != on) return on ? @"a tab list hasn't laid out as a tree" : @"a tab list is still laid out as a tree";
        if (!on && DPTTShowsLines(list)) return @"tree lines are still showing";
    }
    return nil;
}
