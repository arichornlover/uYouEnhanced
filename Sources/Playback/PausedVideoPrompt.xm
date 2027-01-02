#import "uYouEnhanced.h"
#import <objc/runtime.h>

// Issue #1018: keep uYou's "Video paused. Continue watching?" prompt disabled.
static BOOL UYEHasInstanceSelector(Class cls, SEL sel) {
    return cls != Nil && sel != NULL && class_getInstanceMethod(cls, sel) != NULL;
}

static BOOL UYEVideoPausedAlertDisabled(void) {
    NSUserDefaults *uYouDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.miro.uyou"];
    if ([uYouDefaults objectForKey:@"disableVideoPausedAlert"] != nil) {
        return [uYouDefaults boolForKey:@"disableVideoPausedAlert"];
    }

    NSUserDefaults *standardDefaults = [NSUserDefaults standardUserDefaults];
    if ([standardDefaults objectForKey:@"disableVideoPausedAlert"] != nil) {
        return [standardDefaults boolForKey:@"disableVideoPausedAlert"];
    }
    return [standardDefaults boolForKey:@"disableVideoPausedAlert_enabled"];
}

%group UYEYouThereConfig
%hook YTColdConfig
- (BOOL)enableYouthereCommandsOnIos {
    return UYEVideoPausedAlertDisabled() ? NO : %orig;
}
%end
%end

%group UYEYouThereLegacy
%hook YTYouThereController
- (BOOL)shouldShowYouTherePrompt {
    return UYEVideoPausedAlertDisabled() ? NO : %orig;
}

- (void)showYouTherePrompt {
    if (!UYEVideoPausedAlertDisabled()) %orig;
}
%end
%end

%group UYEYouThereModern
%hook YTYouThereControllerImpl
- (BOOL)shouldShowYouTherePrompt {
    return UYEVideoPausedAlertDisabled() ? NO : %orig;
}

- (void)showYouTherePrompt {
    if (!UYEVideoPausedAlertDisabled()) %orig;
}
%end
%end

%ctor {
    if (UYEHasInstanceSelector(objc_getClass("YTColdConfig"), @selector(enableYouthereCommandsOnIos))) {
        %init(UYEYouThereConfig);
    }
    if (UYEHasInstanceSelector(objc_getClass("YTYouThereController"), @selector(shouldShowYouTherePrompt))) {
        %init(UYEYouThereLegacy);
    }
    if (UYEHasInstanceSelector(objc_getClass("YTYouThereControllerImpl"), @selector(shouldShowYouTherePrompt))) {
        %init(UYEYouThereModern);
    }
}
