#import "Patches/TreeTabs/TreeTabs.h"
#import "Commands/GroupTabs/GroupTabs.h"

// ⌘-click opens a link in the background, and Dia then groups the page with the tabs ⌘-clicked from it. In
// a tree the tab is already the page's child, so a group Dia made just for that is taken apart again; one
// that holds other tabs too is the user's, and stays.
static NSMutableSet<NSNumber *> *DPTTBackgroundTabs;  // Sessions of tabs opened by ⌘-click.
static const NSTimeInterval DPTTGroupSettle[] = { 0.3, 1.0 };

static void DPTTUngroup(id browser, long long opener, long long child, NSUInteger attempt) {
    id delegate = DPGroupingDelegate(browser);
    if (!DPTreeTabs.on || !delegate) return;
    DPLoadTabGroups(delegate, browser, ^(NSArray *groups) {
        for (id info in groups) {
            NSArray *raw = [info respondsToSelector:@selector(tabSessionIds)] ? DPMsg(info, @selector(tabSessionIds)) : nil;
            if (![raw isKindOfClass:NSArray.class]) continue;
            NSMutableArray<NSNumber *> *members = [NSMutableArray array];
            for (id sid in raw) [members addObject:@(DPLongID(sid))];
            if (![members containsObject:@(child)]) continue;
            NSMutableSet *others = [NSMutableSet setWithArray:members];
            [others removeObject:@(opener)];
            [others minusSet:DPTTBackgroundTabs];
            if (others.count) return DPTTLog(@"⌘-click tab stays in its group: the group holds %lu other tabs", (unsigned long)others.count);
            DPTTLog(@"⌘-click: taking %lu tabs out of the group Dia made for them", (unsigned long)members.count);
            return DPRemoveFromGroups(delegate, browser, members, ^{});
        }
        // Dia may not have grouped it yet.
        if (attempt + 1 < sizeof DPTTGroupSettle / sizeof *DPTTGroupSettle)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DPTTGroupSettle[attempt + 1] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DPTTUngroup(browser, opener, child, attempt + 1);
            });
    });
}

// From Dia's report of the new tab, so only the sessions are read here; the rest waits.
void DPTTOpenedInBackground(id page, id newPage) {
    long long opener = DPSessionOf(page), child = DPSessionOf(newPage);
    id browser = DPBrowserOfContents(page);
    if (opener <= 0 || child <= 0 || !browser) return;
    if (!DPTTBackgroundTabs) DPTTBackgroundTabs = [NSMutableSet set];
    [DPTTBackgroundTabs addObject:@(child)];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DPTTGroupSettle[0] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DPTTUngroup(browser, opener, child, 0);
    });
}
