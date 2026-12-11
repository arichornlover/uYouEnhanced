#import "uYouPlusPatches.h"
#import <dlfcn.h>
#import <fcntl.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>
#if defined(__has_feature) && __has_feature(ptrauth_calls)
#import <ptrauth.h>
#define UYT_CALLER_ADDR() ptrauth_strip(__builtin_return_address(0), ptrauth_key_return_address)
#else
#define UYT_CALLER_ADDR() __builtin_return_address(0)
#endif

#define YT_BUNDLE_ID @"com.google.ios.youtube"
#define YT_NAME @"YouTube"

// iOS itself has to see the real bundle ID, or it refuses to ask for notifications on
// sideloaded installs (#1037). Only code inside the app gets the fake one.
static char gMainBundlePrefix[PATH_MAX];
static size_t gMainBundlePrefixLen = 0;

static const char *UYTStripPrivatePrefix(const char *path) {
    if (path && strncmp(path, "/private/", 9) == 0) {
        return path + 8;
    }
    return path;
}

static void UYTInitMainBundlePrefix(void) {
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    if (!bundlePath.length) return;
    const char *rawPath = bundlePath.fileSystemRepresentation;
    if (!rawPath) return;

    char resolvedPath[PATH_MAX];
    const char *basePath = realpath(rawPath, resolvedPath) ? resolvedPath : rawPath;
    const char *normPath = UYTStripPrivatePrefix(basePath);
    size_t len = strlen(normPath);
    while (len > 1 && normPath[len - 1] == '/') {
        len--;
    }
    if (len + 2 > sizeof(gMainBundlePrefix)) return;
    memcpy(gMainBundlePrefix, normPath, len);
    gMainBundlePrefix[len] = '/';
    gMainBundlePrefix[len + 1] = '\0';
    gMainBundlePrefixLen = len + 1;
}

static BOOL UYTIsCallerInMainBundle(void *returnAddress) {
    if (!returnAddress || gMainBundlePrefixLen == 0) return NO;
    Dl_info info = {0};
    if (dladdr(returnAddress, &info) == 0 || !info.dli_fname) return NO;
    const char *callerPath = UYTStripPrivatePrefix(info.dli_fname);
    return strncmp(callerPath, gMainBundlePrefix, gMainBundlePrefixLen) == 0;
}

static NSString *accessGroupID() {
    NSDictionary *query = [NSDictionary dictionaryWithObjectsAndKeys:
                           (__bridge NSString *)kSecClassGenericPassword, (__bridge NSString *)kSecClass,
                           @"bundleSeedID", kSecAttrAccount,
                           @"", kSecAttrService,
                           (id)kCFBooleanTrue, kSecReturnAttributes,
                           nil];
    CFDictionaryRef result = nil;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, (CFTypeRef *)&result);
    if (status == errSecItemNotFound) {
        status = SecItemAdd((__bridge CFDictionaryRef)query, (CFTypeRef *)&result);
        if (status != errSecSuccess) {
            return nil;
        }
    }
    NSString *accessGroup = [(__bridge NSDictionary *)result objectForKey:(__bridge NSString *)kSecAttrAccessGroup];
    return accessGroup;
}

@interface MPNowPlayingInfoCenter : NSObject
@property (nonatomic, copy) NSDictionary *nowPlayingInfo;
+ (MPNowPlayingInfoCenter *)defaultCenter;
@end

# pragma mark - YouTube patches

// uYou overrides these methods too, after us. So this starts once the app launches, to run before
// uYou's version, and asks CoreFoundation for the real values, which nobody overrides.
static id UYTRealInfo(NSString *key) {
    return (__bridge id)CFBundleGetValueForInfoDictionaryKey(CFBundleGetMainBundle(), (__bridge CFStringRef)key);
}

static BOOL UYTIsSpoofedKey(NSString *key) {
    return [key isEqualToString:@"CFBundleIdentifier"] || [key isEqualToString:@"CFBundleDisplayName"] || [key isEqualToString:@"CFBundleName"];
}

%group gRealBundleID
%hook NSBundle
- (NSString *)bundleIdentifier {
    if ([self isEqual:NSBundle.mainBundle] && !UYTIsCallerInMainBundle(UYT_CALLER_ADDR()))
        return UYTRealInfo(@"CFBundleIdentifier");
    return %orig;
}
- (NSDictionary *)infoDictionary {
    if (![self isEqual:NSBundle.mainBundle] || UYTIsCallerInMainBundle(UYT_CALLER_ADDR()))
        return %orig;
    NSMutableDictionary *info = [%orig mutableCopy];
    for (NSString *key in info.allKeys)
        if (UYTIsSpoofedKey(key)) info[key] = UYTRealInfo(key);
    return info;
}
- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (UYTIsSpoofedKey(key) && [self isEqual:NSBundle.mainBundle] && !UYTIsCallerInMainBundle(UYT_CALLER_ADDR()))
        return UYTRealInfo(key);
    return %orig;
}
%end
%end

%group gBeforeLaunch
%hook YTAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    UYTInitMainBundlePrefix();
    if (gMainBundlePrefixLen) %init(gRealBundleID);
    return %orig;
}
%end
%end

%group gPatches

%hook NSBundle
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier {
    if ([identifier isEqualToString:YT_BUNDLE_ID])
        return NSBundle.mainBundle;
    return %orig(
        identifier
    );
}
- (NSString *)bundleIdentifier {
    if ([self isEqual:NSBundle.mainBundle])
        return YT_BUNDLE_ID;
    return %orig;
}
- (NSDictionary *)infoDictionary {
    NSDictionary *dict = %orig;
    if (![self isEqual:NSBundle.mainBundle])
        return %orig;
    NSMutableDictionary *info = [dict mutableCopy];
    if (info[@"CFBundleIdentifier"]) info[@"CFBundleIdentifier"] = YT_BUNDLE_ID;
    if (info[@"CFBundleDisplayName"]) info[@"CFBundleDisplayName"] = YT_NAME;
    if (info[@"CFBundleName"]) info[@"CFBundleName"] = YT_NAME;
    return info;
}
- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (![self isEqual:NSBundle.mainBundle])
        return %orig;
    if ([key isEqualToString:@"CFBundleIdentifier"])
        return YT_BUNDLE_ID;
    if ([key isEqualToString:@"CFBundleDisplayName"] || [key isEqualToString:@"CFBundleName"])
        return YT_NAME;
    return %orig;
}
%end

%hook YTDataUtils
+ (NSMutableDictionary *)spamSignalsDictionary {
    return [@{ @"ms": @"" } mutableCopy];
}
+ (NSMutableDictionary *)spamSignalsDictionaryWithoutIDFA {
    return [@{} mutableCopy];
}
%end

%hook YTHotConfig
- (BOOL)disableAfmaIdfaCollection { return NO; }
%end

%hook YTMainAppVideoPlayerOverlayViewController
- (void)updateRelatedVideos {
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"relatedVideosAtTheEndOfYTVideos"]) {
        %orig;
    }
}
%end

typedef NS_ENUM(NSInteger, ShareEntityType) {
    ShareEntityFieldVideo     = 1,
    ShareEntityFieldPlaylist  = 2,
    ShareEntityFieldChannel   = 3,
    ShareEntityFieldPost      = 6,
    ShareEntityFieldClip      = 8,
    ShareEntityFieldShortFlag = 10
};

static inline NSString *extractIdWithFormat(GPBUnknownFields *fields, NSInteger fieldNumber, NSString *format) {
    NSArray<GPBUnknownField *> *fieldArray = [fields fields:fieldNumber];
    if ([fieldArray count] != 1)
        return nil;
    NSString *value = [[NSString alloc] initWithData:[fieldArray firstObject].lengthDelimited encoding:NSUTF8StringEncoding];
    return [NSString stringWithFormat:format, value];
}

static NSString *extractUrlFromFields(GPBUnknownFields *fields) {
    NSString *shareUrl;

    NSArray<GPBUnknownField *> *shareEntityClip = [fields fields:ShareEntityFieldClip];
    if ([shareEntityClip count] == 1) {
        GPBMessage *clipMessage = [%c(GPBMessage) parseFromData:[shareEntityClip firstObject].lengthDelimited error:nil];
        shareUrl = extractIdWithFormat([[%c(GPBUnknownFields) alloc] initFromMessage:clipMessage], 1, @"https://youtube.com/clip/%@");
    }

    if (!shareUrl)
        shareUrl = extractIdWithFormat(fields, ShareEntityFieldChannel, @"https://youtube.com/channel/%@");

    if (!shareUrl)
        shareUrl = extractIdWithFormat(fields, ShareEntityFieldPost, @"https://youtube.com/post/%@");

    if (!shareUrl) {
        shareUrl = extractIdWithFormat(fields, ShareEntityFieldPlaylist, @"%@");
        if (shareUrl) {
            if (![shareUrl hasPrefix:@"PL"] && ![shareUrl hasPrefix:@"FL"])
                shareUrl = [shareUrl stringByAppendingString:@"&playnext=1"];
            shareUrl = [@"https://youtube.com/playlist?list=" stringByAppendingString:shareUrl];
        }
    }

    if (!shareUrl) {
        NSString *format = ([fields fields:ShareEntityFieldShortFlag].count > 0) ? @"https://youtube.com/shorts/%@" : @"https://youtube.com/watch?v=%@";
        shareUrl = extractIdWithFormat(fields, ShareEntityFieldVideo, format);
    }

    return shareUrl;
}

static NSString *extractUrlFromDescription(NSString *desc) {
    NSRegularExpression *regex;
    NSTextCheckingResult *match;

    regex = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\b%ld: \"([^\"]+)\"", (long)ShareEntityFieldChannel] options:0 error:nil];
    match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (match) return [NSString stringWithFormat:@"https://youtube.com/channel/%@", [desc substringWithRange:[match rangeAtIndex:1]]];

    regex = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\b%ld: \"([^\"]+)\"", (long)ShareEntityFieldPost] options:0 error:nil];
    match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (match) return [NSString stringWithFormat:@"https://youtube.com/post/%@", [desc substringWithRange:[match rangeAtIndex:1]]];

    regex = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\b%ld: \"([^\"]+)\"", (long)ShareEntityFieldPlaylist] options:0 error:nil];
    match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (match) {
        NSString *playlistId = [desc substringWithRange:[match rangeAtIndex:1]];
        if (![playlistId hasPrefix:@"PL"] && ![playlistId hasPrefix:@"FL"])
            playlistId = [playlistId stringByAppendingString:@"&playnext=1"];
        return [NSString stringWithFormat:@"https://youtube.com/playlist?list=%@", playlistId];
    }

    regex = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\b%ld: \"([^\"]+)\"", (long)ShareEntityFieldVideo] options:0 error:nil];
    match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (match) return [NSString stringWithFormat:@"https://youtube.com/watch?v=%@", [desc substringWithRange:[match rangeAtIndex:1]]];

    return nil;
}

static BOOL showNativeShareSheet(NSString *serializedShareEntity, UIView *sourceView) {
    GPBMessage *shareEntity = [%c(GPBMessage) deserializeFromString:serializedShareEntity];
    if (!shareEntity) return NO;

    NSString *shareUrl;
    GPBUnknownFields *fields = [[%c(GPBUnknownFields) alloc] initFromMessage:shareEntity];

    if (fields && [fields count] > 0)
        shareUrl = extractUrlFromFields(fields);
    else
        shareUrl = extractUrlFromDescription([shareEntity description]);

    if (!shareUrl) return NO;

    UIActivityViewController *activityViewController = [[UIActivityViewController alloc] initWithActivityItems:@[shareUrl] applicationActivities:nil];
    activityViewController.excludedActivityTypes = @[UIActivityTypeAssignToContact, UIActivityTypePrint];

    UIViewController *topViewController = [%c(YTUIUtils) topViewControllerForPresenting];
    if (activityViewController.popoverPresentationController) {
        if (sourceView) {
            activityViewController.popoverPresentationController.sourceView = sourceView;
            activityViewController.popoverPresentationController.sourceRect = [sourceView convertRect:sourceView.bounds toView:topViewController.view];
        } else {
            activityViewController.popoverPresentationController.sourceView = topViewController.view;
            CGFloat w = [UIScreen mainScreen].bounds.size.width;
            CGFloat h = [UIScreen mainScreen].bounds.size.height;
            activityViewController.popoverPresentationController.sourceRect = CGRectMake(w / 2.0, h, 0, 0);
        }
    }
    [topViewController presentViewController:activityViewController animated:YES completion:nil];
    return YES;
}

%hook ELMPBShowActionSheetCommand
- (void)executeWithCommandContext:(ELMCommandContext *)context handler:(id)handler {
    NSString *desc = [self description];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"serialized_share_entity: \"([^\"]+)\"" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (!match) return %orig;

    NSString *serializedShareEntity = [desc substringWithRange:[match rangeAtIndex:1]];
    UIView *fromView;
    if ([context.context respondsToSelector:@selector(fromView)])
        fromView = context.context.fromView;

    if (!showNativeShareSheet(serializedShareEntity, fromView))
        return %orig;
}
%end

%hook YTShareEntityEndpointCommandHandler
- (void)executeWithCommand:(YTICommand *)command entry:(id)entry fromView:(UIView *)fromView sender:(id)sender {
    NSString *desc = [command description];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"serialized_share_entity: \"([^\"]+)\"" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:desc options:0 range:NSMakeRange(0, desc.length)];
    if (!match) return %orig;

    NSString *serializedShareEntity = [desc substringWithRange:[match rangeAtIndex:1]];
    if (!showNativeShareSheet(serializedShareEntity, fromView))
        return %orig;
}
%end

%end

%group gSideloadingPatches
%hook NSFileManager
- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier {
    if (groupIdentifier != nil) {
        NSArray *paths = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask];
        NSURL *documentsURL = [paths lastObject];
        return [documentsURL URLByAppendingPathComponent:@"AppGroup"];
    }
    return %orig(
        groupIdentifier
    );
}
%end

%hook YTPlayerOverlayManager
%property (nonatomic, assign) float currentPlaybackRate;

%new
- (void)setCurrentPlaybackRate:(float)rate {
    if (![self respondsToSelector:@selector(varispeedSwitchController:didSelectRate:)])
        return;
    id varispeed = [self respondsToSelector:@selector(varispeedController)] ? [self varispeedController] : nil;
    if (!varispeed)
        return;
    @try {
        [self varispeedSwitchController:varispeed didSelectRate:rate];
    } @catch (NSException *e) {
    }
}

%new
- (void)setPlaybackRate:(float)rate {
    if (![self respondsToSelector:@selector(varispeedSwitchController:didSelectRate:)])
        return;
    id varispeed = [self respondsToSelector:@selector(varispeedController)] ? [self varispeedController] : nil;
    if (!varispeed)
        return;
    @try {
        [self varispeedSwitchController:varispeed didSelectRate:rate];
    } @catch (NSException *e) {
    }
}
%end

%hook YTVersionUtils
+ (NSString *)appName { return YT_NAME; }
+ (NSString *)appID { return YT_BUNDLE_ID; }
%end

%hook GCKBUtils
+ (NSString *)appIdentifier { return YT_BUNDLE_ID; }
%end

%hook GPCDeviceInfo
+ (NSString *)bundleId { return YT_BUNDLE_ID; }
%end

%hook OGLBundle
+ (NSString *)shortAppName { return YT_NAME; }
%end

%hook GVROverlayView
+ (NSString *)appName { return YT_NAME; }
%end

%hook OGLPhenotypeFlagServiceImpl
- (NSString *)bundleId { return YT_BUNDLE_ID; }
%end

%hook APMAEU
+ (BOOL)isFAS { return YES; }
%end

%hook GULAppEnvironmentUtil
+ (BOOL)isFromAppStore { return YES; }
%end

%hook SSOClientLogin
+ (NSString *)defaultSourceString { return YT_BUNDLE_ID; }
%end

%hook SSOConfiguration
- (id)initWithClientID:(id)clientID supportedAccountServices:(id)supportedAccountServices {
    self = %orig;
    [self setValue:YT_NAME forKey:@"_shortAppName"];
    [self setValue:YT_BUNDLE_ID forKey:@"_applicationIdentifier"];
    return self;
}
%end

%hook YTHotConfig
- (BOOL)clientInfraClientConfigIosEnableFillingEncodedHacksInnertubeContext { return NO; }
%end

%hook SSOKeychainHelper
+ (id)accessGroup { return accessGroupID(); }
+ (id)sharedAccessGroup { return accessGroupID(); }
%end

%hook SSOFolsomKeychainUtils
- (id)sharedAccessGroup { return accessGroupID(); }
%end

%hook GULKeychainStorage
- (void)getObjectForKey:(id)key objectClass:(Class)objectClass accessGroup:(id)accessGroup completionHandler:(id)handler {
    accessGroup = accessGroupID();
    %orig(
        key,
        objectClass,
        accessGroup,
        handler
    );
}
- (void)setObject:(id)object forKey:(id)key accessGroup:(id)accessGroup completionHandler:(id)handler {
    accessGroup = accessGroupID();
    %orig(
        object,
        key,
        accessGroup,
        handler
    );
}
- (void)removeObjectForKey:(id)key accessGroup:(id)accessGroup completionHandler:(id)handler {
    accessGroup = accessGroupID();
    %orig(
        key,
        accessGroup,
        handler
    );
}
- (void)getObjectFromKeychainForKey:(id)key objectClass:(Class)objectClass accessGroup:(id)accessGroup completionHandler:(id)handler {
    accessGroup = accessGroupID();
    %orig(
        key,
        objectClass,
        accessGroup,
        handler
    );
}
- (id)keychainQueryWithKey:(id)key accessGroup:(id)accessGroup {
    accessGroup = accessGroupID();
    return %orig(
        key,
        accessGroup
    );
}
%end

%hook GNPEncryptionConfiguration
- (id)initWithKeychainAccessGroup:(id)arg {
    arg = accessGroupID();
    return %orig(
        arg
    );
}
- (id)keychainAccessGroup { return accessGroupID(); }
%end

%hook FIRInstallationsStore
- (id)initWithSecureStorage:(id)arg1 accessGroup:(id)arg2 {
    arg2 = accessGroupID();
    return %orig(
        arg1,
        arg2
    );
}
- (id)accessGroup { return accessGroupID(); }
%end

%hook CHMConfiguration
- (void)setKeychainAccessGroup:(id)arg {
    arg = accessGroupID();
    %orig(
        arg
    );
}
- (id)keychainAccessGroup { return accessGroupID(); }
%end

%end

%group gDynamicIslandFix
%hook MPNowPlayingInfoCenter
- (void)setNowPlayingInfo:(NSDictionary *)info {
    UIApplication *app = [UIApplication sharedApplication];
    BOOL isActive = (app != nil && app.applicationState == UIApplicationStateActive);
    if (info != nil && isActive) {
        return;
    }
    %orig;
}
%end
%end

%group gNotificationFix
%hook UNUserNotificationCenter
+ (id)currentNotificationCenter {
    id center = %orig;
    if ([center respondsToSelector:@selector(setNotificationCategories:)]) {
    }
    return center;
}
%end
%end

static BOOL UYTIsJailbroken(void) {
    static BOOL result = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        result = ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"]) ||
                 ([[NSFileManager defaultManager] fileExistsAtPath:@"/.bootstrapped"]) ||
                 (objc_getClass("LSApplicationWorkspace") != NULL && access("/Applications", F_OK) == 0);
    });
    return result;
}

%ctor {
    %init;
    %init(gPatches);
    %init(gBeforeLaunch);
    %init(gSideloadingPatches);
    %init(gNotificationFix);
    BOOL diFixEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:kEnableDynamicIslandFix];
    if (!UYTIsJailbroken() && diFixEnabled) {
        %init(gDynamicIslandFix);

        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:[NSOperationQueue mainQueue]
                   usingBlock:^(NSNotification *note) {
            @try {
                [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
            } @catch (NSException *e) {}
        }];
    }

    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"automaticallyCheckForUpdates"];

    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"showedWelcomeVC"];

    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"disableAgeRestriction"];

}
