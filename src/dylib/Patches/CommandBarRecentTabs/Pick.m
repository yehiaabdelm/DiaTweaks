#import "Patches/CommandBarRecentTabs/RecentTabs.h"

static id DPRTKeyMonitor, DPRTClickMonitor;

// Moving through the rows with the arrow keys fills the field with that row's address.
DPRTEntry *DPRTEntryForText(DPCommandBarOverlay *overlay, NSString *text) {
    if (DPRTIsBlank(text)) return nil;
    NSString *bare = DPRTWithoutScheme(text);
    for (DPRTEntry *entry in DPGet(overlay, &DPRTEntriesKey))
        if ([text isEqualToString:entry.url] || [bare isEqualToString:entry.address] || [text isEqualToString:entry.title]) return entry;
    return nil;
}

static DPRTEntry *DPRTEntryForCell(DPCommandBarOverlay *overlay, NSView *cell) {
    if (!cell) return nil;  // A row Dia hasn't built a view for yet.
    NSMutableArray *parts = [NSMutableArray array];
    NSMutableArray<NSView *> *stack = [NSMutableArray arrayWithObject:cell];
    while (stack.count) {
        NSView *view = stack.lastObject;
        [stack removeLastObject];
        if ([view isKindOfClass:NSTextField.class] && ((NSTextField *)view).stringValue.length) [parts addObject:((NSTextField *)view).stringValue];
        [stack addObjectsFromArray:view.subviews];
    }
    NSString *text = [parts componentsJoinedByString:@" "];
    for (DPRTEntry *entry in DPGet(overlay, &DPRTEntriesKey))
        if ([text containsString:entry.title] && [text containsString:entry.address]) return entry;
    return nil;
}

// A live bar showing our rows: empty, or holding a recent tab's address from the arrow keys.
// Without rows yet (Dia hasn't asked), only an empty bar counts: Return still goes back a tab.
static DPCommandBarOverlay *DPRTListBar(NSWindow *window) {
    DPCommandBarOverlay *overlay = window && !window.attachedSheet ? DPGet(window, &DPOverlayKey) : nil;
    NSTextView *text = DPBarText(overlay);
    if (!DPRTOn() || !overlay || !DPRTBarIsLive(overlay) || !text || text.hasMarkedText) return nil;
    if (![DPGet(overlay, &DPRTEntriesKey) count]) return DPRTIsBlank(text.string) && DPRTCandidates(overlay).count ? overlay : nil;
    return DPRTIsBlank(text.string) || DPRTEntryForText(overlay, text.string) ? overlay : nil;
}

static NSEvent *DPRTHandleReturn(NSEvent *event) {
    if (event.keyCode != 36 && event.keyCode != 76) return event;
    if (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift)) return event;
    DPCommandBarOverlay *overlay = DPRTListBar(event.window);
    if (!overlay) return event;
    if (event.isARepeat) return nil;
    NSArray<DPRTEntry *> *entries = DPGet(overlay, &DPRTEntriesKey);
    DPRTEntry *entry = DPRTEntryForText(overlay, DPBarText(overlay).string);
    NSTableView *table = (NSTableView *)DPFindView(overlay.panel, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaSuggestionsTable); });
    NSInteger row = !entry && [table isKindOfClass:NSTableView.class] ? table.selectedRow : -1;
    if (row >= 0) entry = DPRTEntryForCell(overlay, [table rowViewAtRow:row makeIfNecessary:NO]);
    // With the placeholder in the field, Return never searches: it goes back a tab.
    DPRTGoToTab(overlay, (entry ?: entries.firstObject).tab ?: DPRTCandidates(overlay).firstObject);
    return nil;
}

static NSEvent *DPRTHandleClick(NSEvent *event) {
    NSWindow *window = event.window;
    DPCommandBarOverlay *overlay = DPRTListBar(window);
    NSView *hit = overlay ? [window.contentView hitTest:event.locationInWindow] : nil;
    if (![hit isDescendantOf:overlay.panel]) return event;
    for (NSView *view = hit; view; view = view.superview) {
        if (!DPIsKind(view, DPDiaSuggestionCell)) continue;
        DPRTEntry *entry = DPRTEntryForCell(overlay, view);
        if (!entry) return event;
        DPRTGoToTab(overlay, entry.tab);
        return nil;
    }
    return event;
}

// Switching away from the bar's brand-new tab and then closing it makes Dia, and Open New Tabs Next to
// Current, take you back to the tab the new one came from. So close the bar the way Escape does, which lands
// you on the tab you were on, the page behind the bar, then switch as an ordinary tab switch.
void DPRTGoToTab(DPCommandBarOverlay *overlay, id tab) {
    NSWindow *window = overlay.host;
    NSString *target = DPTabID(tab), *from = DPGet(overlay, &DPRTCurrentKey) ?: DPTabID(overlay.returnTab);
    if (!window || !target) return;
    NSTextView *text = DPBarText(overlay);
    if (DPRTIsPlaceholder(text.string) || DPRTEntryForText(overlay, text.string)) text.string = @"";  // Nothing for Remember What You Typed.
    DPWithoutAnimation(^{ overlay.alphaValue = overlay.shade.alphaValue = 0; });
    DPCancelCommandBar(overlay);
    DPWithoutAnimation(^{ overlay.alphaValue = 1; });  // The bar is reused for the next ⌘T.
    CFTimeInterval closed = CACurrentMediaTime();
    __block CFTimeInterval asked = 0, lastAsk = 0;
    __block int steady = 0;
    NSTimer *wait = [NSTimer timerWithTimeInterval:1.0 / 240 repeats:YES block:^(NSTimer *timer) {
        CFTimeInterval now = CACurrentMediaTime();
        NSString *front = DPActiveTabID(window);
        BOOL waiting = !asked && !(from && [front isEqual:from]) && now - closed < 0.25;
        BOOL landed = asked && [front isEqual:target];
        steady = landed ? steady + 1 : 0;
        if (waiting) return;
        if (steady >= 30 || (asked && now - asked > 0.8)) return [timer invalidate];  // Stayed put, or gave up.
        if (landed || now - lastAsk < 0.06) return;
        // Ask again until it lands: Dia can still be settling from closing the bar.
        id fresh = DPScriptTabInAnyProfile(DPScriptWindow(window), target);
        if (!fresh) return [timer invalidate];
        if (!asked) asked = now;
        lastAsk = now;
        DPFocusTab(fresh);
    }];
    [NSRunLoop.mainRunLoop addTimer:wait forMode:NSRunLoopCommonModes];
}

BOOL DPRTWatchingInput(void) { return DPRTKeyMonitor && DPRTClickMonitor; }

void DPRTWatchInput(BOOL on) {
    DPSyncMonitor(&DPRTKeyMonitor, on, NSEventMaskKeyDown, ^NSEvent *(NSEvent *event) { return DPRTHandleReturn(event); });
    DPSyncMonitor(&DPRTClickMonitor, on, NSEventMaskLeftMouseDown, ^NSEvent *(NSEvent *event) { return DPRTHandleClick(event); });
}
