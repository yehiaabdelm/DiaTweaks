#import "Patches/CommandBar/CommandBarOverlay.h"
#import "Patches/CommandBar/Tabs.h"

extern DPPatch DPCommandBarRecentTabs;

// What a recent-tab row shows, kept so a picked row can be matched back to its tab.
@interface DPRTEntry : NSObject
@property(strong) id tab;
@property(copy) NSString *title, *address, *url;
@end

// Per bar: the tab you were on when it opened, the rows we gave Dia, and when Dia got them.
extern char DPRTCurrentKey, DPRTEntriesKey, DPRTMatchesKey, DPRTDeliveredKey;

BOOL DPRTOn(void);
BOOL DPRTBarIsLive(DPCommandBarOverlay *overlay);
BOOL DPRTBarIsShowing(DPCommandBarOverlay *overlay);
NSArray *DPRTCandidates(DPCommandBarOverlay *overlay);
void DPRTNoteOpening(DPCommandBarOverlay *overlay);

// Matches.m
NSString *DPRTWithoutScheme(NSString *url);
NSArray *DPRTMatches(DPCommandBarOverlay *overlay, NSMutableArray<DPRTEntry *> *entries);

// Placeholder.m
BOOL DPRTIsPlaceholder(NSString *string);
BOOL DPRTIsBlank(NSString *string);
BOOL DPRTBarIsEmpty(DPCommandBarOverlay *overlay);
void DPRTPlacePlaceholder(DPCommandBarOverlay *overlay);
void DPRTPlacePlaceholderSoon(DPCommandBarOverlay *overlay);
void DPRTInstallPlaceholder(void);
void DPRTWatchText(BOOL on);

// Reveal.m
void DPRTHold(DPCommandBarOverlay *overlay);
void DPRTInstallReveal(void);

// Pick.m
DPRTEntry *DPRTEntryForText(DPCommandBarOverlay *overlay, NSString *text);
void DPRTGoToTab(DPCommandBarOverlay *overlay, id tab);
void DPRTWatchInput(BOOL on);
BOOL DPRTWatchingInput(void);
