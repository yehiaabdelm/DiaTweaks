#import "Patches/CommandBarRecentTabs/RecentTabs.h"
#import <objc/message.h>

// Dia only asks for suggestions once the bar has text, so an empty bar holds one invisible, selected
// character. Dia asks, we answer with recent tabs, and the first key typed replaces it. U+200B won't do:
// Foundation counts it as whitespace and Dia trims it away. If Dia doesn't ask for the combining grapheme
// joiner, the word joiner is tried next.
static NSArray<NSString *> *DPRTPlaceholders(void) { return @[ @"͏", @"⁠" ]; }
static NSString *DPRTPlaceholder = @"͏";
static CFTimeInterval DPRTLastAsk;
static id DPRTTextObserver;

BOOL DPRTIsPlaceholder(NSString *string) { return string.length == 1 && [DPRTPlaceholders() containsObject:string]; }
BOOL DPRTIsBlank(NSString *string) { return !string.length || DPRTIsPlaceholder(string); }

BOOL DPRTBarIsEmpty(DPCommandBarOverlay *overlay) {
    NSTextView *text = DPBarText(overlay);
    return text && !text.hasMarkedText && DPRTIsBlank(text.string);
}

void DPRTPlacePlaceholder(DPCommandBarOverlay *overlay) {
    NSTextView *text = DPRTOn() && DPRTBarIsShowing(overlay) ? DPBarText(overlay) : nil;
    if (!text || text.hasMarkedText || text.string.length || !DPRTCandidates(overlay).count) return;
    CFTimeInterval placed = CACurrentMediaTime();
    [text insertText:DPRTPlaceholder replacementRange:NSMakeRange(0, 0)];
    text.selectedRange = NSMakeRange(0, text.string.length);
    __weak NSTextView *weak = text;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        NSTextView *field = weak;
        NSArray *all = DPRTPlaceholders();
        NSUInteger next = [all indexOfObject:DPRTPlaceholder] + 1;
        if (DPRTLastAsk >= placed || !field || !DPRTIsPlaceholder(field.string) || next >= all.count) return;
        DPRTPlaceholder = all[next];
        [field insertText:@"" replacementRange:NSMakeRange(0, field.string.length)];  // Placed again on the change.
    });
}

// The field may not be ready the moment the bar appears, so try a few times; only the first one lands.
void DPRTPlacePlaceholderSoon(DPCommandBarOverlay *overlay) {
    __weak DPCommandBarOverlay *weak = overlay;
    dispatch_async(dispatch_get_main_queue(), ^{ DPRTPlacePlaceholder(weak); });
    for (int ms = 16; ms <= 300; ms = ms < 64 ? ms + 16 : ms * 2)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ DPRTPlacePlaceholder(weak); });
}

// Typed or pasted text never keeps the placeholder, wherever the caret was.
static void DPRTStripPlaceholder(NSTextView *text) {
    NSString *string = text.string, *clean = string;
    if (string.length < 2 || text.hasMarkedText) return;
    NSString *upTo = [string substringToIndex:MIN(text.selectedRange.location, string.length)];
    NSUInteger before = 0;
    for (NSString *placeholder in DPRTPlaceholders()) {
        before += [upTo componentsSeparatedByString:placeholder].count - 1;
        clean = [clean stringByReplacingOccurrencesOfString:placeholder withString:@""];
    }
    if ([clean isEqualToString:string]) return;
    NSUInteger caret = text.selectedRange.location - before;
    [text insertText:clean replacementRange:NSMakeRange(0, string.length)];
    text.selectedRange = NSMakeRange(MIN(caret, clean.length), 0);
}

// For the placeholder, answer at once with recent tabs and run no real search: nothing to wait for, and
// nothing sent to the search engine.
static BOOL DPRT_Browser_autocomplete(id self, SEL _cmd, NSString *text, int cursor, BOOL prevent, BOOL fresh, id keyword, id *error, void (^completion)(id, BOOL)) {
    DPCommandBarOverlay *overlay = DPRTOn() && completion && DPRTIsPlaceholder(text) ? DPGet(NSApp.keyWindow, &DPOverlayKey) : nil;
    Class resultClass = objc_getClass(DPDiaAutocompleteResult);
    NSMutableArray *entries = [NSMutableArray array];
    NSArray *matches = overlay && DPRTBarIsShowing(overlay) && DPRTBarIsEmpty(overlay) && [resultClass instancesRespondToSelector:@selector(init:perProviderMatches:)]
        ? DPRTMatches(overlay, entries) : nil;
    if (!matches.count) return DPCallOriginal(DPRT_Browser_autocomplete, self, text, cursor, prevent, fresh, keyword, error, completion);
    DPRTLastAsk = CACurrentMediaTime();
    DPSet(overlay, &DPRTEntriesKey, entries);
    DPSet(overlay, &DPRTMatchesKey, matches);
    id result = ((id (*)(id, SEL, id, id))objc_msgSend)([resultClass alloc], @selector(init:perProviderMatches:), matches, @{ @"HistoryQuick" : matches });
    void (^finish)(id, BOOL) = [completion copy];
    __weak DPCommandBarOverlay *weak = overlay;
    dispatch_async(dispatch_get_main_queue(), ^{
        DPCommandBarOverlay *bar = weak;
        if (!bar || !DPRTBarIsEmpty(bar)) return;
        finish(result, YES);
        [bar.panel layoutSubtreeIfNeeded];  // Draw the rows now rather than on Dia's next pass.
        DPSet(bar, &DPRTDeliveredKey, @(CACurrentMediaTime()));
    });
    return YES;
}

void DPRTInstallPlaceholder(void) {
    DPHook(DPDiaBrowser, @selector(autocomplete:cursorPosition:preventInlineAutocomplete:startFresh:keyword:error:completion:), (IMP)DPRT_Browser_autocomplete);
}

void DPRTWatchText(BOOL on) {
    if (on == (DPRTTextObserver != nil)) return;
    if (!on) return [NSNotificationCenter.defaultCenter removeObserver:DPRTTextObserver], (void)(DPRTTextObserver = nil);
    DPRTTextObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSTextDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        NSTextView *text = note.object;
        DPCommandBarOverlay *overlay = [text isKindOfClass:NSTextView.class] && text.window ? DPGet(text.window, &DPOverlayKey) : nil;
        if (!overlay || DPBarText(overlay) != text) return;
        __weak NSTextView *weakText = text;
        __weak DPCommandBarOverlay *weakBar = overlay;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTextView *field = weakText;
            if (!field) return;
            if (!field.string.length) DPRTPlacePlaceholder(weakBar);  // Deleting back to empty shows recent tabs again.
            else DPRTStripPlaceholder(field);
        });
    }];
}
