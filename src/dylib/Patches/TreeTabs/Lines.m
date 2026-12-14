#import "Patches/TreeTabs/TreeTabs.h"

// Thin lines behind the rows, from under a parent's icon down and across to each child's icon.
@interface DPTTLines : NSView
@property(weak) NSCollectionView *list;
@end

static char DPTTLinesKey;
static const CGFloat DPTTIconFallback = 20, DPTTRadius = 5;

// A row's favicon: the first small square view in it.
NSView *DPTTIconView(NSView *row) {
    return DPFindView(row, ^BOOL(NSView *view) {
        NSSize size = view.frame.size;
        return view != row && !view.hidden && size.width >= 12 && size.width <= 20 && size.height >= 12 && size.height <= 20;
    });
}

// Where a row's icon sits across it, measured from the row's own views.
CGFloat DPTTIconMid(NSCollectionView *list, NSIndexPath *path) {
    NSView *row = [list itemAtIndexPath:path].view, *icon = DPTTIconView(row);
    return icon ? [icon convertPoint:NSMakePoint(NSMidX(icon.bounds), 0) toView:row].x : DPTTIconFallback;
}

@implementation DPTTLines

- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }

// The lines span the list, so they watch the pointer for the fold chevron; tracking ignores hit-testing.
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    NSTrackingAreaOptions options = NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingCursorUpdate | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint point = [self.list convertPoint:event.locationInWindow fromView:nil];
    DPTTHover(self.list, point);
    DPTTHoverSummary(self.list, self, point);
}
- (void)mouseEntered:(NSEvent *)event { [self mouseMoved:event]; }
- (void)cursorUpdate:(NSEvent *)event { [self mouseMoved:event]; }
- (void)mouseExited:(NSEvent *)event {
    DPTTHover(self.list, NSMakePoint(-1e4, -1e4));
    DPTTHoverSummary(self.list, self, NSMakePoint(-1e4, -1e4));
}

- (void)drawRect:(NSRect)dirty {
    NSCollectionView *list = self.list;
    NSCollectionViewLayout *layout = list.collectionViewLayout;
    DPTTTree *tree = DPTTTreeOf(layout);
    NSBezierPath *path = [NSBezierPath bezierPath];
    path.lineWidth = 1.5;
    path.lineCapStyle = NSLineCapStyleRound;
    path.lineJoinStyle = NSLineJoinStyleRound;
    NSMutableArray<NSArray *> *growing = [NSMutableArray array];
    NSBezierPath *fading = [NSBezierPath bezierPath];  // Lines into tabs fading as they fold or unfold.
    CGFloat summaryShown = 0;
    NSString *fold = DPTTFadingFold(&summaryShown);
    for (NSArray<NSIndexPath *> *edge in tree.edges) {
        NSCollectionViewLayoutAttributes *child = [layout layoutAttributesForItemAtIndexPath:edge[0]];
        NSCollectionViewLayoutAttributes *parent = [layout layoutAttributesForItemAtIndexPath:edge[1]];
        if (!child || !parent || child.hidden || parent.hidden || NSHeight(child.frame) < 4 || NSHeight(parent.frame) < 4) continue;
        CGFloat x = NSMinX(parent.frame) + DPTTIconMid(list, edge[1]), top = NSMidY(parent.frame) + 10;
        // Deep trees step in less, so the stub to the child's icon can shrink to nothing; keep a short one,
        // tucked under the icon if need be, rather than dropping the line.
        CGFloat y = NSMidY(child.frame), end = MAX(x + 4, NSMinX(child.frame) + DPTTIconMid(list, edge[0]) - 12);
        if (y - top < 3) continue;
        CGFloat radius = MIN(DPTTRadius, MIN(end - x, y - top));
        CGFloat shown = DPTTRevealProgress(tree.tabs[edge[0]]);
        if (shown >= 1) {
            NSBezierPath *into = fold && [DPTTAncestors(tree.tabs[edge[0]]) containsObject:fold] ? fading : path;
            [into moveToPoint:NSMakePoint(x, top)];
            [into appendBezierPathWithArcFromPoint:NSMakePoint(x, y) toPoint:NSMakePoint(end, y) radius:radius];
            [into lineToPoint:NSMakePoint(end, y)];
            continue;
        }
        // A new tab's line carries on from where its parent's line already reaches, so nothing is drawn twice.
        CGFloat from = top;
        for (NSArray<NSIndexPath *> *other in tree.edges) {
            if (other == edge || ![other[1] isEqual:edge[1]] || DPTTRevealProgress(tree.tabs[other[0]]) < 1) continue;
            from = MAX(from, MIN(y - radius, NSMidY([layout layoutAttributesForItemAtIndexPath:other[0]].frame) - DPTTRadius));
        }
        NSBezierPath *line = [NSBezierPath bezierPath];
        [line moveToPoint:NSMakePoint(x, from)];
        [line appendBezierPathWithArcFromPoint:NSMakePoint(x, y) toPoint:NSMakePoint(end, y) radius:radius];
        [line lineToPoint:NSMakePoint(end, y)];
        [growing addObject:@[ line, @(shown * ((y - from) + (end - x))) ]];
    }
    DPTTDrawSummaries(list, path);
    // One stroke, so lines that share a stretch don't darken it.
    [[NSColor.labelColor colorWithAlphaComponent:0.2] setStroke];
    [path stroke];
    if (!fading.isEmpty) {
        fading.lineWidth = path.lineWidth;
        fading.lineCapStyle = NSLineCapStyleRound;
        [[NSColor.labelColor colorWithAlphaComponent:0.2 * (1 - summaryShown)] setStroke];
        [fading stroke];
        [[NSColor.labelColor colorWithAlphaComponent:0.2] setStroke];
    }
    for (NSArray *grow in growing) {
        NSBezierPath *line = grow[0];
        CGFloat length = [grow[1] doubleValue], dash[2] = { MAX(0.01, length), 1e4 };
        line.lineWidth = path.lineWidth;
        line.lineCapStyle = NSLineCapStyleRound;
        [line setLineDash:dash count:2 phase:0];
        [line stroke];
    }
}

@end

void DPTTShowLines(NSCollectionView *list, DPTTTree *tree) {
    DPTTLines *lines = DPGet(list, &DPTTLinesKey);
    DPTTTrackList(list);
    if (!tree.edges.count) {
        DPTTHover(list, NSMakePoint(-1e4, -1e4));
        DPTTHoverSummary(list, nil, NSMakePoint(-1e4, -1e4));
        [lines removeFromSuperview];
        DPSet(list, &DPTTLinesKey, nil);
        return;
    }
    if (!lines) {
        lines = [[DPTTLines alloc] initWithFrame:list.bounds];
        lines.list = list;
        lines.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        DPSet(list, &DPTTLinesKey, lines);
    }
    if (lines.superview != list) [list addSubview:lines positioned:NSWindowBelow relativeTo:nil];
    lines.frame = list.bounds;
    lines.needsDisplay = YES;
}

void DPTTRedrawLines(NSCollectionView *list) {
    NSView *lines = list ? DPGet(list, &DPTTLinesKey) : nil;
    lines.needsDisplay = YES;
}

BOOL DPTTShowsLines(NSCollectionView *list) {
    NSView *lines = DPGet(list, &DPTTLinesKey);
    return lines.superview == list && !lines.hidden;
}
