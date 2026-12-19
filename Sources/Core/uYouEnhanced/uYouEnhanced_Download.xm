// Download button reroute and offline event handling
// Extracted from uYouEnhanced.xm for maintainability

// Guard: check if view is in comment thread (prevents intercepting comment section buttons/sheets)
static BOOL UYTViewIsInCommentThread(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return NO;
    for (UIView *v = view; v; v = v.superview) {
        NSString *ident = nil;
        @try { ident = v.accessibilityIdentifier; } @catch (__unused NSException *e) { ident = nil; }
        if ([ident isKindOfClass:[NSString class]]) {
            // Check for explicit comment thread/cell identifiers
            if ([ident isEqualToString:@"id.ui.comment_thread"] ||
                [ident hasPrefix:@"id.ui.comment_thread"] ||
                [ident isEqualToString:@"id.ui.comment_cell"] ||
                [ident hasPrefix:@"id.ui.comment_cell"]) {
                return YES;
            }
            // Fallback: any identifier containing "comment" (case-insensitive)
            NSString *lowerIdent = [ident lowercaseString];
            if ([lowerIdent containsString:@"comment"]) return YES;
        }
        NSString *cls = NSStringFromClass([v class]);
        // Check for comment-related classes
        if ([cls containsString:@"CommentThread"] || [cls containsString:@"CommentCell"] ||
            [cls containsString:@"Comment"]) return YES;
        // Also check class lowercase for "comment" substring
        NSString *lowerCls = [cls lowercaseString];
        if ([lowerCls containsString:@"comment"]) return YES;
    }
    return NO;
}

// Fallback function for checking if an object is in comment thread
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

// Download dialog handled key
static const void *UYTDownloadDialogHandledKey = &UYTDownloadDialogHandledKey;

// _ASDisplayView download dialog guard
%hook _ASDisplayView
- (void)didMoveToWindow {
    %orig;

    // Fallback for YouTube download dialogs that bypass the ELM command hooks.
    // Ignore comment thread/cell UI so comment section buttons are not intercepted.
    if (IS_ENABLED(kReplaceYTDownloadWithuYou) && !UYTViewIsInCommentThread(self)) {
        NSString *ident = self.accessibilityIdentifier;
        if ([ident isEqualToString:@"id.add_to.offline.selection.dialog"] ||
            ([ident containsString:@"add_to.offline"] && [ident containsString:@"selection.dialog"])) {
            if (!objc_getAssociatedObject(self, UYTDownloadDialogHandledKey)) {
                objc_setAssociatedObject(self, UYTDownloadDialogHandledKey, @YES,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                UYTDebugInfo(@"[uYouEnhanced] download dialog appeared (%@) -> uYou download menu", ident);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (UYTPresentuYouDownloadMenu()) {
                        // Dismiss only the confirmed Premium upsell after uYou
                        // has had a chance to present. Never hide the row first.
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            UYTDismissUpsellControllerForView(self);
                        });
                    }
                });
            }
        }
    }
}
%end

// ELMPBUpdateActionSheetCommand: intercept download sheets from action sheets
%hook ELMPBUpdateActionSheetCommand
- (void)executeWithCommandContext:(ELMCommandContext *)context handler:(id)handler {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou) && !UYTEventIsInCommentThread(context) && !UYTEventIsInCommentThread(handler)) {
        NSString *desc = [self description] ?: @("");
        if (UYTStringLooksLikeDownloadSheet(desc) && UYTPresentuYouDownloadMenu()) {
            UYTDebugInfo(@"[uYouEnhanced] intercepted update-download sheet -> uYou download menu");
            return;
        }
    }
    %orig;
}
%end

// ELMTouchCommandPropertiesHandler: intercept download taps
%hook ELMTouchCommandPropertiesHandler
- (void)handleTap {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou) && !UYTEventIsInCommentThread(self)) {
        NSString *desc = [self description] ?: @("");
        if (UYTStringLooksLikeDownloadSheet(desc) && UYTPresentuYouDownloadMenu()) {
            UYTDebugInfo(@"[uYouEnhanced] intercepted download tap -> uYou download menu");
            return;
        }
    }
    %orig;
}
%end

// UYTEventIsInCommentThread: check if event/source is in comment thread
static BOOL UYTEventIsInCommentThread(id event) {
    if (!event) return NO;
    @try {
        if (UYTObjectIsInCommentThread(event)) return YES;
        for (NSString *key in @[@"fromView", @"sourceView", @"view", @"sender", @"firstResponder",
                                @"recognizer", @"commandContext", @"context", @"handler"]) {
            id value = nil;
            @try { value = [event valueForKey:key]; } @catch (__unused NSException *e) { value = nil; }
            if (UYTObjectIsInCommentThread(value)) return YES;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

// UYTStringLooksLikeDownloadSheet: check if text looks like a download sheet
static BOOL UYTStringLooksLikeDownloadSheet(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || !text.length) return NO;
    return [text containsString:@"add_to.offline"] ||
           [text containsString:@"offline_upsell"] ||
           [text containsString:@"offline.selection"] ||
           [text containsString:@"offline"] ||
           [text containsString:@"download"];
}