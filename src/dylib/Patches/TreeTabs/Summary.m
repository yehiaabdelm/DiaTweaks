#import "Patches/TreeTabs/TreeTabs.h"

// Under a folded tab, the tree line runs into "3 collapsed tabs". Pointing at it brightens it with a short
// fade and shows the pointing hand; clicking it unfolds the tab (Toggle.m).
static char DPTTHoverTabKey, DPTTHoverLevelKey, DPTTFadeKey;
static const CGFloat DPTTDim = 0.55, DPTTBright = 0.9, DPTTRadius = 5;
static const CFTimeInterval DPTTFade = 0.15;

// Each folded tab's summary, on the spot of the first tab under it: where the line leaves the parent, its corner,
// that row's top and height, where the words start (that row's icon), and how far it has faded in.
typedef void (^DPTTSummaryVisit)(CGFloat from, NSPoint corner, CGFloat top, CGFloat height, CGFloat textX, NSInteger count, NSString *tab, CGFloat alpha);

static void DPTTVisitSummary(NSCollectionView *list, NSIndexPath *parentPath, NSString *tab, CGFloat top, CGFloat height, CGFloat rowX,
                             NSInteger count, CGFloat alpha, DPTTSummaryVisit visit) {
    NSCollectionViewLayoutAttributes *parent = [list.collectionViewLayout layoutAttributesForItemAtIndexPath:parentPath];
    if (!parent || parent.hidden || !tab) return;
    CGFloat iconMid = DPTTIconMid(list, parentPath), x = NSMinX(parent.frame) + iconMid;
    visit(NSMidY(parent.frame) + 10, NSMakePoint(x, top + height / 2), top, height, rowX + iconMid - 8, count, tab, alpha);
}

static void DPTTEachSummary(NSCollectionView *list, DPTTSummaryVisit visit) {
    NSCollectionViewLayout *layout = list.collectionViewLayout;
    DPTTTree *tree = DPTTTreeOf(layout);
    for (NSDictionary *summary in tree.summaries)
        DPTTVisitSummary(list, summary[@"path"], tree.tabs[summary[@"path"]], [summary[@"top"] doubleValue], [summary[@"height"] doubleValue],
                         [summary[@"x"] doubleValue], [summary[@"count"] integerValue], 1, visit);
    // While a fold fades, its summary fades the other way on its first tab's spot.
    CGFloat alpha = 0;
    NSString *fold = DPTTFadingFold(&alpha);
    NSIndexPath *parentPath = nil, *first = nil;
    NSInteger count = 0;
    for (NSInteger section = 0; fold && section < list.numberOfSections; section++)
        for (NSInteger item = 0, rows = [list numberOfItemsInSection:section]; item < rows; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
            if ([tree.tabs[path] isEqual:fold]) parentPath = path, count = 0, first = nil;
            else if (parentPath && [DPTTAncestors(tree.tabs[path]) containsObject:fold]) first = first ?: path, count++;
            else if (parentPath && first) break;
        }
    if (!first) return;
    NSRect frame = [layout layoutAttributesForItemAtIndexPath:first].frame;
    DPTTVisitSummary(list, parentPath, fold, NSMinY(frame), NSHeight(frame), NSMinX(frame), count, alpha, visit);
}

NSString *DPTTSummaryAt(NSCollectionView *list, NSPoint point) {
    __block NSString *found = nil;
    DPTTEachSummary(list, ^(CGFloat from, NSPoint corner, CGFloat top, CGFloat height, CGFloat textX, NSInteger count, NSString *tab, CGFloat alpha) {
        if (alpha >= 1 && NSPointInRect(point, NSMakeRect(corner.x - 6, top, NSWidth(list.bounds) - corner.x, height))) found = tab;
    });
    return found;
}

void DPTTDrawSummaries(NSCollectionView *list, NSBezierPath *path) {
    NSString *hovered = DPGet(list, &DPTTHoverTabKey);
    CGFloat level = [DPGet(list, &DPTTHoverLevelKey) doubleValue];
    NSFont *font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    DPTTEachSummary(list, ^(CGFloat from, NSPoint corner, CGFloat top, CGFloat height, CGFloat textX, NSInteger count, NSString *tab, CGFloat shown) {
        // The line ends where a tab's would, just short of the icon, so the summary takes the tab's place exactly.
        NSBezierPath *line = shown < 1 ? [NSBezierPath bezierPath] : path;
        [line moveToPoint:NSMakePoint(corner.x, from)];
        [line appendBezierPathWithArcFromPoint:corner toPoint:NSMakePoint(textX - 4, corner.y) radius:MIN(DPTTRadius, corner.y - from)];
        [line lineToPoint:NSMakePoint(textX - 4, corner.y)];
        if (shown < 1) {
            line.lineWidth = path.lineWidth;
            line.lineCapStyle = NSLineCapStyleRound;
            [[NSColor.labelColor colorWithAlphaComponent:0.2 * shown] setStroke];
            [line stroke];
        }
        CGFloat alpha = ([tab isEqual:hovered] ? DPTTDim + (DPTTBright - DPTTDim) * level : DPTTDim) * shown;
        NSDictionary *words = @{ NSFontAttributeName : font, NSForegroundColorAttributeName : [NSColor.labelColor colorWithAlphaComponent:alpha] };
        NSString *text = [NSString stringWithFormat:count == 1 ? @"%ld collapsed tab" : @"%ld collapsed tabs", (long)count];
        [text drawAtPoint:NSMakePoint(textX, corner.y - [text sizeWithAttributes:words].height / 2) withAttributes:words];
    });
}

// Eases the hovered summary toward bright, or back to dim once the pointer leaves it.
static void DPTTFadeTo(NSCollectionView *list, NSView *lines, BOOL bright) {
    [(NSTimer *)DPGet(list, &DPTTFadeKey) invalidate];
    __weak NSCollectionView *weakList = list;
    __weak NSView *weakLines = lines;
    NSTimer *fade = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *timer) {
        NSCollectionView *owner = weakList;
        CGFloat level = [DPGet(owner, &DPTTHoverLevelKey) doubleValue] + (bright ? 1 : -1) / (DPTTFade * 60);
        level = MIN(1, MAX(0, level));
        DPSet(owner, &DPTTHoverLevelKey, @(level));
        if (!bright && level == 0) DPSet(owner, &DPTTHoverTabKey, nil);
        weakLines.needsDisplay = YES;
        if (!owner || level == (bright ? 1 : 0)) [timer invalidate];
    }];
    DPSet(list, &DPTTFadeKey, fade);
    [NSRunLoop.mainRunLoop addTimer:fade forMode:NSRunLoopCommonModes];
}

void DPTTHoverSummary(NSCollectionView *list, NSView *lines, NSPoint point) {
    NSString *tab = lines ? DPTTSummaryAt(list, point) : nil, *was = DPGet(list, &DPTTHoverTabKey);
    BOOL brightening = [DPGet(list, &DPTTFadeKey) isValid] && [DPGet(list, &DPTTHoverLevelKey) doubleValue] < 1 && was;
    if (tab) [NSCursor.pointingHandCursor set];
    if ([tab isEqual:was] && (brightening || [DPGet(list, &DPTTHoverLevelKey) doubleValue] == 1)) return;
    if (tab) {
        if (![tab isEqual:was]) DPSet(list, &DPTTHoverLevelKey, @0);
        DPSet(list, &DPTTHoverTabKey, tab);
        return DPTTFadeTo(list, lines, YES);
    }
    if (!was) return;
    [NSCursor.arrowCursor set];
    DPTTFadeTo(list, lines, NO);
}
