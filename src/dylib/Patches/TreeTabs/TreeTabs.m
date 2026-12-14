#import "Patches/TreeTabs/TreeTabs.h"

static void DPApplyTreeTabs(DPPatch *patch) {
    patch->progress = patch->on;
    DPTTWatchToggles(patch->on);
    DPTTRelayout();
}

// Apply only runs when the switch changes, so a tweak that's on when Dia opens starts watching here.
static void DPInstallTreeTabs(void) {
    DPTTInstallLayout();
    DPTTInstallOpeners();
    DPTTWatchToggles(DPTreeTabs.on);
}

static NSString *DPVerifyTreeTabs(DPPatch *patch) { return DPTTVerify(patch->on); }

DP_PATCH(DPTreeTabs) {
    .key = @"treeTabs",
    .order = 86,
    .title = @"Show Tabs as a Tree",
    .detail = @"A tab you open from a link sits under the tab it came from, indented, with a line joining them. Point at a tab's icon to fold the tabs under it. Close a tab and the ones under it move up a level. Tabs in the sidebar only.",
    .symbol = @"list.bullet.indent",
    .tint = @"systemPinkColor",
    .section = @"Tabs",
    .classes = DPClasses(DPDiaTabListLayout, DPDiaTabListCollection),
    .install = DPInstallTreeTabs,
    .apply = DPApplyTreeTabs,
    .verify = DPVerifyTreeTabs,
};
