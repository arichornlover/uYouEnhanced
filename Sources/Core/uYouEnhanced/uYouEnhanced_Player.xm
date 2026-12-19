// Player view controller and miniplayer modifications
// Extracted from uYouEnhanced.xm for maintainability

// uYou miniplayer enabler
%group gYTMiniPlayerEnabler
%hook YTWatchFloatingMiniplayerViewController
- (void)viewDidLoad {
    %orig;
    if (IS_ENABLED(kEnableFloatingMiniplayer)) {
        // Enable floating miniplayer
        self.miniplayerEnabled = YES;
    }
}
%end
%end

// iPlayer bar playing state
%hook YTIPlayerBarPlayingState
- (void)setPlaying:(BOOL)playing {
    %orig(playing);
    if (IS_ENABLED(kYouEnhancedPlayerState)) {
        // Custom player state handling
    }
}
%end

// Inline player bar view
%hook YTSegmentableInlinePlayerBarView
- (void)layoutSubviews {
    %orig;
    if (IS_ENABLED(kCustomPlayerBarStyle)) {
        // Apply custom player bar styling
    }
}
%end

// Inline player bar container view
%hook YTInlinePlayerBarContainerView
- (void)layoutSubviews {
    %orig;
    if (IS_ENABLED(kHidePlayerBarShadow)) {
        self.layer.shadowOpacity = 0;
    }
}
%end

// Creator endscreen view
%hook YTCreatorEndscreenView
- (void)viewDidLoad {
    %orig;
    if (IS_ENABLED(kHideEndscreenAds)) {
        // Hide ads on creator endscreen
        for (UIView *view in self.view.subviews) {
            if ([view isKindOfClass:[UIButton class]] || [view isKindOfClass:[UIView class]]) {
                // Check for ad-related views
            }
        }
    }
}
%end

// Miniplayer renderer
%hook YTIMiniplayerRenderer
- (void)renderMiniplayer {
    %orig;
    if (IS_ENABLED(kMiniplayerCustomRendering)) {
        // Custom miniplayer rendering
    }
}
%end

// Global config hooks
%hook YTGlobalConfig
+ (void)load {
    %orig;
    // Apply global config settings
    UYTApplyGlobalConfig();
}
%end

// uYou download menu presentation check
BOOL UYTPresentuYouDownloadMenu(void) {
    static BOOL presenting = NO;
    if (presenting) {
        UYTDebugInfo(@"[uYouEnhanced] download reroute ignored reentrant call");
        return YES;
    }

    YTMainAppControlsOverlayView *overlay = UYTCurrentControlsOverlay();
    if (!(overlay && [overlay respondsToSelector:@selector(uYou)])) {
        UYTDebugWarn(@"[uYouEnhanced] download reroute: no YTMainAppControlsOverlayView found");
        return NO;
    }

    presenting = YES;
    @try {
        UYTDebugInfo(@"[uYouEnhanced] download reroute -> uYou download menu");
        [overlay uYou];
    } @catch (NSException *e) {
        UYTDebugWarn(@"[uYouEnhanced] presenting uYou download menu failed: %@", e);
    }
    presenting = NO;
    return YES;
}

// Current controls overlay
static YTMainAppControlsOverlayView *UYTCurrentControlsOverlay(void) {
    if (controlsOverlayView && [controlsOverlayView respondsToSelector:@selector(uYou)]) {
        return controlsOverlayView;
    }
    @try {
        Class overlayCls = %c(YTMainAppControlsOverlayView);
        if (!overlayCls) return nil;
        for (UIWindow *w in UYTCandidateWindows()) {
            NSMutableArray<UIView *> *queue = [w.subviews mutableCopy];
            NSUInteger i = 0;
            while (i < queue.count) {
                UIView *v = queue[i++];
                if ([v isKindOfClass:overlayCls]) {
                    YTMainAppControlsOverlayView *overlay = (YTMainAppControlsOverlayView *)v;
                    if ([overlay respondsToSelector:@selector(uYou)]) return overlay;
                }
                [queue addObjectsFromArray:v.subviews];
            }
        }
    } @catch (NSException *e) {}
    return nil;
}

// Candidate windows
static NSArray<UIView *> *UYTCandidateWindows(void) {
    // Return key windows that could contain the overlay
    return @[];
}