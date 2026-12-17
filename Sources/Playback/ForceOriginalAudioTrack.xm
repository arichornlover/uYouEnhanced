#import "uYouEnhanced.h"

// Issue #302: prefer the original audio track when YouTube picks a dubbed one.
@interface YTIAudioTrack (UYOriginalAudio)
- (NSString *)id_p;
- (BOOL)audioIsDefault;
- (BOOL)isAutoDubbed;
@end

@interface YTPlayerViewController (UYOriginalAudio)
- (id)audioTrackController;
- (void)setAudioTrack:(id)track source:(NSInteger)source;
- (void)uyouApplyOriginalAudioTrack;
@end

@interface YTPlayerBarController (UYOriginalAudio)
- (void)setActiveSingleVideo:(id)video;
@end

static void UYApplyOriginalAudioTrack(YTPlayerViewController *player) {
    if (!IS_ENABLED(kForceOriginalAudioTrack)) return;

    Class audioTrackClass = %c(YTIAudioTrack);
    if (!audioTrackClass || ![player respondsToSelector:@selector(audioTrackController)]) return;

    id controller = [player audioTrackController];
    if (!controller) return;

    NSArray *tracks = nil;
    @try {
        tracks = [controller valueForKey:@"_availableAudioTracks"];
    } @catch (__unused NSException *exception) {
        return;
    }
    if (![tracks isKindOfClass:[NSArray class]] || tracks.count == 0) return;

    id originalTrack = nil;
    for (id track in tracks) {
        if (![track isKindOfClass:audioTrackClass]) continue;
        if ([track respondsToSelector:@selector(isAutoDubbed)] && [track isAutoDubbed]) continue;

        NSString *identifier = [track respondsToSelector:@selector(id_p)] ? [track id_p] : nil;
        BOOL isOriginal = [identifier hasSuffix:@".4"];
        if (!isOriginal && [track respondsToSelector:@selector(audioIsDefault)]) {
            isOriginal = [track audioIsDefault];
        }
        if (isOriginal) {
            originalTrack = track;
            break;
        }
    }

    if (originalTrack && [player respondsToSelector:@selector(setAudioTrack:source:)]) {
        [player setAudioTrack:originalTrack source:0];
    }
}

%hook YTPlayerViewController
%new(v@:)
- (void)uyouApplyOriginalAudioTrack {
    UYApplyOriginalAudioTrack(self);
}

- (void)playbackController:(id)arg1 didActivateVideo:(id)arg2 withPlaybackData:(id)arg3 {
    %orig;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(uyouApplyOriginalAudioTrack) object:nil];
    [self performSelector:@selector(uyouApplyOriginalAudioTrack) withObject:nil afterDelay:0.15];
}

- (void)setPlayerViewLayout:(NSInteger)layout {
    %orig;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(uyouApplyOriginalAudioTrack) object:nil];
    [self performSelector:@selector(uyouApplyOriginalAudioTrack) withObject:nil afterDelay:0.15];
}
%end

%hook YTPlayerBarController
- (void)setActiveSingleVideo:(id)video {
    %orig;
    @try {
        id singleVideo = [self valueForKey:@"_currentSingleVideo"];
        id playerView = [singleVideo valueForKey:@"_playerView"];
        id playerViewController = [playerView valueForKey:@"_playerViewDelegate"];
        if ([playerViewController respondsToSelector:@selector(uyouApplyOriginalAudioTrack)]) {
            [NSObject cancelPreviousPerformRequestsWithTarget:playerViewController selector:@selector(uyouApplyOriginalAudioTrack) object:nil];
            [playerViewController performSelector:@selector(uyouApplyOriginalAudioTrack) withObject:nil afterDelay:0.15];
        }
    } @catch (__unused NSException *exception) {
    }
}
%end
