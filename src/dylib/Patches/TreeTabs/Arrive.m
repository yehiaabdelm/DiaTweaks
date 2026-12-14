#import "Patches/TreeTabs/TreeTabs.h"
#import <QuartzCore/QuartzCore.h>

// A new tab's row stays invisible in its place until Dia has finished moving it there, so it never shows at
// the wrong depth. Then it grows in from slightly smaller while it fades in, and its tree line draws itself
// down to it (Lines.m reads DPTTRevealProgress).
static NSMutableDictionary<NSString *, NSNumber *> *DPTTArriving;   // tab -> when it arrived
static NSMutableDictionary<NSString *, NSNumber *> *DPTTRevealing;  // tab -> when it began to show
static NSMutableDictionary<NSString *, NSValue *> *DPTTLastFrame;   // tab -> where its row was due last check
static const NSTimeInterval DPTTLeastHold = 0.15, DPTTMostHold = 1.2, DPTTFadeIn = 0.22, DPTTSpringFor = 0.45, DPTTCheck = 0.03;
static const CGFloat DPTTStartScale = 0.97, DPTTSpring = 14;

BOOL DPTTIsArriving(NSString *tabID) { return tabID && DPTTArriving[tabID]; }

CGFloat DPTTRevealProgress(NSString *tabID) {
    NSNumber *began = tabID ? DPTTRevealing[tabID] : nil;
    if (!began) return 1;
    CGFloat t = CACurrentMediaTime() - began.doubleValue;
    if (t >= DPTTSpringFor) return 1;
    return 1 - (1 + DPTTSpring * t) * exp(-DPTTSpring * t);  // A critically damped spring.
}

static NSIndexPath *DPTTRowOf(NSCollectionView *list, NSString *tabID) {
    for (NSInteger section = 0; section < list.numberOfSections; section++)
        for (NSInteger item = 0, count = [list numberOfItemsInSection:section]; item < count; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
            if ([DPTabIn(DPRowName(list, path)) isEqual:tabID]) return path;
        }
    return nil;
}

// Grows from its middle while it fades, and its line draws in alongside.
static void DPTTShow(NSCollectionView *list, NSIndexPath *path, NSString *tabID) {
    NSView *row = [list itemAtIndexPath:path].view;
    DPTTRevealing[tabID] = @(CACurrentMediaTime());
    if (row) {
        row.alphaValue = 0;
        row.wantsLayer = YES;
        CGFloat w = NSWidth(row.bounds), h = NSHeight(row.bounds);
        CATransform3D small = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(w / 2, h / 2, 0), DPTTStartScale, DPTTStartScale, 1), -w / 2, -h / 2, 0);
        CASpringAnimation *grow = [CASpringAnimation animationWithKeyPath:@"transform"];
        grow.fromValue = [NSValue valueWithCATransform3D:small];
        grow.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
        grow.stiffness = 260;
        grow.damping = 28;
        grow.duration = grow.settlingDuration;
        [row.layer addAnimation:grow forKey:@"DPTTGrow"];
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = DPTTFadeIn;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            row.animator.alphaValue = 1;
        }];
    }
    __weak NSCollectionView *weak = list;
    NSTimer *draw = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *timer) {
        DPTTRedrawLines(weak);
        if (DPTTRevealProgress(tabID) < 1) return;
        [DPTTRevealing removeObjectForKey:tabID];
        DPTTRedrawLines(weak);
        [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:draw forMode:NSRunLoopCommonModes];
}

static void DPTTTryReveal(NSString *tabID) {
    NSNumber *arrived = DPTTArriving[tabID];
    if (!arrived) return;
    CFTimeInterval waited = CACurrentMediaTime() - arrived.doubleValue;
    for (NSCollectionView *list in DPFindViews(DPDiaTabListCollection)) {
        NSIndexPath *path = [list isKindOfClass:NSCollectionView.class] ? DPTTRowOf(list, tabID) : nil;
        if (!path) continue;
        // Hidden, it has no view to watch; settled is where it's due staying put between checks.
        NSRect want = [list.collectionViewLayout layoutAttributesForItemAtIndexPath:path].frame;
        NSValue *last = DPTTLastFrame[tabID];
        DPTTLastFrame[tabID] = [NSValue valueWithRect:want];
        BOOL settled = last && NSEqualRects(last.rectValue, want);
        // Still sliding into place, or too soon to have its title: wait, though not for ever.
        if ((!settled || waited < DPTTLeastHold) && waited < DPTTMostHold) break;
        [DPTTArriving removeObjectForKey:tabID];
        [DPTTLastFrame removeObjectForKey:tabID];
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0;
            context.allowsImplicitAnimation = NO;
            [list.collectionViewLayout invalidateLayout];
            [list layoutSubtreeIfNeeded];
        }];
        return DPTTShow(list, path, tabID);
    }
    if (waited >= DPTTMostHold) {  // Its row is gone.
        [DPTTArriving removeObjectForKey:tabID];
        return (void)[DPTTLastFrame removeObjectForKey:tabID];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DPTTCheck * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DPTTTryReveal(tabID); });
}

void DPTTArrive(NSString *tabID, BOOL hasParent) {
    if (!DPTTArriving) DPTTArriving = [NSMutableDictionary dictionary], DPTTRevealing = [NSMutableDictionary dictionary], DPTTLastFrame = [NSMutableDictionary dictionary];
    if (!tabID || DPTTArriving[tabID]) return;
    DPTTArriving[tabID] = @(CACurrentMediaTime());
    // Without a parent yet, give a late one a moment before checking.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((hasParent ? DPTTCheck : 0.25) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DPTTTryReveal(tabID); });
}

void DPTTReveal(NSString *tabID) { DPTTTryReveal(tabID); }
