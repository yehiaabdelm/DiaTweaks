#import "StdPatch/StdPatch.h"
#import "Patches/CommandBar/HideTab.h"
#import "Patches/CommandBar/Tabs.h"

extern DPPatch DPTreeTabs, DPTreeTabsLinks, DPTreeTabsNewChild;

// A list's tree as of its last layout.
@interface DPTTTree : NSObject
@property(strong) NSDictionary<NSIndexPath *, NSNumber *> *depths;   // Rows that are indented.
@property(strong) NSArray<NSArray<NSIndexPath *> *> *edges;          // @[child, parent]
@property(strong) NSDictionary<NSIndexPath *, NSString *> *parents;  // Rows with children, and their tab.
@property(strong) NSSet<NSIndexPath *> *hidden;                      // Rows under a folded tab, or waiting to be moved.
@property(strong) NSSet<NSIndexPath *> *placing;                     // New tabs hidden until they're moved.
@property(strong) NSSet<NSIndexPath *> *arriving;                    // New tabs invisible until they fade in.
@property(strong) NSDictionary<NSIndexPath *, NSString *> *tabs;     // Every tab row's tab.
@property(strong) NSDictionary<NSIndexPath *, NSNumber *> *raise;    // How far each row moves up past hidden rows.
@property CGFloat folded;                                            // The height hidden rows gave up.
@property(strong) NSArray<NSDictionary *> *summaries;                // Under each folded tab: path, top, height, x, count.
@property NSInteger deepest;
@end

// Store.m: each tab's parent and which parents are folded, kept beside the dylib by tab ID.
NSString *DPTTParentOf(NSString *tabID);
void DPTTSetParent(NSString *tabID, NSString *parentID);
NSSet<NSString *> *DPTTAncestors(NSString *tabID);
BOOL DPTTIsCollapsed(NSString *tabID);
void DPTTSetCollapsed(NSString *tabID, BOOL collapsed);

// Openers.m
void DPTTInstallOpeners(void);
void DPTTExpectChildOf(NSString *parentID, NSString *why);
void DPTTNoteTabs(NSArray<NSString *> *tabIDs);

// Background.m
void DPTTOpenedInBackground(id page, id newPage);

// Tree.m
DPTTTree *DPTTBuild(NSCollectionView *list);

// Layout.m
void DPTTInstallLayout(void);
void DPTTRelayout(void);
DPTTTree *DPTTTreeOf(NSCollectionViewLayout *layout);
NSString *DPTTVerify(BOOL on);

// Lines.m
NSView *DPTTIconView(NSView *row);
void DPTTShowLines(NSCollectionView *list, DPTTTree *tree);
BOOL DPTTShowsLines(NSCollectionView *list);
void DPTTRedrawLines(NSCollectionView *list);
CGFloat DPTTIconMid(NSCollectionView *list, NSIndexPath *path);

// Summary.m
NSString *DPTTSummaryAt(NSCollectionView *list, NSPoint point);
void DPTTDrawSummaries(NSCollectionView *list, NSBezierPath *path);
void DPTTHoverSummary(NSCollectionView *list, NSView *lines, NSPoint point);

// Fold.m
void DPTTFold(NSCollectionView *list, NSString *tabID, BOOL fold);
BOOL DPTTFoldsNow(NSString *tabID);
CGFloat DPTTFoldFactor(NSString *tabID);
NSString *DPTTFadingFold(CGFloat *summaryAlpha);

// Placing.m: used by Open New Tabs Next to Current.
BOOL DPTTIsPlacing(NSString *tabID);
void DPTTHideUntilPlaced(NSString *tabID, BOOL hide);
NSString *DPTTPlaceAfter(NSArray<NSString *> *ids, NSString *fromID);
void DPTTAdoptNewTab(NSString *tabID, NSString *fromID);

// Log.m: with the developer tools on, to tree-tabs.log beside the dylib.
void DPTTLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *DPTTName(NSString *tabID);

// Arrive.m
BOOL DPTTIsArriving(NSString *tabID);
CGFloat DPTTRevealProgress(NSString *tabID);  // 0 to 1 while a new row shows itself, else 1.
void DPTTArrive(NSString *tabID, BOOL hasParent);
void DPTTReveal(NSString *tabID);

// Toggle.m
void DPTTWatchToggles(BOOL on);
void DPTTHover(NSCollectionView *list, NSPoint point);
void DPTTTrackList(NSCollectionView *list);
