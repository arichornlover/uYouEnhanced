#import "uYouEnhanced.h"
#import "UYTLog.h"
#import <objc/runtime.h>

// Hide player action buttons (Like/Dislike/Share/Ask/Clip/Save/Thanks/Remix/Download/Report/Connect/Comments).
// Lightweight approach: match known accessibility identifiers/labels (and common slim-action-bar variants),
// apply visibility on the main thread, and avoid expensive whole-tree description scans.
// Inspired by the general button-identity filtering approach used by YouMod, implemented independently for this codebase.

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
    if (!checked) {
        checked = YES;
        enabled = !UYTDeviceIsPad() && IS_ENABLED(kReplaceAskWithSaveButton);
    }
    return enabled;
}

static NSSet<NSString *> *UYTEnabledHidePrefs(void) {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableSet<NSString *> *enabled = [NSMutableSet set];
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        NSArray<NSString *> *keys = @[
            kHideShareButton, kHideDownloadButton, kHideRemixButton, kHideClipButton,
            kHideThanksButton, kHideSaveToPlaylistButton, kHideReportButton,
            kHideConnectButton, kHideAskButton, kHideLikeButton, kHideDislikeButton,
            kHideHypeButton, kHideCommentSection
        ];
        for (NSString *k in keys) {
            @try { if ([defs boolForKey:k]) [enabled addObject:k]; } @catch (__unused NSException *e) {}
        }
        if (UYTReplaceAskWithSaveEnabled()) {
            [enabled addObject:kHideAskButton];
            [enabled removeObject:kHideSaveToPlaylistButton]; // force-show Save when replacing Ask
        }
        set = [enabled copy];
        UYTDebugInfo(@"HidePlayerButtons: %lu hide prefs enabled (replaceAskWithSave=%d)", (unsigned long)set.count, (int)UYTReplaceAskWithSaveEnabled());
    });
    return set;
}

static inline BOOL UYTHasAnyHideRule(void) {
    return UYTReplaceAskWithSaveEnabled() || UYTEnabledHidePrefs().count > 0;
}

static inline BOOL UYTHideEnabled(NSString *pref) {
    return pref && [UYTEnabledHidePrefs() containsObject:pref];
}

static inline NSString *UYTLower(NSString *s) { return s.length ? [s lowercaseString] : s; }

static inline BOOL UYTIsActionBarIdentifier(NSString *accId) {
    if (![accId isKindOfClass:[NSString class]]) return NO;
    // Known iPad and iPhone action bar accessibility identifiers.
    return [accId isEqualToString:@"id.video.scrollable_action_bar"] ||
           [accId isEqualToString:@"id.video.player_action_bar"] ||
           [accId isEqualToString:@"id.video.action_bar"] ||
           [accId isEqualToString:@"id.video.overflow_action_bar"];
}

static inline BOOL UYTIsAsk(NSString *v) {
    if (!v.length) return NO;
    NSString *l = UYTLower(v);
    // iPhone YouTube patterns (expanded from original)
    return [l isEqualToString:@"ask"] || [l containsString:@"ask.button"] || [l containsString:@"action_bar_ask"] ||
           [l containsString:@"youchat"] || [l hasSuffix:@".ask"] || [l containsString:@"_ask_"] ||
           // iPhone-specific: more/overflow/dots patterns
           [l isEqualToString:@"more"] || [l containsString:@"overflow"] || [l containsString:@"dots"] ||
           [l containsString:@"additional_action"] || [l containsString:@"see_more"];
}

static inline BOOL UYTIsSave(NSString *v) {
    if (!v.length) return NO;
    NSString *l = UYTLower(v);
    // iPhone YouTube patterns (expanded from original)
    return [l isEqualToString:@"save"] || [l isEqualToString:@"save to playlist"] || [l containsString:@"save_to.playlist"] ||
           [l containsString:@"action_bar_save"] ||
           // iPhone-specific: download/save video patterns
           [l isEqualToString:@"download"] || [l containsString:@"save_video"] ||
           [l containsString:@"saveclip"] || [l containsString:@"save_link"];
}

static NSString *UYTPrefForValue(NSString *value) {
    if (!value.length) return nil;
    NSString *v = UYTLower(value);

    if ([v isEqualToString:@"like"]) return kHideLikeButton;
    if ([v isEqualToString:@"dislike"]) return kHideDislikeButton;
    if ([v isEqualToString:@"share"]) return kHideShareButton;
    if ([v isEqualToString:@"ask"]) return kHideAskButton;
    if ([v isEqualToString:@"ask_button"]) return kHideAskButton; // iPhone variant
    if ([v isEqualToString:@"download"]) return kHideDownloadButton;
    if ([v isEqualToString:@"hype"]) return kHideHypeButton;
    if ([v isEqualToString:@"thanks"]) return kHideThanksButton;
    if ([v isEqualToString:@"remix"]) return kHideRemixButton;
    if ([v isEqualToString:@"clip"]) return kHideClipButton;
    if ([v isEqualToString:@"save"]) return kHideSaveToPlaylistButton; // iPhone: exact save
    if ([v isEqualToString:@"save to playlist"]) return kHideSaveToPlaylistButton;
    if ([v isEqualToString:@"report"]) return kHideReportButton;
    if ([v isEqualToString:@"connect account"]) return kHideConnectButton;

    // iPhone-specific direct matches
    if ([v isEqualToString:@"more"]) return kHideCommentSection; // iPhone: more button often hides comment section
    if ([v isEqualToString:@"overflow"]) return kHideCommentSection; // iPhone: overflow button

    if (UYTIsAsk(v)) return kHideAskButton;
    if (UYTIsSave(v)) return kHideSaveToPlaylistButton;
    if ([v containsString:@"share.button"] || [v containsString:@"action_bar_share"]) return kHideShareButton;
    if ([v containsString:@"add_to.offline.button"] || [v containsString:@"action_bar_download"]) return kHideDownloadButton;
    if ([v containsString:@"remix.button"] || [v containsString:@"action_bar_remix"]) return kHideRemixButton;
    if ([v containsString:@"thanks.button"] || [v containsString:@"action_bar_thanks"]) return kHideThanksButton;
    if ([v containsString:@"clip_button"] || [v containsString:@"action_bar_clip"]) return kHideClipButton;
    if ([v containsString:@"report.button"]) return kHideReportButton;
    if ([v containsString:@"connect.button"]) return kHideConnectButton;
    if ([v containsString:@"carousel_header"] || [v containsString:@"comment_section"] || [v isEqualToString:@"comments"]) return kHideCommentSection;
    return nil;
}

static void UYTApplyHiddenState(id view, BOOL hidden) {
    if (!view) return;
    @try {
        if ([view respondsToSelector:@selector(setHidden:)]) [(UIView *)view setHidden:hidden];
        if ([view respondsToSelector:@selector(setAlpha:)]) [(UIView *)view setAlpha:hidden ? 0.0 : 1.0];
        if ([view respondsToSelector:@selector(setUserInteractionEnabled:)]) [(UIView *)view setUserInteractionEnabled:!hidden];
        if ([view respondsToSelector:@selector(setAccessibilityElementsHidden:)]) [(id)view setAccessibilityElementsHidden:hidden];
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons UYTApplyHiddenState exception: %@", ex);
    }
}

static void UYTSafeSetViewHidden(id view, BOOL hidden) {
    if (!view) return;
    void (^apply)(void) = ^{
        UYTApplyHiddenState(view, hidden);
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

static BOOL UYTInspectAndHideIfMatch(id view) {
    if (!view || !UYTHasAnyHideRule()) return NO;
    @try {
        NSString *accId = nil;
        NSString *accLabel = nil;
        @try { if ([view respondsToSelector:@selector(accessibilityIdentifier)]) accId = [view accessibilityIdentifier]; } @catch (__unused NSException *e) {}
        @try { if ([view respondsToSelector:@selector(accessibilityLabel)]) accLabel = [view accessibilityLabel]; } @catch (__unused NSException *e) {}

        NSString *values[2] = { accId, accLabel };
        for (int i = 0; i < 2; i++) {
            NSString *value = values[i];
            if (!value.length) continue;

            if (UYTReplaceAskWithSaveEnabled()) {
                if (UYTIsAsk(value)) { UYTSafeSetViewHidden(view, YES); return YES; }
                if (UYTIsSave(value)) { UYTSafeSetViewHidden(view, NO); return NO; }
            }

            NSString *pref = UYTPrefForValue(value);
            if (!pref || !UYTHideEnabled(pref)) continue;
            if (UYTReplaceAskWithSaveEnabled() && [pref isEqualToString:kHideSaveToPlaylistButton]) {
                UYTSafeSetViewHidden(view, NO);
                return NO;
            }
            UYTSafeSetViewHidden(view, YES);
            return YES;
        }
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons inspect exception: %@", ex);
    }
    return NO;
}

static void UYTTraverseAndHideViews(UIView *root) {
    if (![root isKindOfClass:[UIView class]] || !UYTHasAnyHideRule()) return;
    @try {
        UYTInspectAndHideIfMatch(root);
        NSArray<UIView *> *subs = nil;
        @try { subs = [root.subviews copy]; } @catch (__unused NSException *e) { subs = nil; }
        for (UIView *sub in subs) UYTTraverseAndHideViews(sub);
    } @catch (NSException *ex) {
        UYTDebugErr(@"HidePlayerButtons traverse exception: %@", ex);
    }
}

static BOOL UYTNodeOrViewMatchesHiddenPref(id node, id nodeView) {
    if (!UYTHasAnyHideRule()) return NO;
    NSString *nodeAccId = nil;
    NSString *nodeAccLabel = nil;
    NSString *viewAccId = nil;
    NSString *viewAccLabel = nil;
    @try { if (node && [node respondsToSelector:@selector(accessibilityIdentifier)]) nodeAccId = [node accessibilityIdentifier]; } @catch (__unused NSException *e) {}
    @try { if (node && [node respondsToSelector:@selector(accessibilityLabel)]) nodeAccLabel = [node accessibilityLabel]; } @catch (__unused NSException *e) {}
    @try { if (nodeView && [nodeView respondsToSelector:@selector(accessibilityIdentifier)]) viewAccId = [nodeView accessibilityIdentifier]; } @catch (__unused NSException *e) {}
    @try { if (nodeView && [nodeView respondsToSelector:@selector(accessibilityLabel)]) viewAccLabel = [nodeView accessibilityLabel]; } @catch (__unused NSException *e) {}

    NSString *values[4] = { nodeAccId, nodeAccLabel, viewAccId, viewAccLabel };
    for (int i = 0; i < 4; i++) {
        NSString *v = values[i];
        if (!v.length) continue;
        if (UYTReplaceAskWithSaveEnabled()) {
            if (UYTIsSave(v)) return NO;
            if (UYTIsAsk(v)) return YES;
        }
        NSString *pref = UYTPrefForValue(v);
        if (pref && UYTHideEnabled(pref)) {
            if (UYTReplaceAskWithSaveEnabled() && [pref isEqualToString:kHideSaveToPlaylistButton]) return NO;
            return YES;
        }
    }
    return NO;
}

static void UYTHideButtonsInActionBarIfNeeded(id collectionView) {
    @try {
        if (!collectionView || !UYTHasAnyHideRule()) return;
        if (![collectionView respondsToSelector:@selector(accessibilityIdentifier)]) return;
        NSString *accId = nil;
        @try { accId = [collectionView accessibilityIdentifier]; } @catch (__unused NSException *e) { accId = nil; }
        if (!UYTIsActionBarIdentifier(accId)) return;

        NSArray *visibleNodes = nil;
        SEL visibleNodesSel = NSSelectorFromString(@"visibleNodes");
        @try {
            if ([collectionView respondsToSelector:visibleNodesSel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                visibleNodes = [collectionView performSelector:visibleNodesSel];
#pragma clang diagnostic pop
            }
        } @catch (__unused NSException *e) { visibleNodes = nil; }
        if (![visibleNodes isKindOfClass:[NSArray class]] || visibleNodes.count == 0) {
            // Fallback: visibleNodes selector missing or returned no nodes,
            // traverse all subviews guaranteed to find buttons
            UYTTraverseAndHideViews((UIView *)collectionView);
            if (collectionView) {
                @try {
                    if ([collectionView respondsToSelector:@selector(setNeedsLayout)]) [(UIView *)collectionView setNeedsLayout];
                    if ([collectionView respondsToSelector:@selector(layoutIfNeeded)]) [(UIView *)collectionView layoutIfNeeded];
                    if ([collectionView respondsToSelector:@selector(collectionViewLayout)]) {
                        id layout = [(UICollectionView *)collectionView collectionViewLayout];
                        if ([layout respondsToSelector:@selector(invalidateLayout)]) [layout invalidateLayout];
                    }
                } @catch (__unused NSException *e) {}
            }
            return;
        }

        BOOL changed = NO;
        for (id node in visibleNodes) {
            @try {
                id nodeView = nil;
                @try { if ([node respondsToSelector:@selector(view)]) nodeView = [node performSelector:@selector(view)]; } @catch (__unused NSException *e) { nodeView = nil; }

                BOOL hide = UYTNodeOrViewMatchesHiddenPref(node, nodeView);
                if (hide) {
                    if (nodeView) UYTSafeSetViewHidden(nodeView, YES);
                    UYTSafeSetViewHidden(node, YES);
                    changed = YES;
                    continue;
                }

                // Only scan subviews for nodes that are relevant (keeps cost bounded).
                if (nodeView && [nodeView isKindOfClass:[UIView class]]) {
                    UYTTraverseAndHideViews((UIView *)nodeView);
                }
            } @catch (NSException *ex) {
                UYTDebugErr(@"HidePlayerButtons cell scan exception: %@", ex);
            }
        }

        if (changed) {
            @try {
                if ([collectionView respondsToSelector:@selector(setNeedsLayout)]) [(UIView *)collectionView setNeedsLayout];
                if ([collectionView respondsToSelector:@selector(layoutIfNeeded)]) [(UIView *)collectionView layoutIfNeeded];
                if ([collectionView respondsToSelector:@selector(collectionViewLayout)]) {
                    id layout = [(UICollectionView *)collectionView collectionViewLayout];
                    if ([layout respondsToSelector:@selector(invalidateLayout)]) [layout invalidateLayout];
                }
            } @catch (__unused NSException *e) {}
        }
    } @catch (NSException *exception) {
        UYTDebugErr(@"HidePlayerButtons hideButtonsInActionBarIfNeeded exception: %@", exception);
    }
}

static void UYTScheduleHideButtonsForCollectionView(id collectionView) {
    if (!collectionView || !UYTHasAnyHideRule()) return;
    static void *kUYTPlayerButtonsHideScheduled = &kUYTPlayerButtonsHideScheduled;
    @try {
        if (objc_getAssociatedObject(collectionView, kUYTPlayerButtonsHideScheduled)) return;
        objc_setAssociatedObject(collectionView, kUYTPlayerButtonsHideScheduled, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}

    __weak id weakCollectionView = collectionView;
    dispatch_async(dispatch_get_main_queue(), ^{
        id strongCollectionView = weakCollectionView;
        @try {
            if (strongCollectionView) objc_setAssociatedObject(strongCollectionView, kUYTPlayerButtonsHideScheduled, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } @catch (__unused NSException *e) {}
        @try { UYTHideButtonsInActionBarIfNeeded(strongCollectionView); }
        @catch (NSException *e) { UYTDebugErr(@"HidePlayerButtons scheduled hide exception: %@", e); }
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
        if (!UYTHasAnyHideRule()) return size;
        NSString *accId = nil;
        @try { if ([self respondsToSelector:@selector(accessibilityIdentifier)]) accId = [self accessibilityIdentifier]; } @catch (__unused NSException *e) {}
        if (!UYTIsActionBarIdentifier(accId)) return size;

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
        if (!node) return size;

        NSString *nodeAccId = nil;
        NSString *nodeAccLabel = nil;
        @try { if ([node respondsToSelector:@selector(accessibilityIdentifier)]) nodeAccId = [node accessibilityIdentifier]; } @catch (__unused NSException *e) {}
        @try { if ([node respondsToSelector:@selector(accessibilityLabel)]) nodeAccLabel = [node accessibilityLabel]; } @catch (__unused NSException *e) {}
        NSString *vals[2] = { nodeAccId, nodeAccLabel };
        for (int i = 0; i < 2; i++) {
            NSString *v = vals[i];
            if (!v.length) continue;
            if (UYTReplaceAskWithSaveEnabled()) {
                if (UYTIsSave(v)) return size;
                if (UYTIsAsk(v)) return CGSizeZero;
            }
            NSString *pref = UYTPrefForValue(v);
            if (pref && UYTHideEnabled(pref)) return CGSizeZero;
        }
    } @catch (__unused NSException *e) {}
    return size;
}
%end

%end

%ctor {
    @try {
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        BOOL hasAny = [defs boolForKey:kHideShareButton] || [defs boolForKey:kHideDownloadButton] || [defs boolForKey:kHideRemixButton] ||
            [defs boolForKey:kHideClipButton] || [defs boolForKey:kHideThanksButton] || [defs boolForKey:kHideSaveToPlaylistButton] ||
            [defs boolForKey:kHideReportButton] || [defs boolForKey:kHideConnectButton] || [defs boolForKey:kHideAskButton] ||
            [defs boolForKey:kHideLikeButton] || [defs boolForKey:kHideDislikeButton] || [defs boolForKey:kHideHypeButton] ||
            [defs boolForKey:kHideCommentSection] || [defs boolForKey:kReplaceAskWithSaveButton];
        if (hasAny) {
            %init(gHidePlayerButtons);
        }
    } @catch (NSException *e) {
        UYTDebugErr(@"HidePlayerButtons ctor exception: %@", e);
    }
}
