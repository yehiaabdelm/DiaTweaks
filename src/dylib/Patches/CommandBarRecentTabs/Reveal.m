#import "Patches/CommandBarRecentTabs/RecentTabs.h"

// The command bar keeps itself invisible until Dia has built it. Keep it invisible a little longer, until the
// recent tabs are laid out in Dia's list, so it opens straight onto them instead of an empty bar.
static const CFTimeInterval DPRTHoldLimit = 0.3;
static char DPRTHoldKey, DPRTWantAlphaKey;

static NSTableView *DPRTTable(DPCommandBarOverlay *overlay) {
    NSView *table = DPFindView(overlay.panel, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaSuggestionsTable); });
    return [table isKindOfClass:NSTableView.class] ? (NSTableView *)table : nil;
}

static BOOL DPRTRowsDrawn(NSTableView *table, NSUInteger rows) {
    for (NSUInteger row = 0; row < rows; row++)
        if (![table rowViewAtRow:(NSInteger)row makeIfNecessary:NO]) return NO;
    return rows > 0;
}

static void DPRTRelease(DPCommandBarOverlay *overlay) {
    if (![DPGet(overlay, &DPRTHoldKey) boolValue]) return;
    NSNumber *want = DPGet(overlay, &DPRTWantAlphaKey);
    DPSet(overlay, &DPRTHoldKey, nil);
    DPSet(overlay, &DPRTWantAlphaKey, nil);
    CGFloat alpha = want ? want.doubleValue : 1;
    DPWithoutAnimation(^{
        overlay.shade.alphaValue = alpha;
        overlay.alphaValue = alpha;
    });
}

void DPRTHold(DPCommandBarOverlay *overlay) {
    if (!DPRTOn() || [DPGet(overlay, &DPRTHoldKey) boolValue]) return;
    DPSet(overlay, &DPRTHoldKey, @YES);
    if (overlay.alphaValue > 0) {
        DPSet(overlay, &DPRTWantAlphaKey, @(overlay.alphaValue));
        DPWithoutAnimation(^{ overlay.alphaValue = overlay.shade.alphaValue = 0; });
    }
    CFTimeInterval opened = CACurrentMediaTime();
    __weak DPCommandBarOverlay *weak = overlay;
    NSTimer *check = [NSTimer timerWithTimeInterval:1.0 / 120 repeats:YES block:^(NSTimer *timer) {
        DPCommandBarOverlay *bar = weak;
        if (!bar || ![DPGet(bar, &DPRTHoldKey) boolValue]) return [timer invalidate];
        CFTimeInterval now = CACurrentMediaTime(), elapsed = now - opened;
        if (!DPBarText(bar).string.length) DPRTPlacePlaceholder(bar);  // As soon as the field takes it.
        BOOL done = !bar.superview || elapsed > DPRTHoldLimit || !DPRTBarIsEmpty(bar)
            || (elapsed > 0.08 && (!DPRTBarIsShowing(bar) || !DPRTCandidates(bar).count));
        if (!done && DPGet(bar, &DPRTDeliveredKey)) {
            NSTableView *table = DPRTTable(bar);
            [bar.panel layoutSubtreeIfNeeded];
            NSUInteger rows = MIN([DPGet(bar, &DPRTEntriesKey) count], (NSUInteger)table.numberOfRows);
            done = DPRTRowsDrawn(table, rows);  // The icons fill in on their own a moment later.
        }
        if (!done) return;
        [timer invalidate];
        DPRTRelease(bar);
    }];
    [NSRunLoop.mainRunLoop addTimer:check forMode:NSRunLoopCommonModes];
}

static void DPRT_Overlay_setAlphaValue(DPCommandBarOverlay *self, SEL _cmd, CGFloat alpha) {
    if (alpha > 0 && [DPGet(self, &DPRTHoldKey) boolValue]) {
        DPSet(self, &DPRTWantAlphaKey, @(alpha));
        self.shade.alphaValue = 0;
        alpha = 0;
    }
    DPCallOriginal(DPRT_Overlay_setAlphaValue, self, alpha);
}

static void DPRTOpened(DPCommandBarOverlay *overlay) {
    if (!DPRTOn()) return;
    DPRTNoteOpening(overlay);
    DPRTHold(overlay);
    DPRTPlacePlaceholder(overlay);
    DPRTPlacePlaceholderSoon(overlay);
}

static void DPRT_Overlay_viewDidMoveToSuperview(DPCommandBarOverlay *self, SEL _cmd) {
    DPCallOriginal(DPRT_Overlay_viewDidMoveToSuperview, self);
    if (self.superview) DPRTOpened(self);
}

// A parked bar comes back by being unhidden rather than added again.
static void DPRT_Overlay_viewDidUnhide(DPCommandBarOverlay *self, SEL _cmd) {
    DPCallOriginal(DPRT_Overlay_viewDidUnhide, self);
    DPRTOpened(self);
}

void DPRTInstallReveal(void) {
    DPHookClass(DPCommandBarOverlay.class, @selector(viewDidMoveToSuperview), (IMP)DPRT_Overlay_viewDidMoveToSuperview);
    DPHookClass(DPCommandBarOverlay.class, @selector(viewDidUnhide), (IMP)DPRT_Overlay_viewDidUnhide);
    DPHookClass(DPCommandBarOverlay.class, @selector(setAlphaValue:), (IMP)DPRT_Overlay_setAlphaValue);
}
