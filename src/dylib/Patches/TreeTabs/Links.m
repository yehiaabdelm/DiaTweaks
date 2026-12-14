#import "Patches/TreeTabs/TreeTabs.h"
#import "Commands/GroupTabs/GroupTabs.h"

// Like Horse: a link you click opens its page as a child tab, and the page you were on stays as its parent.
static CFTimeInterval DPTTClickedAt;
static id DPTTUpMonitor;

static BOOL DPTTJustClicked(void) {
    NSEventModifierFlags held = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagShift | NSEventModifierFlagControl;
    return !(NSEvent.modifierFlags & held) && CACurrentMediaTime() - DPTTClickedAt < 1;
}

// A jump within the page isn't a new page.
static BOOL DPTTSamePage(NSURL *from, NSURL *to) {
    NSURLComponents *a = [NSURLComponents componentsWithURL:from resolvingAgainstBaseURL:NO], *b = [NSURLComponents componentsWithURL:to resolvingAgainstBaseURL:NO];
    a.fragment = b.fragment = nil;
    return [a.URL isEqual:b.URL];
}

// Only the front tab of a window with tabs in the sidebar, so not a Peek, Little Dia or the other side of a split.
static NSString *DPTTFrontTabShowing(id page, NSURL *from) {
    NSWindow *window = DPBrowserWindow(DPBrowserOfContents(page));
    if (!window || !DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabListCollection); })) return nil;
    NSString *front = DPActiveTabID(window);
    NSString *address = [DPValueForKey(DPScriptTab(window, front), @"URL") description];
    return [address isEqual:from.absoluteString] ? front : nil;
}

static NSInteger DPTT_decidePolicy(id self, SEL _cmd, id webContents, id action) {
    NSInteger policy = DPCallOriginal(DPTT_decidePolicy, self, webContents, action);
    if (DPTreeTabs.on && CACurrentMediaTime() - DPTTClickedAt < 1) {
        NSString *where = [[DPValueForKey(action, @"url") description] copy];
        NSInteger kind = [DPValueForKey(action, @"navigationType") integerValue], asked = [DPValueForKey(action, @"navigationDisposition") integerValue];
        unsigned long held = (unsigned long)(NSEvent.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask);
        dispatch_async(dispatch_get_main_queue(), ^{ DPTTLog(@"decide: %@ type %ld disposition %ld -> policy %ld, keys 0x%lx", where, (long)kind, (long)asked, (long)policy, held); });
    }
    if (!DPTreeTabs.on || !DPTreeTabsLinks.on || policy != DPCurrentTab || !DPTTJustClicked()) return policy;
    NSInteger type = [DPValueForKey(action, @"navigationType") integerValue];
    NSInteger disposition = [DPValueForKey(action, @"navigationDisposition") integerValue];
    if (type != 0 || disposition != DPCurrentTab) return policy;  // 0 is a link activation.
    NSURL *to = DPValueForKey(action, @"url"), *from = DPValueForKey(webContents, @"url");
    if (![to isKindOfClass:NSURL.class] || ![from isKindOfClass:NSURL.class] || !DPIsWebURL(to) || !DPIsWebURL(from) || DPTTSamePage(from, to)) return policy;
    NSString *parent = DPTTFrontTabShowing(webContents, from);
    if (!parent) {
        DPTTLog(@"click: %@ -> %@ stays in its tab: not the front tab of a sidebar window", from.host, to.host);
        return policy;
    }
    NSString *why = [NSString stringWithFormat:@"click opens %@%@ as a child", to.host, to.path];
    dispatch_async(dispatch_get_main_queue(), ^{ DPTTExpectChildOf(parent, why); });  // Not from inside Dia's decision.
    return DPForegroundTab;
}

static void DPApplyTreeTabsLinks(DPPatch *patch) {
    DPSyncMonitor(&DPTTUpMonitor, patch->on, NSEventMaskLeftMouseUp, ^NSEvent *(NSEvent *event) {
        DPTTClickedAt = CACurrentMediaTime();
        return event;
    });
}

static void DPInstallTreeTabsLinks(void) {
    DPApplyTreeTabsLinks(&DPTreeTabsLinks);
    DPOnLaunch(^{ DPHook(DPDiaWebContent, @selector(webContents:decidePolicyForNavigationAction:), (IMP)DPTT_decidePolicy); });
}

static NSString *DPVerifyTreeTabsLinks(DPPatch *patch) {
    if ((DPTTUpMonitor != nil) != patch->on) return patch->on ? @"clicks aren't watched" : @"clicks are still watched";
    return nil;
}

DP_PATCH(DPTreeTabsLinks) {
    .key = @"treeTabsLinks",
    .order = 86,
    .title = @"Open Links as Child Tabs",
    .detail = @"Clicking a link opens its page in a new tab under the one you're on, which stays where it was, like Horse. Links within the same page, forms and pages that change themselves stay in the tab.",
    .symbol = @"arrow.turn.down.right",
    .tint = @"systemPinkColor",
    .requires = @"treeTabs",
    .section = @"Tabs",
    .install = DPInstallTreeTabsLinks,
    .apply = DPApplyTreeTabsLinks,
    .verify = DPVerifyTreeTabsLinks,
};
