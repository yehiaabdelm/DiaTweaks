#import "Patches/CommandBarRecentTabs/RecentTabs.h"
#import <objc/message.h>

// Recent tabs reach Dia's list as real ArcAutocompleteMatch objects, so Dia draws, highlights and moves
// through them like its own. The subclass answers every public property from a dictionary; allocating it
// runs the base class's C++ constructor, so the Chromium match it wraps is a valid empty one. Picking one
// is handled in Pick.m, so Dia never opens a match it didn't make.

static char DPRTInfoKey;

static id DPRTObject(id self, SEL _cmd) {
    id value = [objc_getAssociatedObject(self, &DPRTInfoKey) objectForKey:NSStringFromSelector(_cmd)];
    return value == NSNull.null ? nil : value;
}
static BOOL DPRTBool(id self, SEL _cmd) { return [[objc_getAssociatedObject(self, &DPRTInfoKey) objectForKey:NSStringFromSelector(_cmd)] boolValue]; }
static int32_t DPRTInt(id self, SEL _cmd) { return [[objc_getAssociatedObject(self, &DPRTInfoKey) objectForKey:NSStringFromSelector(_cmd)] intValue]; }

static Class DPRTMatchClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class base = objc_getClass(DPDiaAutocompleteMatch);
        if (!base || !(cls = objc_allocateClassPair(base, "DPRTMatch", 0))) return;
        for (NSString *name in @[ @"destinationUrl", @"destinationUrlSpec", @"imageUrl", @"imageUrlSpec", @"contents", @"matchType", @"providerType",
                                  @"inlineAutocompleteText", @"description", @"additionalData", @"keyword", @"fillIntoEdit",
                                  @"fillIntoEditAdditionalText", @"transition", @"duplicates", @"associatedKeyword" ])
            class_addMethod(cls, NSSelectorFromString(name), (IMP)DPRTObject, "@@:");
        for (NSString *name in @[ @"hasTabMatch", @"allowedToBeDefaultMatch", @"deletable", @"swapContentsAndDescription", @"isFromPrevious", @"isFromKeyword" ])
            class_addMethod(cls, NSSelectorFromString(name), (IMP)DPRTBool, "B@:");
        class_addMethod(cls, @selector(relevance), (IMP)DPRTInt, "i@:");
        objc_registerClassPair(cls);
    });
    return cls;
}

NSString *DPRTWithoutScheme(NSString *url) {
    for (NSString *prefix in @[ @"https://", @"http://", @"www." ])
        if ([url hasPrefix:prefix]) url = [url substringFromIndex:prefix.length];
    return [url hasSuffix:@"/"] ? [url substringToIndex:url.length - 1] : url;
}

// Shown as Dia shows a history match: the title, then the address.
static id DPRTMatch(DPRTEntry *entry, NSUInteger index) {
    Class cls = DPRTMatchClass();
    if (!cls) return nil;
    id match = [cls alloc];
    objc_setAssociatedObject(match, &DPRTInfoKey, @{
        @"destinationUrl" : [NSURL URLWithString:entry.url] ?: NSNull.null,
        @"destinationUrlSpec" : entry.url, @"fillIntoEdit" : entry.url,
        @"contents" : entry.address, @"description" : entry.title,
        @"matchType" : @"history-url", @"providerType" : @"HistoryQuick", @"transition" : @"typed",
        @"imageUrl" : NSNull.null, @"imageUrlSpec" : NSNull.null, @"inlineAutocompleteText" : NSNull.null,
        @"keyword" : NSNull.null, @"fillIntoEditAdditionalText" : NSNull.null, @"associatedKeyword" : NSNull.null,
        @"additionalData" : @[], @"duplicates" : @[],
        @"hasTabMatch" : @YES, @"allowedToBeDefaultMatch" : @(index == 0),
        @"deletable" : @NO, @"swapContentsAndDescription" : @NO, @"isFromPrevious" : @NO, @"isFromKeyword" : @NO,
        @"relevance" : @(1600 - (int)index),
    }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return match;
}

NSArray *DPRTMatches(DPCommandBarOverlay *overlay, NSMutableArray<DPRTEntry *> *entries) {
    NSMutableArray *matches = [NSMutableArray array];
    for (id tab in DPRTCandidates(overlay)) {
        DPRTEntry *entry = [DPRTEntry new];
        NSString *url = [DPValueForKey(tab, @"URL") description] ?: @"", *title = [DPValueForKey(tab, @"title") description];
        entry.tab = tab;
        entry.url = url;
        entry.address = DPRTWithoutScheme(url);
        entry.title = title.length ? title : entry.address;
        id match = DPRTMatch(entry, matches.count);
        if (!match) break;
        [matches addObject:match];
        [entries addObject:entry];
    }
    return matches;
}
