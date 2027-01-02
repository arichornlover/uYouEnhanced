#import <UIKit/UIKit.h>
#import <YouTubeHeader/YTPlayerView.h>
#import <objc/runtime.h>

// One tap on the floating miniplayer should open the video.
//
// YouTube turns off user interaction on YTPlayerView while it sits in the miniplayer
// (-[YTPlayerView setPlayerViewLayout:]), so touches there reach only the miniplayer: one tap
// opens the video, two taps resize the miniplayer. The single tap waits up to 0.3 s for a
// possible second tap.
//
// iSponsorBlock replaces -[YTPlayerView hitTest:withEvent:] to reach its own views outside the
// player and doesn't check userInteractionEnabled. With it, a tap on the miniplayer can land in
// the player overlay. When it lands on YTMainAppVideoPlayerOverlayView itself, the overlay's own
// tap (show controls) fires at once and cancels the miniplayer's tap, so the video doesn't open.
// Double taps still work, because a single-tap recognizer can't cancel a double-tap one.
//
// This hook applies UIKit's rule again: hidden, transparent or disabled views take no touches.
// iSponsorBlock never calls the original and installs its hook at the end of
// -[YTAppDelegate application:didFinishLaunchingWithOptions:], so this one is installed after
// launch to wrap it.

%group MiniplayerTapHitTest
%hook YTPlayerView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.userInteractionEnabled || self.hidden || self.alpha < 0.01) return nil;
    return %orig;
}
%end
%end

%ctor {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            if (objc_getClass("YTPlayerView")) %init(MiniplayerTapHitTest);
        });
    }];
}
