// Visual tweaks and UI modifications
// Extracted from uYouEnhanced.xm for maintainability

// Hide Shorts buttons when paused
%hook _ASDisplayView
- (void)didMoveToWindow {
    %orig;

    if (IS_ENABLED(kHideShortsClipButton) && ([self.accessibilityIdentifier isEqualToString:@"clip_button.eml"])) {
        self.hidden = YES;
    }
    if (IS_ENABLED(kHideShortsDownloadButton) && ([self.accessibilityIdentifier isEqualToString:@"id.ui.add_to.offline.button"])) {
        self.hidden = YES;
    }
    if (IS_ENABLED(kHideShortsRemixButton) && ([self.accessibilityIdentifier isEqualToString:@"id.video.remix.button"])) {
        self.hidden = YES;
    }
    if (IS_ENABLED(kHideShortsStatsButton) && ([self.accessibilityIdentifier isEqualToString:@"id.video.stats_for_nerds.button"])) {
        self.hidden = YES;
    }
    // Fallback: hide by description for Shorts pause-state buttons
    if (IS_ENABLED(kHideShortsClipButton) || IS_ENABLED(kHideShortsDownloadButton) || IS_ENABLED(kHideShortsRemixButton) || IS_ENABLED(kHideShortsStatsButton)) {
        NSString *desc = self.accessibilityLabel;
        if (desc) {
            if (IS_ENABLED(kHideShortsClipButton) && [desc isEqualToString:@"Clip"]) self.hidden = YES;
            if (IS_ENABLED(kHideShortsDownloadButton) && [desc isEqualToString:@"Download"]) self.hidden = YES;
            if (IS_ENABLED(kHideShortsRemixButton) && [desc isEqualToString:@"Remix"]) self.hidden = YES;
            if (IS_ENABLED(kHideShortsStatsButton) && [desc isEqualToString:@"Stats for nerds"]) self.hidden = YES;
        }
    }
}
%end

// Hide header links under channel profile
%hook _ASDisplayView
- (void)didMoveToWindow {
    %orig;

    if ((IS_ENABLED(kHideChannelHeaderLinks)) && ([self.accessibilityIdentifier isEqualToString:@"eml.channel_header_links"])) {
        self.hidden = YES;
        self.opaque = YES;
        self.userInteractionEnabled = NO;
        [self sizeToFit];
        [self.superview layoutIfNeeded];
        [self setNeedsLayout];
    }
}
%end

// Hide Shorts quality sheet buttons
%hook YTShortsQualitySelectorViewController
- (void)viewDidLoad {
    %orig;
    if (IS_ENABLED(kHideShortsQualityButtons)) {
        // Hide specific quality buttons
        for (UIView *view in self.view.subviews) {
            if ([view isKindOfClass:[UIButton class]]) {
                UIButton *btn = (UIButton *)view;
                if ([btn.accessibilityIdentifier isEqualToString:@"quality_label"] ||
                    [btn.accessibilityIdentifier isEqualToString:@"quality_button"]) {
                    btn.hidden = YES;
                }
            }
        }
    }
}
%end

// uYou menu image rendering (AccountsCell handling)
%hook AccountsCell
- (void)layoutSubviews {
    %orig;
    @try { UYTRepairUYouAccountsCellImages(self); } @catch (__unused NSException *e) {}
}
%end

// uYou social profile images (UserButtonCell handling)
%hook UserButtonCell
- (void)layoutSubviews {
    %orig;
    @try { UYTRepairUYouSocialImage(self); } @catch (__unused NSException *e) {}
}
%end

// Shorts controls overlay options static functions
static BOOL UYTViewIsInCommentThread(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return NO;
    for (UIView *v = view; v; v = v.superview) {
        NSString *ident = nil;
        @try { ident = v.accessibilityIdentifier; } @catch (__unused NSException *e) { ident = nil; }
        if ([ident isKindOfClass:[NSString class]]) {
            if ([ident isEqualToString:@"id.ui.comment_thread"] ||
                [ident hasPrefix:@"id.ui.comment_thread"] ||
                [ident isEqualToString:@"id.ui.comment_cell"] ||
                [ident hasPrefix:@"id.ui.comment_cell"]) {
                return YES;
            }
            NSString *lowerIdent = [ident lowercaseString];
            if ([lowerIdent containsString:@"comment"]) return YES;
        }
        NSString *cls = NSStringFromClass([v class]);
        if ([cls containsString:@"CommentThread"] || [cls containsString:@"CommentCell"] ||
            [cls containsString:@"Comment"]) return YES;
        NSString *lowerCls = [cls lowercaseString];
        if ([lowerCls containsString:@"comment"]) return YES;
    }
    return NO;
}

static BOOL UYTObjectIsInCommentThread(id source) {
    if (!source) return NO;
    @try {
        if ([source isKindOfClass:[UIView class]]) return UYTViewIsInCommentThread((UIView *)source);
        if ([source respondsToSelector:@selector(view)]) {
            UIView *v = nil;
            @try { v = [source valueForKey:@"view"]; } @catch (__unused NSException *e) { v = nil; }
            if (UYTViewIsInCommentThread(v)) return YES;
        }
        for (UIResponder *r = [source isKindOfClass:[UIResponder class]] ? (UIResponder *)source : nil; r; r = r.nextResponder) {
            if ([r isKindOfClass:[UIView class]] && UYTViewIsInCommentThread((UIView *)r)) return YES;
            NSString *cls = NSStringFromClass([r class]);
            if ([cls containsString:@"CommentThread"] || [cls containsString:@"CommentCell"] ||
                [cls containsString:@"Comment"]) return YES;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}