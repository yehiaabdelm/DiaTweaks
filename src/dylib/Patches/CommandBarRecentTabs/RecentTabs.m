#import "Patches/CommandBarRecentTabs/RecentTabs.h"

char DPRTCurrentKey, DPRTEntriesKey, DPRTMatchesKey, DPRTDeliveredKey;

@implementation DPRTEntry
@end

static const NSUInteger DPRTRecentLimit = 30, DPRTRows = 6;
static NSMapTable<NSWindow *, NSMutableArray<NSString *> *> *DPRTRecent;
static NSTimer *DPRTTimer;

BOOL DPRTOn(void) { return DPCommandBarRecentTabs.on && DPCommandBar.on; }

// On screen, though Dia may not have made the bar's new tab yet. A bar is added to the window just before
// it's recorded as the window's bar, so one not recorded yet counts while nothing else is.
BOOL DPRTBarIsShowing(DPCommandBarOverlay *overlay) {
    NSWindow *window = overlay.host;
    DPCommandBarOverlay *recorded = window ? DPGet(window, &DPOverlayKey) : nil;
    return window && (recorded == overlay || !recorded) && overlay.superview && !overlay.hidden && DPSpareIn(window) != overlay;
}

BOOL DPRTBarIsLive(DPCommandBarOverlay *overlay) {
    NSWindow *window = overlay.host;
    return window && DPGet(window, &DPOverlayKey) == overlay && overlay.superview && !overlay.hidden && overlay.openedTab && DPSpareIn(window) != overlay;
}

// While a bar is open the front tab is the bar's own, which says nothing about where you were.
static void DPRTNote(NSWindow *window, NSString *tabID) {
    DPCommandBarOverlay *open = window ? DPGet(window, &DPOverlayKey) : nil;
    if (!window || !tabID || (open.superview && !open.hidden) || [DPTabID(open.openedTab) isEqual:tabID]) return;
    NSMutableArray *recent = [DPRTRecent objectForKey:window];
    if (!recent) [DPRTRecent setObject:(recent = [NSMutableArray array]) forKey:window];
    if ([recent.lastObject isEqual:tabID]) return;
    [recent removeObject:tabID];
    [recent addObject:tabID];
    if (recent.count > DPRTRecentLimit) [recent removeObjectAtIndex:0];
}

static void DPRTNoteFront(NSWindow *window) { if (window) DPRTNote(window, DPActiveTabID(window)); }

// Dia moves a tab's content pane into the window each time that tab comes to the front.
static void DPRT_ContentPane_viewDidMoveToWindow(NSView *self, SEL _cmd) {
    DPCallOriginal(DPRT_ContentPane_viewDidMoveToWindow, self);
    if (!DPRTOn() || !self.window) return;
    __weak NSWindow *window = self.window;
    dispatch_async(dispatch_get_main_queue(), ^{ DPRTNoteFront(window); });
}

// The front tab is already the bar's new tab by now, so the tab you were on is the last one noted.
void DPRTNoteOpening(DPCommandBarOverlay *overlay) {
    NSWindow *window = overlay.window ?: overlay.host;
    if (!window || !DPRTOn()) return;
    NSMutableArray *recent = [DPRTRecent objectForKey:window];
    NSString *current = recent.lastObject ?: DPTabID(overlay.returnTab);
    DPSet(overlay, &DPRTCurrentKey, current);
    DPSet(overlay, &DPRTEntriesKey, nil);
    DPSet(overlay, &DPRTMatchesKey, nil);
    DPSet(overlay, &DPRTDeliveredKey, nil);
}

// Recent tabs in the bar's space, newest first, then the window's other tabs, without the bar's tab or yours.
NSArray *DPRTCandidates(DPCommandBarOverlay *overlay) {
    NSWindow *window = overlay.host;
    NSString *barID = DPTabID(overlay.openedTab), *current = DPGet(overlay, &DPRTCurrentKey) ?: DPTabID(overlay.returnTab);
    if (!window || !current) return @[];
    id scriptWindow = DPScriptWindow(window);
    id space = DPScriptProfileHolding(scriptWindow, current) ?: scriptWindow;
    NSMutableArray *tabs = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet setWithObjects:current, barID ?: @"", DPActiveTabID(window) ?: @"", nil];
    void (^add)(id) = ^(id tab) {
        NSString *tabID = DPTabID(tab);
        if (!tab || !tabID || [seen containsObject:tabID] || tabs.count == DPRTRows) return;
        [seen addObject:tabID];
        [tabs addObject:tab];
    };
    for (NSString *tabID in [DPRTRecent objectForKey:window].reverseObjectEnumerator) add(DPScriptTabIn(space, tabID));
    for (id tab in DPScriptTabs(space)) add(tab);
    return tabs;
}

static void DPApplyRecentTabs(DPPatch *patch) {
    patch->progress = patch->on;
    DPRTWatchText(patch->on);
    DPRTWatchInput(patch->on);
    [DPRTTimer invalidate];
    // Backstop for switches that don't move a content pane.
    DPRTTimer = patch->on ? [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        NSWindow *key = NSApp.keyWindow;
        if (key && DPScriptWindow(key)) DPRTNoteFront(key);
    }] : nil;
}

// Apply only runs when the switch changes, so a tweak that's on when Dia opens starts watching here.
static void DPInstallRecentTabs(void) {
    DPRTRecent = [NSMapTable weakToStrongObjectsMapTable];
    DPHook(DPDiaContentPane, @selector(viewDidMoveToWindow), (IMP)DPRT_ContentPane_viewDidMoveToWindow);
    DPRTInstallPlaceholder();
    DPRTInstallReveal();
    DPApplyRecentTabs(&DPCommandBarRecentTabs);
}

// An open, empty new-tab bar should be showing our rows; with no bar open there's nothing to check.
static NSString *DPVerifyRecentTabs(DPPatch *patch) {
    if (DPRTWatchingInput() != patch->on) return patch->on ? @"Return and clicks aren't watched" : @"Return and clicks are still watched";
    for (NSWindow *window in NSApp.windows) {
        DPCommandBarOverlay *overlay = DPGet(window, &DPOverlayKey);
        if (!overlay || !DPRTBarIsLive(overlay) || !DPRTBarIsEmpty(overlay)) continue;
        BOOL shows = [DPGet(overlay, &DPRTEntriesKey) count] > 0;
        if (patch->on && !shows && DPRTCandidates(overlay).count) return @"empty bar shows no recent tabs";
        if (!patch->on && shows && DPRTIsPlaceholder(DPBarText(overlay).string)) return @"recent tabs still showing";
    }
    return nil;
}

DP_PATCH(DPCommandBarRecentTabs) {
    .key = @"commandBarRecentTabs",
    .order = 94,
    .title = @"Show Recent Tabs",
    .detail = @"List your recent tabs in the empty command bar, like Arc. Return goes back to the tab you were on before, ↑ and ↓ pick another, and typing shows the usual results.",
    .symbol = @"clock.arrow.circlepath",
    .tint = @"systemOrangeColor",
    .requires = @"commandBar",
    .section = @"Behavior",
    .classes = DPClasses(DPDiaContentPane, DPDiaBrowser, DPDiaAutocompleteMatch, DPDiaAutocompleteResult, DPDiaSuggestionsTable, DPDiaSuggestionCell),
    .install = DPInstallRecentTabs,
    .apply = DPApplyRecentTabs,
    .verify = DPVerifyRecentTabs,
};
