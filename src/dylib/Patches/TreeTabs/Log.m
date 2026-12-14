#import "Patches/TreeTabs/TreeTabs.h"
#import "DevTools/DevTools.h"

// With the developer tools on, what the tree decides goes to tree-tabs.log beside the dylib: each link Dia
// reports, each new tab and the parent it got or why it got none, so a wrong tree can be traced afterwards.
static const unsigned long long DPTTLogLimit = 2 * 1024 * 1024;

static BOOL DPTTLogging(void) { return [DPSettingsDefaults() boolForKey:@"devTools"]; }

// "Title (host) [first 8 of the ID]", looked up across windows; only worth the lookup while logging.
NSString *DPTTName(NSString *tabID) {
    if (!tabID) return @"(none)";
    if (!DPTTLogging()) return tabID;
    for (NSWindow *window in NSApp.windows) {
        id tab = DPScriptTab(window, tabID);
        if (!tab) continue;
        NSString *title = [DPValueForKey(tab, @"title") description], *host = [NSURL URLWithString:[DPValueForKey(tab, @"URL") description]].host;
        return [NSString stringWithFormat:@"\"%@\" (%@) [%@]", title.length > 40 ? [[title substringToIndex:40] stringByAppendingString:@"…"] : title, host ?: @"-",
                                          [tabID substringToIndex:MIN((NSUInteger)8, tabID.length)]];
    }
    return [NSString stringWithFormat:@"[%@, not listed]", [tabID substringToIndex:MIN((NSUInteger)8, tabID.length)]];
}

void DPTTLog(NSString *format, ...) {
    if (!DPTTLogging()) return;
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static NSDateFormatter *clock;
    if (!clock) {
        clock = [NSDateFormatter new];
        clock.dateFormat = @"HH:mm:ss.SSS";
    }
    NSString *path = DPBesideDylib(@"tree-tabs.log");
    NSDictionary *info = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (info.fileSize > DPTTLogLimit) [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    FILE *file = fopen(path.fileSystemRepresentation, "a");
    if (!file) return;
    fprintf(file, "%s  %s\n", [clock stringFromDate:NSDate.date].UTF8String, line.UTF8String);
    fclose(file);
}
