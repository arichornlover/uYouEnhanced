
#import "uYouEnhanced.h"
#import "UYTLog.h"

#import <YouTubeHeader/YTIHamplayerConfig.h>
#import <YouTubeHeader/YTIHamplayerHotConfig.h>
#import <YouTubeHeader/YTHotConfig.h>
#import <YouTubeHeader/MLInnerTubePlayerConfig.h>
#import <YouTubeHeader/MLDefaultPlayerViewFactory.h>
#import <YouTubeHeader/MLPlayerPool.h>
#import <YouTubeHeader/MLPlayerPoolImpl.h>
#import <YouTubeHeader/MLVideoDecoderFactory.h>
#import <YouTubeHeader/MLVideo.h>
#import <YouTubeHeader/YTMainAppVideoPlayerOverlayViewController.h>
#import <YouTubeHeader/YTPlayerViewController.h>
#import <YouTubeHeader/YTWatchController.h>

@interface YTWatchController (uYouFixPlayback)
- (void)reload;
@end

@interface YTGLMediaPlayerViewFactory : NSObject
@end

// The pinned YouTubeHeader predates these members, but the shipped binary
// implements them. Declare them in a category so the hooks compile without
// editing the submodule.
@interface MLStreamingData (UYTFixPlayback)
- (BOOL)hasHLSData;
- (BOOL)hasSupportedAudioDASHStreams;
- (BOOL)hasSupportedVideoDASHStreams;
@end

#pragma mark - [1] Render path: force HAM render view to METAL (YTUHD / YouPiP)

%group gFixPlaybackRenderer

static void UYTFixForceRenderTypeBase(YTIHamplayerConfig *hamplayerConfig) {
    if (!hamplayerConfig) return;
    if (hamplayerConfig.renderViewType != HAMPLAYER_RENDER_VIEW_TYPE_METAL) {
        hamplayerConfig.renderViewType = HAMPLAYER_RENDER_VIEW_TYPE_METAL;
    }
}

static void UYTFixForceRenderTypeHot(YTIHamplayerHotConfig *hotConfig) {
    if (!hotConfig) return;
    if (hotConfig.renderViewType != HAMPLAYER_RENDER_VIEW_TYPE_METAL) {
        hotConfig.renderViewType = HAMPLAYER_RENDER_VIEW_TYPE_METAL;
    }
}

static void UYTFixForceRenderType(YTHotConfig *config) {
    if (!config) return;
    UYTFixForceRenderTypeHot(config.hamplayerHotConfig);
}

%hook MLPlayerPoolImpl
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLPlayerPool
- (BOOL)canUsePlayerView:(id)playerView forVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLDefaultPlayerViewFactory
- (id)hamPlayerViewForVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (id)hamPlayerViewForPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (BOOL)canUsePlayerView:(id)playerView forVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLVideoDecoderFactory
- (void)prepareDecoderForFormatDescription:(id)formatDescription delegateQueue:(id)delegateQueue {
    UYTFixForceRenderTypeHot((YTIHamplayerHotConfig *)[self valueForKey:@"_hotConfig"]);
    %orig;
}
- (void)prepareDecoderForFormatDescription:(id)formatDescription setPixelBufferTypeOnlyIfEmpty:(BOOL)setPixelBufferTypeOnlyIfEmpty delegateQueue:(id)delegateQueue {
    UYTFixForceRenderTypeHot((YTIHamplayerHotConfig *)[self valueForKey:@"_hotConfig"]);
    %orig;
}
%end

%hook YTGLMediaPlayerViewFactory
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (id)hamPlayerViewForPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%end

#pragma mark - [2] Safety net: reload the watch controller on the classic playback error

%group gFixPlayback

static NSTimeInterval uytLastPlaybackReload = 0;

%hook YTMainAppVideoPlayerOverlayViewController
- (void)handleError:(NSError *)error {
    if (error && [error.domain isEqualToString:@"com.google.ios.youtube.ErrorDomain.playback"] && error.code == 14) {
        YTPlayerViewController *playerViewController = (YTPlayerViewController *)self.parentViewController;
        if (![playerViewController.UIDelegate isKindOfClass:%c(YTWatchController)]) return;
        YTWatchController *watchController = (YTWatchController *)playerViewController.UIDelegate;
        NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
        if (now - uytLastPlaybackReload < 10.0) {
            UYTDebugWarn(@"FixPlayback: playback error 14 repeated — suppressing reload loop");
            return;
        }
        uytLastPlaybackReload = now;
        dispatch_async(dispatch_get_main_queue(), ^{
            [watchController reload];
        });
        return;
    }
    %orig;
}
%end

%end

#pragma mark - [3] Route playback through HLS when the video offers a manifest

%group gFixPlaybackHLS

// The player-stack gate (MLPlayerPoolImpl canQueuePlayerPlayVideo /
// acquirePlayerForVideo) reads these two getters when deciding between the
// HAM/DASH path and MLAVPlayer. Reporting NO while HLS data exists routes
// playback to MLAVPlayer, whose MLStreamSelector prefers MLHLSStreamSelector.
// Falls back to the existing behavior when a video has no HLS manifest.
%hook MLStreamingData
- (BOOL)hasSupportedAudioDASHStreams {
    if ([self respondsToSelector:@selector(hasHLSData)] && [self hasHLSData]) return NO;
    return %orig;
}
- (BOOL)hasSupportedVideoDASHStreams {
    if ([self respondsToSelector:@selector(hasHLSData)] && [self hasHLSData]) return NO;
    return %orig;
}
%end

%end

%ctor {
    if (!IS_ENABLED(kFixPlaybackIssues)) return;
    %init(gFixPlaybackRenderer);
    %init(gFixPlayback);
    %init(gFixPlaybackHLS);
    UYTDebugInfo(@"[uYouEnhanced] FixPlayback: renderer and error 14 hooks installed");
}