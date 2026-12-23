#import "uYouEnhanced.h"
#import "UYTLog.h"
#import <objc/runtime.h>

%group gHidePlayerButtons

static inline BOOL UYTDeviceIsPad(void) {
    static BOOL isPad;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        isPad = ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad);
    });
    return isPad;
}

static inline BOOL UYTReplaceAskWithSaveEnabled(void) {
    static BOOL checked = NO;
    static BOOL enabled = NO;
    // Read once per launch; settings changes take effect on next app launch like most toggles.
    if (!checked) {
        checked = YES;
        enabled = !UYTDeviceIsPad() && IS_ENABLED(kReplaceAskWithSaveButton);
    }
    return enabled;
}

static NSDictionary<NSString *, NSString *> *HideToggleMap(void) {
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableDictionary<NSString *, NSString *> *m = [@{
            @"id.video.share.button": @"hideShareButton_enabled",
            @"id.video.share.button.wrapper": @"hideShareButton_enabled",
            @"id.ui.add_to.offline.button": @"hideDownloadButton_enabled",
            @"id.video.remix.button": @"hideRemixButton_enabled",
            @"id.video.remix.button.wrapper": @"hideRemixButton_enabled",
            @"clip_button.eml": @"hideClipButton_enabled",
            @"id.ui.carousel_header": @"hideCommentSection_enabled",
            @"id.video.thanks.button": @"hideThanksButton_enabled",
            @"id.video.save_to.playlist.button": @"hideSaveToPlaylistButton_enabled",
            @"id.video.report.button": @"hideReportButton_enabled",
            @"id.video.connect.button": @"hideConnectButton_enabled",
            @"id.video.ask.button": @"hideAskButton_enabled",
            @"id.video.ask.button.wrapper": @"hideAskButton_enabled",
            @"slim_video_action_bar_share": @"hideShareButton_enabled",
            @"slim_video_action_bar_download": @"hideDownloadButton_enabled",
            @"slim_video_action_bar_remix": @"hideRemixButton_enabled",
            @"slim_video_action_bar_thanks": @"hideThanksButton_enabled",
            @"slim_video_action_bar_clip": @"hideClipButton_enabled",
            @"slim_video_action_bar_save": @"hideSaveToPlaylistButton_enabled",
            @"slim_video_action_bar_save_to_playlist": @"hideSaveToPlaylistButton_enabled",
            @"slim_video_action_bar_ask": @"hideAskButton_enabled",
            @"Like": @"hideLikeButton_enabled",
            @"Dislike": @"hideDislikeButton_enabled",
            @"Share": @"hideShareButton_enabled",
            @"Ask": @"hideAskButton_enabled",
            @"Download": @"hideDownloadButton_enabled",
            @"Hype": @"hideHypeButton_enabled",
            @"Thanks": @"hideThanksButton_enabled",
            @"Remix": @"hideRemixButton_enabled",
            @"Clip": @"hideClipButton_enabled",
            @"Save to playlist": @"hideSaveToPlaylistButton_enabled",
            @"Save": @"hideSaveToPlaylistButton_enabled",
            @"Report": @"hideReportButton_enabled",
            @"connect account": @"hideConnectButton_enabled"
        } mutableCopy];
        map = [m copy];
    });
    return map;
}

static NSSet<NSString *> *HideEnabledPrefs(void) {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableSet<NSString *> *enabled = [NSMutableSet set];
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        for (NSString *pref in [NSSet setWithArray:HideToggleMap().allValues]) {
            if ([defs boolForKey:pref]) [enabled addObject:pref];
        }
        // iPhone-only convenience: replace Ask with Save by hiding Ask.
        if (UYTReplaceAskWithSaveEnabled()) {
            [enabled addObject:@"hideAskButton_enabled"];
            [enabled removeObject:@"hideSaveToPlaylistButton_enabled"];
        }
        set = [enabled copy];
        UYTDebugInfo(@"HidePlayerButtons: %lu hide prefs enabled (replaceAskWithSave=%d)", (unsigned long)set.count, (int)UYTReplaceAskWithSaveEnabled());
    });
    return set;
}

static BOOL shouldHideForPref(NSString *pref) {
    if (!pref) return NO;
    return [HideEnabledPrefs() containsObject:pref];
}

static NSString *UYTLower(NSString *s) {
    return s.length ? [s lowercaseString] : s;
}

static BOOL UYTLooksLikeAskButton(NSString *value) {
    if (!value.length) return NO;
    NSString *v = UYTLower(value);
    return [v isEqualToString:@"ask"] || [v containsString:@"ask.button"] || [v containsString:@"action_bar_ask"] || [v hasSuffix:@".ask"] || [v containsString:@"_ask_"];
}

static BOOL UYTLooksLikeSaveButton(NSString *value) {
    if (!value.length) return NO;
    NSString *v = UYTLower(value);
    return [v isEqualToString:@"save"] || [v isEqualToString:@"save to playlist"] || [v containsString:@"save_to.playlist"] || [v containsString:@"action_bar_save"];
}

static NSString *prefForMatchedValue(NSString *value) {
    if (!value.length) return nil;
    NSString *pref = HideToggleMap()[value];
    if (pref) return pref;

    NSString *lower = UYTLower(value);
    // Fast path for common identifier/label forms.
    if (UYTLooksLikeAskButton(lower)) return @"hideAskButton_enabled";
    if (UYTLooksLikeSaveButton(lower)) return @"hideSaveToPlaylistButton_enabled";

    static NSDictionary<NSString *, NSString *> *containsMap = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        containsMap = @{
            @"share.button": @"hideShareButton_enabled",
            @"action_bar_share": @"hideShareButton_enabled",
            @"add_to.offline.button": @"hideDownloadButton_enabled",
            @"action_bar_download": @"hideDownloadButton_enabled",
            @"remix.button": @"hideRemixButton_enabled",
            @"action_bar_remix": @"hideRemixButton_enabled",
            @"thanks.button": @"hideThanksButton_enabled",
            @"action_bar_thanks": @"hideThanksButton_enabled",
            @"clip_button": @"hideClipButton_enabled",
            @"action_bar_clip": @"hideClipButton_enabled",
            @"report.button": @"hideReportButton_enabled",
            @"connect.button": @"hideConnectButton_enabled",
            @"ask.button": @"hideAskButton_enabled",
            @"action_bar_ask": @"hideAskButton_enabled",
            @"save_to.playlist": @"hideSaveToPlaylistButton_enabled",
            @"action_bar_save": @"hideSaveToPlaylistButton_enabled",
        };
    });
    for (NSString *needle in containsMap) {
        if ([lower containsString:needle]) return containsMap[needle];
    }
    return nil;
}

static void UYTApplyHiddenState(id view, BOOL hidden) {
    if (!view) return;
    @try {
        if ([view respondsToSelector:@selector(setHidden:)]) {
            [(UIView *)view setHidden:hidden];
        }
        if ([view respondsToSelector:@selector(setAlpha:)]) {
            // Keep alpha coherent when we force-show Save for replace-ask mode.
            [(UIView *)view setAlpha:hidden ? 0.0 : 1.0];
        }
        if ([view respondsToSelector:@selector(setUserInteractionEnabled:)]) {
            [(UIView *)view setUserInteractionEnabled:!hidden];
        }
        if ([view respondsToSelector:@selector(setAccessibilityElementsHidden:)]) {
            [(id)view setAccessibilityElementsHidden:hidden];
        }
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons UYTApplyHiddenState exception: %@", ex);
    }
}

static void safeSetViewHidden(id view, BOOL hidden) {
    if (!view) return;
    void (^apply)(void) = ^{
        UYTApplyHiddenState(view, hidden);
        // If this is an ASDisplayNode-like object with a view, also apply to view.
        @try {
            if (![view isKindOfClass:[UIView class]] && [view respondsToSelector:@selector(view)]) {
                id nodeView = [view performSelector:@selector(view)];
                if ([nodeView isKindOfClass:[UIView class]]) UYTApplyHiddenState(nodeView, hidden);
            }
        } @catch (__unused NSException *e) {}
    };
    if ([NSThread isMainThread]) apply();
    else dispatch_async(dispatch_get_main_queue(), apply);
}

static BOOL inspectAndHideIfMatch(id view) {
    if (!view) return NO;
    @try {
        NSString *accId = nil;
        if ([view respondsToSelector:@selector(accessibilityIdentifier)]) {
            @try { accId = [view accessibilityIdentifier]; } @catch (__unused NSException *e) { accId = nil; }
        }
        NSString *accLabel = nil;
        if ([view respondsToSelector:@selector(accessibilityLabel)]) {
            @try { accLabel = [view accessibilityLabel]; } @catch (__unused NSException *e) { accLabel = nil; }
        }

        NSString *values[2] = { accId, accLabel };
        for (int i = 0; i < 2; i++) {
            NSString *value = values[i];
            if (!value.length) continue;

            // iPhone-only option: replace Ask with Save.
            if (UYTReplaceAskWithSaveEnabled()) {
                if (UYTLooksLikeAskButton(value)) {
                    safeSetViewHidden(view, YES);
                    return YES;
                }
                if (UYTLooksLikeSaveButton(value)) {
                    safeSetViewHidden(view, NO);
                    return NO;
                }
            }

            NSString *pref = prefForMatchedValue(value);
            if (pref && shouldHideForPref(pref)) {
                // Never hide Save when user asked to replace Ask with Save on iPhone.
                if (UYTReplaceAskWithSaveEnabled() && [pref isEqualToString:@"hideSaveToPlaylistButton_enabled"]) {
                    safeSetViewHidden(view, NO);
                    return NO;
                }
                safeSetViewHidden(view, YES);
                return YES;
            }
        }

        // Last resort: description scan only when we actually have enabled hide prefs.
        if (HideEnabledPrefs().count == 0) return NO;
        NSString *desc = nil;
        @try { desc = [[view description] copy]; } @catch (__unused NSException *e) { desc = nil; }
        if (desc.length) {
            if (UYTReplaceAskWithSaveEnabled() && UYTLooksLikeAskButton(desc)) {
                safeSetViewHidden(view, YES);
                return YES;
            }
            for (NSString *key in HideToggleMap()) {
                if ([desc containsString:key]) {
                    NSString *pref = HideToggleMap()[key];
                    if (UYTReplaceAskWithSaveEnabled() && [pref isEqualToString:@"hideSaveToPlaylistButton_enabled"]) continue;
                    if (shouldHideForPref(pref)) {
                        safeSetViewHidden(view, YES);
                        return YES;
                    }
                }
            }
        }
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons inspectAndHideIfMatch exception: %@", ex);
    }
    return NO;
}

static void traverseAndHideViews(UIView *root) {
    if (![root isKindOfClass:[UIView class]]) return;
    @try {
        inspectAndHideIfMatch(root);
        NSArray<UIView *> *subs = nil;
        @try { subs = [root.subviews copy]; } @catch (__unused NSException *e) { subs = nil; }
        for (UIView *sv in subs) {
            if ([sv isKindOfClass:[UIView class]]) traverseAndHideViews(sv);
        }
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons traverseAndHideViews exception: %@", ex);
    }
}

static void hideButtonsInActionBarIfNeeded(id collectionView) {
    if (!collectionView || HideEnabledPrefs().count == 0) return;
    @try {
        NSString *accId = nil;
        if ([collectionView respondsToSelector:@selector(accessibilityIdentifier)]) {
            @try { accId = [collectionView accessibilityIdentifier]; } @catch (__unused NSException *e) { accId = nil; }
        }
        if (![accId isKindOfClass:[NSString class]] || ![accId isEqualToString:@"id.video.scrollable_action_bar"]) return;

        NSArray *cells = nil;
        if ([collectionView respondsToSelector:@selector(visibleCells)]) {
            @try { cells = [[collectionView visibleCells] copy]; } @catch (__unused NSException *e) { cells = nil; }
        }
        if (cells.count == 0 && [collectionView respondsToSelector:@selector(subviews)]) {
            @try { cells = [[collectionView subviews] copy]; } @catch (__unused NSException *e) { cells = nil; }
        }
        if (cells.count == 0) return;

        BOOL changed = NO;
        for (id cell in cells) {
            @try {
                if ([cell isKindOfClass:[UIView class]]) {
                    inspectAndHideIfMatch(cell);
                    traverseAndHideViews((UIView *)cell);
                    changed = YES;
                    continue;
                }
                // ASCellNode path
                if ([cell respondsToSelector:@selector(view)]) {
                    id view = nil;
                    @try { view = [cell performSelector:@selector(view)]; } @catch (__unused NSException *e) { view = nil; }
                    if ([view isKindOfClass:[UIView class]]) {
                        inspectAndHideIfMatch(view);
                        traverseAndHideViews((UIView *)view);
                        changed = YES;
                    }
                }
            } @catch (NSException *ex) {
                UYTDebugErr(@"HidePlayerButtons cell scan exception: %@", ex);
            }
        }

        // Re-layout once after hiding to reduce visible gaps where the collection layout honors hidden/size changes.
        if (changed) {
            if ([collectionView respondsToSelector:@selector(setNeedsLayout)]) {
                @try { [(UIView *)collectionView setNeedsLayout]; } @catch (__unused NSException *e) {}
            }
            if ([collectionView respondsToSelector:@selector(layoutIfNeeded)]) {
                @try { [(UIView *)collectionView layoutIfNeeded]; } @catch (__unused NSException *e) {}
            }
            if ([collectionView respondsToSelector:@selector(collectionViewLayout)]) {
                @try {
                    id layout = [(UICollectionView *)collectionView collectionViewLayout];
                    if ([layout respondsToSelector:@selector(invalidateLayout)]) [layout invalidateLayout];
                } @catch (__unused NSException *e) {}
            }
        }
    } @catch (NSException *exception) {
        UYTDebugErr(@"HidePlayerButtons hideButtonsInActionBarIfNeeded exception: %@", exception);
    }
}

static void UYTScheduleHideButtonsForCollectionView(id collectionView) {
    if (!collectionView || HideEnabledPrefs().count == 0) return;
    static void *kUYTPlayerButtonsHideScheduled = &kUYTPlayerButtonsHideScheduled;
    @try {
        if (objc_getAssociatedObject(collectionView, kUYTPlayerButtonsHideScheduled)) return;
        objc_setAssociatedObject(collectionView, kUYTPlayerButtonsHideScheduled, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {
        // If association fails, still attempt a direct async scan.
    }

    __weak id weakCollectionView = collectionView;
    dispatch_async(dispatch_get_main_queue(), ^{
        id strongCollectionView = weakCollectionView;
        @try {
            if (strongCollectionView) {
                objc_setAssociatedObject(strongCollectionView, kUYTPlayerButtonsHideScheduled, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        } @catch (__unused NSException *e) {}
        @try {
            hideButtonsInActionBarIfNeeded(strongCollectionView);
        } @catch (NSException *e) {
            UYTDebugErr(@"HidePlayerButtons scheduled hide exception: %@", e);
        }
    });
}

%hook ASCollectionView
- (id)nodeForItemAtIndexPath:(NSIndexPath *)indexPath {
    id node = %orig;
    UYTScheduleHideButtonsForCollectionView(self);
    return node;
}
- (void)nodesDidRelayout:(NSArray *)nodes {
    %orig;
    UYTScheduleHideButtonsForCollectionView(self);
}
- (CGSize)calculatedSizeForNodeAtIndexPath:(NSIndexPath *)indexPath {
    CGSize size = %orig;
    @try {
        NSString *accId = nil;
        if ([self respondsToSelector:@selector(accessibilityIdentifier)]) {
            @try { accId = [self accessibilityIdentifier]; } @catch (__unused NSException *e) { accId = nil; }
        }
        if ([accId isKindOfClass:[NSString class]] && [accId isEqualToString:@"id.video.scrollable_action_bar"] && HideEnabledPrefs().count > 0) {
            id node = nil;
            @try {
                SEL sel = NSSelectorFromString(@"nodeForItemAtIndexPath:");
                if ([self respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                    node = [self performSelector:sel withObject:indexPath];
#pragma clang diagnostic pop
                }
            } @catch (__unused NSException *e) { node = nil; }
            if (node) {
                NSString *nodeAccId = nil;
                NSString *nodeAccLabel = nil;
                @try { if ([node respondsToSelector:@selector(accessibilityIdentifier)]) nodeAccId = [node accessibilityIdentifier]; } @catch (__unused NSException *e) {}
                @try { if ([node respondsToSelector:@selector(accessibilityLabel)]) nodeAccLabel = [node accessibilityLabel]; } @catch (__unused NSException *e) {}
                NSString *vals[2] = { nodeAccId, nodeAccLabel };
                for (int i = 0; i < 2; i++) {
                    NSString *v = vals[i];
                    if (!v.length) continue;
                    if (UYTReplaceAskWithSaveEnabled() && UYTLooksLikeSaveButton(v)) return size;
                    if (UYTReplaceAskWithSaveEnabled() && UYTLooksLikeAskButton(v)) return CGSizeZero;
                    NSString *pref = prefForMatchedValue(v);
                    if (pref && shouldHideForPref(pref)) return CGSizeZero;
                }
            }
        }
    } @catch (__unused NSException *e) {}
    return size;
}
%end

%end

%ctor {
    @try {
        %init(gHidePlayerButtons);
    } @catch (NSException *e) {
        UYTDebugErr(@"HidePlayerButtons ctor exception: %@", e);
    }
}
