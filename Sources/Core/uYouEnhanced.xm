#import "uYouEnhanced.h"
#import "UYTLog.h"
#import "../Settings/SettingsKeys.h"
#import "uYouEnhancedPatches.h"
#import "uYouCompatibilityPatches.h"
#import "DownloadPipeline.h"
#import <objc/message.h>
#import <YouTubeHeader/YTReelPlayerViewController.h>
#import <YouTubeHeader/YTReelHeaderView.h>
#import <YouTubeHeader/YTShortsPlayerViewController.h>
#import <YouTubeHeader/YTFrostedGlassView.h>
#import <YouTubeHeader/YTOfflineButtonPressedResponderEvent.h>
#import <YouTubeHeader/YTActionSheetController.h>
#import <YouTubeHeader/YTActionSheetAction.h>
#import <YouTubeHeader/YTActionSheetDialogViewController.h>
#import <YouTubeHeader/YTQTMButton.h>
#if __has_include(<YouTubeHeader/ELMPBUpdateActionSheetCommand.h>)
#import <YouTubeHeader/ELMPBUpdateActionSheetCommand.h>
#else
@interface ELMPBUpdateActionSheetCommand : NSObject
@end
#endif
#if __has_include(<YouTubeHeader/ELMTouchCommandPropertiesHandler.h>)
#import <YouTubeHeader/ELMTouchCommandPropertiesHandler.h>
#else
@interface ELMTouchCommandPropertiesHandler : NSObject
@end
#endif

#pragma mark - Localization Bundle

// Tweak's bundle for Localizations support - @PoomSmart - https://github.com/PoomSmart/YouPiP/commit/aea2473f64c75d73cab713e1e2d5d0a77675024f
NSBundle *uYouEnhancedBundle() {
    static NSBundle *bundle = nil;
    static dispatch_once_t onceToken;
 	dispatch_once(&onceToken, ^{
        NSString *tweakBundlePath = [[NSBundle mainBundle] pathForResource:@"uYouEnhanced" ofType:@"bundle"];
        if (tweakBundlePath)
            bundle = [NSBundle bundleWithPath:tweakBundlePath];
        else
            bundle = [NSBundle bundleWithPath:ROOT_PATH_NS(@"/Library/Application Support/uYouEnhanced.bundle")];
    });
    return bundle;
}
NSBundle *tweakBundle = uYouEnhancedBundle();

#pragma mark - Save To Playlist Reroute

@protocol UYTSlimTapDelegate <NSObject>
- (void)didTapButton:(id)button fromRect:(CGRect)rect inView:(id)view;
@end

static BOOL UYTIsSaveChipView(UIView *view) {
    if (!view) return NO;
    NSString *ident = view.accessibilityIdentifier ?: @"";
    return [ident isEqualToString:@"id.video.save_to.playlist.button"] ||
           [ident containsString:@"save_to_playlist"] ||
           [ident containsString:@"save.to.playlist"];
}

static UIView *UYTFindSaveChip(UIView *root, NSInteger depth) {
    if (!root || depth > 20) return nil;
    if (UYTIsSaveChipView(root)) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = UYTFindSaveChip(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static NSArray<UIWindow *> *UYTCandidateWindows(void) {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        if (scene.activationState != UISceneActivationStateForegroundActive &&
            scene.activationState != UISceneActivationStateForegroundInactive) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) [windows addObject:w];
    }
    UIWindow *key = UIApplication.sharedApplication.keyWindow;
    if (key && ![windows containsObject:key]) [windows insertObject:key atIndex:0];
    return windows;
}

static BOOL UYTFireGestureTargets(UIView *view) {
    for (UIGestureRecognizer *gesture in view.gestureRecognizers) {
        @try {
            NSArray *targets = [gesture valueForKey:@"_targets"];
            for (id targetEntry in targets) {
                id target = [targetEntry valueForKey:@"_target"];
                NSString *actionName = [targetEntry valueForKey:@"_action"];
                if (!target || !actionName.length) continue;
                SEL action = NSSelectorFromString(actionName);
                if (![target respondsToSelector:action]) continue;
                NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:
                    [(id)target methodSignatureForSelector:action]];
                [invocation setTarget:target];
                [invocation setSelector:action];
                if ([invocation.methodSignature numberOfArguments] > 2) {
                    __strong id arg = gesture;
                    [invocation setArgument:&arg atIndex:2];
                }
                [invocation invoke];
                UYTDebugInfo(@"[uYouEnhanced] Save reroute: fired gesture target %@", actionName);
                return YES;
            }
        } @catch (NSException *e) {}
    }
    return NO;
}

static BOOL UYTActivateRealSaveChip(void) {
    UIView *chip = nil;
    for (UIWindow *window in UYTCandidateWindows()) {
        chip = UYTFindSaveChip(window, 0);
        if (chip) break;
    }
    if (!chip) {
        UYTDebugWarn(@"[uYouEnhanced] Save reroute: real save chip not visible on screen");
        return NO;
    }

    if ([chip isKindOfClass:[UIControl class]]) {
        UIControl *control = (UIControl *)chip;
        [control sendActionsForControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        UYTDebugInfo(@"[uYouEnhanced] Save reroute: sent control actions to %@", NSStringFromClass([chip class]));
        return YES;
    }
    if ([chip respondsToSelector:@selector(accessibilityActivate)]) {
        @try {
            BOOL ok = [(id)chip accessibilityActivate];
            if (ok) {
                UYTDebugInfo(@"[uYouEnhanced] Save reroute: activated via accessibilityActivate");
                return YES;
            }
        } @catch (NSException *e) {}
    }
    Class slimActionClass = %c(YTSlimVideoDetailsActionView);
    if (slimActionClass && [chip isKindOfClass:slimActionClass]) {
        id delegate = [chip respondsToSelector:@selector(delegate)] ? [chip performSelector:@selector(delegate)] : nil;
        SEL tap = @selector(didTapButton:fromRect:inView:);
        if (delegate && [delegate respondsToSelector:tap]) {
            [(id<UYTSlimTapDelegate>)delegate didTapButton:chip fromRect:chip.bounds inView:chip];
            UYTDebugInfo(@"[uYouEnhanced] Save reroute: invoked slim action delegate");
            return YES;
        }
    }
    if (UYTFireGestureTargets(chip)) return YES;

        UYTDebugWarn(@"[uYouEnhanced] Save reroute: chip found (%@) but no activation path matched", NSStringFromClass([chip class]));
    return NO;
}

@interface UYTSaveRerouteRouter : NSObject
+ (instancetype)sharedRouter;
- (void)rerouteTapped:(UIButton *)sender;
@end
@implementation UYTSaveRerouteRouter
+ (instancetype)sharedRouter {
    static UYTSaveRerouteRouter *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (void)rerouteTapped:(UIButton *)sender {
    @try {
        if (!UYTActivateRealSaveChip()) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (!UYTActivateRealSaveChip()) {
                    UYTDebugInfo(@"[uYouEnhanced] Save reroute: real save chip unavailable");
                }
            });
        }
    } @catch (NSException *e) {
        UYTDebugErr(@"uYouEnhanced Save reroute exception: %@", e);
    }
}
@end

#pragma mark - uYou Button forward diagnostics (12.20.7+ / Shorts rebuild)

static NSString *UYTDNSLogFilePath(void) {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return [dirs.firstObject stringByAppendingPathComponent:@"uYouUnrecognizedSelector.log"];
}

static void UYTAppendSelectorLog(NSString *line) {
    NSString *path = UYTDNSLogFilePath();
    static NSDateFormatter *stamp;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        stamp = [NSDateFormatter new];
        stamp.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    });
    NSString *dated = [NSString stringWithFormat:@"[%@] %@", [stamp stringFromDate:[NSDate date]], line];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingToURL:[NSURL fileURLWithPath:path] error:nil];
    if (!fh) {
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        fh = [NSFileHandle fileHandleForWritingToURL:[NSURL fileURLWithPath:path] error:nil];
    }
    if (fh) {
        @try {
            [fh seekToEndOfFile];
            [fh writeData:[[dated stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        } @catch (NSException *e) {}
    }
}

static BOOL UYTSelectorIsOurs(NSString *selName) {
    if (selName.length == 0) return NO;
    if ([selName hasPrefix:@"uYou"] || [selName hasPrefix:@"uyt_"] ||
        [selName hasPrefix:@"UYT"] || [selName hasPrefix:@"YT_uYou"]) {
        return YES;
    }
    static NSSet *ours;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ours = [NSSet setWithArray:@[
            @"hideMatchingSubviews:", @"applyRedColorToSubscribeButton:",
            @"uYouDownloadButtonTapped:", @"updateTweakSectionWithEntry:"
        ]];
    });
    return [ours containsObject:selName];
}

%hook UIResponder
- (void)doesNotRecognizeSelector:(SEL)aSelector {
    NSString *selName = NSStringFromSelector(aSelector) ?: @"<nil-sel>";
    NSString *clsName = NSStringFromClass([self class]) ?: @"<nil-class>";
    BOOL ours = UYTSelectorIsOurs(selName);
    NSString *line = [NSString stringWithFormat:
        @"[%@] UNRECOGNIZED SELECTOR target=%@ (%@) SEL=[%@] inst=%p",
        ours ? @"OURS" : @"other-tweak", clsName, self, selName, self];
    UYTDebugWarn(@"%@", line);
    UYTAppendSelectorLog(line);
    %orig;
}
%end

%group gAlwaysOn

// Hide Player Buttons - moved to Sources/HidePlayerButtons.xm
// Replace YouTube's download with uYou's - v19.30.2+ (still valid on current 21.x builds)
YTMainAppControlsOverlayView *controlsOverlayView;
%hook YTMainAppControlsOverlayView
- (id)initWithDelegate:(id)arg1 {
    controlsOverlayView = %orig;
    return controlsOverlayView;
}
%end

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

BOOL UYTStringLooksLikeDownloadSheet(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || !text.length) return NO;
    NSString *lower = text.lowercaseString;
    // Match specific offline/download sheet identifiers only.
    // Broad tokens like "download"/"offline" can appear in comments or channel UI.
    return [lower containsString:@"add_to.offline.selection"] ||
           [lower containsString:@"offline_upsell"] ||
           [lower containsString:@"offline.selection"] ||
           [lower containsString:@"offline_selection"];
}

static BOOL UYTViewIsDownloadUpsell(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return NO;
    NSString *identifier = view.accessibilityIdentifier ?: @"";
    if ([identifier isEqualToString:@"id.add_to.offline.selection.dialog"] ||
        [identifier containsString:@"offline_upsell"] ||
        ([identifier containsString:@"add_to.offline"] && [identifier containsString:@"selection"])) {
        return YES;
    }
    NSString *lower = identifier.lowercaseString;
    return [lower containsString:@"offline"] && [lower containsString:@"dialog"];
}

static BOOL UYTViewTreeContainsDownloadUpsell(UIView *view, NSUInteger depth) {
    if (!view || depth > 12) return NO;
    if (UYTViewIsDownloadUpsell(view)) return YES;
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UIView class]] && UYTViewTreeContainsDownloadUpsell(subview, depth + 1))
            return YES;
    }
    return NO;
}

static void UYTDismissUpsellControllerForView(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return;
    @try {
        UIResponder *responder = view;
        while (responder) {
            if ([responder isKindOfClass:[UIViewController class]]) {
                UIViewController *vc = (UIViewController *)responder;
                UIViewController *host = vc.presentingViewController;
                if (host && !vc.isBeingDismissed && !vc.isBeingPresented &&
                    UYTViewTreeContainsDownloadUpsell(vc.view, 0)) {
                    UYTDebugInfo(@"[uYouEnhanced] dismissing download upsell controller");
                    [host dismissViewControllerAnimated:NO completion:nil];
                    return;
                }
                break;
            }
            responder = [responder nextResponder];
        }

        Class modalClass = NSClassFromString(@"GOOModalView");
        for (UIView *candidate = view; candidate; candidate = [candidate superview]) {
            if (modalClass && [candidate isKindOfClass:modalClass] &&
                UYTViewTreeContainsDownloadUpsell(candidate, 0)) {
                if ([candidate respondsToSelector:@selector(dismiss)]) {
                    [(id)candidate dismiss];
                } else {
                    [candidate removeFromSuperview];
                }
                return;
            }
        }
        // Do not hide arbitrary views; hiding can leave an invisible modal
        // that soft-locks the app.
    } @catch (NSException *e) {
        UYTDebugWarn(@"[uYouEnhanced] dismiss upsell failed: %@", e);
    }
}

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
        presenting = NO;
        return NO;
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        presenting = NO;
    });
    return YES;
}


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
            if ([cls containsString:@"CommentThread"] || [cls containsString:@"CommentCell"]) return YES;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

static BOOL UYTIsPlayerControlsSource(id source) {
    if (!source) return NO;
    @try {
        Class controlsClass = %c(YTMainAppControlsOverlayView);
        if (controlsClass && [source isKindOfClass:controlsClass]) return YES;

        if ([source isKindOfClass:[UIView class]]) {
            for (UIView *view = (UIView *)source; view; view = view.superview) {
                if (controlsClass && [view isKindOfClass:controlsClass]) return YES;
                NSString *ident = view.accessibilityIdentifier ?: @"";
                if ([ident isEqualToString:@"id.video.player.controls_overlay"] ||
                    [ident isEqualToString:@"id.player.controls_overlay"]) {
                    return YES;
                }
            }
        }

        for (UIResponder *r = [source isKindOfClass:[UIResponder class]] ? (UIResponder *)source : nil; r; r = r.nextResponder) {
            if (controlsClass && [r isKindOfClass:controlsClass]) return YES;
            if ([r isKindOfClass:[UIView class]]) {
                NSString *ident = ((UIView *)r).accessibilityIdentifier ?: @"";
                if ([ident isEqualToString:@"id.video.player.controls_overlay"] ||
                    [ident isEqualToString:@"id.player.controls_overlay"]) {
                    return YES;
                }
            }
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

static BOOL UYTEventIsInCommentThread(id event) {
    if (!event) return NO;
    @try {
        if (UYTObjectIsInCommentThread(event)) return YES;
        for (NSString *key in @[@"fromView", @"sourceView", @"view", @"sender", @"firstResponder",
                                @"recognizer", @"commandContext", @"context", @"handler"]) {
            id value = nil;
            @try { value = [event valueForKey:key]; } @catch (__unused NSException *e) { value = nil; }
            if (!value) continue;
            // Check via UIView method
            if ([value isKindOfClass:[UIView class]]) {
                if (UYTViewIsInCommentThread((UIView *)value)) return YES;
            }
            // Fallback: check accessibilityIdentifier containing "comment"
            @try {
                id identObj = [value valueForKey:@"accessibilityIdentifier"];
                if (identObj && [identObj isKindOfClass:[NSString class]]) {
                    NSString *ident = identObj;
                    NSString *lower = [ident lowercaseString];
                    if ([lower containsString:@"comment"]) return YES;
                }
            } @catch (__unused NSException *e) {}
            // Fallback: check class name containing "comment"
            @try {
                NSString *cls = NSStringFromClass([value class]);
                NSString *lowerCls = [cls lowercaseString];
                if ([lowerCls containsString:@"comment"]) return YES;
            } @catch (__unused NSException *e) {}
        }
    } @catch (__unused NSException *e) {}
    return NO;
}
%hook YTElementsDefaultSheetController
+ (void)showSheetController:(id)arg1 showCommand:(id)arg2 commandContext:(id)arg3 handler:(id)arg4 {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou) && [arg2 isKindOfClass:%c(ELMPBShowActionSheetCommand)]
        && !UYTEventIsInCommentThread(arg3) && !UYTObjectIsInCommentThread(arg1) && !UYTObjectIsInCommentThread(arg4)) {
        ELMPBShowActionSheetCommand *showCommand = (ELMPBShowActionSheetCommand *)arg2;
        NSArray *listOptions = [showCommand listOptionArray];

        NSString *sheetId = showCommand.sheetId;
        BOOL isDownloadSheet = UYTStringLooksLikeDownloadSheet(sheetId);
        if (!isDownloadSheet && [showCommand respondsToSelector:@selector(header)]) {
            isDownloadSheet = UYTStringLooksLikeDownloadSheet([[showCommand header] description]);
        }
        if (isDownloadSheet) {
            UYTDebugInfo(@"[uYouEnhanced] download sheet detected via sheetId: %@", sheetId);
        }

        BOOL elementMatched = NO;
        if (!isDownloadSheet) {
            for (ELMPBElement *element in listOptions) {
                ELMPBProperties *properties = [element properties];
                if (!properties) continue;

                NSMutableArray<NSString *> *idHints = [NSMutableArray array];

                if ([properties respondsToSelector:@selector(firstSubmessage)]) {
                    id sub = [properties firstSubmessage];
                    if ([sub respondsToSelector:@selector(identifier)] && [sub identifier]) {
                        [idHints addObject:[sub identifier]];
                    }
                }
                if ([properties respondsToSelector:@selector(submessageAtIndex:)]) {
                    id sub = [properties submessageAtIndex:0];
                    if ([sub respondsToSelector:@selector(identifier)] && [sub identifier]) {
                        [idHints addObject:[sub identifier]];
                    }
                }
                NSString *desc = [properties description] ?: @"";

                BOOL matched = NO;
                for (NSString *hint in idHints) {
                    if (UYTStringLooksLikeDownloadSheet(hint)) {
                        matched = YES;
                        break;
                    }
                }
                if (!matched && UYTStringLooksLikeDownloadSheet(desc)) {
                    matched = YES;
                }

                if (matched) {
                    isDownloadSheet = YES;
                    elementMatched = YES;
                    break;
                }
            }
        }

        if (isDownloadSheet) {
            if (UYTPresentuYouDownloadMenu()) {
                UYTDebugInfo(@"[uYouEnhanced] intercepted download sheet%s",
                             elementMatched ? "" : " (sheetId)");
                return;
            }
            UYTDebugWarn(@"[uYouEnhanced] download sheet detected but no YTMainAppControlsOverlayView "
                      "found in the window hierarchy — showing original sheet");
        }
    }
    %orig;
}
%end

// Replace YouTube's offline/download button event with the uYou menu when the
// user enabled that option. This covers the path that never reaches the action
// sheet (and therefore showed the Premium popup).
%hook YTOfflineButtonPressedResponderEvent
- (void)send {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou) && !UYTEventIsInCommentThread(self)) {
        if (UYTPresentuYouDownloadMenu()) {
            UYTDebugInfo(@"[uYouEnhanced] offline button event -> uYou download menu");
            return;
        }
        UYTDebugWarn(@"[uYouEnhanced] offline button event: no controls overlay, passing through");
    }
    %orig;
}
%end

// YouTube 21.x sends its Download button (and Download in a video's menu) to
// YTOfflineVideoEndpointCommandHandlerImpl as an offlineVideoEndpoint. That
// handler is what opens the Premium upsell, or the quality dialog for Premium
// accounts, so open uYou's menu there instead and neither appears (#991).
static id UYTOfflineVideoEndpoint(id command) {
    Class endpointClass = %c(YTIOfflineVideoEndpoint);
    if (!endpointClass || !command) return nil;
    if ([command isKindOfClass:endpointClass]) return command;
    @try {
        if (![command respondsToSelector:@selector(extensionsCurrentlySet)]) return nil;
        for (GPBExtensionDescriptor *extension in [(GPBMessage *)command extensionsCurrentlySet]) {
            id value = [(GPBMessage *)command getExtension:extension];
            if ([value isKindOfClass:endpointClass]) return value;
        }
    } @catch (NSException *e) {}
    return nil;
}

// The player's menus set videoId. Feed menus set video_entity_key instead and
// keep the ID in onAddCommand (getDownloadActionCommand.videoId).
static NSString *UYTOfflineEndpointVideoID(id endpoint) {
    @try {
        id videoID = [endpoint respondsToSelector:@selector(videoId)]
            ? ((id (*)(id, SEL))objc_msgSend)(endpoint, @selector(videoId)) : nil;
        if ([videoID isKindOfClass:[NSString class]] && [videoID length]) return videoID;
        id onAdd = [endpoint respondsToSelector:@selector(onAddCommand)]
            ? ((id (*)(id, SEL))objc_msgSend)(endpoint, @selector(onAddCommand)) : nil;
        if (![onAdd respondsToSelector:@selector(extensionsCurrentlySet)]) return nil;
        for (GPBExtensionDescriptor *extension in [(GPBMessage *)onAdd extensionsCurrentlySet]) {
            id value = [(GPBMessage *)onAdd getExtension:extension];
            if (![value respondsToSelector:@selector(videoId)]) continue;
            videoID = ((id (*)(id, SEL))objc_msgSend)(value, @selector(videoId));
            if ([videoID isKindOfClass:[NSString class]] && [videoID length]) return videoID;
        }
    } @catch (NSException *e) {}
    return nil;
}

// The overlay's view controller (YTMainAppVideoPlayerOverlayViewController,
// -videoID) or the player above it (YTPlayerViewController, -currentVideoID).
static NSString *UYTPlayingVideoID(YTMainAppControlsOverlayView *overlay) {
    @try {
        id controller = [overlay respondsToSelector:@selector(eventsDelegate)]
            ? ((id (*)(id, SEL))objc_msgSend)(overlay, @selector(eventsDelegate)) : nil;
        NSMutableArray *candidates = [NSMutableArray array];
        if (controller) [candidates addObject:controller];
        for (UIResponder *responder = overlay.nextResponder; responder; responder = responder.nextResponder) {
            if ([responder isKindOfClass:[UIViewController class]]) [candidates addObject:responder];
        }
        for (id candidate in candidates) {
            for (NSString *name in @[@"videoID", @"currentVideoID"]) {
                SEL selector = NSSelectorFromString(name);
                if (![candidate respondsToSelector:selector]) continue;
                id videoID = ((id (*)(id, SEL))objc_msgSend)(candidate, selector);
                if ([videoID isKindOfClass:[NSString class]] && [videoID length]) return videoID;
            }
        }
    } @catch (NSException *e) {}
    return nil;
}

static BOOL UYTRerouteOfflineVideoCommand(id command, id fromView, id sender) {
    if (!IS_ENABLED(kReplaceYTDownloadWithuYou)) return NO;

    // Never reroute from comment/profile UI; only reroute player-control actions (#1069).
    if (UYTObjectIsInCommentThread(fromView) || UYTObjectIsInCommentThread(sender)) return NO;
    if ((fromView || sender) && !UYTIsPlayerControlsSource(fromView) && !UYTIsPlayerControlsSource(sender)) return NO;

    id endpoint = UYTOfflineVideoEndpoint(command);
    if (!endpoint) return NO;

    // OfflineVideoActionType: Unknown 0, Add 1, DownloadImmediately 6 and
    // InferAutomatically 11 start a download. Pause, resume, retry, renew and
    // remove still go to YouTube for videos it has already downloaded.
    int action = [endpoint respondsToSelector:@selector(action)]
        ? ((int (*)(id, SEL))objc_msgSend)(endpoint, @selector(action)) : 0;
    if (action != 0 && action != 1 && action != 6 && action != 11) return NO;

    // uYou's menu downloads the video in the player. Leave Download on any
    // other video (e.g. from a feed item's menu) to YouTube.
    YTMainAppControlsOverlayView *overlay = UYTCurrentControlsOverlay();
    NSString *playingID = overlay.window ? UYTPlayingVideoID(overlay) : nil;
    NSString *videoID = UYTOfflineEndpointVideoID(endpoint);
    if (!playingID || !videoID || ![videoID isEqualToString:playingID]) {
        UYTDebugInfo(@"[uYouEnhanced] offline endpoint for %@ (playing %@): YouTube handles it", videoID, playingID);
        return NO;
    }
    if (!UYTPresentuYouDownloadMenu()) return NO;
    UYTDebugInfo(@"[uYouEnhanced] offline endpoint for %@ -> uYou download menu", videoID);
    return YES;
}

%hook YTOfflineVideoEndpointCommandHandlerImpl
- (void)executeWithCommand:(id)command entry:(id)entry fromView:(id)fromView sender:(id)sender {
    if (UYTRerouteOfflineVideoCommand(command, fromView, sender)) return;
    %orig;
}
- (void)executeWithCommand:(id)command entry:(id)entry fromView:(id)fromView sender:(id)sender completionBlock:(id)completionBlock {
    if (UYTRerouteOfflineVideoCommand(command, fromView, sender)) return;
    %orig;
}
%end

// 21.x routes the player's Download button through ELM commands instead of
// YTOfflineButtonPressedResponderEvent. Intercept both the action sheet command
// and the generic touch-command handler so the Premium upsell never opens.
%hook ELMPBUpdateActionSheetCommand
- (void)executeWithCommandContext:(ELMCommandContext *)context handler:(id)handler {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou)
        && !UYTEventIsInCommentThread(context)
        && !UYTEventIsInCommentThread(handler)) {
        NSString *desc = [self description] ?: @"";
        if (UYTStringLooksLikeDownloadSheet(desc) && UYTPresentuYouDownloadMenu()) {
            UYTDebugInfo(@"[uYouEnhanced] intercepted update-download sheet -> uYou download menu");
            return;
        }
    }
    %orig;
}
%end

%hook ELMTouchCommandPropertiesHandler
- (void)handleTap {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou)
        && !UYTEventIsInCommentThread(self)) {
        NSString *desc = [self description] ?: @"";
        if (UYTStringLooksLikeDownloadSheet(desc) && UYTPresentuYouDownloadMenu()) {
            UYTDebugInfo(@"[uYouEnhanced] intercepted download tap -> uYou download menu");
            return;
        }
    }
    %orig;
}
%end

// Suppress the Premium/upgrade dialog while the download replacement is on.
%hook YTGlobalConfig
- (BOOL)shouldBlockUpgradeDialog {
    if (IS_ENABLED(kReplaceYTDownloadWithuYou)) return YES;
    return %orig;
}
%end

# pragma mark - Other hooks

#pragma mark - Shorts and modern YouTube selector compatibility

// uYou 3.0.6 still asks the Shorts controller and header for these selectors.
// YouTube 21.x moved/renamed them, so the requests fall through to
// -doesNotRecognizeSelector:. Restore them and route the button to uYou's own
// download entry point instead of showing a dead button or a popup.

// Resolve the reel/shorts controllers through the runtime so the tweak keeps
// working when YouTube renames, splits, or relocates these classes.
static BOOL UYTIsReelController(id object) {
    if (!object) return NO;
    static const char *names[] = {
        "YTReelPlayerViewController",
        "YTShortsPlayerViewController",
        "YTReelPlayerViewControllerSub",
        "YTReelContainerViewController", // 21.49
    };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        Class cls = objc_getClass(names[i]);
        if (cls && [object isKindOfClass:cls]) return YES;
    }
    return NO;
}

static id UYTReelControllerForView(UIView *view) {
    @try {
        for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
            if (UYTIsReelController(responder)) {
                return responder;
            }
            // 21.49: the header isn't inside the player anymore, but they share a parent
            // that knows which Short is on screen.
            SEL current = NSSelectorFromString(@"currentItemController");
            if ([responder respondsToSelector:current]) {
                id controller = ((id (*)(id, SEL))objc_msgSend)(responder, current);
                if (UYTIsReelController(controller)) return controller;
            }
        }
    } @catch (NSException *e) {}

    @try {
        for (UIWindow *window in UYTCandidateWindows()) {
            NSMutableArray *queue = [NSMutableArray arrayWithObject:window];
            NSUInteger index = 0;
            while (index < queue.count) {
                id node = queue[index++];
                if (UYTIsReelController(node)) {
                    return node;
                }
                if ([node isKindOfClass:[UIViewController class]]) {
                    UIViewController *vc = (UIViewController *)node;
                    [queue addObjectsFromArray:vc.childViewControllers];
                    if (vc.view) [queue addObject:vc.view];
                } else if ([node isKindOfClass:[UIView class]]) {
                    [queue addObjectsFromArray:((UIView *)node).subviews];
                }
            }
        }
    } @catch (NSException *e) {}
    return nil;
}

static NSString *UYTReelString(id value) {
    if ([value isKindOfClass:[NSString class]] && [value length]) return value;
    return nil;
}

static NSString *UYTReelVideoID(id reel) {
    if (!reel) return nil;
    @try {
        if ([reel respondsToSelector:@selector(videoId)]) {
            NSString *videoID = UYTReelString([reel videoId]);
            if (videoID) return videoID;
        }
        if ([reel respondsToSelector:@selector(currentVideoID)]) {
            NSString *videoID = UYTReelString([reel currentVideoID]);
            if (videoID) return videoID;
        }
        if ([reel respondsToSelector:@selector(currentVideo)]) {
            id single = [reel currentVideo];
            if ([single respondsToSelector:@selector(singleVideo)]) {
                id video = [single singleVideo];
                if ([video respondsToSelector:@selector(videoId)]) {
                    NSString *videoID = UYTReelString([video videoId]);
                    if (videoID) return videoID;
                }
            }
            if ([single respondsToSelector:@selector(videoData)]) {
                id video = [single videoData];
                if ([video respondsToSelector:@selector(videoId)]) {
                    NSString *videoID = UYTReelString([video videoId]);
                    if (videoID) return videoID;
                }
            }
        }
        if ([reel respondsToSelector:@selector(player)]) {
            id player = ((id (*)(id, SEL))objc_msgSend)(reel, @selector(player));
            if ([player respondsToSelector:@selector(currentVideoID)]) {
                NSString *videoID = UYTReelString([player currentVideoID]);
                if (videoID) return videoID;
            }
        }
    } @catch (NSException *e) {}
    return nil;
}
// The Shorts quality sheet mirrors uYou 3.0.4's action sheet: the title is
// "uYouEnhanced\n<video title>" so the recreated download button identifies the
// uYouEnhanced build, every adaptive video format is one row titled
// "<qualityLabel> (<container>)" and the last row is "Audio Only (<container>)".
// The selected row is turned back into a RequestItem and handed to uYou's own
// downloader, with the resolved URLs seeded into UYTDownloadPipeline so its
// DownloadItem hook swaps any expiring URLs for working ones.

static const void *UYTShortsHeaderButtonKey = &UYTShortsHeaderButtonKey;

@interface YTReelHeaderView (UYTShortsDownload)
- (id)uYouButton;
@end

@interface YTActionSheetController (UYTShortsDownload)
- (void)addAction:(YTActionSheetAction *)action;
- (YTActionSheetDialogViewController *)dialogViewController;
- (void)setSourceView:(UIView *)sourceView;
@end

@interface GOODialogView (UYTShortsDownload)
- (UIImageView *)imageView;
@end

@interface YTActionSheetAction (UYTShortsDownload)
@property (nonatomic, copy) NSString *accessibilityIdentifier;
@end

@interface YTQTMButton (UYTShortsDownload)
+ (instancetype)closeButtonWithTemplateImage;
@end

static id UYTSafeValueForKey(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try {
        if ([object respondsToSelector:NSSelectorFromString(key)]) {
            return [object valueForKey:key];
        }
    } @catch (NSException *e) {}
    return nil;
}

// YTReelPlayerViewController.currentVideo is a YTSingleVideoController, its
// singleVideo/videoData is a YTSingleVideo and only YTSingleVideo.video is the
// MLVideo that owns videoDetails. The player's activeVideo.playerItem.video
// path mirrors what old uYou used for Shorts and is populated earliest.
static id UYTShortsVideoDetails(id reel) {
    if (!reel) return nil;

    id player = UYTSafeValueForKey(reel, @"player");
    id playerItem = UYTSafeValueForKey(UYTSafeValueForKey(player, @"activeVideo"), @"playerItem");
    id details = UYTSafeValueForKey(UYTSafeValueForKey(playerItem, @"video"), @"videoDetails")
              ?: UYTSafeValueForKey(playerItem, @"videoDetails");
    if (details) return details;

    NSMutableArray *controllers = [NSMutableArray array];
    id current = UYTSafeValueForKey(reel, @"currentVideo");
    if (current) [controllers addObject:current];
    id active = UYTSafeValueForKey(player, @"activeVideo");
    if (active && active != current) [controllers addObject:active];

    for (id controller in controllers) {
        id single = UYTSafeValueForKey(controller, @"singleVideo")
                 ?: UYTSafeValueForKey(controller, @"videoData");
        details = UYTSafeValueForKey(UYTSafeValueForKey(single, @"video"), @"videoDetails");
        if (details) return details;

        id playback = UYTSafeValueForKey(single, @"playbackData");
        details = UYTSafeValueForKey(UYTSafeValueForKey(playback, @"video"), @"videoDetails");
        if (details) return details;
        id response = UYTSafeValueForKey(playback, @"playerResponse");
        details = UYTSafeValueForKey(UYTSafeValueForKey(response, @"playerData"), @"videoDetails");
        if (details) return details;
        details = UYTSafeValueForKey(response, @"videoDetails");
        if (details) return details;
    }

    id response = UYTSafeValueForKey(player, @"playerResponse");
    details = UYTSafeValueForKey(UYTSafeValueForKey(response, @"playerData"), @"videoDetails")
           ?: UYTSafeValueForKey(response, @"videoDetails");
    if (details) return details;
    details = UYTSafeValueForKey(UYTSafeValueForKey(reel, @"model"), @"playerResponseOverride");
    details = UYTSafeValueForKey(details, @"playerData") ?: details;
    return UYTSafeValueForKey(details, @"videoDetails");
}

// Video details sometimes expose a formatted-string object instead of a plain
// NSString, so unwrap the common text accessors before handing values to uYou.
static NSString *UYTShortsStringValue(id object, NSString *key) {
    id value = UYTSafeValueForKey(object, key);
    if ([value isKindOfClass:[NSString class]] && [value length]) return value;
    for (NSString *textKey in @[@"simpleText", @"toString", @"text", @"string"]) {
        id text = UYTSafeValueForKey(value, textKey);
        if ([text isKindOfClass:[NSString class]] && [text length]) return text;
    }
    return nil;
}

static NSString *UYTShortsVideoExtension(UYTStreamFormat *format) {
    NSString *mime = [format.mimeType lowercaseString] ?: @"";
    return [mime containsString:@"webm"] ? @"webm" : @"mp4";
}

static NSString *UYTShortsAudioExtension(UYTStreamFormat *format) {
    NSString *mime = [format.mimeType lowercaseString] ?: @"";
    return [mime containsString:@"webm"] ? @"webm" : @"m4a";
}

// uYou labelled the audio row by container ("mp4"/"webm"); keep that wording
// while the downloader stores the MP4-class stream as .m4a.
static NSString *UYTShortsAudioDisplayExtension(UYTStreamFormat *format) {
    NSString *mime = [format.mimeType lowercaseString] ?: @"";
    return [mime containsString:@"webm"] ? @"webm" : @"mp4";
}

// 2160p60 > 2160p > 1440p60 > 1440p > 1080p60 > 1080p > ... > 144p.
static NSInteger UYTShortsQualityRank(NSString *label) {
    if (!label.length) return 0;
    NSInteger height = 0;
    [[NSScanner scannerWithString:label] scanInteger:&height];
    NSInteger rank = height * 100;
    NSRange p = [label rangeOfString:@"p" options:NSCaseInsensitiveSearch];
    if (p.location != NSNotFound && p.location + 1 < label.length) {
        NSInteger fps = 0;
        NSString *tail = [label substringFromIndex:p.location + 1];
        [[NSScanner scannerWithString:tail] scanInteger:&fps];
        if (fps >= 50) rank += 1;
    }
    return rank;
}

// uYou only auto-downloads when a default quality is set; "alwaysAsk" keeps
// opening the quality sheet. Same key the rest of uYou reads.
static NSString *UYTShortsPreferredQuality(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"downloadQuality"];
    return [value isKindOfClass:[NSString class]] && [value length] ? value : @"alwaysAsk";
}

// Exact label first, otherwise the highest available quality that does not
// exceed the requested one (2160p60 requested on a 1440p-only Short).
static NSDictionary *UYTShortsAutoChoice(NSArray<NSDictionary *> *choices,
                                         NSString *preferredQuality) {
    if (!choices.count || !preferredQuality.length) return nil;
    for (NSDictionary *choice in choices) {
        if ([choice[@"label"] caseInsensitiveCompare:preferredQuality] == NSOrderedSame) {
            return choice;
        }
    }

    NSInteger wanted = UYTShortsQualityRank(preferredQuality);
    if (!wanted) return nil;
    NSDictionary *best = nil;
    NSInteger bestRank = -1;
    for (NSDictionary *choice in choices) {
        NSInteger rank = [choice[@"rank"] integerValue];
        if (rank <= wanted && rank > bestRank) {
            best = choice;
            bestRank = rank;
        }
    }
    return best;
}

// uYou's menu listed every selectable video format. Keep that behaviour while
// collapsing exact duplicates (same label and container) to the best bitrate.
static NSArray<NSDictionary *> *UYTShortsVideoChoices(NSArray<UYTStreamFormat *> *formats) {
    // Only split video/audio when both adaptive halves exist. Some Shorts only
    // expose muxed streams, and picking an adaptive video then would leave the
    // audio leg without a URL.
    BOOL hasAdaptiveVideo = NO;
    BOOL hasAdaptiveAudio = NO;
    for (UYTStreamFormat *format in formats) {
        if (format.hasVideo && !format.hasAudio) hasAdaptiveVideo = YES;
        if (format.hasAudio && !format.hasVideo) hasAdaptiveAudio = YES;
    }
    BOOL useAdaptive = hasAdaptiveVideo && hasAdaptiveAudio;

    NSMutableDictionary<NSString *, NSDictionary *> *byKey = [NSMutableDictionary dictionary];
    for (UYTStreamFormat *format in formats) {
        if (!format.hasVideo || !format.url.length) continue;
        if (useAdaptive && format.hasAudio) continue;
        if (!useAdaptive && !format.hasAudio) continue;

        NSString *label = format.qualityLabel.length ? format.qualityLabel : @"Video";
        NSString *ext = UYTShortsVideoExtension(format);
        NSString *key = [NSString stringWithFormat:@"%@|%@", label, ext];
        NSDictionary *existing = byKey[key];
        long long bitrate = format.bitrate;
        if (!existing || bitrate > [existing[@"bitrate"] longLongValue]) {
            byKey[key] = @{ @"format": format,
                            @"label": label,
                            @"ext": ext,
                            @"bitrate": @(bitrate),
                            @"rank": @(UYTShortsQualityRank(label)) };
        }
    }

    return [byKey.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger rankA = [a[@"rank"] integerValue];
        NSInteger rankB = [b[@"rank"] integerValue];
        if (rankA != rankB) return rankA > rankB ? NSOrderedAscending : NSOrderedDescending;
        long long bitrateA = [a[@"bitrate"] longLongValue];
        long long bitrateB = [b[@"bitrate"] longLongValue];
        if (bitrateA != bitrateB) return bitrateA > bitrateB ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"ext"] compare:b[@"ext"]];
    }];
}

static UIViewController *UYTShortsTopViewController(void) {
    // uYou already knows how to walk the modern tab/overlay hierarchy.
    @try {
        id manager = [%c(DownloadsManager) sharedInstance];
        if ([manager respondsToSelector:@selector(topViewController)]) {
            id top = [manager topViewController];
            if ([top isKindOfClass:[UIViewController class]]) return top;
        }
    } @catch (NSException *e) {}

    for (UIWindow *window in UYTCandidateWindows()) {
        UIViewController *controller = window.rootViewController;
        while (controller.presentedViewController) controller = controller.presentedViewController;
        if (controller) return controller;
    }
    return nil;
}

static void UYTShortsShowErrorHUD(NSString *message) {
    @try {
        DownloadsManager *manager = [%c(DownloadsManager) sharedInstance];
        if ([manager respondsToSelector:@selector(errorHUDWithMeessage:inView:delay:)]) {
            [manager errorHUDWithMeessage:message inView:nil delay:2.0];
        }
    } @catch (NSException *e) {}
}

static void UYTShortsStartDownload(NSString *videoID,
                                   NSString *title,
                                   NSString *channel,
                                   NSString *channelURL,
                                   UIView *sourceView,
                                   UYTStreamFormat *audio,
                                   UYTStreamFormat *video,
                                   BOOL audioOnly) {
    @try {
        if (audioOnly ? !audio.url.length : !video.url.length) {
            UYTDebugErr(@"[uYouEnhanced] Shorts download %@ has no URL for selected format", videoID);
            UYTShortsShowErrorHUD(@"Error!\nNo links found");
            return;
        }
        RequestItem *request = [[%c(RequestItem) alloc] init];
        request.videoID = videoID;
        request.sourceView = sourceView;
        request.title = title.length ? title : videoID;
        request.channel = channel;
        request.channelURL = channelURL;
        request.type = audioOnly ? 0 : 2;
        request.downloadQuality = UYTShortsPreferredQuality();

        if (audioOnly) {
            request.audioURL = audio.url;
            request.audioFormat = UYTShortsAudioExtension(audio);
        } else {
            BOOL muxed = video && video.hasAudio;
            request.audioURL = audio.url.length ? audio.url : (muxed ? video.url : nil);
            request.audioFormat = audio ? UYTShortsAudioExtension(audio)
                                        : (muxed ? UYTShortsVideoExtension(video) : nil);
        }

        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        if (audioOnly) {
            info[@"qualityLabel"] = @"Audio Only";
            info[@"quality"] = @"audio";
            // Shorts identity for the queue; RequestItem.type stays 0 so uYou
            // creates only the audio leg and writes a .m4a file.
            info[@"type"] = @2;
            UYTMarkAudioOnly(videoID, YES);
            UYTStoreResolvedURLs(videoID, nil, audio.url, nil);
        } else {
            NSString *label = video.qualityLabel.length ? video.qualityLabel : @"Video";
            info[@"qualityLabel"] = label;
            info[@"quality"] = [label stringByReplacingOccurrencesOfString:@" " withString:@""];
            info[@"type"] = @2;
            info[@"videoURL"] = video.url;
            info[@"videoFormat"] = UYTShortsVideoExtension(video);
            UYTMarkAudioOnly(videoID, NO);
            if (video.hasAudio) {
                UYTStoreResolvedURLs(videoID, video.url, request.audioURL, nil);
            } else {
                UYTStoreResolvedURLs(videoID, nil, request.audioURL, video.url);
            }
        }

        UYTDebugInfo(@"[uYouEnhanced] Shorts download %@ audioOnly=%d quality=%@",
                     videoID, audioOnly, info[@"qualityLabel"]);
        DownloadsManager *manager = [%c(DownloadsManager) sharedInstance];
        if (!manager) {
            UYTShortsShowErrorHUD(@"No links found");
            return;
        }
        if ([manager respondsToSelector:@selector(downloadingHUDWithMeessage:inView:)]) {
            NSString *hud = [NSString stringWithFormat:@"Quality: (%@)\nDownload started",
                             info[@"qualityLabel"]];
            [manager downloadingHUDWithMeessage:hud inView:nil];
        }
        [manager startDownloadWithRequestItem:request info:info];
    } @catch (NSException *e) {
        UYTDebugErr(@"[uYouEnhanced] Shorts download start failed: %@", e);
    }
}

static void UYTShortsPresentQualitySheet(NSString *videoID,
                                         NSString *title,
                                         NSString *channel,
                                         NSString *channelURL,
                                         UIView *sourceView,
                                         NSArray<UYTStreamFormat *> *formats) {
    UYTStreamFormat *audio = [UYTDownloadPipeline bestAudioFormat:formats];
    NSArray<NSDictionary *> *videoChoices = UYTShortsVideoChoices(formats);
    if (!videoChoices.count && !audio) {
        UYTShortsShowErrorHUD(@"Error!\nNo links found");
        return;
    }

    void (^startVideo)(NSDictionary *) = ^(NSDictionary *choice) {
        UYTShortsStartDownload(videoID, title, channel, channelURL, sourceView,
                               audio, choice[@"format"], NO);
    };
    void (^startAudio)(void) = ^{
        UYTShortsStartDownload(videoID, title, channel, channelURL, sourceView,
                               audio, nil, YES);
    };

    NSString *sheetTitle = [NSString stringWithFormat:@"uYouEnhanced\n%@",
                            title.length ? title : videoID];

    Class sheetClass = NSClassFromString(@"YTActionSheetController");
    if (sheetClass) {
        @try {
            YTActionSheetController *sheet = [sheetClass actionSheetController];
            if (sheet) {
                YTActionSheetDialogViewController *dialog = [sheet dialogViewController];
                GOODialogView *sheetView = [dialog actionSheetView];
                if (sheetView) {
                    if ([sheetView respondsToSelector:@selector(titleLabel)]) {
                        UILabel *titleLabel = [sheetView titleLabel];
                        titleLabel.text = sheetTitle;
                        titleLabel.textAlignment = NSTextAlignmentCenter;
                    }
                    if ([sheetView respondsToSelector:@selector(imageView)]) {
                        UIImageView *imageView = [sheetView imageView];
                        UIImage *icon = [UIImage imageNamed:@"UI/uye_settings_24pt.png"
                                                   inBundle:uYouEnhancedBundle()
                              compatibleWithTraitCollection:nil];
                        if (icon) {
                            CGSize size = CGSizeMake(30.0, 30.0);
                            UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
                            [icon drawInRect:CGRectMake(0.0, 0.0, size.width, size.height)];
                            UIImage *resized = UIGraphicsGetImageFromCurrentImageContext();
                            UIGraphicsEndImageContext();
                            imageView.image = [resized imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
                        } else {
                            imageView.image = UYUUYouGlyphIcon(CGSizeMake(30.0, 30.0),
                                                               [UIColor labelColor], NO);
                        }
                        imageView.tintColor = [UIColor labelColor];
                    }
                }

                UIImage *videoIcon = [UIImage systemImageNamed:@"video.fill"];
                UIImage *audioIcon = [UIImage systemImageNamed:@"speaker.wave.3.fill"];
                for (NSDictionary *choice in videoChoices) {
                    NSString *actionTitle = [NSString stringWithFormat:@"%@ (%@)",
                                             choice[@"label"], choice[@"ext"]];
                    YTActionSheetAction *action = [%c(YTActionSheetAction) actionWithTitle:actionTitle
                                                                             iconImage:videoIcon
                                                                                 style:0
                                                                               handler:^(YTActionSheetAction *selected) {
                        startVideo(choice);
                    }];
                    action.accessibilityIdentifier = @"uYou";
                    [sheet addAction:action];
                }
                if (audio) {
                    NSString *actionTitle = [NSString stringWithFormat:@"Audio Only (%@)",
                                             UYTShortsAudioDisplayExtension(audio)];
                    YTActionSheetAction *action = [%c(YTActionSheetAction) actionWithTitle:actionTitle
                                                                             iconImage:audioIcon
                                                                                 style:0
                                                                               handler:^(YTActionSheetAction *selected) {
                        startAudio();
                    }];
                    action.accessibilityIdentifier = @"uYou";
                    [sheet addAction:action];
                }
                [sheet addCancelActionIfNeeded];
                if (sourceView) [sheet setSourceView:sourceView];

                UIViewController *presenter = UYTShortsTopViewController();
                if (presenter) {
                    [sheet presentFromViewController:presenter animated:YES completion:nil];
                    return;
                }
            }
        } @catch (NSException *e) {
            UYTDebugWarn(@"[uYouEnhanced] Shorts quality sheet failed, using UIAlertController: %@", e);
        }
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:sheetTitle
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *choice in videoChoices) {
        NSString *actionTitle = [NSString stringWithFormat:@"%@ (%@)", choice[@"label"], choice[@"ext"]];
        [alert addAction:[UIAlertAction actionWithTitle:actionTitle
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) { startVideo(choice); }]];
    }
    if (audio) {
        NSString *actionTitle = [NSString stringWithFormat:@"Audio Only (%@)", UYTShortsAudioDisplayExtension(audio)];
        [alert addAction:[UIAlertAction actionWithTitle:actionTitle
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) { startAudio(); }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *presenter = UYTShortsTopViewController();
    if (alert.popoverPresentationController) {
        UIView *anchor = sourceView ?: presenter.view;
        alert.popoverPresentationController.sourceView = anchor;
        alert.popoverPresentationController.sourceRect = anchor
            ? CGRectMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds), 1, 1)
            : CGRectMake(0, 0, 1, 1);
    }
    if (presenter) [presenter presentViewController:alert animated:YES completion:nil];
}

static BOOL UYTShortsControlHasUYouAction(UIControl *control) {
    static NSArray<NSString *> *legacyActions;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        legacyActions = @[@"uYou", @"uYouDownloadButtonTapped:"];
    });
    for (id target in control.allTargets) {
        NSArray<NSString *> *actions = [control actionsForTarget:target
                                                 forControlEvent:UIControlEventTouchUpInside];
        for (NSString *action in actions) {
            if ([legacyActions containsObject:action]) return YES;
        }
    }
    return NO;
}

static UIButton *UYTShortsCreateDownloadButton(id target) {
    UIImage *icon = UYUUYouGlyphIcon(CGSizeMake(20.0, 20.0), [UIColor whiteColor], NO);
    if (!icon) icon = [UIImage systemImageNamed:@"arrow.down.to.line"];

    UIButton *button = nil;
    Class buttonClass = NSClassFromString(@"YTQTMButton");
    if (buttonClass) {
        if ([buttonClass respondsToSelector:@selector(closeButtonWithTemplateImage)]) {
            button = [buttonClass closeButtonWithTemplateImage];
        } else if ([buttonClass respondsToSelector:@selector(buttonWithImage:accessibilityLabel:accessibilityIdentifier:)]) {
            button = [buttonClass buttonWithImage:icon
                                 accessibilityLabel:@"Download"
                             accessibilityIdentifier:@"uyou.enhanced.shorts.download"];
        } else if ([buttonClass respondsToSelector:@selector(button)]) {
            button = [buttonClass button];
        }
    }
    if (!button) button = [UIButton buttonWithType:UIButtonTypeSystem];

    if (icon) [button setImage:icon forState:UIControlStateNormal];
    button.tintColor = [UIColor whiteColor];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.accessibilityIdentifier = @"uyou.enhanced.shorts.download";
    button.accessibilityLabel = @"Download";
    // YTQTMButton's close factory can carry its own handler; this button only
    // opens the download sheet.
    [button removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [button addTarget:target
               action:@selector(uYouEnhancedDownloadTapped:)
     forControlEvents:UIControlEventTouchUpInside];
    return button;
}

// Keeps exactly one visible uYou download button in the reel header. Any
// leftover button created by uYou's own hook is hidden in place (removing it
// would only make uYou insert it again on the next layout pass).
static BOOL UYTShortsButtonHidden(void) {
    if (IS_ENABLED(kHideShortsDownloadButton)) return YES;
    // Respect uYou's own Shorts-button preference too, so upgrading users who
    // previously hid it do not suddenly see a second button.
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"hideUYouButtonShorts"];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static void UYTShortsSyncHeaderButton(YTReelHeaderView *header) {
    UIStackView *stack = nil;
    @try {
        id value = [header valueForKey:@"_rightStackView"];
        if ([value isKindOfClass:[UIView class]] &&
            [value respondsToSelector:@selector(insertArrangedSubview:atIndex:)]) {
            stack = (UIStackView *)value;
        }
    } @catch (NSException *e) {}

    BOOL hidden = UYTShortsButtonHidden();
    UIButton *button = objc_getAssociatedObject(header, UYTShortsHeaderButtonKey);
    if (!button) {
        button = UYTShortsCreateDownloadButton(header);
        objc_setAssociatedObject(header, UYTShortsHeaderButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button) {
        // uYou's layout swaps the action of whatever uYouButton returns for its
        // own. Clear that and put ours back, so tapping reaches the new download.
        [button removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
        [button addTarget:header
                   action:@selector(uYouEnhancedDownloadTapped:)
         forControlEvents:UIControlEventTouchUpInside];
        button.hidden = hidden;
        button.userInteractionEnabled = !hidden;
    }
    if (stack && button && !hidden && button.superview != stack) {
        [stack insertArrangedSubview:button atIndex:0];
    }

    NSMutableArray<UIView *> *queue = [header.subviews mutableCopy] ?: [NSMutableArray array];
    while (queue.count) {
        UIView *subview = queue.firstObject;
        [queue removeObjectAtIndex:0];
        [queue addObjectsFromArray:subview.subviews];
        if (subview == button) continue;
        if (![subview isKindOfClass:[UIControl class]]) continue;
        if (UYTShortsControlHasUYouAction((UIControl *)subview)) {
            subview.hidden = YES;
            subview.userInteractionEnabled = NO;
            subview.accessibilityElementsHidden = YES;
        }
    }
}

static NSString *UYTYouTubeAppVersion(void) {
    id dict = [[NSBundle mainBundle] infoDictionary];
    id version = [dict objectForKey:@"CFBundleShortVersionString"];
    if ([version isKindOfClass:[NSString class]] && [version length]) return version;
    return nil;
}

// Required YouTube version for the new Shorts download button.
// Older YouTube versions (≤ 21.14.4) use the original uYou Shorts behavior;
 // 21.15.4+ gets the modern remade button and quality popup.
#define kYouTubeRequiredVersionForShorts @"21.15.4"

static BOOL UYTShortsVersionCheck(void) {
    NSString *cur = UYTYouTubeAppVersion();
    if (!cur) return NO; // Can't determine version; default to old behavior
    return [cur compare:kYouTubeRequiredVersionForShorts options:NSNumericSearch] != NSOrderedAscending;
}

static void UYTLaunchShortsDownload(UIView *sourceView) {
    @try {
        if (!UYTShortsVersionCheck()) {
            UYTDebugInfo(@"[uYouEnhanced] Shorts: YouTube version < 21.15.4, using original uYou behavior");
            return;
        }
        id reel = UYTReelControllerForView(sourceView);
        NSString *videoID = UYTReelVideoID(reel);
        if (!videoID.length) {
            UYTDebugWarn(@"[uYouEnhanced] Shorts download: no active video ID");
            UYTShortsShowErrorHUD(@"Error!\nNo links found");
            return;
        }

        id details = UYTShortsVideoDetails(reel);
        NSString *title = UYTShortsStringValue(details, @"title")
                       ?: UYTShortsStringValue(reel, @"title")
                       ?: videoID;
        NSString *channel = UYTShortsStringValue(details, @"author");
        NSString *channelID = UYTShortsStringValue(details, @"channelId");
        if (!channelID.length) {
            // YTPlayerViewController carries channelID on the modern layout even
            // when the reel's videoDetails are still being filled in.
            id player = UYTSafeValueForKey(reel, @"player");
            id value = UYTSafeValueForKey(player, @"channelID");
            if ([value isKindOfClass:[NSString class]] && [value length]) channelID = value;
        }
        NSString *channelURL = channelID.length
            ? [NSString stringWithFormat:@"https://www.youtube.com/channel/%@", channelID]
            : nil;

        __weak UIView *weakSourceView = sourceView;
        [UYTDownloadPipeline fetchFormatsForVideoID:videoID
                                         isShorts:YES
                                         progress:nil
                                       completion:^(NSArray<UYTStreamFormat *> * _Nullable formats,
                                                    NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!formats.count) {
                    UYTDebugErr(@"[uYouEnhanced] Shorts download: no formats for %@ (%@)",
                                videoID, error.localizedDescription ?: @"none");
                    UYTShortsShowErrorHUD(@"Error!\nNo links found");
                    return;
                }
                UYTDebugInfo(@"[uYouEnhanced] Shorts download resolved %lu formats for %@",
                             (unsigned long)formats.count, videoID);
                UYTStreamFormat *audio = [UYTDownloadPipeline bestAudioFormat:formats];
                NSString *preferred = UYTShortsPreferredQuality();
                if ([preferred caseInsensitiveCompare:@"alwaysAsk"] != NSOrderedSame) {
                    if (audio && [preferred caseInsensitiveCompare:@"Audio Only"] == NSOrderedSame) {
                        UYTShortsStartDownload(videoID, title, channel, channelURL,
                                               weakSourceView, audio, nil, YES);
                        return;
                    }
                    NSDictionary *choice = UYTShortsAutoChoice(UYTShortsVideoChoices(formats),
                                                               preferred);
                    if (choice) {
                        UYTShortsStartDownload(videoID, title, channel, channelURL,
                                               weakSourceView, audio, choice[@"format"], NO);
                        return;
                    }
                }
                UYTShortsPresentQualitySheet(videoID, title, channel, channelURL,
                                             weakSourceView, formats);
            });
        }];
    } @catch (NSException *e) {
        UYTDebugErr(@"[uYouEnhanced] Shorts download failed: %@", e);
    }
}

// uYou asks whichever reel controller is on screen for this selector, so add
// it to all of the classes that can be instantiated instead of only the base.
%hook YTReelPlayerViewController
%new
- (NSString *)activeReelPlaybackVideoID {
    return UYTReelVideoID(self);
}
%end

%hook YTShortsPlayerViewController
%new
- (NSString *)activeReelPlaybackVideoID {
    return UYTReelVideoID(self);
}
%end

%hook YTReelPlayerViewControllerSub
%new
- (NSString *)activeReelPlaybackVideoID {
    return UYTReelVideoID(self);
}
%end

%hook YTReelHeaderView
// uYou's layout inserts whatever this returns at index 0. Returning nil while
// the button is hidden makes uYou call insertArrangedSubview:nil, so always
// hand back a real button and let UYTShortsSyncHeaderButton hide it.
- (id)uYouButton {
    UIButton *button = objc_getAssociatedObject(self, UYTShortsHeaderButtonKey);
    if (!button) {
        button = UYTShortsCreateDownloadButton(self);
        objc_setAssociatedObject(self, UYTShortsHeaderButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    button.hidden = UYTShortsButtonHidden();
    return button;
}
- (void)layoutSubviews {
    %orig;
    UYTShortsSyncHeaderButton(self);
    __weak YTReelHeaderView *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        YTReelHeaderView *strongSelf = weakSelf;
        if (strongSelf) UYTShortsSyncHeaderButton(strongSelf);
    });
}
%new
- (void)uYouEnhancedDownloadTapped:(id)sender {
    UYTLaunchShortsDownload(self);
}
// Kept for compatibility with older uYou builds that still target this action.
%new
- (void)uYouDownloadButtonTapped:(id)sender {
    UYTLaunchShortsDownload(self);
}
%end

#pragma mark - Frosted glass compatibility

// YouTube 21.x replaced -initWithBlurEffectStyle: with UIVisualEffectView-based
// construction. uYou still allocates YTFrostedGlassView through the old
// initializer, so provide a working UIKit-backed implementation.
%hook YTFrostedGlassView
%new
+ (NSInteger)frostedGlassBlurEffectStyle {
    return UIBlurEffectStyleSystemMaterial;
}
%new
- (UIVisualEffectView *)blurEffectView {
    return objc_getAssociatedObject(self, @selector(blurEffectView));
}
%new
- (void)setBlurEffectView:(UIVisualEffectView *)blurEffectView {
    objc_setAssociatedObject(self, @selector(blurEffectView), blurEffectView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%new
- (UIView *)overlayView {
    return objc_getAssociatedObject(self, @selector(overlayView));
}
%new
- (void)setOverlayView:(UIView *)overlayView {
    objc_setAssociatedObject(self, @selector(overlayView), overlayView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%new
- (CGFloat)cornerRadius {
    NSNumber *value = objc_getAssociatedObject(self, @selector(cornerRadius));
    return value.doubleValue;
}
%new
- (void)setCornerRadius:(CGFloat)cornerRadius {
    objc_setAssociatedObject(self, @selector(cornerRadius), @(cornerRadius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.layer.cornerRadius = cornerRadius;
    self.layer.masksToBounds = YES;
}
%new
- (instancetype)initWithBlurEffectStyle:(NSInteger)style {
    return [self initWithBlurEffectStyle:style alpha:1.0];
}
%new
- (instancetype)initWithBlurEffectStyle:(NSInteger)style alpha:(CGFloat)alpha {
    self = [self initWithFrame:CGRectZero];
    if (self) {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc]
            initWithEffect:[UIBlurEffect effectWithStyle:(UIBlurEffectStyle)style]];
        blur.alpha = alpha;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.frame = self.bounds;
        [self addSubview:blur];
        self.blurEffectView = blur;
        self.clipsToBounds = YES;
    }
    return self;
}
%new
- (instancetype)initWithFallbackEffect {
    return [self initWithBlurEffectStyle:UIBlurEffectStyleSystemMaterial];
}
%new
- (void)setOverlayColor:(UIColor *)color {
    UIView *overlay = self.overlayView;
    if (!overlay) {
        overlay = [[UIView alloc] initWithFrame:self.bounds];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.userInteractionEnabled = NO;
        [self addSubview:overlay];
        self.overlayView = overlay;
    }
    overlay.backgroundColor = color;
}
%new
- (void)maybeApplyToView:(UIView *)view {
    if (!view || !self.blurEffectView) return;
    self.frame = view.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (self.superview != view) [view insertSubview:self atIndex:0];
}
%end


// Activate FLEX
static NSString * const kUYTBootPendingKey = @"uyt_bootPending";
static NSString * const kUYTBootFailCountKey = @"uyt_bootFailCount";
static NSString * const kUYTForceIPhoneLayoutBootPending = @"uyt_forceIPhoneLayout_bootPending";

static void UYTResetTweakPreferencesForSafety(void) {
    @try {
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        NSArray *keys = UYTAllSettingKeys();
        for (NSString *key in keys) {
            @try { [defs removeObjectForKey:key]; } @catch (__unused NSException *e) {}
        }
        // Also clear common runtime flags that can trap startup.
        NSArray<NSString *> *extra = @[
            kUYTForceIPhoneLayoutBootPending,
            @"uyt_lastLaunchCrashed",
        ];
        for (NSString *key in extra) {
            @try { [defs removeObjectForKey:key]; } @catch (__unused NSException *e) {}
        }
        [defs removeObjectForKey:kUYTBootPendingKey];
        [defs removeObjectForKey:kUYTBootFailCountKey];
        [defs synchronize];
        UYTDebugWarn(@"[UYE] Boot safety net reset tweak preferences (account/session not touched).");
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] Boot safety net reset failed: %@", e);
    }
}

static void UYTBootGuardMarkLaunchStarted(void) {
    @try {
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        BOOL pending = [defs boolForKey:kUYTBootPendingKey];
        NSInteger fails = [defs integerForKey:kUYTBootFailCountKey];
        if (pending) {
            fails += 1;
            [defs setInteger:fails forKey:kUYTBootFailCountKey];
            UYTDebugWarn(@"[UYE] Previous launch did not complete cleanly (count=%ld).", (long)fails);
        } else {
            // Fresh clean state.
            if (fails > 0) [defs setInteger:0 forKey:kUYTBootFailCountKey];
        }
        [defs setBool:YES forKey:kUYTBootPendingKey];
        [defs synchronize];

        // Two consecutive incomplete launches => reset tweak prefs only (no account sign-out).
        if (fails >= 2) {
            UYTResetTweakPreferencesForSafety();
        }
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] Boot guard start failed: %@", e);
    }
}

static void UYTBootGuardMarkLaunchCompleted(void) {
    @try {
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        [defs setBool:NO forKey:kUYTBootPendingKey];
        [defs setInteger:0 forKey:kUYTBootFailCountKey];
        [defs synchronize];
    } @catch (__unused NSException *e) {}
}

%hook YTAppDelegate
- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions {
    UYTBootGuardMarkLaunchStarted();
    BOOL didFinishLaunching = %orig;

    if (IS_ENABLED(kFlex)) {
        // There's no window scene yet, FLEX would stay invisible if it started now.
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            [[%c(FLEXManager) performSelector:@selector(sharedManager)] performSelector:@selector(showExplorer)];
        }];
    }

    if (IS_ENABLED(kDisableResumeToShorts)) {
    }

    // Mark boot as completed shortly after launch returns; if startup loops/crashes before this,
    // the next launch will trip the safety net and reset tweak prefs (not account data).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UYTBootGuardMarkLaunchCompleted();
    });

    return didFinishLaunching;
}
%end

// YTPlayerOverlayManager + NSFileManager fix - moved to Sources/Core/uYouEnhancedPatches.xm
// Remove App Rating Prompt in YouTube (for Sideloaded - iOS 14+) - @arichornlover
%hook SKStoreReviewController
+ (void)requestReview { }
%end

// Enable Alternate Icons - @arichornlover
%hook UIApplication
- (BOOL)supportsAlternateIcons {
    return YES;
}
- (NSString *)alternateIconName {
    NSString *savedIcon = [[NSUserDefaults standardUserDefaults] stringForKey:@"customAppIcon_name"];
    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:@"appIconCustomization_enabled"];
    if (enabled && savedIcon.length > 0) {
        return savedIcon;
    }
    return %orig;
}
- (void)setAlternateIconName:(NSString *)alternateIconName completionHandler:(void (^)(NSError *_Nullable))completionHandler {
    if (alternateIconName.length > 0) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"appIconCustomization_enabled"];
        [[NSUserDefaults standardUserDefaults] setObject:alternateIconName forKey:@"customAppIcon_name"];
    } else {
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"appIconCustomization_enabled"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"customAppIcon_name"];
    }
    %orig;
}
%end

%end

%group gDisableResumeToShorts
%hook YTAppViewControllerImpl
- (void)setSelectedIndex:(NSUInteger)index {
    if (IS_ENABLED(kDisableResumeToShorts) && index == 1) {
        %orig(
            0
        );
        return;
    }
    %orig(
        index
    );
}
%end
%hook YTTabBarController
- (void)setSelectedIndex:(NSUInteger)index {
    if (IS_ENABLED(kDisableResumeToShorts) && index == 1) {
        %orig(
            0
        );
        return;
    }
    %orig(
        index
    );
}
%end
%end

#pragma mark - [3] Feature Groups

// Ad Blocking - moved to Sources/AdBlocking.xm
// Hide YouTube Logo - @dayanch96
%group gHideYouTubeLogo

%hook YTHeaderLogoController

- (YTHeaderLogoController *)init {
    return nil;
}

%end

%hook YTNavigationBarTitleView

- (void)layoutSubviews {
    %orig;

    if (self.subviews.count > 1 &&
        [self.subviews[1].accessibilityIdentifier isEqualToString:@"id.yoodle.logo"]) {
        self.subviews[1].hidden = YES;
    }
}

%end
%end

// Center YouTube Logo - @arichornlover
%group gCenterYouTubeLogo

%hook YTNavigationBarTitleView

- (void)layoutSubviews {
    %orig;

    @try {
        UIView *superview = self.superview;

        if (!superview || superview.bounds.size.width <= 0) {
            return;
        }

        if (self.hidden || self.frame.size.width <= 0) {
            return;
        }

        CGRect frame = self.frame;
        CGFloat centeredX =
            (superview.bounds.size.width - frame.size.width) / 2.0;

        if (fabs(centeredX - frame.origin.x) > 0.5) {
            frame.origin.x = centeredX;
            self.frame = frame;
        }
    }
    @catch (NSException *exception) {
        UYTDebugInfo(@"[uYouEnhanced] CenterYouTubeLogo Exception: %@", exception);
    }
}

%end
%end

%group gMisc1

// YTMiniPlayerEnabler: https://github.com/level3tjg/YTMiniplayerEnabler/
// Legacy docked miniplayer controller (YouTube <= 20.x)
%hook YTWatchMiniBarViewController

- (void)updateMiniBarPlayerStateFromRenderer {
    if (!IS_ENABLED(kYTMiniPlayer)) {
        %orig;
    }
}

%end

// Modern floating miniplayer controller (YouTube 20.x-21.x+) (#997, #955)
%hook YTWatchFloatingMiniplayerViewController

- (void)updateMiniBarPlayerStateFromRenderer {
    if (!IS_ENABLED(kYTMiniPlayer)) {
        %orig;
    }
}

- (BOOL)isMiniplayerRendererPlaybackModePauseOnly {
    if (IS_ENABLED(kYTMiniPlayer)) {
        return NO;
    }
    return %orig;
}

%end

%hook YTIPlayerBarPlayingState

- (BOOL)enableSnapToChapter {
    if (IS_ENABLED(kSnapToChapter)) {
        return NO;
    }

    return %orig;
}

%end

// Disable snap to chapter
%hook YTSegmentableInlinePlayerBarView

- (BOOL)enableSnapToChapter {
    if (IS_ENABLED(kSnapToChapter)) {
        return NO;
    }

    return %orig;
}

- (void)setEnableSnapToChapter:(BOOL)enabled {
    %orig(IS_ENABLED(kSnapToChapter) ? NO : enabled);
}

- (void)didMoveToWindow {
    %orig;

    if (IS_ENABLED(kSnapToChapter)) {
        self.enableSnapToChapter = NO;
    }
}

%end

// Modern player bar (19.22.3+): the old enableSnapToChapter property is gone and
// the scrubber consults this delegate callback instead - @bhackel / YouMod
%hook YTInlinePlayerBarContainerView

- (void)inlinePlayerBarView:(id)arg1 didScrubToChapteredTime:(CGFloat)arg2 shouldSnap:(BOOL)arg3 {
    %orig(arg1, arg2, IS_ENABLED(kSnapToChapter) ? NO : arg3);
}

%end

// YTNoHoverCards: https://github.com/level3tjg/YTNoHoverCards
%hook YTCreatorEndscreenView

- (void)setHidden:(BOOL)hidden {
    if (IS_ENABLED(kHideHoverCards)) {
        hidden = YES;
    }

    %orig;
}

%end

// YTClassicVideoQuality: https://github.com/PoomSmart/YTClassicVideoQuality
%hook YTIMediaQualitySettingsHotConfig

%new(B@:)
- (BOOL)enableQuickMenuVideoQualitySettings {
    return NO;
}

%end

%end

%group gYTMiniPlayerEnabler

%hook YTIMiniplayerRenderer

%new
- (BOOL)hasMinimizedEndpoint {
    return NO;
}

%new
- (BOOL)hasPlaybackMode {
    return NO;
}

%end
%end

// A/B flags (floating miniplayer flags are handled elsewhere in current builds)
%group gMisc1b

%hook YTGlobalConfig
- (BOOL)iosEnableBackstageFullscreenImageViewer {
    return YES;
}
%end

%hook YTColdConfig

// YouRememberCaption compatibility - deprecated flag; kept for older builds.
- (BOOL)respectDeviceCaptionSetting {
    return NO;
}

// Swipe right to dismiss the right panel in fullscreen - deprecated flag.
- (BOOL)isLandscapeEngagementPanelSwipeRightToDismissEnabled {
    return YES;
}

// Fixes some iSponsorBlock problems.
- (BOOL)enableModularPlayerBarController {
    return NO;
}

// Enable the floating tab bar for users still on the old bar.
// Respect the uYouEnhanced toggle both ways: OFF => force old pivot bar (A/B off),
// ON => force floaty pivot bar (A/B on). This prevents forcing floaty bar on users
// who never enabled the option and lets us observe upstream removal of old bar code.
- (BOOL)mainAppCoreClientIosEnablePositionedFloatyBars {
    return IS_ENABLED(kFloatyPivotBar);
}

%end
%end

// Only older YouTube versions have a separate A/B flag for hiding tab labels.
static BOOL (*UYEOriginalHideFloatyLabels)(id, SEL);
static BOOL UYEHideFloatyLabels(id config, SEL selector) {
    return IS_ENABLED(kFloatyPivotBar);
}

%group gMisc1c

%hook YTColdConfig

- (BOOL)disableCinematicForLowPowerMode {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)enableCinematicContainer {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)enableCinematicContainerOnClient {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)enableCinematicContainerOnTablet {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)iosCinematicContainerClientImprovement {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)mainAppCoreClientEnableClientCinematicPlaylists {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)mainAppCoreClientEnableClientCinematicPlaylistsPostMvp {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

- (BOOL)mainAppCoreClientEnableClientCinematicTablets {
    if (IS_ENABLED(kDisableAmbientMode)) {
        return NO;
    }

    return %orig;
}

// Disable Pinch to zoom.
- (BOOL)videoZoomFreeZoomEnabledGlobalConfig {
    if (IS_ENABLED(kPinchToZoom)) {
        return NO;
    }

    return %orig;
}

// Use stock iOS volume HUD (YTColdConfig path).
- (BOOL)iosUseSystemVolumeControlInFullscreen {
    if (IS_ENABLED(kStockVolumeHUD)) {
        return YES;
    }

    return NO;
}

- (BOOL)speedMasterArm2FastForwardWithoutSeekBySliding {
    if (IS_ENABLED(kSlideToSeek)) {
        return NO;
    }

    return %orig;
}

// Hide Channel Watermark.
// YTHUDMessageView / YTAnnotationsViewController no longer exist in YouTube 21.x
// per PoomSmart/YouTubeHeader, so this cold-config flag is the active path.
- (BOOL)iosEnableFeaturedChannelWatermarkOverlayFix {
    if (IS_ENABLED(kHideChannelWatermark)) {
        return NO;
    }

    return %orig;
}

// Hide previous and next buttons in all videos - @bhackel
- (BOOL)removeNextPaddleForAllVideos {
    if (IS_ENABLED(kHidePreviousAndNextButton)) {
        return YES;
    }

    return %orig;
}

- (BOOL)removePreviousPaddleForAllVideos {
    if (IS_ENABLED(kHidePreviousAndNextButton)) {
        return YES;
    }

    return %orig;
}

// Disable the right panel in fullscreen mode.
- (BOOL)isLandscapeEngagementPanelEnabled {
    if (IS_ENABLED(kHideRightPanel)) {
        return NO;
    }

    return %orig;
}

- (BOOL)iosEnableVideoPlayerScrubber {
    if (IS_ENABLED(kShortsProgressBar)) {
        return YES;
    }

    return %orig;
}

- (BOOL)mobileShortsTablnlinedExpandWatchOnDismiss {
    if (IS_ENABLED(kShortsProgressBar)) {
        return YES;
    }

    return %orig;
}

// YT startup animation.
- (BOOL)mainAppCoreClientIosEnableStartupAnimation {
    if (IS_ENABLED(kYTStartupAnimation)) {
        return YES;
    }

    return NO;
}

%end

%end

// NOYTPremium - https://github.com/PoomSmart/NoYTPremium/
%group gMisc2

%hook YTCommerceEventGroupHandler
- (void)addEventHandlers {}
%end

%hook YTInterstitialPromoEventGroupHandler
- (void)addEventHandlers {}
%end

%hook YTPromosheetEventGroupHandler
- (void)addEventHandlers {}
%end

%hook YTPromoThrottleController
- (BOOL)canShowThrottledPromo { return NO; }
- (BOOL)canShowThrottledPromoWithFrequencyCap:(id)arg1 { return NO; }
- (BOOL)canShowThrottledPromoWithFrequencyCaps:(id)arg1 { return NO; }
%end

%hook YTPromoThrottleControllerImpl
- (BOOL)canShowThrottledPromo { return NO; }
- (BOOL)canShowThrottledPromoWithFrequencyCap:(id)arg1 { return NO; }
- (BOOL)canShowThrottledPromoWithFrequencyCaps:(id)arg1 { return NO; }
%end

%hook YTIShowFullscreenInterstitialCommand
- (BOOL)shouldThrottleInterstitial {
    if (self.hasModalClientThrottlingRules)
        self.modalClientThrottlingRules.oncePerTimeWindow = YES;
    return %orig;
}
%end

%hook YTSettingsSectionItemManager
- (void)updatePremiumEarlyAccessSectionWithEntry:(id)arg1 {}
%end

%hook YTSurveyController
- (void)showSurveyWithRenderer:(id)arg1 surveyParentResponder:(id)arg2 {}
%end

%end

// Hide "Get YouTube Premium" in "You" tab - @bhackel
%group gHidePremiumPromos
%hook YTAppCollectionViewController
- (void)loadWithModel:(YTISectionListRenderer *)model {
    NSMutableArray <YTISectionListSupportedRenderers *> *overallContentsArray = model.contentsArray;
    YTISectionListSupportedRenderers *supportedRenderers;
// Check each item in the overall array - this represents the whole You page
    for (supportedRenderers in overallContentsArray) {
        YTIItemSectionRenderer *itemSectionRenderer = supportedRenderers.itemSectionRenderer;
// Check each subobject - this would be visible as a cell in the You page
        NSMutableArray <YTIItemSectionSupportedRenderers *> *subContentsArray = itemSectionRenderer.contentsArray;
        bool found = NO;
        YTIItemSectionSupportedRenderers *itemSectionSupportedRenderers;
        for (itemSectionSupportedRenderers in subContentsArray) {
// Check for a link cell
            if ([itemSectionSupportedRenderers hasCompactLinkRenderer]) {
                YTICompactLinkRenderer *compactLinkRenderer = [itemSectionSupportedRenderers compactLinkRenderer];
// Check for an icon in this cell
                if ([compactLinkRenderer hasIcon]) {
                    YTIIcon *icon = [compactLinkRenderer icon];
// Check if the icon is for the premium promo
                    if ([icon hasIconType] && icon.iconType == 117) {
                        found = YES;
                        break;
                    }
                }
            }
        }
// Remove object from array - perform outside of loop to avoid error
        if (found) {
            [subContentsArray removeObject:itemSectionSupportedRenderers];
            break;
        }
    }
    %orig;
}
%end
%end

%group gMisc3

// YouTube Premium logo - @bhackel & @Tonwalter888
%hook YTHeaderLogoController
- (void)setTopbarLogoRenderer:(YTITopbarLogoRenderer *)renderer {
    if (!IS_ENABLED(kYTPremiumLogo)) {
        %orig;
        return;
    }
// Modify the type of the icon before setting the renderer
    YTIIcon *icon = renderer.iconImage;
    if (icon) {
        @try {
            icon.iconType = YT_PREMIUM_LOGO;
        } @catch (NSException *e) {
            UYTDebugWarn(@"[uYouEnhanced] premium logo iconType %d rejected by YouTube: %@", (int)YT_PREMIUM_LOGO, e.reason);
        }
    }
    %orig(
        renderer
    );
}
// Legacy path for YouTube versions before 18.34.5
- (void)setPremiumLogo:(BOOL)arg {
    if (IS_ENABLED(kYTPremiumLogo)) {
        %orig(
            YES
        );
    } else {
        %orig;
    }
}
- (BOOL)isPremiumLogo {
    if (IS_ENABLED(kYTPremiumLogo)) {
        return YES;
    }
    return %orig;
}
%end

%hook YTHeaderLogoControllerImpl
- (void)setTopbarLogoRenderer:(YTITopbarLogoRenderer *)renderer {
    if (!IS_ENABLED(kYTPremiumLogo)) {
        %orig;
        return;
    }
// Modify the type of the icon before setting the renderer
    YTIIcon *icon = renderer.iconImage;
    if (icon) {
        @try {
            icon.iconType = YT_PREMIUM_LOGO;
        } @catch (NSException *e) {
            UYTDebugWarn(@"[uYouEnhanced] premium logo iconType %d rejected by YouTube: %@", (int)YT_PREMIUM_LOGO, e.reason);
        }
    }
    %orig(
        renderer
    );
}
// Legacy path for YouTube versions before 18.34.5
- (void)setPremiumLogo:(BOOL)arg {
    if (IS_ENABLED(kYTPremiumLogo)) {
        %orig(
            YES
        );
    } else {
        %orig;
    }
}
- (BOOL)isPremiumLogo {
    if (IS_ENABLED(kYTPremiumLogo)) {
        return YES;
    }
    return %orig;
}
%end

// Disable animated YouTube Logo - @bhackel
%hook YTHeaderLogoControllerImpl
- (void)configureYoodleNitrateController {
    if (IS_ENABLED(kDisableAnimatedYouTubeLogo)) {
        return;
    }
    %orig;
}
%end

// YTNoPaidPromo: https://github.com/PoomSmart/YTNoPaidPromo
%hook YTMainAppVideoPlayerOverlayViewController
- (void)setPaidContentWithPlayerData:(id)data {
    if (!IS_ENABLED(kHidePaidPromotionCard)) {
        %orig;
    }
}
- (void)playerOverlayProvider:(YTPlayerOverlayProvider *)provider didInsertPlayerOverlay:(YTPlayerOverlay *)overlay {
    if ([[overlay overlayIdentifier] isEqualToString:@"player_overlay_paid_content"] && IS_ENABLED(kHidePaidPromotionCard)) return;
    %orig;
}
%end

%hook YTInlineMutedPlaybackPlayerOverlayViewController
- (void)setPaidContentWithPlayerData:(id)data {
    if (!IS_ENABLED(kHidePaidPromotionCard)) {
        %orig;
    }
}
%end

%end

// Disable Ambient Mode in Fullscreen - v21.10.2+ (still valid on current 21.x builds) - @arichornlover
%group gDisableAmbientMode
%hook YTCinematicContainerView
- (BOOL)watchFullScreenCinematicSupported {
    return NO;
}
- (BOOL)watchFullScreenCinematicEnabled {
    return NO;
}
%end
%end

// Hide YouTube Heatwaves in Video Player - v20.02.3+ (still valid on current 21.x builds) - @arichornlover
%group gHideHeatwaves
%hook YTInlinePlayerBarContainerView
- (BOOL)canShowHeatwave { return NO; }
%end
%hook YTPlayerBarController
- (void)setHeatmap:(id)arg1 {
    %orig(
        NULL
    );
}
%end
%end

%group gSection5

// YTNoSuggestedVideo - https://github.com/bhackel/YTNoSuggestedVideo
%hook YTMainAppVideoPlayerOverlayViewController
- (bool)shouldShowAutonavEndscreen {
    if (UYTHideSuggestedVideoEnabled()) {
        return false;
    }
    return %orig;
}
%end

%end

// YTTapToSeek - https://github.com/bhackel/YTTapToSeek
%group gYTTapToSeek
    %hook YTInlinePlayerBarContainerView
    - (void)didPressScrubber:(id)arg1 {
        %orig;
// Get access to the seekToTime method
        YTMainAppVideoPlayerOverlayViewController *mainAppController = [self.delegate valueForKey:@"_delegate"];
        YTPlayerViewController *playerViewController = [mainAppController valueForKey:@"parentViewController"];
// Get the X position of this tap from arg1
        UIGestureRecognizer *gestureRecognizer = (UIGestureRecognizer *)arg1;
        CGPoint location = [gestureRecognizer locationInView:self];
        CGFloat x = location.x;
// Get the associated proportion of time using scrubRangeForScrubX
        double timestampFraction = [self scrubRangeForScrubX:x];
// Get the timestamp from the fraction
        double timestamp = [mainAppController totalTime] * timestampFraction;
// Jump to the timestamp
        [playerViewController seekToTime:timestamp];
    }
    %end
%end

// Fix uYou Repeat - @bhackel
// When uYou repeat is enabled, and Suggested Video Popup is disabled,
// the endscreen view with multiple suggestions is overlayed when it
// should not be.
%hook YTFullscreenEngagementOverlayController
- (BOOL)isEnabled {
// repeatVideo is the key for uYou Repeat
    return IS_ENABLED(@"repeatVideo") ? NO : %orig;
}
%end

# pragma mark - Gonerino navigation button layout

static UIView *UYEGonerinoButtonInRightNav(YTRightNavigationButtons *owner) {
    UIView *gonView = nil;
    @try {
        if ([owner respondsToSelector:@selector(actionButton)]) {
            id actionButton = [owner valueForKey:@"actionButton"];
            if ([actionButton isKindOfClass:[UIView class]]) gonView = (UIView *)actionButton;
        }
    } @catch (__unused NSException *e) {
        gonView = nil;
    }
    if (!gonView) {
        for (UIView *sub in [owner.subviews copy]) {
            if (![sub isKindOfClass:[UIControl class]]) continue;
            UIControl *ctrl = (UIControl *)sub;
            NSArray<NSString *> *actions = [ctrl actionsForTarget:owner forControlEvent:UIControlEventTouchUpInside] ?: @[];
            if ([actions containsObject:@"actionButtonPressed:"] ||
                [actions containsObject:@"GonerinoButtonPressed:"]) {
                gonView = ctrl;
                break;
            }
        }
    }
    if (!gonView) {
        for (UIView *sub in [owner.subviews copy]) {
            NSString *label = sub.accessibilityLabel.lowercaseString ?: @"";
            if ([label containsString:@"gonerino"]) {
                gonView = sub;
                break;
            }
        }
    }
    return gonView;
}

static CGFloat UYEMedianCGFloat(NSMutableArray<NSNumber *> *values, CGFloat fallback) {
    if (values.count == 0) return fallback;
    [values sortUsingSelector:@selector(compare:)];
    NSUInteger mid = values.count / 2;
    if (values.count % 2 == 0) {
        return ([values[mid - 1] doubleValue] + [values[mid] doubleValue]) / 2.0;
    }
    return [values[mid] doubleValue];
}

static const void *kUYEGonerinoNavIconInsetsAppliedKey = &kUYEGonerinoNavIconInsetsAppliedKey;

// Gonerino creates its button in initWithFrame:/initWithCoder: at (0,0,40,40)
// with flexible right margin, before YouTube adds its own buttons. Because the
// button is not in YouTube's _buttons map, YouTube's layoutSubviews never sets
// its frame and it sits at the bottom of the z-order behind every other button.
// Align only Gonerino's button to YouTube's own button size/gap/row, place it
// LEFT of iSponsorBlock (the leftmost peer), and bring it above the peers.
static void UYELayoutGonerinoNavigationButton(YTRightNavigationButtons *owner) {
    UIView *gonView = UYEGonerinoButtonInRightNav(owner);
    if (![gonView isKindOfClass:[UIView class]] || gonView.hidden || gonView.alpha <= 0.01 ||
        gonView.superview != owner) return;

    NSMutableArray<UIView *> *peers = [NSMutableArray array];
    NSArray *visibleButtons = nil;
    @try { visibleButtons = owner.visibleButtons; } @catch (__unused NSException *e) { visibleButtons = nil; }
    for (id button in visibleButtons ?: @[]) {
        if (![button isKindOfClass:[UIView class]]) continue;
        UIView *v = (UIView *)button;
        if (v == gonView || v.hidden || v.alpha <= 0.01 || v.superview != owner) continue;
        if (v.bounds.size.width < 20.0 || v.bounds.size.height < 20.0) continue;
        if (![peers containsObject:v]) [peers addObject:v];
    }
    // Also include buttons from _buttons (and an explicitly exposed sponsorBlockButton)
    // in case visibleButtons is unavailable or omits injected buttons.
    NSMutableArray *extraPeers = [NSMutableArray array];
    @try {
        id buttons = [owner valueForKey:@"_buttons"];
        if ([buttons isKindOfClass:[NSDictionary class]]) {
            [extraPeers addObjectsFromArray:[(NSDictionary *)buttons allValues]];
        } else if ([buttons isKindOfClass:[NSMapTable class]]) {
            for (id v in [(NSMapTable *)buttons objectEnumerator]) {
                if (v) [extraPeers addObject:v];
            }
        }
    } @catch (__unused NSException *e) {}
    @try {
        if ([owner respondsToSelector:@selector(sponsorBlockButton)]) {
            id sb = owner.sponsorBlockButton;
            if (sb) [extraPeers addObject:sb];
        }
    } @catch (__unused NSException *e) {}
    for (id button in extraPeers) {
        if (![button isKindOfClass:[UIView class]]) continue;
        UIView *v = (UIView *)button;
        if (v == gonView || v.hidden || v.alpha <= 0.01 || v.superview != owner) continue;
        if (v.bounds.size.width < 20.0 || v.bounds.size.height < 20.0) continue;
        if (![peers containsObject:v]) [peers addObject:v];
    }
    if (peers.count == 0) return;

    [peers sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = CGRectGetMinX(a.frame);
        CGFloat bx = CGRectGetMinX(b.frame);
        if (ax < bx) return NSOrderedAscending;
        if (ax > bx) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    NSMutableArray<NSNumber *> *widths = [NSMutableArray array];
    NSMutableArray<NSNumber *> *heights = [NSMutableArray array];
    NSMutableArray<NSNumber *> *gaps = [NSMutableArray array];
    for (UIView *p in peers) {
        [widths addObject:@(p.bounds.size.width)];
        [heights addObject:@(p.bounds.size.height)];
    }
    for (NSUInteger i = 1; i < peers.count; i++) {
        CGFloat g = CGRectGetMinX(((UIView *)peers[i]).frame) - CGRectGetMaxX(((UIView *)peers[i - 1]).frame);
        if (g >= -1.0 && g <= 24.0) [gaps addObject:@(MAX(0.0, g))];
    }
    CGFloat btnW = MIN(56.0, MAX(32.0, UYEMedianCGFloat(widths, 40.0)));
    CGFloat btnH = MIN(56.0, MAX(32.0, UYEMedianCGFloat(heights, owner.bounds.size.height > 28.0 ? owner.bounds.size.height : 40.0)));
    CGFloat gap = MIN(16.0, UYEMedianCGFloat(gaps, 8.0));

    CGFloat centerY = owner.bounds.size.height / 2.0;
    UIView *leftmost = peers.firstObject;
    for (UIView *p in peers) {
        if (fabs(CGRectGetMidY(p.frame) - centerY) < fabs(CGRectGetMidY(leftmost.frame) - centerY)) {
            leftmost = p;
        }
    }
    CGFloat y = CGRectGetMidY(leftmost.frame) - btnH / 2.0;
    if (y < 0.0 || y + btnH > owner.bounds.size.height + 1.0) y = centerY - btnH / 2.0;
    if (y < 0.0) y = 0.0;

    CGFloat leading = owner.leadingPadding;
    if (leading <= 0.0 || leading > 24.0) leading = 0.0;
    CGFloat targetX = CGRectGetMinX(leftmost.frame) - gap - btnW;
    if (targetX < leading) targetX = leading;

    // Keep Gonerino left of every visible peer even if YouTube's row is tight.
    for (UIView *p in peers) {
        if (fabs(CGRectGetMidY(p.frame) - (y + btnH / 2.0)) > btnH * 0.75) continue;
        if (targetX + btnW > CGRectGetMinX(p.frame) - 0.5) {
            targetX = MAX(leading, CGRectGetMinX(p.frame) - btnW);
        }
    }

    CGRect desired = CGRectMake(targetX, y, btnW, btnH);
    if (fabs(gonView.frame.origin.x - desired.origin.x) > 0.5 ||
        fabs(gonView.frame.origin.y - desired.origin.y) > 0.5 ||
        fabs(gonView.frame.size.width - desired.size.width) > 0.5 ||
        fabs(gonView.frame.size.height - desired.size.height) > 0.5) {
        gonView.frame = desired;
        gonView.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    }

    NSUInteger gonIndex = [owner.subviews indexOfObject:gonView];
    for (UIView *p in peers) {
        NSUInteger idx = [owner.subviews indexOfObject:p];
        if (idx != NSNotFound && idx > gonIndex) {
            [owner bringSubviewToFront:gonView];
            break;
        }
    }

    // Gonerino's image is 20pt of icon plus 12pt of trailing padding baked into
    // the bitmap, which makes the icon look off-center inside a 40pt button.
    if (!objc_getAssociatedObject(gonView, kUYEGonerinoNavIconInsetsAppliedKey)) {
        @try {
            if ([gonView isKindOfClass:[UIButton class]]) {
                UIButton *gonButton = (UIButton *)gonView;
                UIImage *img = [gonButton imageForState:UIControlStateNormal];
                if (img.size.width > 22.0 && img.size.width <= 44.0 && img.size.height <= 30.0) {
                    CGFloat nudge = (img.size.width - 20.0) / 2.0;
                    gonButton.imageEdgeInsets = UIEdgeInsetsMake(0.0, nudge, 0.0, -nudge);
                    objc_setAssociatedObject(gonView, kUYEGonerinoNavIconInsetsAppliedKey, @YES,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        } @catch (__unused NSException *e) {}
    }
}

static const void *kUYEGonerinoNavLayoutScheduledKey = &kUYEGonerinoNavLayoutScheduledKey;

# pragma mark - Hide Notification Button && SponsorBlock Button && Gonerino Button
%hook YTRightNavigationButtons
- (void)layoutSubviews {
    %orig;

    if (IS_ENABLED(@"hideNotificationButton_enabled")) {
        self.notificationButton.hidden = YES;
    }

    if (IS_ENABLED(kHideMessagesButton)) {
        id messagesButton = nil;
        if ([self respondsToSelector:@selector(connectionsInboxButton)]) {
            messagesButton = self.connectionsInboxButton;
        }
        if (!messagesButton) {
            for (id button in self.visibleButtons) {
                NSString *identifier = [button respondsToSelector:@selector(accessibilityIdentifier)]
                    ? [button accessibilityIdentifier] : nil;
                if ([identifier isEqualToString:@"id.connections.inbox.button"]) {
                    messagesButton = button;
                    break;
                }
            }
        }
        if (messagesButton) [messagesButton setHidden:YES];
    }

    // Resolve iSponsorBlock/Gonerino nav-bar buttons for hide + overlap fixes.
    // Not guarded by compile flags: these tweaks may be injected separately.
    YTQTMButton *sponsorBlockButton = nil;
    @try {
        NSMapTable *buttons = [self valueForKey:@"_buttons"];
        NSUInteger isbIndex = 'ispb';
        sponsorBlockButton = [buttons objectForKey:@(isbIndex)];
    } @catch (__unused NSException *exception) {
        sponsorBlockButton = nil;
    }
    if (!sponsorBlockButton && [self respondsToSelector:@selector(sponsorBlockButton)]) {
        @try { sponsorBlockButton = self.sponsorBlockButton; } @catch (__unused NSException *e) { sponsorBlockButton = nil; }
    }

    UIView *gonerinoButton = nil;
    @try {
        if ([self respondsToSelector:@selector(actionButton)]) {
            id actionButton = [self valueForKey:@"actionButton"];
            if ([actionButton isKindOfClass:[UIView class]]) gonerinoButton = (UIView *)actionButton;
        }
    } @catch (__unused NSException *exception) {
        gonerinoButton = nil;
    }
    if (!gonerinoButton) {
        for (id button in self.visibleButtons) {
            if (![button isKindOfClass:[UIControl class]]) continue;
            UIControl *ctrl = (UIControl *)button;
            NSArray<NSString *> *actions = [ctrl actionsForTarget:self forControlEvent:UIControlEventTouchUpInside] ?: @[];
            if ([actions containsObject:@"actionButtonPressed:"] ||
                [actions containsObject:@"GonerinoButtonPressed:"]) {
                gonerinoButton = ctrl;
                break;
            }
        }
    }

    // Not guarded by SPONSORBLOCK_ENABLED: several sideload setups inject
    // iSponsorBlock as a separate dylib, so the button can exist even in a
    // build where the optional tweak was not compiled in (#1028/#1036).
    if (IS_ENABLED(kHideiSponsorBlockButton) && sponsorBlockButton) {
        sponsorBlockButton.hidden = YES;
        sponsorBlockButton.frame = CGRectZero;
    }

    // Gonerino adds a custom nav-bar action button (GonerinoButtonPressed:).
    // Hide it when requested, including builds where Gonerino is injected separately.
    if (IS_ENABLED(kHideGonerinoButton) && gonerinoButton) {
        gonerinoButton.hidden = YES;
        gonerinoButton.frame = CGRectZero;
    }

    UYELayoutGonerinoNavigationButton(self);
    [self uyt_scheduleGonerinoNavLayout];
}

- (void)didMoveToWindow {
    %orig;
    [self uyt_scheduleGonerinoNavLayout];
}

%new
- (void)uyt_scheduleGonerinoNavLayout {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self uyt_scheduleGonerinoNavLayout];
        });
        return;
    }
    if (objc_getAssociatedObject(self, kUYEGonerinoNavLayoutScheduledKey)) return;
    objc_setAssociatedObject(self, kUYEGonerinoNavLayoutScheduledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(self, kUYEGonerinoNavLayoutScheduledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UYELayoutGonerinoNavigationButton(self);
    });
}
%end

// Hide Fullscreen Actions buttons - @bhackel & @arichornlover
%group hideFullscreenActions
%hook YTMainAppVideoPlayerOverlayViewController
- (BOOL)isFullscreenActionsEnabled {
    return NO;
}
%end
%hook YTFullscreenActionsView
- (BOOL)enabled {
    return NO;
}
- (void)layoutSubviews {
// Check if already removed from superview
    if (self.superview) {
        [self removeFromSuperview];
    }
    self.hidden = YES;
    self.frame = CGRectZero;
    %orig;
}
%end
%end

# pragma mark - uYouEnhanced

%group gSection6

// Video Player Options
// Skips content warning before playing *some videos - @PoomSmart
%hook YTPlayabilityResolutionUserActionUIController
- (void)showConfirmAlert { [self confirmAlertDidPressConfirm]; }
%end

%end

// Portrait Fullscreen - @Dayanch96
%group gPortraitFullscreen
%hook YTWatchViewController
- (unsigned long long)allowedFullScreenOrientations {
    return UIInterfaceOrientationMaskAllButUpsideDown;
}
%end
%end

static inline UIInterfaceOrientationMask UYTForceLandscapeRightMask(UIInterfaceOrientationMask mask) {
    if (mask & UIInterfaceOrientationMaskLandscape) {
        return (mask & ~UIInterfaceOrientationMaskLandscapeLeft) | UIInterfaceOrientationMaskLandscapeRight;
    }
    return mask;
}

%group gFullscreenToTheRight
%hook YTWatchViewController
- (UIInterfaceOrientationMask)preferredFullscreenOrientations {
    return UYTForceLandscapeRightMask(%orig);
}
- (UIInterfaceOrientationMask)allowedFullScreenOrientations {
    return UYTForceLandscapeRightMask(%orig);
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UYTForceLandscapeRightMask(%orig);
}
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    return UIInterfaceOrientationLandscapeRight;
}
%end
%hook YTWatchLayerViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UYTForceLandscapeRightMask(%orig);
}
- (void)requestGeometryUpdateWithInterfaceOrientationMask:(UIInterfaceOrientationMask)mask errorHandler:(id)errorHandler {
    %orig(UYTForceLandscapeRightMask(mask), errorHandler);
}
%end
%end

%group gSection7

// Disable Double tap to skip chapter - @bhackel
%hook YTDoubleTapToSeekController
- (void)didTwoFingerDoubleTap:(id)arg1 {
    if (IS_ENABLED(kDisableChapterSkip)) {
        return;
    }
    %orig;
}
%end

%end

// Use stock iOS volume HUD
// YTColdConfig path: https://x.com/PoomSmart/status/1756904290445332653
%group gStockVolumeHUD
%hook UIApplication
- (void)setSystemVolumeHUDEnabled:(BOOL)arg1 forAudioCategory:(id)arg2 {
        %orig(
            true,
            arg2
        );
}
%end
%end

%group gSection8

// Disable double tap to seek
%hook YTDoubleTapToSeekController
- (void)enableDoubleTapToSeek:(BOOL)arg1 {
    if (IS_ENABLED(kDoubleTapToSeek)) {
        %orig(
            NO
        );
    } else {
        %orig;
    }
}
%end

%end

// Disable pull to enter vertical/portrait fullscreen gesture - @bhackel
// Introduced in YouTube 19.x; only applies to landscape videos.
%group gDisablePullToFull
%hook YTWatchPullToFullController
- (BOOL)shouldRecognizeOverscrollEventsFromWatchOverscrollController:(id)arg1 {
// Get the current player orientation
    YTWatchViewController *watchViewController = (YTWatchViewController *)self.playerViewSource;
    NSUInteger allowedFullScreenOrientations = [watchViewController allowedFullScreenOrientations];
// Check if the current player orientation is portrait
    if (allowedFullScreenOrientations == UIInterfaceOrientationMaskAllButUpsideDown
            || allowedFullScreenOrientations == UIInterfaceOrientationMaskPortrait
            || allowedFullScreenOrientations == UIInterfaceOrientationMaskPortraitUpsideDown) {
        return %orig;
    } else {
        return NO;
    }
}
%end
%end

@interface YTMainAppControlsOverlayView (uYouEnhanced)
- (void)uyt_attachSaveRerouteToSubviews:(UIView *)view depth:(NSInteger)depth;
@end

%group gSection9

// Video Controls Overlay Options
// Hide CC / Hide Autoplay switch / Hide YTMusic Button / Enable Share Button / Enable Save to Playlist Button
%hook YTMainAppControlsOverlayView
%new - (void)uyt_attachSaveRerouteToSubviews:(UIView *)view depth:(NSInteger)depth {
    if (!view || depth > 8) return;
    for (UIView *sub in [view.subviews copy]) {
        if ([sub isKindOfClass:[UIControl class]]) {
            NSString *ident = sub.accessibilityIdentifier.lowercaseString ?: @"";
            NSString *lbl = sub.accessibilityLabel.lowercaseString ?: @"";
            BOOL isSaveButton = [ident containsString:@"save_to"] || [ident containsString:@"add_to"]
                             || [lbl containsString:@"save"] || [lbl containsString:@"add to"];
            if (isSaveButton) {
                id router = [UYTSaveRerouteRouter sharedRouter];
                SEL reroute = @selector(rerouteTapped:);
                NSArray *existing = [(UIControl *)sub actionsForTarget:router forControlEvent:UIControlEventTouchUpInside];
                if (![existing containsObject:NSStringFromSelector(reroute)]) {
                    [(UIControl *)sub addTarget:router action:reroute
                                 forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        UYTDebugInfo(@"[uYouEnhanced] Save reroute attached via overlay scan (%@ / %@)", ident, lbl);
                }
            }
        }
        [self uyt_attachSaveRerouteToSubviews:sub depth:depth + 1];
    }
}
- (YTQTMButton *)buttonWithImage:(UIImage *)image accessibilityLabel:(NSString *)accessibilityLabel verticalContentPadding:(CGFloat)verticalContentPadding {
    YTQTMButton *button = %orig;
    // #1014: the old setAutoplaySwitchButtonRenderer: selector is gone on
    // modern builds; hide the switch at creation time instead.
    if (IS_ENABLED(kHideAutoplaySwitch) && button) {
        NSString *ident = button.accessibilityIdentifier.lowercaseString ?: @"";
        NSString *lbl = accessibilityLabel.lowercaseString ?: @"";
        if ([ident containsString:@"autoplay"] || [lbl containsString:@"autoplay"]) {
            button.hidden = YES;
        }
    }
    if (IS_ENABLED(kEnableSaveToButton) && button) {
        NSString *ident = button.accessibilityIdentifier.lowercaseString ?: @"";
        NSString *lbl = accessibilityLabel.lowercaseString ?: @"";
        BOOL isSaveButton = [ident containsString:@"save_to"] || [ident containsString:@"add_to"]
                         || [lbl containsString:@"save"];
        if (isSaveButton) {
            id router = [UYTSaveRerouteRouter sharedRouter];
            SEL reroute = @selector(rerouteTapped:);
            NSArray *existing = [button actionsForTarget:router forControlEvent:UIControlEventTouchUpInside];
            if (![existing containsObject:NSStringFromSelector(reroute)]) {
                [button addTarget:router action:reroute
                           forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
                UYTDebugInfo(@"[uYouEnhanced] Save reroute attached to overlay button (%@)", accessibilityLabel);
            }
        }
    }
    return button;
}
// Hide CC button
- (void)setClosedCaptionsOrSubtitlesButtonAvailable:(BOOL)arg1 {
    if (IS_ENABLED(kHideCC)) {
        %orig(
            NO
        );
    } else {
        %orig;
    }
}
// Hide Autoplay switch
- (void)setAutoplaySwitchButtonRenderer:(id)arg1 {
    if (!IS_ENABLED(kHideAutoplaySwitch)) {
        %orig;
    }
}
- (void)setYoutubeMusicButton:(id)arg1 {
    if (IS_ENABLED(kHideYTMusicButton)) {
    } else {
        %orig(
            arg1
        );
    }
}
- (void)setShareButtonAvailable:(BOOL)arg1 {
    if (IS_ENABLED(kEnableShareButton)) {
        %orig(
            YES
        );
    } else {
        %orig(
            NO
        );
    }
}
- (void)setAddToButtonAvailable:(BOOL)arg1 {
    if (IS_ENABLED(kEnableSaveToButton)) {
        %orig(
            YES
        );
        [self uyt_attachSaveRerouteToSubviews:self depth:0];
    } else {
        %orig(
            NO
        );
    }
}
%end

// Hide Video Player Collapse Button - @arichornlover
%hook YTMainAppControlsOverlayView
- (void)layoutSubviews {
    %orig;
    if (IS_ENABLED(kDisableCollapseButton)) {
        if (self.watchCollapseButton) {
            [self.watchCollapseButton removeFromSuperview];
        }
    }
}
- (BOOL)watchCollapseButtonHidden {
    if (IS_ENABLED(kDisableCollapseButton)) {
        return YES;
    } else {
        return %orig;
    }
}
- (void)setWatchCollapseButtonAvailable:(BOOL)available {
    if (IS_ENABLED(kDisableCollapseButton)) {
    } else {
        %orig(
            available
        );
    }
}
%end

%end

// Hide Fullscreen Button - @arichornlover
%group gHideFullscreenButton
%hook YTInlinePlayerBarContainerView
- (BOOL)fullscreenButtonDisabled { return YES; }
- (BOOL)canShowFullscreenButton { return NO; }
- (BOOL)canShowFullscreenButtonExperimental { return NO; }
- (void)layoutSubviews {
    %orig;
// - (void)setFullscreenButtonDisabled:(BOOL) - might be useful later - @arichornlover
    if ([self respondsToSelector:@selector(exitFullscreenButton)] && self.exitFullscreenButton && !self.exitFullscreenButton.hidden) {
        self.exitFullscreenButton.hidden = YES;
    }
    if ([self respondsToSelector:@selector(enterFullscreenButton)] && self.enterFullscreenButton && !self.enterFullscreenButton.hidden) {
        self.enterFullscreenButton.hidden = YES;
    }
    if ([self respondsToSelector:@selector(enterExitFullscreenButton)]) {
        @try {
            UIView *enterExit = [self valueForKey:@"enterExitFullscreenButton"];
            if (enterExit && !enterExit.hidden) {
                enterExit.hidden = YES;
            }
        } @catch (NSException *e) {}
    }
}
%end
%end

%group gSection10

// Always use remaining time in the video player - @bhackel
// When a new video is played, enable the time remaining flag
%hook YTPlayerBarController
- (void)setActiveSingleVideo:(id)arg1 {
    %orig;
    if (IS_ENABLED(@"alwaysShowRemainingTime_enabled")) {
// Get the player bar view
        YTInlinePlayerBarContainerView *playerBar = self.playerBar;
        if (playerBar) {
// Enable the time remaining flag
            playerBar.shouldDisplayTimeRemaining = YES;
        }
    }
}
%end

// Disable toggle time remaining - @bhackel
%hook YTInlinePlayerBarContainerView
- (void)setShouldDisplayTimeRemaining:(BOOL)arg1 {
    if (IS_ENABLED(@"disableRemainingTime_enabled")) {
// Set true if alwaysShowRemainingTime
        if (IS_ENABLED(@"alwaysShowRemainingTime_enabled")) {
            %orig(
                YES
            );
        } else {
            %orig(
                NO
            );
        }
        return;
    }
    %orig;
}
%end

%end

%group gSection11

// Hide Video Title when in Fullscreen - @arichornlover
%hook YTMainAppControlsOverlayView
- (BOOL)titleViewHidden {
    return IS_ENABLED(@"hideVideoTitle_enabled") ? YES : %orig;
}
%end

%end

// Hide Dark Overlay Background - @Dayanch96
%group gHideOverlayDarkBackground
%hook YTMainAppVideoPlayerOverlayView
- (void)setBackgroundVisible:(BOOL)arg1 isGradientBackground:(BOOL)arg2 {
    %orig(
        NO,
        arg2
    );
}
%end
%end

// Hide Shadow Overlay Buttons (Play/Pause, Next, previous, Fast forward & Rewind buttons)
%group gHideVideoPlayerShadowOverlayButtons
%hook YTMainAppControlsOverlayView
- (void)layoutSubviews {
	%orig();
    MSHookIvar<YTTransportControlsButtonView *>(self, "_previousButtonView").backgroundColor = nil;
    MSHookIvar<YTTransportControlsButtonView *>(self, "_nextButtonView").backgroundColor = nil;
    MSHookIvar<YTTransportControlsButtonView *>(self, "_seekBackwardAccessibilityButtonView").backgroundColor = nil;
    MSHookIvar<YTTransportControlsButtonView *>(self, "_seekForwardAccessibilityButtonView").backgroundColor = nil;
    MSHookIvar<YTPlaybackButton *>(self, "_playPauseButton").backgroundColor = nil;
}
%end
%end

// Bring back the Red Progress Bar and Gray Buffer Progress
%group gRedProgressBar

static BOOL YouSliderIsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"YouSliderEnabled"];
}

%hook YTPlayerBarSegmentView
- (void)setBufferedProgressBarColor:(id)arg1 {
    %orig(
        [UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:0.50]
    );
}
%end

%hook YTSegmentableInlinePlayerBarView
- (void)setBufferedProgressBarColor:(id)arg1 {
    %orig(
        [UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:0.50]
    );
}
%end

// Red Progress Bar - current player-bar decoration implementation
%hook YTPlayerBarRectangleDecorationView
- (void)drawRectangleDecorationWithSideMasks:(CGRect)rect {
    if (IS_ENABLED(kRedProgressBar) && !YouSliderIsEnabled()) {
        YTIPlayerBarDecorationModel *model = [(id)self valueForKey:@"_model"];
        YTIPlayerBarPlayingStateOverlayMode overlayMode = model.playingState.overlayMode;
        model.playingState.overlayMode = PLAYER_BAR_OVERLAY_MODE_DEFAULT;
        if ([model respondsToSelector:@selector(style)] && [model style]) {
            model.style.gradientColor = nil;
        }
        %orig;
        model.playingState.overlayMode = overlayMode;
    } else
        %orig;
}
- (void)drawProgressRect:(CGRect)rect withColor:(UIColor *)color {
    if (IS_ENABLED(kRedProgressBar) && !YouSliderIsEnabled()) {
        YTIPlayerBarDecorationModel *model = [self valueForKey:@"_model"];
        BOOL isLive = model.playingState.mode == PLAYER_BAR_MODE_LIVE || model.playingState.mode == PLAYER_BAR_MODE_LIVE_VDR;
        UIColor *targetColor = isLive ? [UIColor colorWithRed:1.00 green:0.00 blue:0.00 alpha:1.00] : [UIColor redColor];
        %orig(rect, targetColor);
    } else {
        %orig(rect, color);
    }
}
%end

%hook YTPlayerBarProgressDecorationView
- (BOOL)shouldApplyGradientColor {
    return (IS_ENABLED(kRedProgressBar) && !YouSliderIsEnabled()) ? NO : %orig;
}
- (void)drawProgressRect:(CGRect)rect withColor:(UIColor *)color {
    if (IS_ENABLED(kRedProgressBar) && !YouSliderIsEnabled()) {
        YTIPlayerBarDecorationModel *model = [self valueForKey:@"_model"];
        BOOL isLive = model.playingState.mode == PLAYER_BAR_MODE_LIVE || model.playingState.mode == PLAYER_BAR_MODE_LIVE_VDR;
        UIColor *targetColor = isLive ? [UIColor colorWithRed:1.00 green:0.00 blue:0.00 alpha:1.00] : [UIColor redColor];
        %orig(rect, targetColor);
    } else {
        %orig(rect, color);
    }
}
%end

%end

// Shorts Quality Picker - @arichornlover
%group gShortsQualityPicker
%hook YTHotConfig
- (BOOL)enableOmitAdvancedMenuInShortsVideoQualityPicker { return YES; }
- (BOOL)enableShortsVideoQualityPicker { return YES; }
- (BOOL)iosEnableImmersiveLivePlayerVideoQuality { return YES; }
- (BOOL)iosEnableShortsPlayerVideoQuality { return YES; }
- (BOOL)iosEnableShortsPlayerVideoQualityRestartVideo { return YES; }
- (BOOL)iosEnableSimplerTitleInShortsVideoQualityPicker { return YES; }
%end
%end

%group gSection12

// YTShortsProgress - https://github.com/PoomSmart/YTShortsProgress/
%hook YTShortsPlayerViewController
- (BOOL)shouldAlwaysEnablePlayerBar { return YES; }
- (BOOL)shouldEnablePlayerBarOnlyOnPause { return NO; }
%end

%hook YTReelPlayerViewController
- (BOOL)shouldAlwaysEnablePlayerBar { return YES; }
- (BOOL)shouldEnablePlayerBarOnlyOnPause { return NO; }
%end

%hook YTReelPlayerViewControllerSub
- (BOOL)shouldAlwaysEnablePlayerBar { return YES; }
- (BOOL)shouldEnablePlayerBarOnlyOnPause { return NO; }
%end

// Hide Shorts Cells - YTUnShorts-style filter, extended for standalone Shorts cards
static BOOL containsShortsMarker(NSString *string) {
    if (!string.length) return NO;
    static NSArray<NSString *> *markers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        markers = @[
            @"shorts_shelf", @"shorts_video_cell", @"shorts_lockup", @"shortsLockup",
            @"shorts_card", @"shorts.eml", @"reel_item_renderer", @"reelItemRenderer",
            @"reelWatchEndpoint", @"YTIReelWatchEndpoint"
        ];
    });
    for (NSString *marker in markers) {
        if ([string rangeOfString:marker options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static BOOL shouldHideWatchMoreShorts(void) {
    return IS_ENABLED(kHideWatchMoreShorts);
}

static BOOL containsWatchMoreShortsMarker(NSString *string) {
    if (!shouldHideWatchMoreShorts() || !string.length) return NO;
    static NSArray<NSString *> *markers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        markers = @[
            @"watch_more_shorts", @"watchMoreShorts", @"watchmoresho",
            @"more_shorts", @"moreShorts", @"watch_more_reels"
        ];
    });
    for (NSString *marker in markers) {
        if ([string rangeOfString:marker options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static NSString *printableStringFromData(NSData *data) {
    if (!data.length) return nil;
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSUInteger length = data.length;
    unichar *buffer = (unichar *)malloc(length * sizeof(unichar));
    if (!buffer) return nil;
    for (NSUInteger i = 0; i < length; i++) {
        unsigned char byte = bytes[i];
        buffer[i] = (byte >= 0x20 && byte < 0x7F) ? (unichar)byte : (unichar)' ';
    }
    return [[NSString alloc] initWithCharactersNoCopy:buffer length:length freeWhenDone:YES];
}

// #1017: standalone Shorts cards can be ordinary feed entries rather than a
// shorts_shelf. Detect the renderer class, class name, and reel endpoint keys
// before falling back to the printable protobuf data.
static BOOL rendererHasShortsEndpoint(id renderer) {
    if (!renderer) return NO;
    @try {
        for (NSString *key in @[@"reelWatchEndpoint", @"reelItemRenderer", @"shortsLockupViewModel"]) {
            if ([renderer valueForKey:key]) return YES;
        }
    } @catch (__unused NSException *exception) {
        return NO;
    }
    return NO;
}

static BOOL isShortsRenderer(id renderer) {
    if (!renderer) return NO;
    if ([renderer isKindOfClass:%c(YTIReelWatchEndpoint)]) return YES;

    Class reelItemRendererClass = objc_getClass("YTIReelItemRenderer");
    if (reelItemRendererClass && [renderer isKindOfClass:reelItemRendererClass]) return YES;
    if (containsShortsMarker(NSStringFromClass([renderer class]))) return YES;
    if (rendererHasShortsEndpoint(renderer)) return YES;

    NSString *description = [renderer description];
    if (containsShortsMarker(description) || containsWatchMoreShortsMarker(description)) return YES;
    if ([renderer isKindOfClass:%c(YTIElementRenderer)]) {
        NSString *printable = printableStringFromData(((YTIElementRenderer *)renderer).elementData);
        if (containsShortsMarker(printable) || containsWatchMoreShortsMarker(printable)) return YES;
    }
    return NO;
}

static void removeShortsItemsFromArray(NSMutableArray *items) {
    if (!items.count) return;
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
        if (isShortsRenderer(item)) [indexes addIndex:idx];
    }];
    [items removeObjectsAtIndexes:indexes];
}

static NSMutableArray <YTIItemSectionRenderer *> *filteredUpcomingStreamArray(NSArray <YTIItemSectionRenderer *> *array);

// Feed batches re-run the filters over every section already on screen. Sections
// are pointer-identified and their remove/keep decision is cached so only freshly
// appended sections pay for the protobuf description scans.
static NSMapTable *UYTFilterDecisionCache(BOOL upcoming) {
    static NSMapTable *shortsCache;
    static NSMapTable *upcomingCache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSPointerFunctionsOptions keyOptions = NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality;
        shortsCache = [[NSMapTable alloc] initWithKeyOptions:keyOptions
                                                valueOptions:NSPointerFunctionsStrongMemory
                                                    capacity:64];
        upcomingCache = [[NSMapTable alloc] initWithKeyOptions:keyOptions
                                                  valueOptions:NSPointerFunctionsStrongMemory
                                                      capacity:64];
    });
    return upcoming ? upcomingCache : shortsCache;
}

static BOOL UYTCachedFilterDecision(NSMapTable *cache, id sectionRenderer, BOOL *found) {
    @synchronized (cache) {
        NSNumber *decision = [cache objectForKey:sectionRenderer];
        if (decision) {
            if (found) *found = YES;
            return decision.boolValue;
        }
    }
    if (found) *found = NO;
    return NO;
}

static void UYTCacheFilterDecision(NSMapTable *cache, id sectionRenderer, BOOL remove) {
    @synchronized (cache) {
        [cache setObject:@(remove) forKey:sectionRenderer];
    }
}

static BOOL UYTFilterShortsSection(id sectionRenderer) {
    if ([sectionRenderer isKindOfClass:%c(YTIShelfRenderer)] ||
        [sectionRenderer isKindOfClass:%c(YTIItemSectionRenderer)]) {
        NSString *sectionDescription = [sectionRenderer description];
        if ([sectionDescription rangeOfString:@"shorts_shelf" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            containsWatchMoreShortsMarker(sectionDescription)) {
            return YES;
        }
    }
    if ([sectionRenderer isKindOfClass:%c(YTIShelfRenderer)]) {
        YTIShelfSupportedRenderers *content = ((YTIShelfRenderer *)sectionRenderer).content;
        removeShortsItemsFromArray(content.horizontalListRenderer.itemsArray);
        return NO;
    }
    if ([sectionRenderer isKindOfClass:%c(YTIItemSectionRenderer)]) {
        NSMutableArray *contents = ((YTIItemSectionRenderer *)sectionRenderer).contentsArray;
        removeShortsItemsFromArray(contents);
        return contents && contents.count == 0;
    }
    return isShortsRenderer(sectionRenderer);
}

// uYou's "Hide Shorts Cells" switch saves removeShortsCell. This filter only
// read hideShortsCells, which nothing sets, so it never ran (#1017).
static BOOL UYTHideShortsCells(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    return [defaults boolForKey:@"removeShortsCell"] || [defaults boolForKey:@"hideShortsCells"];
}

static NSMutableArray <YTIItemSectionRenderer *> *filteredShortsArray(NSArray <YTIItemSectionRenderer *> *array) {
    if (!UYTHideShortsCells() || !array) {
        return [array mutableCopy];
    }
    NSMutableArray *newArray = [array mutableCopy];
    NSMapTable *cache = UYTFilterDecisionCache(NO);
    NSMutableIndexSet *removeIndexes = [NSMutableIndexSet indexSet];
    [newArray enumerateObjectsUsingBlock:^(id sectionRenderer, NSUInteger idx, BOOL *stop) {
        BOOL found = NO;
        BOOL remove = UYTCachedFilterDecision(cache, sectionRenderer, &found);
        if (!found) {
            remove = UYTFilterShortsSection(sectionRenderer);
            UYTCacheFilterDecision(cache, sectionRenderer, remove);
        }
        if (remove) [removeIndexes addIndex:idx];
    }];
    [newArray removeObjectsAtIndexes:removeIndexes];
    return newArray;
}

%hook YTInnerTubeCollectionViewController
- (void)displaySectionsWithReloadingSectionControllerByRenderer:(id)renderer {
    if (UYTHideShortsCells() || IS_ENABLED(kHideUpcomingStreams)) {
        NSMutableArray *sectionRenderers = [self valueForKey:@"_sectionRenderers"];
        if (sectionRenderers && [sectionRenderers isKindOfClass:[NSArray class]]) {
            NSArray *filtered = filteredShortsArray(sectionRenderers);
            filtered = filteredUpcomingStreamArray(filtered);
            [self setValue:[filtered mutableCopy] forKey:@"_sectionRenderers"];
        }
    }
    %orig;
}

- (void)addSectionsFromArray:(NSArray <YTIItemSectionRenderer *> *)array {
    NSArray *filtered = array;
    if (UYTHideShortsCells() && filtered) {
        filtered = filteredShortsArray(filtered);
    }
    if (IS_ENABLED(kHideUpcomingStreams) && filtered) {
        filtered = filteredUpcomingStreamArray(filtered);
    }
    if (filtered != array && filtered) {
        %orig(filtered);
    } else {
        %orig;
    }
}
%end

// Hide Upcoming Streams (#479)
static BOOL containsUpcomingStreamMarker(NSString *string) {
    if (!IS_ENABLED(kHideUpcomingStreams) || !string.length) return NO;
    static NSArray<NSString *> *markers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        markers = @[
            @"upcomingEventData", @"upcoming_event_data", @"isUpcoming", @"is_upcoming",
            @"upcomingEvent", @"upcoming_event", @"scheduledStartTime", @"scheduled_start_time"
        ];
    });
    for (NSString *marker in markers) {
        if ([string rangeOfString:marker options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static BOOL isUpcomingStreamRenderer(id renderer) {
    if (!IS_ENABLED(kHideUpcomingStreams) || !renderer) return NO;
    NSString *description = [renderer description];
    if (containsUpcomingStreamMarker(description)) return YES;
    if ([renderer isKindOfClass:%c(YTIElementRenderer)]) {
        NSString *printable = printableStringFromData(((YTIElementRenderer *)renderer).elementData);
        if (containsUpcomingStreamMarker(printable)) return YES;
    }
    return NO;
}

static void removeUpcomingStreamItemsFromArray(NSMutableArray *items) {
    if (!IS_ENABLED(kHideUpcomingStreams) || !items.count) return;
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
        if (isUpcomingStreamRenderer(item)) [indexes addIndex:idx];
    }];
    [items removeObjectsAtIndexes:indexes];
}

static BOOL UYTFilterUpcomingSection(id sectionRenderer) {
    if ([sectionRenderer isKindOfClass:%c(YTIShelfRenderer)]) {
        YTIShelfSupportedRenderers *content = ((YTIShelfRenderer *)sectionRenderer).content;
        removeUpcomingStreamItemsFromArray(content.horizontalListRenderer.itemsArray);
        return isUpcomingStreamRenderer(sectionRenderer);
    }
    if ([sectionRenderer isKindOfClass:%c(YTIItemSectionRenderer)]) {
        NSMutableArray *contents = ((YTIItemSectionRenderer *)sectionRenderer).contentsArray;
        removeUpcomingStreamItemsFromArray(contents);
        return isUpcomingStreamRenderer(sectionRenderer) || (contents && contents.count == 0);
    }
    return isUpcomingStreamRenderer(sectionRenderer);
}

static NSMutableArray <YTIItemSectionRenderer *> *filteredUpcomingStreamArray(NSArray <YTIItemSectionRenderer *> *array) {
    if (!IS_ENABLED(kHideUpcomingStreams) || !array) return [array mutableCopy];
    NSMutableArray *newArray = [array mutableCopy];
    NSMapTable *cache = UYTFilterDecisionCache(YES);
    NSMutableIndexSet *removeIndexes = [NSMutableIndexSet indexSet];
    [newArray enumerateObjectsUsingBlock:^(id sectionRenderer, NSUInteger idx, BOOL *stop) {
        BOOL found = NO;
        BOOL remove = UYTCachedFilterDecision(cache, sectionRenderer, &found);
        if (!found) {
            remove = UYTFilterUpcomingSection(sectionRenderer);
            UYTCacheFilterDecision(cache, sectionRenderer, remove);
        }
        if (remove) [removeIndexes addIndex:idx];
    }];
    [newArray removeObjectsAtIndexes:removeIndexes];
    return newArray;
}

// Shorts Controls Overlay Options
static const void *UYTDownloadDialogHandledKey = &UYTDownloadDialogHandledKey;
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

    if ((IS_ENABLED(kHideBuySuperThanks)) && ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.suggested_action"])) {
        self.hidden = YES;
    }

// Hide Shorts Buttons when Paused - Clip, Download, Remix, Stats for Nerds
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

// Hide Header Links under Channel Profile - @arichornlover
    if ((IS_ENABLED(kHideChannelHeaderLinks)) && ([self.accessibilityIdentifier isEqualToString:@"eml.channel_header_links"])) {
        self.hidden = YES;
        self.opaque = YES;
        self.userInteractionEnabled = NO;
        [self sizeToFit];
        [self.superview layoutIfNeeded];
        [self setNeedsLayout];
        [self removeFromSuperview];
    }

// Completely Remove the Comment Section under the Video Player - @arichornlover
    if ((IS_ENABLED(kHideCommentSection)) && ([self.accessibilityIdentifier isEqualToString:@"id.ui.comments_entry_point_teaser"]
    || [self.accessibilityIdentifier isEqualToString:@"id.ui.comments_entry_point_simplebox"]
    || [self.accessibilityIdentifier isEqualToString:@"id.ui.video_metadata_carousel"]
    || [self.accessibilityIdentifier isEqualToString:@"id.ui.carousel_header"])) {
        self.hidden = YES;
        self.opaque = YES;
        self.userInteractionEnabled = NO;
        CGRect bounds = self.frame;
        bounds.size.height = 0;
        self.frame = bounds;
        [self.superview layoutIfNeeded];
        [self setNeedsLayout];
        [self removeFromSuperview];
    }

// Hide the Comment Section Previews under the Video Player - @arichornlover
    if ((IS_ENABLED(kHidePreviewCommentSection)) && ([self.accessibilityIdentifier isEqualToString:@"id.ui.comments_entry_point_teaser"])) {
        self.hidden = YES;
        self.opaque = YES;
        self.userInteractionEnabled = NO;
        CGRect bounds = self.frame;
        bounds.size.height = 0;
        self.frame = bounds;
        [self.superview layoutIfNeeded];
        [self setNeedsLayout];
        [self removeFromSuperview];
    }
}
%end

%hook YTReelWatchRootViewController
- (void)setPausedStateCarouselView {
    if (!IS_ENABLED(kHideSubscriptions)) {
        %orig;
    }
}
%end

// Red Subscribe Button + Hide the Button Containers under the Video Player - @arichornlover
// Hide the Button Containers - v20.02.3+ (still valid on current 21.x builds) - @arichornlover
%hook ELMContainerNode
- (void)layoutSubviews {
    %orig;

    NSString *desc = [self description];

// Red Subscribe Button - v20.02.3+ (still valid on current 21.x builds) - @arichornlover
    if ([desc containsString:@"eml.compact_subscribe_button"] && IS_ENABLED(kRedSubscribeButton)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self applyRedColorToSubscribeButton:self];
        });
    }
// Hide the Button Containers under the Video Player - v20.02.3+ (still valid on current 21.x builds) - @arichornlover
    if (IS_ENABLED(kHideButtonContainers)) {
        if ([desc containsString:@"id.video.like.button"] ||
            [desc containsString:@"id.video.dislike.button"] ||
            [desc containsString:@"id.video.share.button"] ||
            [desc containsString:@"id.video.remix.button"] ||
            [desc containsString:@"id.ui.add_to.offline.button"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self hideMatchingSubviews:self];
            });
        }
    }
}
- (void)applyRedColorToSubscribeButton:(id)view {
    if (!view) return;

    NSString *desc = [view description];
    if ([desc containsString:@"eml.compact_subscribe_button"]) {
        if ([view respondsToSelector:@selector(setBackgroundColor:)]) {
            [view setBackgroundColor:[UIColor redColor]];
        }
    }
    if ([view respondsToSelector:@selector(subviews)]) {
        for (id subview in [view subviews]) {
            [self applyRedColorToSubscribeButton:subview];
        }
    }
}
- (void)hideMatchingSubviews:(id)view {
    if (!view) return;

    if ([view respondsToSelector:@selector(subviews)]) {
        for (id subview in [view subviews]) {
            NSString *desc = [subview description];

            if ([desc containsString:@"id.video.like.button"] ||
                [desc containsString:@"id.video.dislike.button"] ||
                [desc containsString:@"id.video.share.button"] ||
                [desc containsString:@"id.video.remix.button"] ||
                [desc containsString:@"id.ui.add_to.offline.button"]) {
                if ([subview respondsToSelector:@selector(setHidden:)]) {
                    [subview setHidden:YES];
                }
            } else {
                [self hideMatchingSubviews:subview];
            }
        }
    }
}
%end

%end

// App Settings Overlay Options moved to Sources/Core/AppSettingsOverlayOptions.xm

// Miscellaneous

// Hide Home Tab - @bhackel
%group gHideHomeTab
%hook YTPivotBarView
- (void)setRenderer:(YTIPivotBarRenderer *)renderer {
    UYTDebugInfo(@"bhackel: setting renderer");
    NSUInteger indexToRemove = -1;
    NSMutableArray <YTIPivotBarSupportedRenderers *> *itemsArray = renderer.itemsArray;
    UYTDebugInfo(@"bhackel: starting loop");
// Iterate over each renderer item
    for (NSUInteger i = 0; i < itemsArray.count; i++) {
        UYTDebugInfo(@"bhackel: iterating index %lu", (unsigned long)i);
        YTIPivotBarSupportedRenderers *item = itemsArray[i];
        UYTDebugInfo(@"bhackel: checking identifier");
// Check if this is the home tab button
        YTIPivotBarItemRenderer *pivotBarItemRenderer = item.pivotBarItemRenderer;
        NSString *pivotIdentifier = pivotBarItemRenderer.pivotIdentifier;
        if ([pivotIdentifier isEqualToString:@"FEwhat_to_watch"]) {
            UYTDebugInfo(@"bhackel: removing home tab button");
// Remove the home tab button
            indexToRemove = i;
            break;
        }
    }
    if (indexToRemove != -1) {
        [itemsArray removeObjectAtIndex:indexToRemove];
    }
    %orig;
}
%end
%end

// Auto-Hide Home Bar
%group gAutoHideHomeBar
%hook UIViewController
- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}
%end
%end

// Disable hints
%group gDisableHints
%hook YTSettings
- (BOOL)areHintsDisabled {
	return YES;
}
- (void)setHintsDisabled:(BOOL)arg1 {
    %orig(
        YES
    );
}
%end
%hook YTUserDefaults
- (BOOL)areHintsDisabled {
	return YES;
}
- (void)setHintsDisabled:(BOOL)arg1 {
    %orig(
        YES
    );
}
%end
%end

// Keep the top navigation header visible while scrolling.
%group gStickNavigationBar
%hook YTHeaderView
- (BOOL)stickyNavHeaderEnabled { return YES; }
%end
%end

// Hide the Chip Bar (Upper Bar) in Home feed
%group gHideChipBar
%hook YTMySubsFilterHeaderView
- (void)setChipFilterView:(id)arg1 {}
%end

%hook YTHeaderContentComboView
- (void)enableSubheaderBarWithView:(id)arg1 {}
%end

%hook YTHeaderContentComboView
- (void)setFeedHeaderScrollMode:(int)arg1 {
    %orig(
        0
    );
}
%end

%end

%group gSection13

// Hide "Play next in queue" (upstream uYouPlus fix reference: qnblackcat/uYouPlus#1138)
%hook YTMenuItemVisibilityHandler
- (BOOL)shouldShowServiceItemRenderer:(YTIMenuConditionalServiceItemRenderer *)renderer {
    if (IS_ENABLED(kHidePlayNextInQueue) && renderer.icon.iconType == YT_QUEUE_PLAY_NEXT) {
        return NO;
    }
    return %orig;
}
%end

%hook YTMenuItemVisibilityHandlerImpl
- (BOOL)shouldShowServiceItemRenderer:(YTIMenuConditionalServiceItemRenderer *)renderer {
    if (IS_ENABLED(kHidePlayNextInQueue) && renderer.icon.iconType == YT_QUEUE_PLAY_NEXT) {
        return NO;
    }
    return %orig;
}
%end

%end

// Hide the Videos under the Video Player - @Dayanch96 & @arichornlover
%group gNoRelatedWatchNexts
%hook YTWatchNextResultsViewController
- (void)setVisibleSections:(NSInteger)arg1 {
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad && UIInterfaceOrientationIsLandscape([UIApplication sharedApplication].statusBarOrientation)) {
// Don't hide Videos under the Video Player if iPad is in Landscape mode to prevent conflicts
        return;
    } else {
        arg1 = 1;
        %orig(
            arg1
        );
    }
}
%end
%end

// Hide Videos when in Fullscreen - @arichornlover
%group gNoVideosInFullscreen
%hook YTFullscreenEngagementOverlayView
- (void)setRelatedVideosView:(id)view {
}
- (void)updateRelatedVideosViewSafeAreaInsets {
}
- (id)relatedVideosView {
    return nil;
}
%end

%hook YTFullscreenEngagementOverlayController
- (void)setRelatedVideosVisible:(BOOL)visible {
}
- (BOOL)relatedVideosPeekingEnabled {
    return NO;
}
%end
%end

// Force iPhone Layout - @arichornlover
// Modernized for current iOS/iPadOS + YouTube:
//  - Removed the old private UIKit hooks (UIStatusBarStyleAttributes, UIKBTree,
//    UIKBRenderer). Their orientation-dependent, ABI-fragile return values could
//    disagree with UIDevice and wedge YouTube's startup (stuck on the logo).
//  - Uses only the public UIDevice.userInterfaceIdiom API (the same signal
//    YouTube uses for iPhone/iPad layout decisions). No private classes, no
//    trait overrides, no orientation hacks.
//  - Captures the real device idiom once at %ctor before installing hooks.
//  - Boot guard: if the app fails to finish launching while this is enabled, the
//    next launch auto-disables the toggle and skips the hook so the user is not
//    stuck on the YouTube logo. This makes the experimental toggle recoverable.
// NOTE: This spoofs layout idiom only; it cannot reproduce Apple's system-level
// "iPhone compatibility mode" (smaller screen/canvas). It is iPad-only.
static BOOL UYTRealDeviceIsPad = NO;

static inline BOOL UYTForceIPhoneLayoutEnabled(void) {
    return UYTRealDeviceIsPad && IS_ENABLED(kiPhoneLayout);
}

static void UYTForceIPhoneLayoutMarkBootPending(BOOL pending) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:pending forKey:kUYTForceIPhoneLayoutBootPending];
    [defaults synchronize];
}

static BOOL UYTForceIPhoneLayoutConsumeBootGuard(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![defaults boolForKey:kiPhoneLayout]) {
        [defaults setBool:NO forKey:kUYTForceIPhoneLayoutBootPending];
        [defaults synchronize];
        return NO;
    }
    if ([defaults boolForKey:kUYTForceIPhoneLayoutBootPending]) {
        // Previous launch never completed while this was enabled; disable it so
        // the user can boot and turn it off/on intentionally.
        [defaults setBool:NO forKey:kiPhoneLayout];
        [defaults setBool:NO forKey:kUYTForceIPhoneLayoutBootPending];
        [defaults synchronize];
        UYTDebugWarn(@"Force iPhone Layout: previous launch did not complete; auto-disabled for safety.");
        return NO;
    }
    return YES;
}

static void UYTForceIPhoneLayoutClearBootPendingAfterLaunch(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UYTForceIPhoneLayoutMarkBootPending(NO);
    });
}

%group giPhoneLayout
%hook UIDevice
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    if (UYTForceIPhoneLayoutEnabled()) {
        return UIUserInterfaceIdiomPhone;
    }
    return %orig;
}
%end
%end

// Hide Indicators - @Dayanch96 & @arichornlover
%group gHideSubscriptionsNotificationBadge
%hook YTPivotBarIndicatorView
- (void)didMoveToWindow {
    [self setHidden:YES];
    %orig;
}
- (void)setFillColor:(id)arg1 {
    %orig(
        [UIColor clearColor]
    );
}
- (void)setBorderColor:(id)arg1 {
    %orig(
        [UIColor clearColor]
    );
}
%end
%hook YTCountView
- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
}
%end
%end

#pragma mark - [4] Constructor
// YouTube 21.50.4 moved the duration label to WatchTimestampView.
// iSponsorBlock still asks the player bar for it when showing the adjusted time.
@interface YTInlinePlayerBarContainerView (UYETimestamp)
@property (nonatomic, readonly) UIView *timestampGestureView;
@end

static UILabel *UYEDurationLabel(YTInlinePlayerBarContainerView *bar, SEL _cmd) {
    if (![bar respondsToSelector:@selector(timestampGestureView)]) return nil;
    id timestamp = bar.timestampGestureView;
    return [timestamp respondsToSelector:@selector(durationLabel)] ? [timestamp durationLabel] : nil;
}

%ctor {
    Class playerBar = %c(YTInlinePlayerBarContainerView);
    if (playerBar && ![playerBar instancesRespondToSelector:@selector(durationLabel)]) {
        class_addMethod(playerBar, @selector(durationLabel), (IMP)UYEDurationLabel, "@@:");
    }

    Class coldConfig = %c(YTColdConfig);
    SEL hideLabels = NSSelectorFromString(@"mainAppCoreClientIosHideLabelsOnFloatyBars");
    if ([coldConfig instancesRespondToSelector:hideLabels]) {
        MSHookMessageEx(coldConfig, hideLabels, (IMP)UYEHideFloatyLabels, (IMP *)&UYEOriginalHideFloatyLabels);
    }

// Load uYou first so its functions are available for hooks.
// dlopen([[NSString stringWithFormat:@"%@/Frameworks/uYou.dylib", [[NSBundle mainBundle] bundlePath]] UTF8String], RTLD_LAZY);
    %init;
    %init(gAlwaysOn);
    %init(gMisc1);
    %init(gMisc1b);
    %init(gMisc1c);
    %init(gMisc2);
    %init(gMisc3);
    %init(gSection5);
    %init(gSection6);
    %init(gSection7);
    %init(gSection8);
    %init(gSection9);
    %init(gSection10);
    %init(gSection11);
    %init(gSection12);
    %init(gSection13);

    if (IS_ENABLED(kYTMiniPlayer)) {
        %init(gYTMiniPlayerEnabler);
    }
    if (IS_ENABLED(kHideYouTubeLogo)) {
        %init(gHideYouTubeLogo);
    }
    if (IS_ENABLED(kCenterYouTubeLogo)) {
        %init(gCenterYouTubeLogo);
    }
// gShowNotificationsTab - initialized in Sources/NotificationsTab.xm
    if (IS_ENABLED(kHideSubscriptionsNotificationBadge)) {
        %init(gHideSubscriptionsNotificationBadge);
    }
    if (IS_ENABLED(kHideOverlayDarkBackground)) {
        %init(gHideOverlayDarkBackground);
    }
    if (IS_ENABLED(kHideVideoPlayerShadowOverlayButtons)) {
        %init(gHideVideoPlayerShadowOverlayButtons);
    }
    if (IS_ENABLED(kDisableHints)) {
        %init(gDisableHints);
    }
    if (IS_ENABLED(kRedProgressBar)) {
        %init(gRedProgressBar);
    }
    Class headerViewClass = %c(YTHeaderView);
    if (IS_ENABLED(kStickNavigationBar) && headerViewClass &&
        [headerViewClass instancesRespondToSelector:@selector(stickyNavHeaderEnabled)]) {
        %init(gStickNavigationBar);
    }
    if (IS_ENABLED(kHideChipBar)) {
        %init(gHideChipBar);
    }
    if (IS_ENABLED(kPortraitFullscreen)) {
        %init(gPortraitFullscreen);
    }
    if (IS_ENABLED(kFullscreenToTheRight)) {
        %init(gFullscreenToTheRight);
    }
    if (IS_ENABLED(kDisableFullscreenButton)) {
        %init(gHideFullscreenButton);
    }
    if (IS_ENABLED(kHideFullscreenActions)) {
        %init(hideFullscreenActions);
    }
    // Capture the real device idiom before installing any idiom hooks.
    UYTRealDeviceIsPad = ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad);
    if (UYTRealDeviceIsPad && IS_ENABLED(kiPhoneLayout) && UYTForceIPhoneLayoutConsumeBootGuard()) {
        UYTForceIPhoneLayoutMarkBootPending(YES);
        %init(giPhoneLayout);
        UYTForceIPhoneLayoutClearBootPendingAfterLaunch();
    }
    if (IS_ENABLED(kStockVolumeHUD)) {
        %init(gStockVolumeHUD);
    }
    if (IS_ENABLED(kHideHeatwaves)) {
        %init(gHideHeatwaves);
    }
    if (IS_ENABLED(kHideRelatedWatchNexts)) {
        %init(gNoRelatedWatchNexts);
    }
    if (IS_ENABLED(kHideVideosInFullscreen)) {
        %init(gNoVideosInFullscreen);
    }
    if (IS_ENABLED(kDisableAmbientMode)) {
        %init(gDisableAmbientMode);
    }
    // App Settings Overlay section hiding is initialized in Sources/Core/AppSettingsOverlayOptions.xm
    if (IS_ENABLED(kYTTapToSeek)) {
        %init(gYTTapToSeek);
    }
    if (IS_ENABLED(kHidePremiumPromos)) {
        %init(gHidePremiumPromos);
    }
    if (IS_ENABLED(kDisablePullToFull)) {
        %init(gDisablePullToFull);
    }
    if (IS_ENABLED(kHideHomeTab)) {
        %init(gHideHomeTab);
    }
    if (IS_ENABLED(kAutoHideHomeBar)) {
        %init(gAutoHideHomeBar);
    }
    if (IS_ENABLED(kShortsQualityPicker)) {
        %init(gShortsQualityPicker);
    }
    if (IS_ENABLED(kDisableResumeToShorts)) {
        %init(gDisableResumeToShorts);
    }

// Change the default value of some options
    NSArray *allKeys = [[[NSUserDefaults standardUserDefaults] dictionaryRepresentation] allKeys];
    if (![allKeys containsObject:kHidePlayNextInQueue]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kHidePlayNextInQueue];
    }
    if (![allKeys containsObject:@"relatedVideosAtTheEndOfYTVideos"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"relatedVideosAtTheEndOfYTVideos"];
    }
    if (![allKeys containsObject:@"shortsProgressBar"]) {
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"shortsProgressBar"];
    }
    if (![allKeys containsObject:@"RYD-ENABLED"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"RYD-ENABLED"];
    }
    if (![allKeys containsObject:@"YouPiPEnabled"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"YouPiPEnabled"];
    }
    if (![allKeys containsObject:kReplaceYTDownloadWithuYou]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kReplaceYTDownloadWithuYou];
    }
// uYouAdBlockingWorkaroundLite + uYouAdBlockingWorkaround are initialized in Features/AdBlocking.xm.
    if (![allKeys containsObject:kAdBlockWorkaroundLite]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kAdBlockWorkaroundLite];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kAdBlockWorkaround];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"removeYouTubeAds"];
    }
    if (![allKeys containsObject:kAdBlockWorkaround]) {
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kAdBlockWorkaroundLite];
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kAdBlockWorkaround];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"removeYouTubeAds"];
    }
// Legacy uYou 3.0.3 setting: No Suggested Videos at The Video End
// Set default to allow autoplay; the user can disable it later
    if (![allKeys containsObject:@"noSuggestedVideoAtEnd"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"noSuggestedVideoAtEnd"];
    }
}

