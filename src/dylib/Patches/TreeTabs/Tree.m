#import "Patches/TreeTabs/TreeTabs.h"

@implementation DPTTTree
@end

// Walk the rows in order, keeping the chain of tabs above the current one. A tab hangs from the nearest of
// its ancestors still in that chain, so when its parent closes it moves up to its grandparent, and a tab
// dragged away from its parent's rows goes back to the top level. Rows under a folded tab are hidden.
DPTTTree *DPTTBuild(NSCollectionView *list) {
    NSMutableArray<NSString *> *tabs = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    for (NSInteger section = 0; section < list.numberOfSections; section++)
        for (NSInteger item = 0, count = [list numberOfItemsInSection:section]; item < count; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
            [tabs addObject:DPTabIn(DPRowName(list, path)) ?: @""];
            [paths addObject:path];
        }
    NSMutableArray *listed = [tabs mutableCopy];
    [listed removeObject:@""];
    DPTTNoteTabs(listed);

    NSMutableDictionary *depths = [NSMutableDictionary dictionary], *parents = [NSMutableDictionary dictionary], *rows = [NSMutableDictionary dictionary];
    NSMutableArray *edges = [NSMutableArray array];
    NSMutableSet *hidden = [NSMutableSet set], *placing = [NSMutableSet set], *arriving = [NSMutableSet set];
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *chainPaths = [NSMutableArray array];
    NSMutableArray<NSNumber *> *chainFolds = [NSMutableArray array];  // That tab is folded or out of sight.
    NSInteger deepest = 0, section = -1;
    for (NSUInteger i = 0; i < tabs.count; i++) {
        NSString *tab = tabs[i];
        // A row that isn't a tab, or a new section, starts over.
        if (!tab.length || paths[i].section != section) {
            [chain removeAllObjects];
            [chainPaths removeAllObjects];
            [chainFolds removeAllObjects];
            section = paths[i].section;
            if (!tab.length) continue;
        }
        rows[paths[i]] = tab;
        // A new tab still hidden and waiting for its parent, or for its move, mustn't cut the tree it sits in.
        BOOL waiting = DPTTIsPlacing(tab) || (DPTTIsArriving(tab) && !DPTTParentOf(tab));
        if (waiting) {
            [DPTTIsPlacing(tab) ? placing : arriving addObject:paths[i]];
            continue;
        }
        NSSet *ancestors = DPTTAncestors(tab);
        while (chain.count && ![ancestors containsObject:chain.lastObject]) {
            [chain removeLastObject];
            [chainPaths removeLastObject];
            [chainFolds removeLastObject];
        }
        BOOL out = chainFolds.lastObject.boolValue;
        if (chain.count) {
            depths[paths[i]] = @(chain.count);
            [edges addObject:@[ paths[i], chainPaths.lastObject ]];
            parents[chainPaths.lastObject] = chain.lastObject;
            deepest = MAX(deepest, (NSInteger)chain.count);
            if (out) [hidden addObject:paths[i]];
        }
        if (DPTTIsPlacing(tab)) [placing addObject:paths[i]];
        if (DPTTIsArriving(tab)) [arriving addObject:paths[i]];
        [chain addObject:tab];
        [chainPaths addObject:paths[i]];
        [chainFolds addObject:@(out || DPTTFoldsNow(tab))];
    }
    DPTTTree *tree = [DPTTTree new];
    tree.depths = depths;
    tree.edges = edges;
    tree.parents = parents;
    [hidden unionSet:placing];
    tree.hidden = hidden;
    tree.placing = placing;
    tree.tabs = rows;
    tree.arriving = arriving;
    tree.deepest = deepest;
    return tree;
}
