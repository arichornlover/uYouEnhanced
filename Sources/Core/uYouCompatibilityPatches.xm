#import "uYouEnhanced.h"
#import "uYouCompatibilityPatches.h"
#import "UYTMediaKit.h"
#import "DownloadPipeline.h"
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Compatibility builds compile this file without uYouEnhanced.xm, so avoid linking
// against the global tweakBundle symbol. Resolve localization locally.
static NSBundle *UYTCompatBundle(void) {
    static NSBundle *bundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *tweakBundlePath = [[NSBundle mainBundle] pathForResource:@"uYouEnhanced" ofType:@"bundle"];
        if (tweakBundlePath)
            bundle = [NSBundle bundleWithPath:tweakBundlePath];
        if (!bundle)
            bundle = [NSBundle bundleWithPath:ROOT_PATH_NS(@"/Library/Application Support/uYouEnhanced.bundle")];
        if (!bundle)
            bundle = [NSBundle mainBundle];
    });
    return bundle;
}
#undef LOC
#define LOC(x) [UYTCompatBundle() localizedStringForKey:x value:nil table:nil]

// ---------------------------------------------------------------------------
// UYTLog compat
// ---------------------------------------------------------------------------
#if __has_include("UYTLog.h")
#import "UYTLog.h"
#define UYTPatchInfo(fmt, ...) do { UYTDebugInfo(fmt, ##__VA_ARGS__); HBLogInfo(fmt, ##__VA_ARGS__); } while (0)
#define UYTPatchWarn(fmt, ...) do { UYTDebugWarn(fmt, ##__VA_ARGS__); HBLogWarn(fmt, ##__VA_ARGS__); } while (0)
#define UYTPatchErr(fmt, ...)  do { UYTDebugErr(fmt, ##__VA_ARGS__);  HBLogError(fmt, ##__VA_ARGS__); } while (0)
#else
#define UYTPatchInfo(fmt, ...) HBLogInfo(fmt, ##__VA_ARGS__)
#define UYTPatchWarn(fmt, ...) HBLogWarn(fmt, ##__VA_ARGS__)
#define UYTPatchErr(fmt, ...)  HBLogError(fmt, ##__VA_ARGS__)
#endif

# pragma mark - uYou Compatibility Patches
// Fixes below carry the issue number they address in the comment above them.

@class FRPSettings;

@interface SettingsVC : UIViewController
- (instancetype)initWithSettings:(FRPSettings *)settings;
@end

@interface FRPSettings : NSObject
@property (nonatomic, strong) NSArray *sections;
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections footer:(NSString *)footer;
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections;
@end

@interface FRPSection : NSObject
@property (nonatomic, strong) NSArray *items;
- (instancetype)initWithTitle:(NSString *)title footer:(NSString *)footer items:(NSArray *)items;
@end

@interface UserButtonCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *button;
@end

static NSArray<NSBundle *> *UYTMenuResourceBundles(void);

static id UYTSettingsValue(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static NSArray<NSString *> *UYTLocalizedMenuStringsForKeys(NSArray<NSString *> *keys) {
    NSArray<NSBundle *> *bundles = UYTMenuResourceBundles();
    if (!bundles.count) return @[];
    NSMutableArray<NSString *> *values = [NSMutableArray array];
    for (NSString *key in keys) {
        for (NSBundle *bundle in bundles) {
            NSString *value = [bundle localizedStringForKey:key value:nil table:@"Localizable"];
            if (![value isKindOfClass:[NSString class]] || !value.length || [value isEqualToString:key]) {
                value = [bundle localizedStringForKey:key value:nil table:nil];
            }
            if ([value isKindOfClass:[NSString class]] && value.length &&
                ![value isEqualToString:key]) {
                [values addObject:value];
            }
        }
    }
    return values;
}

static BOOL UYTStringMatchesAny(NSString *text, NSArray<NSString *> *candidates) {
    if (![text isKindOfClass:[NSString class]]) return NO;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length) return NO;
    for (NSString *candidate in candidates) {
        if ([trimmed caseInsensitiveCompare:candidate] == NSOrderedSame) return YES;
    }
    return NO;
}

static BOOL UYTStringIsUpdaterRelated(NSString *text) {
    if (![text isKindOfClass:[NSString class]]) return NO;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length) return NO;
    NSString *lower = [trimmed lowercaseString];
    static NSArray<NSString *> *updaterStrings;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *strings = [NSMutableArray arrayWithObjects:
            @"uYou Updates", @"Automatically Check For Updates", @"Check For Update",
            @"Check For Updates", @"automaticallyCheckForUpdates", @"Check Update",
            @"Update uYou", @"uYouCheckUpdate", nil];
        [strings addObjectsFromArray:UYTLocalizedMenuStringsForKeys(@[
            @"UYOU UPDATES", @"UYOU_UPDATES", @"UPDATES", @"CHECK_FOR_UPDATES",
            @"CHECK_FOR_UPDATE", @"Automatically Check For Updates", @"Check For Update",
            @"AUTOMATICALLY_CHECK_FOR_UPDATES", @"automaticallyCheckForUpdates",
            @"UPDATE_UYOU", @"UYOU_UPDATE", @"CHECK_UPDATE", @"UPDATE NOW",
        ])];
        updaterStrings = [strings copy];
    });
    if (UYTStringMatchesAny(trimmed, updaterStrings)) return YES;
    // Conservative fallback for the same broken updater rows only.
    if ([lower containsString:@"check for update"]) return YES;
    if ([lower containsString:@"uyou"] && [lower containsString:@"update"]) return YES;
    return NO;
}

static inline BOOL UYTIsIPadDeviceCompat(void) {
    static BOOL isPad;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        isPad = ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad);
    });
    return isPad;
}

// On iPad we force uYou's "Playback Speed Controls" (Video Player) OFF and remove
// its row; the uYouEnhanced replacement lives in uYouEnhanced Settings.
static BOOL UYTStringIsBrokenIPadSpeedControl(NSString *text) {
    if (!UYTIsIPadDeviceCompat() || ![text isKindOfClass:[NSString class]]) return NO;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length) return NO;
    NSString *lower = [trimmed lowercaseString];
    static NSArray<NSString *> *speedStrings;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *strings = [NSMutableArray arrayWithObjects:
            @"Playback Speed Controls", @"Playback speed controls",
            @"speedControls", @"speed_controls", @"speedcontrols_enabled",
            @"showPlaybackSpeedControls", nil];
        [strings addObjectsFromArray:UYTLocalizedMenuStringsForKeys(@[
            @"Playback Speed Controls", @"PLAYBACK_SPEED_CONTROLS", @"SPEED_CONTROLS",
            @"SPEEDCONTROLS", @"UYOU_PLAYBACK_SPEED_CONTROLS",
            @"SHOW_PLAYBACK_SPEED_CONTROLS", @"speedControls",
        ])];
        speedStrings = [strings copy];
    });
    if (UYTStringMatchesAny(trimmed, speedStrings)) return YES;
    if ([lower containsString:@"playback speed controls"]) return YES;
    return NO;
}

static void UYTForceDisableIPadUYouSpeedControls(void) {
    if (!UYTIsIPadDeviceCompat()) return;
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if ([defaults boolForKey:@"speedControls"]) {
            [defaults setBool:NO forKey:@"speedControls"];
            [defaults synchronize];
        }
    } @catch (__unused NSException *e) {}
}

static BOOL UYTIsUpdaterSettingsItem(id item) {
    if (!item) return NO;
    NSString *className = NSStringFromClass([item class]) ?: @"";
    NSString *lowerClass = [className lowercaseString];
    if ([lowerClass isEqualToString:@"uyoucheckupdate"] || [lowerClass containsString:@"checkupdate"]) return YES;

    for (NSString *key in @[@"title", @"text", @"label", @"name", @"key", @"identifier", @"settingKey", @"preferenceKey", @"defaultsKey", @"selector", @"headerTitle", @"footerTitle"]) {
        id value = UYTSettingsValue(item, key);
        if ([value isKindOfClass:[NSString class]]) {
            NSString *s = (NSString *)value;
            if (UYTStringIsUpdaterRelated(s)) return YES;
            if (UYTStringIsBrokenIPadSpeedControl(s)) return YES;
        }
    }
    return NO;
}

static BOOL UYTIsUpdaterSettingsSection(id section) {
    if (!section) return NO;
    NSString *className = NSStringFromClass([section class]) ?: @"";
    if ([[className lowercaseString] containsString:@"uyouupdate"]) return YES;

    NSString *title = UYTSettingsValue(section, @"title");
    if (UYTStringIsUpdaterRelated(title)) return YES;
    NSString *header = UYTSettingsValue(section, @"header");
    if (UYTStringIsUpdaterRelated(header)) return YES;
    NSString *footer = UYTSettingsValue(section, @"footer");
    if (UYTStringIsUpdaterRelated(footer)) return YES;
    // uYou's menu often puts "uYou Updates" in headerTitle/footerTitle.
    NSString *headerTitle = UYTSettingsValue(section, @"headerTitle");
    if (UYTStringIsUpdaterRelated(headerTitle)) return YES;
    NSString *footerTitle = UYTSettingsValue(section, @"footerTitle");
    if (UYTStringIsUpdaterRelated(footerTitle)) return YES;

    for (NSString *key in @[@"items", @"cells", @"rows", @"options"]) {
        id entries = UYTSettingsValue(section, key);
        if (![entries isKindOfClass:[NSArray class]]) continue;
        NSUInteger count = [(NSArray *)entries count];
        if (count == 0) continue;
        NSUInteger updaterCount = 0;
        for (id item in (NSArray *)entries) {
            if (UYTIsUpdaterSettingsItem(item)) updaterCount++;
        }
        // Remove the whole section when it's the dedicated updater section.
        if (updaterCount > 0 && updaterCount == count) return YES;
    }
    return NO;
}

static id UYTSectionWithoutUpdaterItems(id section) {
    if (!section) return section;
    if (UYTIsUpdaterSettingsSection(section)) return nil;

    BOOL changed = NO;
    id mutableSection = section;
    for (NSString *key in @[@"items", @"cells", @"rows", @"options"]) {
        id entries = UYTSettingsValue(section, key);
        if (![entries isKindOfClass:[NSArray class]]) continue;
        NSArray *arr = (NSArray *)entries;
        BOOL hasUpdater = NO;
        for (id item in arr) {
            if (UYTIsUpdaterSettingsItem(item)) { hasUpdater = YES; break; }
        }
        if (!hasUpdater) continue;

        NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:arr.count];
        for (id item in arr) {
            if (!UYTIsUpdaterSettingsItem(item)) [filtered addObject:item];
        }
        if (filtered.count == arr.count) continue;

        @try {
            [mutableSection setValue:[filtered copy] forKey:key];
            changed = YES;
        } @catch (__unused NSException *e) {
            // If section is immutable/unexpected, fall back to leaving it alone.
        }

        // If the section became empty after removing updater rows, drop the whole section (no gap).
        if (filtered.count == 0) return nil;
    }
    return changed ? mutableSection : section;
}

static NSArray *UYTSectionsWithoutUpdater(NSArray *sections) {
    if (![sections isKindOfClass:[NSArray class]] || sections.count == 0) return sections;
    NSMutableArray *visibleSections = [NSMutableArray arrayWithCapacity:sections.count];
    BOOL changed = NO;
    for (id section in sections) {
        id filtered = UYTSectionWithoutUpdaterItems(section);
        if (!filtered) {
            changed = YES;
            continue;
        }
        if (filtered != section) changed = YES;
        [visibleSections addObject:filtered];
    }
    return changed ? [visibleSections copy] : sections;
}

static BOOL UYTPruneUpdaterSections(id owner) {
    id sections = UYTSettingsValue(owner, @"sections");
    if (![sections isKindOfClass:[NSArray class]]) return NO;
    NSArray *visibleSections = UYTSectionsWithoutUpdater(sections);
    if (visibleSections == sections || visibleSections.count == ((NSArray *)sections).count) return NO;
    @try {
        [owner setValue:visibleSections forKey:@"sections"];
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static void UYTPruneUYouUpdaterSettings(id settingsController) {
    id settings = UYTSettingsValue(settingsController, @"settings") ?: UYTSettingsValue(settingsController, @"_settings");
    BOOL changed = settings ? UYTPruneUpdaterSections(settings) : NO;
    changed = UYTPruneUpdaterSections(settingsController) || changed;
    if (!changed) return;

    id tableView = UYTSettingsValue(settingsController, @"tableView") ?: UYTSettingsValue(settingsController, @"_tableView");
    if ([tableView respondsToSelector:@selector(reloadData)]) [tableView reloadData];
}

%group gUYouUpdaterSections
%hook FRPSettings
- (void)setSections:(NSArray *)sections {
    %orig(UYTSectionsWithoutUpdater(sections));
}
- (NSArray *)sections {
    return UYTSectionsWithoutUpdater(%orig);
}
%end
%end

%group gUYouUpdaterSectionInitWithFooter
%hook FRPSettings
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections footer:(NSString *)footer {
    return %orig(title, UYTSectionsWithoutUpdater(sections), footer);
}
%end
%end

%group gUYouUpdaterSectionInit
%hook FRPSettings
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections {
    return %orig(title, UYTSectionsWithoutUpdater(sections));
}
%end
%end

// uYou builds "uYou Updates" as an FRPSection with updater rows. Strip those
// rows (and the iPad-broken "Playback Speed Controls" row) at section creation
// so no empty updater section header is ever rendered.
%group gUYouUpdaterFRPSection
%hook FRPSection
- (instancetype)initWithTitle:(NSString *)title footer:(NSString *)footer items:(NSArray *)items {
    if (UYTStringIsUpdaterRelated(title) || UYTStringIsBrokenIPadSpeedControl(title)) {
        items = @[];
    } else {
        NSMutableArray *visibleItems = [NSMutableArray array];
        for (id item in items ?: @[]) {
            if (!UYTIsUpdaterSettingsItem(item)) [visibleItems addObject:item];
        }
        items = visibleItems.count == [(NSArray *)items count] ? items : [visibleItems copy];
    }
    return %orig(title, footer, items);
}
- (void)setItems:(NSArray *)items {
    NSMutableArray *visibleItems = [NSMutableArray array];
    for (id item in items ?: @[]) {
        if (!UYTIsUpdaterSettingsItem(item)) [visibleItems addObject:item];
    }
    %orig(visibleItems.count == [(NSArray *)items count] ? items : [visibleItems copy]);
}
%end
%end

%group gUYouUpdaterSettingsInit
%hook SettingsVC
- (instancetype)initWithSettings:(FRPSettings *)settings {
    UYTForceDisableIPadUYouSpeedControls();
    UYTPruneUpdaterSections(settings);
    return %orig(settings);
}
%end
%end

static void UYTRemoveUpdaterViewsFromTable(UITableView *tableView) {
    if (![tableView isKindOfClass:[UITableView class]]) return;
    @try {
        NSArray<UITableViewCell *> *cells = [tableView.visibleCells copy] ?: @[];
        for (UITableViewCell *cell in cells) {
            if (![cell isKindOfClass:[UITableViewCell class]]) continue;
            BOOL matches = NO;
            @try {
                UILabel *textLabel = cell.textLabel;
                if ([textLabel isKindOfClass:[UILabel class]] && UYTStringIsUpdaterRelated(textLabel.text)) matches = YES;
            } @catch (__unused NSException *e) {}
            @try {
                if (!matches) {
                    NSString *acc = cell.accessibilityLabel;
                    if ([acc isKindOfClass:[NSString class]] && UYTStringIsUpdaterRelated(acc)) matches = YES;
                }
            } @catch (__unused NSException *e) {}
            @try {
                if (!matches) {
                    // FRPLinkCell/FRPSwitchCell-style titleLabel (uYou-specific cells).
                    id titleLabel = nil;
                    @try { titleLabel = [cell valueForKey:@"titleLabel"]; } @catch (__unused NSException *e) { titleLabel = nil; }
                    if ([titleLabel respondsToSelector:@selector(text)]) {
                        id t = [titleLabel performSelector:@selector(text)];
                        if ([t isKindOfClass:[NSString class]] && UYTStringIsUpdaterRelated((NSString *)t)) matches = YES;
                    }
                }
            } @catch (__unused NSException *e) {}
            if (!matches) continue;
            // Defensive fallback only: model pruning should already remove section/items.
            cell.hidden = YES;
            cell.userInteractionEnabled = NO;
            cell.accessibilityElementsHidden = YES;
        }
        // Hide any leftover "uYou Updates" section header/footer labels.
        for (UIView *sub in [tableView.subviews copy]) {
            if (![sub isKindOfClass:[UILabel class]]) continue;
            UILabel *label = (UILabel *)sub;
            if (UYTStringIsUpdaterRelated(label.text)) {
                label.hidden = YES;
            }
        }
    } @catch (__unused NSException *e) {}
}

static void UYTCleanUYouUpdaterViews(id controller) {
    UYTForceDisableIPadUYouSpeedControls();
    UYTPruneUYouUpdaterSettings(controller);
    id tableView = UYTSettingsValue(controller, @"tableView") ?: UYTSettingsValue(controller, @"_tableView");
    if ([tableView isKindOfClass:[UITableView class]]) UYTRemoveUpdaterViewsFromTable((UITableView *)tableView);
}

%group gUYouUpdaterSettings
%hook SettingsVC
- (void)viewDidLoad {
    UYTForceDisableIPadUYouSpeedControls();
    UYTPruneUYouUpdaterSettings(self);
    %orig;
    UYTCleanUYouUpdaterViews(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    UYTCleanUYouUpdaterViews(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    UYTCleanUYouUpdaterViews(self);
}
%end
%end

%group gUYouUpdaterTable
%hook SettingsVC
- (void)reloadData {
    UYTForceDisableIPadUYouSpeedControls();
    UYTPruneUYouUpdaterSettings(self);
    %orig;
}
%end
%end

static BOOL UYTUpdaterVCHooksInstalled = NO;
static BOOL UYTUpdaterModelHooksInstalled = NO;
static BOOL UYTUpdaterSectionHooksInstalled = NO;
static int UYTUpdaterInstallAttempts = 0;

static void UYTInstallUpdaterHooks(void) {
    Class vcClass = objc_getClass("SettingsVC");
    if (vcClass && !UYTUpdaterVCHooksInstalled &&
        [vcClass instancesRespondToSelector:@selector(viewDidLoad)]) {
        %init(gUYouUpdaterSettings);
        if ([vcClass instancesRespondToSelector:@selector(initWithSettings:)])
            %init(gUYouUpdaterSettingsInit);
        if ([vcClass instancesRespondToSelector:@selector(reloadData)])
            %init(gUYouUpdaterTable);
        UYTUpdaterVCHooksInstalled = YES;
    }
    Class modelClass = objc_getClass("FRPSettings");
    if (modelClass && !UYTUpdaterModelHooksInstalled) {
        if ([modelClass instancesRespondToSelector:@selector(setSections:)])
            %init(gUYouUpdaterSections);
        if ([modelClass instancesRespondToSelector:@selector(initWithTitle:sections:footer:)])
            %init(gUYouUpdaterSectionInitWithFooter);
        if ([modelClass instancesRespondToSelector:@selector(initWithTitle:sections:)])
            %init(gUYouUpdaterSectionInit);
        UYTUpdaterModelHooksInstalled = YES;
    }
    Class sectionClass = objc_getClass("FRPSection");
    if (sectionClass && !UYTUpdaterSectionHooksInstalled) {
        if ([sectionClass instancesRespondToSelector:@selector(initWithTitle:footer:items:)])
            %init(gUYouUpdaterFRPSection);
        UYTUpdaterSectionHooksInstalled = YES;
    }
    if (UYTUpdaterVCHooksInstalled && UYTUpdaterModelHooksInstalled &&
        UYTUpdaterSectionHooksInstalled) return;
    // uYou's dylib can load after this tweak's constructor; keep trying briefly.
    if (UYTUpdaterInstallAttempts++ < 20) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            UYTInstallUpdaterHooks();
        });
    }
}

static NSArray<NSBundle *> *UYTMenuResourceBundles(void) {
    NSMutableArray<NSBundle *> *bundles = [NSMutableArray array];
    @try {
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        for (NSString *name in @[@"uYouLocalization", @"uYouBundle"]) {
            NSString *resolved = [[NSBundle mainBundle] pathForResource:name ofType:@"bundle"];
            if (resolved.length) [candidates addObject:resolved];
            NSString *appBundlePath = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:
                                       [NSString stringWithFormat:@"Library/Application Support/%@.bundle", name]];
            if (appBundlePath.length) [candidates addObject:appBundlePath];
            [candidates addObjectsFromArray:@[
                [NSString stringWithFormat:@"/var/jb/Library/Application Support/%@.bundle", name],
                [NSString stringWithFormat:@"/Library/Application Support/%@.bundle", name],
            ]];
        }
        for (NSString *path in candidates) {
            if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
                NSBundle *bundle = [NSBundle bundleWithPath:path];
                if (bundle && ![bundles containsObject:bundle]) [bundles addObject:bundle];
            }
        }
    } @catch (__unused NSException *exception) {
        return bundles;
    }
    return bundles;
}

static UIImage *UYTMenuCachedImage(NSString *name, NSString *extension) {
    if (![name isKindOfClass:[NSString class]] || ![extension isKindOfClass:[NSString class]] || !name.length || !extension.length) return nil;
    static NSCache<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [[NSCache alloc] init]; });
    NSString *cacheKey = [NSString stringWithFormat:@"%@.%@", name, extension];
    UIImage *image = [cache objectForKey:cacheKey];
    if (image) return image;
    @try {
        for (NSBundle *bundle in UYTMenuResourceBundles()) {
            NSString *path = [bundle pathForResource:name ofType:extension];
            if (path.length) image = [UIImage imageWithContentsOfFile:path];
            if (image) break;
        }
        if (image) [cache setObject:image forKey:cacheKey];
    } @catch (__unused NSException *exception) {
        return nil;
    }
    return image;
}

static UIImageView *UYTFirstEmptyMenuImageView(UIView *view, NSUInteger depth) {
    if (![view isKindOfClass:[UIView class]] || depth > 3) return nil;
    @try {
        NSArray<UIView *> *subviews = [view.subviews copy];
        if (![subviews isKindOfClass:[NSArray class]]) return nil;
        for (UIView *candidate in subviews) {
            if (![candidate isKindOfClass:[UIImageView class]]) continue;
            UIImageView *imageView = (UIImageView *)candidate;
            UIImage *current = nil;
            @try { current = imageView.image; } @catch (__unused NSException *e) { current = nil; }
            if (!current) return imageView;
        }
        for (UIView *candidate in subviews) {
            if (![candidate isKindOfClass:[UIView class]]) continue;
            UIImageView *nested = UYTFirstEmptyMenuImageView(candidate, depth + 1);
            if (nested) return nested;
        }
    } @catch (__unused NSException *exception) {
        return nil;
    }
    return nil;
}

static NSString *UYTMenuSafeText(id value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return text.length ? text : nil;
}

static void UYTMenuAppendText(NSMutableArray<NSString *> *texts, id value) {
    NSString *text = UYTMenuSafeText(value);
    if (text) [texts addObject:text];
}

static id UYTMenuSafeValue(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}

static BOOL UYTMenuTextMatches(NSString *normalized, NSArray<NSString *> *needles) {
    if (![normalized isKindOfClass:[NSString class]] || normalized.length == 0) return NO;
    for (NSString *needle in needles) {
        if ([needle isKindOfClass:[NSString class]] && needle.length && [normalized containsString:needle]) return YES;
    }
    return NO;
}

static void UYTApplyMenuImageToImageView(UIImageView *imageView, UIImage *image, BOOL isAvatar) {
    if (![imageView isKindOfClass:[UIImageView class]] || ![image isKindOfClass:[UIImage class]]) return;
    @try {
        UIImage *existing = nil;
        @try { existing = imageView.image; } @catch (__unused NSException *e) { existing = nil; }
        // For known social rows we can rebuild missing images; keep existing real images.
        if (existing) return;
        UIImage *rendered = isAvatar ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]
                                     : [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        if (!rendered) return;
        imageView.image = rendered;
        imageView.hidden = NO;
        imageView.alpha = 1.0;
        imageView.contentMode = isAvatar ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
        imageView.clipsToBounds = isAvatar;
        if (!isAvatar) {
            UIColor *tint = imageView.tintColor;
            if (![tint isKindOfClass:[UIColor class]]) tint = [UIColor labelColor];
            imageView.tintColor = tint;
        }
    } @catch (__unused NSException *e) {
        // Leave original image view untouched on failure.
    }
}

static void UYTApplyMenuImageToButton(id button, UIImage *image, BOOL isAvatar) {
    if (!button || ![image isKindOfClass:[UIImage class]]) return;
    @try {
        if ([button respondsToSelector:@selector(imageView)]) {
            id iv = nil;
            @try { iv = [button performSelector:@selector(imageView)]; } @catch (__unused NSException *e) { iv = nil; }
            if ([iv isKindOfClass:[UIImageView class]]) UYTApplyMenuImageToImageView((UIImageView *)iv, image, isAvatar);
        }
        if ([button isKindOfClass:[UIView class]]) {
            UIImageView *empty = UYTFirstEmptyMenuImageView((UIView *)button, 0);
            if (empty) UYTApplyMenuImageToImageView(empty, image, isAvatar);
        }
    } @catch (__unused NSException *e) {}
}

static NSString *UYTMenuNormalizedTextForObject(id obj) {
    if (!obj) return @"";
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    @try { UYTMenuAppendText(texts, [(id)obj accessibilityLabel]); } @catch (__unused NSException *e) {}
    @try { UYTMenuAppendText(texts, [(id)obj accessibilityIdentifier]); } @catch (__unused NSException *e) {}
    @try { if ([(NSObject *)obj respondsToSelector:@selector(reuseIdentifier)]) UYTMenuAppendText(texts, [(id)obj performSelector:@selector(reuseIdentifier)]); } @catch (__unused NSException *e) {}
    @try {
        if ([(NSObject *)obj respondsToSelector:@selector(textLabel)]) {
            UILabel *tl = [(UITableViewCell *)obj textLabel];
            if ([tl isKindOfClass:[UILabel class]]) UYTMenuAppendText(texts, tl.text);
        }
    } @catch (__unused NSException *e) {}
    @try {
        if ([(NSObject *)obj respondsToSelector:@selector(detailTextLabel)]) {
            UILabel *dl = [(UITableViewCell *)obj detailTextLabel];
            if ([dl isKindOfClass:[UILabel class]]) UYTMenuAppendText(texts, dl.text);
        }
    } @catch (__unused NSException *e) {}

    id titleLabel = UYTMenuSafeValue(obj, @"titleLabel");
    @try { if ([titleLabel respondsToSelector:@selector(text)]) UYTMenuAppendText(texts, [titleLabel performSelector:@selector(text)]); } @catch (__unused NSException *e) {}
    id button = UYTMenuSafeValue(obj, @"button");
    @try { if ([button respondsToSelector:@selector(currentTitle)]) UYTMenuAppendText(texts, [button performSelector:@selector(currentTitle)]); } @catch (__unused NSException *e) {}
    @try {
        if ([button respondsToSelector:@selector(titleLabel)]) {
            id bl = [button performSelector:@selector(titleLabel)];
            if ([bl respondsToSelector:@selector(text)]) UYTMenuAppendText(texts, [bl performSelector:@selector(text)]);
        }
    } @catch (__unused NSException *e) {}

    for (NSString *key in @[@"nameLabel", @"usernameLabel", @"handleLabel", @"subtitleLabel", @"headerLabel", @"title", @"name", @"subtitle", @"authorLabel", @"twitterLabel", @"githubLabel"]) {
        id v = UYTMenuSafeValue(obj, key);
        @try { if ([v respondsToSelector:@selector(text)]) UYTMenuAppendText(texts, [v performSelector:@selector(text)]); } @catch (__unused NSException *e) {}
        UYTMenuAppendText(texts, v);
    }
    if (texts.count == 0) return @"";
    return [[texts componentsJoinedByString:@" "] lowercaseString];
}

static void UYTRepairUYouSocialImage(id cell) {
    @try {
        Class cellClass = objc_getClass("UserButtonCell");
        if (!cell || (cellClass && ![(NSObject *)cell isKindOfClass:cellClass])) return;

        NSString *normalized = UYTMenuNormalizedTextForObject(cell);
        if (!normalized.length) return;

        NSString *asset = nil;
        NSString *extension = @"jpg";
        BOOL isAvatar = YES;
        if (UYTMenuTextMatches(normalized, @[@"miro92", @"miro 92", @"@miro92", @"miro"])) {
            asset = @"miro92";
        } else if (UYTMenuTextMatches(normalized, @[@"ounidesigns", @"@ounidesigns", @"ouni designs", @"ouni", @"dayanch96"])) {
            // User clarified: Ouni / @ounidesigns.
            asset = @"ouni";
        } else if (UYTMenuTextMatches(normalized, @[@"support my", @"donate", @"donation", @"sponsor", @"coffee", @"patreon", @"ko-fi", @"kofi", @"buymeacoffee", @"paypal"])) {
            asset = @"donation";
            extension = @"png";
            isAvatar = NO;
        } else {
            return;
        }

        // Don't permanently "give up" before the view has an image slot; but do avoid
        // repeated work once the target image is already present.
        static const void *kUYTMenuImageRepairDone = &kUYTMenuImageRepairDone;
        @try { if (objc_getAssociatedObject(cell, kUYTMenuImageRepairDone)) return; } @catch (__unused NSException *e) {}

        UIImage *image = UYTMenuCachedImage(asset, extension);
        if (!image) return; // missing bundle asset -> keep original

        UIImageView *imageView = nil;
        id titleLabel = UYTMenuSafeValue(cell, @"titleLabel");
        id button = UYTMenuSafeValue(cell, @"button");
        // Guess common image-view properties/ivars on real uYou cells.
        for (NSString *key in @[@"avatarImageView", @"profileImageView", @"profilePic", @"profilePicture", @"iconImageView", @"userImageView", @"userAvatar", @"avatarView", @"imgView", @"logoImageView", @"leftImageView", @"imageView"]) {
            id v = UYTMenuSafeValue(cell, key);
            if ([v isKindOfClass:[UIImageView class]]) { imageView = (UIImageView *)v; break; }
        }
        @try {
            if (!imageView && [button respondsToSelector:@selector(imageView)]) {
                id bv = [button performSelector:@selector(imageView)];
                if ([bv isKindOfClass:[UIImageView class]]) imageView = (UIImageView *)bv;
            }
        } @catch (__unused NSException *e) {}
        @try {
            if (!imageView && [button isKindOfClass:[UIView class]]) imageView = UYTFirstEmptyMenuImageView((UIView *)button, 0);
        } @catch (__unused NSException *e) {}
        @try {
            if (!imageView && [(NSObject *)cell respondsToSelector:@selector(contentView)]) {
                UIView *contentView = [(UITableViewCell *)cell contentView];
                if ([contentView isKindOfClass:[UIView class]]) imageView = UYTFirstEmptyMenuImageView(contentView, 0);
            }
        } @catch (__unused NSException *e) {}
        @try {
            if (!imageView && [(NSObject *)cell respondsToSelector:@selector(imageView)]) {
                id civ = [(UITableViewCell *)cell imageView];
                if ([civ isKindOfClass:[UIImageView class]]) imageView = (UIImageView *)civ;
            }
        } @catch (__unused NSException *e) {}

        BOOL applied = NO;
        if ([imageView isKindOfClass:[UIImageView class]]) {
            UIImage *existing = nil;
            @try { existing = imageView.image; } @catch (__unused NSException *e) { existing = nil; }
            if (existing) {
                @try { objc_setAssociatedObject(cell, kUYTMenuImageRepairDone, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); } @catch (__unused NSException *e) {}
                return;
            }
            UYTApplyMenuImageToImageView(imageView, image, isAvatar);
            UIImage *now = nil;
            @try { now = imageView.image; } @catch (__unused NSException *e) { now = nil; }
            applied = (now != nil);
            if (!isAvatar && applied) {
                @try {
                    UIColor *tint = nil;
                    if ([titleLabel respondsToSelector:@selector(textColor)]) tint = [titleLabel performSelector:@selector(textColor)];
                    if (![tint isKindOfClass:[UIColor class]]) tint = [UIColor labelColor];
                    imageView.tintColor = tint;
                } @catch (__unused NSException *e) {}
            }
        } else {
            // Fallback: try button image directly.
            UYTApplyMenuImageToButton(button, image, isAvatar);
            @try {
                if ([button respondsToSelector:@selector(imageView)]) {
                    id bv = [button performSelector:@selector(imageView)];
                    if ([bv isKindOfClass:[UIImageView class]] && ((UIImageView *)bv).image) applied = YES;
                }
            } @catch (__unused NSException *e) {}
        }

        if (applied) {
            @try { objc_setAssociatedObject(cell, kUYTMenuImageRepairDone, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); } @catch (__unused NSException *e) {}
        }
        // If not applied, do not mark done; a later layout pass may have the real image view.
    } @catch (__unused NSException *exception) {
        return; // fail closed
    }
}

static void UYTRepairUYouAccountsCellImages(id cell) {
    @try {
        Class cellClass = objc_getClass("AccountsCell");
        if (!cell || (cellClass && ![(NSObject *)cell isKindOfClass:cellClass])) return;
        static const void *kUYTAccountsImageRepairTried = &kUYTAccountsImageRepairTried;
        @try {
            if (objc_getAssociatedObject(cell, kUYTAccountsImageRepairTried)) return;
            objc_setAssociatedObject(cell, kUYTAccountsImageRepairTried, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } @catch (__unused NSException *e) {}

        UIImage *miro = UYTMenuCachedImage(@"miro92", @"jpg");
        UIImage *ouni = UYTMenuCachedImage(@"ouni", @"jpg");
        UIImage *donation = UYTMenuCachedImage(@"donation", @"png");
        if (!miro && !ouni && !donation) return;

        // Known/guessed ivars/properties from user: userButton (MiRO92), designerButton (Ouni), donationButton.
        struct { __unsafe_unretained NSString *key; __unsafe_unretained UIImage *image; BOOL avatar; } guesses[] = {
            { @"userButton", miro, YES },
            { @"miroButton", miro, YES },
            { @"miro92Button", miro, YES },
            { @"developerButton", miro, YES },
            { @"designerButton", ouni, YES },
            { @"ouniButton", ouni, YES },
            { @"ounidesignsButton", ouni, YES },
            { @"donationButton", donation, NO },
            { @"supportButton", donation, NO },
            { @"donateButton", donation, NO },
        };
        for (size_t i = 0; i < sizeof(guesses) / sizeof(guesses[0]); i++) {
            if (!guesses[i].image) continue;
            id button = UYTMenuSafeValue(cell, guesses[i].key);
            if (button) UYTApplyMenuImageToButton(button, guesses[i].image, guesses[i].avatar);
        }

        // Also try avatarImageView if present and missing (generic AccountsCell stub has it).
        if (miro) {
            id avatar = UYTMenuSafeValue(cell, @"avatarImageView");
            if ([avatar isKindOfClass:[UIImageView class]]) {
                // Only fill when it's clearly the MiRO92 row by text; otherwise leave alone.
                NSString *normalized = UYTMenuNormalizedTextForObject(cell);
                if (UYTMenuTextMatches(normalized, @[@"miro92", @"miro"])) UYTApplyMenuImageToImageView((UIImageView *)avatar, miro, YES);
                if (UYTMenuTextMatches(normalized, @[@"ouni", @"ounidesigns", @"dayanch96"])) UYTApplyMenuImageToImageView((UIImageView *)avatar, ouni, YES);
            }
        }

        // Last resort: scan obvious empty image views in content only for known-named cells.
        NSString *normalized = UYTMenuNormalizedTextForObject(cell);
        if (UYTMenuTextMatches(normalized, @[@"miro92", @"miro"])) {
            UIImageView *iv = nil;
            @try { if ([(NSObject *)cell respondsToSelector:@selector(contentView)]) iv = UYTFirstEmptyMenuImageView([(UITableViewCell *)cell contentView], 0); } @catch (__unused NSException *e) {}
            if (iv) UYTApplyMenuImageToImageView(iv, miro, YES);
        } else if (UYTMenuTextMatches(normalized, @[@"ouni", @"ounidesigns", @"dayanch96"])) {
            UIImageView *iv = nil;
            @try { if ([(NSObject *)cell respondsToSelector:@selector(contentView)]) iv = UYTFirstEmptyMenuImageView([(UITableViewCell *)cell contentView], 0); } @catch (__unused NSException *e) {}
            if (iv) UYTApplyMenuImageToImageView(iv, ouni, YES);
        }
    } @catch (__unused NSException *e) {
        return;
    }
}

%group gUYouSocialProfileImages
%hook UserButtonCell
- (void)layoutSubviews {
    %orig;
    @try { UYTRepairUYouSocialImage(self); } @catch (__unused NSException *e) {}
}
%end
%hook AccountsCell
- (void)layoutSubviews {
    %orig;
    @try { UYTRepairUYouAccountsCellImages(self); } @catch (__unused NSException *e) {}
}
%end
%end

// Shared access group / sideloading utilities
static NSString *uYouAccessGroupIDInternal() {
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
    if (accessGroup) {
        NSArray *components = [accessGroup componentsSeparatedByString:@"."];
        if (components.count >= 2) {
            return components[0];
        }
    }
    return accessGroup;
}

static BOOL uYouIsSideStoreInternal() {
    NSString *accessGroup = uYouAccessGroupIDInternal();
    if (accessGroup && ![accessGroup isEqualToString:@""]) {
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        NSString *embeddedProfile = [bundlePath stringByAppendingPathComponent:@"embedded.mobileprovision"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:embeddedProfile]) {
            NSData *profileData = [NSData dataWithContentsOfFile:embeddedProfile];
            if (profileData) {
                NSString *profileString = [[NSString alloc] initWithData:profileData encoding:NSASCIIStringEncoding];
                if ([profileString containsString:@"SideStore"] || [profileString containsString:@"sidestore"]) {
                    return YES;
                }
            }
        }
    }
    return NO;
}

NSString *uYouAccessGroupID() {
    return uYouAccessGroupIDInternal();
}

BOOL uYouIsSideStore() {
    return uYouIsSideStoreInternal();
}

// ============================================================================
// MARK: - uYou compatibility fixes
// ============================================================================

%group gYouFixes

// Workaround for qnblackcat/uYouPlus#10 - Prevent crash on nil traitCollection
%hook UIViewController
- (UITraitCollection *)traitCollection {
    @try {
        return %orig;
    } @catch(NSException *e) {
        return [UITraitCollection currentTraitCollection];
    }
}
%end

// Prevent uYou player bar from showing when not playing downloaded media
%hook PlayerManager
- (void)pause {
    if (isnan([self progress]))
        return;
    %orig;
}
%end

// Fix stretched artwork in uYou's player view - https://github.com/MiRO92/uYou-for-YouTube/issues/287
%hook ArtworkImageView
- (id)imageView {
    UIImageView *imageView = %orig;
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    // Make artwork a bit bigger
    UIView *artworkImageView = imageView.superview;
    if (artworkImageView != nil && !artworkImageView.translatesAutoresizingMaskIntoConstraints) {
        [artworkImageView.leftAnchor constraintEqualToAnchor:artworkImageView.superview.leftAnchor constant:16].active = YES;
        [artworkImageView.rightAnchor constraintEqualToAnchor:artworkImageView.superview.rightAnchor constant:-16].active = YES;
    }
    return imageView;
}
%end

// Fix navigation bar showing a lighter grey with default dark mode
// https://github.com/therealFoxster/uYouPlus/commit/8db8197
%hook YTCommonColorPalette
- (UIColor *)brandBackgroundSolid {
    BOOL darkPageStyle = NO;
    if ([self respondsToSelector:@selector(pageStyle)]) {
        darkPageStyle = (self.pageStyle == 1);
    } else {
        darkPageStyle = (UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    }
    return darkPageStyle ? [UIColor colorWithRed:0.05882352941176471 green:0.05882352941176471 blue:0.05882352941176471 alpha:1.0] : %orig;
}
%end

// Fix uYou's appearance not updating if the app is backgrounded
static DownloadsPagerVC *downloadsPagerVC;
static NSUInteger selectedTabIndex;
%hook DownloadsPagerVC
- (id)init {
    downloadsPagerVC = %orig;
    return downloadsPagerVC;
}
- (void)viewPager:(id)viewPager didChangeTabToIndex:(NSUInteger)arg1 fromTabIndex:(NSUInteger)arg2 {
    %orig; selectedTabIndex = arg1;
}
%end
static void refreshUYouAppearance() {
    if (!downloadsPagerVC) return;
    @try {
    [downloadsPagerVC updatePageStyles];
    for (UIViewController *vc in [downloadsPagerVC viewControllers]) {
        if ([vc isKindOfClass:%c(DownloadingVC)]) {
            [(DownloadingVC *)vc updatePageStyles];
            for (UITableViewCell *cell in [(DownloadingVC *)vc tableView].visibleCells)
                if ([cell isKindOfClass:%c(DownloadingCell)])
                    [(DownloadingCell *)cell updatePageStyles];
        }
        else if ([vc isKindOfClass:%c(DownloadedVC)]) {
            [(DownloadedVC *)vc updatePageStyles];
            for (UITableViewCell *cell in [(DownloadedVC *)vc tableView].visibleCells)
                if ([cell isKindOfClass:%c(DownloadedCell)])
                    [(DownloadedCell *)cell updatePageStyles];
        }
    }
    for (UIView *subview in [downloadsPagerVC view].subviews) {
        if ([subview isKindOfClass:[UIScrollView class]]) {
            UIScrollView *tabs = (UIScrollView *)subview;
            NSUInteger i = 0;
            for (UIView *item in tabs.subviews) {
                if ([item isKindOfClass:[UILabel class]]) {
                    UILabel *tabLabel = (UILabel *)item;
                    if (i == selectedTabIndex) {} // Selected tab should be excluded
                    else [tabLabel setTextColor:[UILabel _defaultColor]];
                    i++;
                }
            }
        }
    }
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] refreshUYouAppearance failed: %@", e);
    }
}
%hook UIViewController
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ refreshUYouAppearance(); });
}
%end

// Prevent uYou's playback from colliding with YouTube's
%hook PlayerVC
- (void)close {
    %orig;
    [[%c(PlayerManager) sharedInstance] setSource:nil];
}
%end
%hook HAMPlayerInternal
- (void)play {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[%c(PlayerManager) sharedInstance] pause];
    });
    %orig;
}
%end

// Temporarily disable uYou's bouncy animation cause it's buggy
%hook SSBouncyButton
- (void)beginShrinkAnimation {}
- (void)beginEnlargeAnimation {}
%end

// uYou's stock dialogs start with "uYou\n"; the recreated Shorts download
// sheet starts with "uYouEnhanced\n" and supplies its own header icon.
static BOOL UYUDialogTitleHasStockUYouHeader(NSString *text) {
    return [text containsString:@"uYou\n"];
}

static NSString *UYUDialogTitleWithExtraSpacing(NSString *text) {
    if (!text.length) return text;
    for (NSString *prefix in @[@"uYouEnhanced\n", @"uYou\n"]) {
        NSString *spaced = [prefix stringByAppendingString:@"\n"];
        if ([text containsString:prefix] && ![text containsString:spaced]) {
            text = [text stringByReplacingOccurrencesOfString:prefix withString:spaced];
        }
    }
    return text;
}

// Fix uYou download dialog image + label spacing
%hook GOODialogView
- (id)imageView {
    UIImageView *imageView = %orig;
    UILabel *dialogTitleLabel = nil;
    @try { dialogTitleLabel = [self valueForKey:@"titleLabel"]; } @catch (NSException *e) {}
    if (UYUDialogTitleHasStockUYouHeader(dialogTitleLabel.text)) {
        // Load icon_clipped.png from uYouBundle.bundle
        NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouBundle" ofType:@"bundle"];
        NSBundle *bundle = [NSBundle bundleWithPath:bundlePath];
        NSString *iconPath = [bundle pathForResource:@"icon_clipped" ofType:@"png"];
        UIImage *icon = [UIImage imageWithContentsOfFile:iconPath];
        [imageView setImage:icon];
        // Resize image to 30x30
        CGSize size = CGSizeMake(30, 30);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        [icon drawInRect:CGRectMake(0, 0, size.width, size.height)];
        UIImage *resizedImage = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        [imageView setImage:resizedImage];
    }
    return imageView;
}
// Increase space between uYou label and video title
- (id)titleLabel {
    UILabel *titleLabel = %orig;
    NSString *text = UYUDialogTitleWithExtraSpacing(titleLabel.text);
    if (![text isEqualToString:titleLabel.text]) {
        [titleLabel setText:text];
    }
    return titleLabel;
}
%end

// uYou's speed label between - and + was empty: its button is 26 pt wide but
// YouTube keeps 16 pt of padding on each side, so no room is left for text
// like "1.5x". Make the button wider than its circle by that padding.
%hook YTTransportControlsButtonView
- (void)layoutSubviews {
    %orig;
    UIView *overlay = self.superview;
    if (![overlay respondsToSelector:@selector(resetPlaybackRateButtonView)]) return;
    if (((id (*)(id, SEL))objc_msgSend)(overlay, @selector(resetPlaybackRateButtonView)) != self) return;
    if (![self respondsToSelector:@selector(button)]) return;
    UIButton *button = ((id (*)(id, SEL))objc_msgSend)(self, @selector(button));
    if (![button isKindOfClass:[UIButton class]] || CGRectIsEmpty(self.bounds)) return;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = 0.7;
    button.frame = CGRectInset(self.bounds, -16, 0);
}
%end

%end // gYouFixes

// --- Issue #87: Fix "Save Thumbnail to Camera Roll" crash ---
// uYou's stock implementation can pass a non-CGImage object to Photos on
// modern iOS and crash. Never call the original. Rebuild the image using the
// same thumbnail source pipeline used by downloads.
static NSString *UYUTrimmedString(id value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *trimmed = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return trimmed.length ? trimmed : nil;
}

static NSString *UYUVideoIDFromDownloadItem(id item) {
    if (!item) return nil;
    @try {
        NSString *vid = UYUTrimmedString([item valueForKey:@"videoID"]);
        if (vid.length) return vid;
        id uYouItem = [item valueForKey:@"uYouItem"];
        vid = UYUTrimmedString([uYouItem valueForKey:@"videoID"]);
        if (vid.length) return vid;
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *UYUDownloadsDirectory(void) {
    static NSString *dir = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
        dir = [docs stringByAppendingPathComponent:@"uYouDownloads"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    });
    return dir;
}

static NSData *UYUImageDataFromDownloads(id downloads, NSString *videoID) {
    if (!downloads || !videoID.length) return nil;
    SEL sel = NSSelectorFromString(@"imageForVideoID:");
    if (![downloads respondsToSelector:sel]) return nil;
    @try {
        id value = ((id (*)(id, SEL, id))objc_msgSend)(downloads, sel, videoID);
        if ([value isKindOfClass:[NSData class]]) return (NSData *)value;
        if ([value isKindOfClass:[UIImage class]]) return UIImagePNGRepresentation((UIImage *)value);
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSData *UYULocalThumbnailDataForVideoID(NSString *videoID) {
    if (!videoID.length) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *base = [UYUDownloadsDirectory() stringByAppendingPathComponent:videoID];
    for (NSString *ext in @[@"jpg", @"jpeg", @"png", @"webp"]) {
        NSString *path = [base stringByAppendingPathExtension:ext];
        if ([fm fileExistsAtPath:path]) {
            NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
            if (data.length) return data;
        }
    }
    return nil;
}

static NSString *UYUCurrentVideoID(void) {
    @try {
        id pm = [%c(PlayerManager) respondsToSelector:@selector(sharedInstance)] ? [%c(PlayerManager) sharedInstance] : nil;
        NSString *vid = UYUTrimmedString([pm valueForKey:@"playerID"]);
        if (vid.length) return vid;
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *UYUThumbnailURLStringForVideoID(NSString *videoID) {
    NSString *vid = UYUTrimmedString(videoID);
    if (!vid.length) return nil;
    NSString *encoded = [vid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]] ?: vid;
    // hqdefault is broadly available and is the same family download pipeline uses.
    return [NSString stringWithFormat:@"https://i.ytimg.com/vi/%@/hqdefault.jpg", encoded];
}

static NSData *UYUFetchThumbnailDataForVideoID(NSString *videoID) {
    NSString *urlString = UYUThumbnailURLStringForVideoID(videoID);
    NSURL *url = urlString.length ? [NSURL URLWithString:urlString] : nil;
    if (!url) return nil;

    dispatch_semaphore_t sema = dispatch_semaphore_create(0);
    __block NSData *result = nil;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 15.0;
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && [data isKindOfClass:[NSData class]] && data.length > 0) {
            NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 200;
            if (status >= 200 && status < 300) result = data;
        }
        dispatch_semaphore_signal(sema);
    }] resume];
    dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(16 * NSEC_PER_SEC)));
    return result;
}

static UIImage *UYUThumbnailImageForSave(id sourceItem) {
    NSString *videoID = UYUVideoIDFromDownloadItem(sourceItem) ?: UYUCurrentVideoID();
    NSData *data = nil;

    @try {
        id downloads = [%c(DownloadsManager) respondsToSelector:@selector(sharedInstance)] ? [%c(DownloadsManager) sharedInstance] : nil;
        data = UYUImageDataFromDownloads(downloads, videoID);
    } @catch (__unused NSException *e) {}

    if (!data.length) data = UYULocalThumbnailDataForVideoID(videoID);
    if (!data.length) data = UYUFetchThumbnailDataForVideoID(videoID);
    if (!data.length) return nil;

    UIImage *image = [UIImage imageWithData:data];
    if (!image.CGImage) return nil;
    return image;
}

static void UYUShowThumbnailSaveHUD(BOOL success, BOOL denied) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *title = success ? LOC(@"DONE") : LOC(@"ERROR");
        NSString *message = nil;
        if (success) {
            message = LOC(@"PHOTO_SAVED");
            if (![message isKindOfClass:[NSString class]] || message.length == 0 || [message isEqualToString:@"PHOTO_SAVED"]) {
                message = @"Saved to Photos.";
            }
        } else if (denied) {
            message = LOC(@"NO_PHOTO_ACCESS");
            if (![message isKindOfClass:[NSString class]] || message.length == 0 || [message isEqualToString:@"NO_PHOTO_ACCESS"]) {
                message = @"Photos access is required to save thumbnails.";
            }
        } else {
            message = @"Could not save thumbnail.";
        }

        UIWindow *window = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { window = w; break; }
            }
            if (window) break;
        }
        if (!window) window = UIApplication.sharedApplication.keyWindow;
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:LOC(@"OK") style:UIAlertActionStyleDefault handler:nil]];
        [top presentViewController:alert animated:YES completion:nil];
    });
}

static void UYUSaveThumbnailImageToPhotos(UIImage *image) {
    if (!image) {
        UYUShowThumbnailSaveHUD(NO, NO);
        return;
    }

    void (^saveBlock)(void) = ^{
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetChangeRequest creationRequestForAssetFromImage:image];
        } completionHandler:^(BOOL success, NSError *error) {
            if (!success) {
                UYTDebugWarn(@"[uYouCompatibility] thumbnail save failed: %@", error.localizedDescription ?: error);
            }
            UYUShowThumbnailSaveHUD(success, NO);
        }];
    };

    if (@available(iOS 14, *)) {
        PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
        if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
            saveBlock();
            return;
        }
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus newStatus) {
                if (newStatus == PHAuthorizationStatusAuthorized || newStatus == PHAuthorizationStatusLimited) {
                    saveBlock();
                } else {
                    UYUShowThumbnailSaveHUD(NO, YES);
                }
            }];
            return;
        }
        UYUShowThumbnailSaveHUD(NO, YES);
        return;
    }

    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatus];
    if (status == PHAuthorizationStatusAuthorized) {
        saveBlock();
    } else if (status == PHAuthorizationStatusNotDetermined) {
        [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus newStatus) {
            if (newStatus == PHAuthorizationStatusAuthorized) saveBlock();
            else UYUShowThumbnailSaveHUD(NO, YES);
        }];
    } else {
        UYUShowThumbnailSaveHUD(NO, YES);
    }
}

static void UYUSaveThumbnailForItem(id item) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @try {
            UIImage *image = UYUThumbnailImageForSave(item);
            if (!image) {
                UYTDebugWarn(@"[uYouCompatibility] no thumbnail image available for save");
                UYUShowThumbnailSaveHUD(NO, NO);
                return;
            }
            UYUSaveThumbnailImageToPhotos(image);
        } @catch (NSException *e) {
            UYTDebugWarn(@"[uYouCompatibility] thumbnail save exception: %@", e);
            UYUShowThumbnailSaveHUD(NO, NO);
        }
    });
}

%group gYouThumbnailFixes

%hook DownloadsManager
- (void)savePhoto:(id)item {
    UYTDebugInfo(@"[uYouCompatibility] savePhoto: using safe thumbnail pipeline");
    UYUSaveThumbnailForItem(item);
}
- (void)saveThumbnail:(id)item {
    UYTDebugInfo(@"[uYouCompatibility] saveThumbnail: using safe thumbnail pipeline");
    UYUSaveThumbnailForItem(item);
}
- (void)saveThumbnailToCameraRoll:(id)item {
    UYTDebugInfo(@"[uYouCompatibility] saveThumbnailToCameraRoll: using safe thumbnail pipeline");
    UYUSaveThumbnailForItem(item);
}
- (void)savePhotoToCameraRollWithImage:(UIImage *)image {
    // Never call original; source object may not be a real CGImage-backed UIImage.
    UYTDebugInfo(@"[uYouCompatibility] savePhotoToCameraRollWithImage: rerouted to safe thumbnail pipeline");
    UYUSaveThumbnailForItem(nil);
}
%end

// uYou 3.0.4's DownloadsManager has none of the methods above. Its "Save
// Thumbnail to Camera Roll" calls UIImageWriteToSavedPhotosAlbum() with
// cell.metadata[@"image"], which is the thumbnail's file path (an NSString).
// UIKit hands that to this instance method, where Photos sends it -CGImage and
// the app aborts. Load the image from the path before Photos sees it.
%hook PHPhotoLibrary
- (void)legacySaveImageToCameraRoll:(id)image
                   completionTarget:(id)target
                 completionSelector:(SEL)selector
                        contextInfo:(void *)contextInfo {
    if ([image isKindOfClass:[UIImage class]]) {
        %orig;
        return;
    }
    UIImage *loaded = nil;
    if ([image isKindOfClass:[NSString class]]) {
        loaded = [UIImage imageWithContentsOfFile:(NSString *)image];
    } else if ([image isKindOfClass:[NSURL class]]) {
        loaded = [UIImage imageWithContentsOfFile:[(NSURL *)image path]];
    } else if ([image isKindOfClass:[NSData class]]) {
        loaded = [UIImage imageWithData:(NSData *)image];
    }
    if (!loaded.CGImage) {
        UYTDebugWarn(@"[uYouCompatibility] legacySaveImageToCameraRoll: no image in %@", NSStringFromClass([image class]));
        return;
    }
    UYTDebugInfo(@"[uYouCompatibility] legacySaveImageToCameraRoll: loaded %@ from its file", NSStringFromClass([image class]));
    %orig(loaded, target, selector, contextInfo);
}
%end
%end // gYouThumbnailFixes

// Fix uYou varispeed controller fallback.
%group gVarispeedFallbackFix
%hook YTPlayerViewController
- (id)varispeedController {
    id controller = %orig;
    if (controller == nil && [self respondsToSelector:@selector(overlayManager)]) {
        @try {
            id overlayManager = [self overlayManager];
            if (overlayManager && [overlayManager respondsToSelector:@selector(varispeedController)])
                controller = [overlayManager varispeedController];
        } @catch (NSException *e) {
            UYTPatchWarn(@"[uYouCompatibility] varispeedController fallback failed: %@", e);
        }
    }
    return controller;
}
%end
%end // gVarispeedFallbackFix

// uYou Download Fixes (#948, #70, #520, #241, #814, #813, #735)

%group gYouDownloadFixes

// --- Background Download Session Support (#70, #159) ---
%hook DownloadsManager
- (void)setupURLSessionConfiguration {
    %orig;
}
%end

// --- Prevent Idle Timer During Downloads (#813) ---
static BOOL uYouDownloadIsActive = NO;
static NSInteger uYouActiveDownloadCount = 0;

// --- WebM Audio Format Fix (#771, #465, #814) ---
static BOOL uYouConvertWebmAudioToM4a(NSString *webmPath, NSString *m4aPath) {
    if (!webmPath || !m4aPath) return NO;

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:webmPath]) return NO;
    if ([webmPath isEqualToString:m4aPath]) return NO;

    if (!UYTFFConvertWebmAudioToM4a(webmPath, m4aPath)) {
        UYTPatchWarn(@"[uYouCompatibility] WebM to M4A conversion failed: %@", webmPath);
        return NO;
    }

    AVURLAsset *check = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:m4aPath] options:nil];
    AVAssetTrack *audioTrack = [[check tracksWithMediaType:AVMediaTypeAudio] firstObject];
    unsigned long long fileSize = [[fm attributesOfItemAtPath:m4aPath error:nil] fileSize];
    if (audioTrack && CMTimeCompare(check.duration, kCMTimeZero) > 0) {
        UYTPatchInfo(@"[uYouCompatibility] WebM->M4A conversion succeeded: %@ (%llu bytes, %.1fs)",
                     m4aPath, fileSize, CMTimeGetSeconds(check.duration));
        return YES;
    }
    UYTPatchWarn(@"[uYouCompatibility] WebM->M4A output exists but has no valid audio track/duration: %@", m4aPath);
    [fm removeItemAtPath:m4aPath error:nil];
    return NO;
}

// Point uYouItem's tmpAudioPath at the converted m4a via audioFormat (#1010:
// tmpAudioPath has no setter, so KVC on it throws NSUnknownKeyException).
static BOOL UYTPointItemAtConvertedAudio(id uyouItem, NSString *webmPath, NSString *m4aPath) {
    @try {
        [uyouItem setValue:@"m4a" forKey:@"audioFormat"];
        NSString *now = [uyouItem valueForKey:@"tmpAudioPath"];
        if (![now isEqualToString:m4aPath]) {
            UYTPatchWarn(@"[uYouCompatibility] tmpAudioPath is %@ after conversion, expected %@", now, m4aPath);
            return NO;
        }
        [[NSFileManager defaultManager] removeItemAtPath:webmPath error:nil];
        UYTPatchInfo(@"[uYouCompatibility] item now points at converted audio %@", m4aPath);
        return YES;
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] could not point item at converted audio: %@", e);
        return NO;
    }
}

// Post-conversion check: is the item's audio still WebM? If yes, calling
// %orig would hang forever inside AVAssetExportSession (it never completes
// an mp4+webm merge and never throws), so callers must skip the merge.
// Content-sniffed via magic bytes (UYTFileLooksLikeWebm) rather than by
// extension alone, so a lying file name cannot walk into the hang.
static BOOL UYTAudioStillWebm(id item) {
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (!uyouItem) return NO;
        NSString *audioPath = [uyouItem valueForKey:@"tmpAudioPath"] ?: [uyouItem valueForKey:@"cachedAudioPath"];
        if (!audioPath) return NO;
        return UYTFileLooksLikeWebm(audioPath);
    } @catch (NSException *e) {
        return NO;
    }
}

// The audio leg is allowed to be empty when a download failed or was cancelled.
// Running ffmpeg over a 0-byte file cannot succeed, so callers finalize the
// video instead of waiting for a conversion that will never produce audio.
static NSString *UYTAudioPathForItem(id item) {
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (!uyouItem) return nil;
        NSString *audioPath = [uyouItem valueForKey:@"tmpAudioPath"];
        if (!audioPath.length) audioPath = [uyouItem valueForKey:@"cachedAudioPath"];
        return audioPath;
    } @catch (NSException *e) {
        return nil;
    }
}

static BOOL UYTAudioLegHasBytes(id item) {
    NSString *audioPath = UYTAudioPathForItem(item);
    if (!audioPath.length) return NO;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:audioPath error:nil];
    return attrs && [attrs fileSize] > 0;
}

// AVAssetExportSession merges into a silent mp4 when the audio leg is empty;
// detect that case up front so the result is a muxed file rather than a stall.
static void UYTFallbackToVideoOnly(id item);

static BOOL UYTFinalizeWithoutMerge(id item, NSString *reason) {
    UYTPatchWarn(@"[uYouCompatibility] %@ - finalizing without merge", reason ?: @"audio leg unusable");
    UYTFallbackToVideoOnly(item);
    return YES;
}

static BOOL UYTFileHasAudioTrack(NSString *path) {
    if (!path.length) return NO;
    @try {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
        return [[asset tracksWithMediaType:AVMediaTypeAudio] count] > 0;
    } @catch (NSException *e) {
        return NO;
    }
}

// A completion candidate must be a real, non-empty, natively playable file.
// Zero-byte legs and raw WebM must never be presented as a finished download
// (#997/#1024: "Completed" with null audio / 0-byte media).
static BOOL UYTUsableFinalFile(NSString *path) {
    if (!path.length) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDirectory = NO;
    if (![fm fileExistsAtPath:path isDirectory:&isDirectory] || isDirectory) return NO;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (!attrs || [attrs fileSize] <= 0) return NO;
    return !UYTFileLooksLikeWebm(path);
}

// Finish the download gracefully instead of hanging. Prefers our pipeline's
// muxed mp4 (video+audio) when available; otherwise falls back to uYou's
// cached video-only stream.
static void UYTFallbackToVideoOnly(id item) {
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (!uyouItem) return;
        NSString *filePath = [uyouItem filePath];
        if (!filePath) return;

        NSString *src = nil;
        BOOL usedMuxed = NO;
        NSString *vid = nil;
        if ([uyouItem respondsToSelector:@selector(videoID)]) {
            vid = [uyouItem valueForKey:@"videoID"];
        }
        NSFileManager *fm = [NSFileManager defaultManager];

        // 1) Preferred: a completed pipeline file. uYou and our pipeline use
        // different folders across versions, so check every known location.
        if (vid.length) {
            NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject];
            NSArray<NSString *> *relativeCandidates = @[
                [NSString stringWithFormat:@"uYou/Downloaded/%@.mp4", vid],
                [NSString stringWithFormat:@"uYouDownloads/%@.mp4", vid],
                [NSString stringWithFormat:@"Downloaded/%@.mp4", vid],
            ];
            for (NSString *relative in relativeCandidates) {
                NSString *candidate = [docs stringByAppendingPathComponent:relative];
                if (UYTUsableFinalFile(candidate)) {
                    src = candidate;
                    usedMuxed = YES;
                    break;
                }
            }
        }
        // 2) Otherwise: uYou's cached video-only stream (silent, but playable).
        NSString *cachedVideoPath = [uyouItem cachedVideoPath];
        if (!src && cachedVideoPath && [fm fileExistsAtPath:cachedVideoPath]) src = cachedVideoPath;
        // 3) The video-only leg file of THIS item (…_Video.mp4 already on disk).
        @try {
            NSString *itemPath = [item respondsToSelector:@selector(filePath)] ? [item filePath] : nil;
            if (!src && itemPath.length &&
                [itemPath.pathExtension.lowercaseString isEqualToString:@"mp4"] &&
                [itemPath rangeOfString:@"_Video"].location != NSNotFound &&
                [fm fileExistsAtPath:itemPath]) {
                src = itemPath;
            }
        } @catch (NSException *e) {}

        if (src && UYTUsableFinalFile(src)) {
            BOOL sourceHasAudio = UYTFileHasAudioTrack(src);
            BOOL alreadyInPlace = [[src stringByStandardizingPath]
                isEqualToString:[filePath stringByStandardizingPath]];
            BOOL ok = alreadyInPlace;
            if (!alreadyInPlace) {
                if ([fm fileExistsAtPath:filePath]) [fm removeItemAtPath:filePath error:nil];
                NSError *err = nil;
                ok = [fm moveItemAtPath:src toPath:filePath error:&err];
                if (!ok) ok = [fm copyItemAtPath:src toPath:filePath error:&err];
            }
            if (ok && UYTUsableFinalFile(filePath)) {
                UYTPatchWarn(@"[uYouCompatibility] Completed without merge (%@): %@",
                             sourceHasAudio ? @"muxed stream keeps audio" :
                                              (usedMuxed ? @"pipeline file" : @"video-only stream"),
                             filePath);
            } else {
                UYTPatchErr(@"[uYouCompatibility] no-merge fallback produced an unusable file: %@", filePath);
            }
        } else {
            UYTPatchErr(@"[uYouCompatibility] no-merge fallback found no usable candidate for %@", vid ?: @"unknown video");
        }
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] no-merge fallback failed: %@", e);
    }
}

// AVAssetExportSession silent-hang family (#452/#241/#520/#830/#676).
static void UYTArmStallWatchdog(id item, NSTimeInterval seconds) {
    __weak id weakItem = item;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        id strongItem = weakItem;
        if (!strongItem) return;
        @try {
            uYouItem *ui = [strongItem valueForKey:@"uYouItem"];
            if (!ui) return;
            NSString *filePath = [ui filePath];
            if (!filePath.length) return;

            NSFileManager *fm = [NSFileManager defaultManager];

            BOOL finished = NO;
            if ([ui respondsToSelector:@selector(isDownloadFinished)]) {
                finished = [ui isDownloadFinished];
            }
            if (!finished) {
                NSDictionary *attrs = [fm attributesOfItemAtPath:filePath error:nil];
                finished = (attrs && [attrs fileSize] > 0);
            }
            if (finished) return; // completed normally

            UYTPatchWarn(@"[uYouCompatibility] download stalled >%.0fs - forcing completion", seconds);

            NSMutableArray<NSString *> *candidates = [NSMutableArray array];
            NSString *vid = nil;
            if ([ui respondsToSelector:@selector(videoID)]) vid = [ui valueForKey:@"videoID"];
            if (vid.length) {
                NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject];
                for (NSString *relative in @[
                    [NSString stringWithFormat:@"uYou/Downloaded/%@.mp4", vid],
                    [NSString stringWithFormat:@"uYouDownloads/%@.mp4", vid],
                    [NSString stringWithFormat:@"Downloaded/%@.mp4", vid],
                ]) {
                    [candidates addObject:[docs stringByAppendingPathComponent:relative]];
                }
            }
            // Converted/downloaded audio (skip raw webm - unplayable natively)
            for (NSString *key in @[@"tmpAudioPath", @"cachedAudioPath"]) {
                NSString *p = [ui valueForKey:key];
                if (p.length && ![p.pathExtension.lowercaseString isEqualToString:@"webm"]) [candidates addObject:p];
            }
            NSString *cv = [ui cachedVideoPath];
            if (cv.length) [candidates addObject:cv];
            // The video-only leg of THIS item (…_Video.mp4 already on disk).
            @try {
                NSString *itemPath = [strongItem respondsToSelector:@selector(filePath)] ? [strongItem filePath] : nil;
                if (itemPath.length &&
                    [itemPath.pathExtension.lowercaseString isEqualToString:@"mp4"] &&
                    [itemPath rangeOfString:@"_Video"].location != NSNotFound &&
                    [fm fileExistsAtPath:itemPath]) {
                    [candidates addObject:itemPath];
                }
            } @catch (NSException *e) {}

            for (NSString *cand in candidates) {
                if (!UYTUsableFinalFile(cand)) continue;
                BOOL ok = [[cand stringByStandardizingPath]
                    isEqualToString:[filePath stringByStandardizingPath]];
                if (!ok) {
                    if ([fm fileExistsAtPath:filePath]) [fm removeItemAtPath:filePath error:nil];
                    ok = [fm moveItemAtPath:cand toPath:filePath error:nil];
                    if (!ok) ok = [fm copyItemAtPath:cand toPath:filePath error:nil];
                }
                if (ok && UYTUsableFinalFile(filePath)) {
                    UYTPatchWarn(@"[uYouCompatibility] forced completion via %@", cand);
                    // Mimic uYou's native completion: it posts download/conversion
                    // notifications so cells + lists refresh. Object = the item.
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [[NSNotificationCenter defaultCenter]
                            postNotificationName:@"downloadDidCompleteNotification" object:strongItem];
                        [[NSNotificationCenter defaultCenter]
                            postNotificationName:@"conversionDidCompleteNotification" object:strongItem];
                    });
                    return;
                }
            }
            // No playable candidate: never report success (#997/#1024).
            UYTPatchErr(@"[uYouCompatibility] stalled download has no usable file - refusing to mark Completed: %@", filePath);
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:@"uYouDownloadMetadataFailed" object:strongItem];
            });
        } @catch (NSException *e) {}
    });
}

%hook DownloadsManager
- (void)getLinksLocallyPlayerItem:(id)item videoID:(id)videoID sourceView:(id)sourceView isShorts:(BOOL)isShorts {
    // Modern Shorts (YouTube 21.x) no longer exposes the 2023 player-item layout
    // this legacy path walks. The Shorts button now seeds the pipeline directly
    // and calls startDownloadWithRequestItem:info:, so never re-enter the old
    // Shorts link builder and crash on the modern controller.
    if (isShorts) {
        UYTPatchInfo(@"[uYouCompatibility] ignoring legacy Shorts link builder for %@", videoID);
        return;
    }
    // Prefetch working stream URLs (#1010): setRemoteURL: in DownloadPipeline.xm
    // swaps any broken URL for the resolved one. Best case fixes the HTTP 400
    // dead end; worst case uYou keeps its own URL.
    if (videoID) {
        @try {
            NSString *vid = [NSString stringWithFormat:@"%@", videoID];
            if (vid.length) UYTRefreshResolvedURLsForVideo(vid);
        } @catch (NSException *e) {
            UYTPatchWarn(@"[uYouCompatibility] resolved-URL refresh failed: %@", e);
        }
    }
    %orig;
    uYouActiveDownloadCount++;
    if (!uYouDownloadIsActive) {
        uYouDownloadIsActive = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            [[UIApplication sharedApplication] setIdleTimerDisabled:YES];
        });
    }
}
%end

// --- uYou's own converter ("Conversion failed with code %d") ---
// uYou.dylib's bundled old MobileFFmpeg can't decode webm/opus, so log calls
// so a report shows what the converter was handed before it fails with rc != 0.
%hook DownloadsManager
- (int)convertVideo:(id)video toAudio:(id)audio {
    @try {
        NSString *videoDesc = video ? [NSString stringWithFormat:@"%@ (%@)", NSStringFromClass([video class]), video] : @"(nil)";
        NSString *audioDesc = audio ? [NSString stringWithFormat:@"%@ (%@)", NSStringFromClass([audio class]), audio] : @"(nil)";
        UYTPatchInfo(@"[uYouCompatibility] convertVideo:toAudio: called video=%@ audio=%@", videoDesc, audioDesc);
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] convertVideo:toAudio: arg description failed: %@", e);
    }
    int rc = %orig;
    @try {
        UYTPatchInfo(@"[uYouCompatibility] convertVideo:toAudio: rc=%d", rc);
    } @catch (NSException *e) {}
    return rc;
}
%end

// --- Format Detection Fallback (#735, #814, #520) ---
%hook uYouItem
- (BOOL)isMP4 {
    BOOL origResult = %orig;
    if (origResult) return YES;

    NSString *typeAndQuality = [self valueForKey:@"typeAndQuality"];
    if (!typeAndQuality) {
        typeAndQuality = self.qualityLabel;
    }

    if (typeAndQuality) {
        NSString *lower = [typeAndQuality lowercaseString];
        if ([lower containsString:@"audio"] ||
            [lower containsString:@"mp4a"] ||
            [lower containsString:@"mp4v"] ||
            [lower containsString:@"mp4"] ||
            [lower containsString:@"avc1"] ||
            [lower containsString:@"video/mp4"]) {
            return YES;
        }
    }

    NSString *filePath = self.filePath;
    if (filePath) {
        return [[filePath pathExtension] isEqualToString:@"mp4"];
    }

    return NO;
}
%end

// --- Metadata Attachment Exception Handling (#1010, #241, #814, #771, #947) ---
// AddMetadata can throw on corrupt/webm audio; convert to m4a first, point the
// item at it via audioFormat (#1010), skip the merge if still WebM, watchdog it.
%hook DownloadsManager
- (void)addMetadataToAudioForDownloadItem:(id)item {
    @try {
        id ui = [item valueForKey:@"uYouItem"];
        UYTDebugInfo(@"[uYouCompatibility] addMetadata entered file=%@ audio=%@",
                     [item valueForKey:@"filePath"],
                     ui ? [ui valueForKey:@"tmpAudioPath"] : nil);
    } @catch (NSException *e) {}
    if (!UYTAudioLegHasBytes(item)) {
        UYTFinalizeWithoutMerge(item, @"audio leg is empty/missing");
        return;
    }
    // Pre-fix: convert webm audio to m4a if needed (#771, #465, #1010)
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (uyouItem) {
            NSString *audioPath = [uyouItem valueForKey:@"tmpAudioPath"];
            if (!audioPath) audioPath = [uyouItem valueForKey:@"cachedAudioPath"];
            if (audioPath && [[audioPath pathExtension] isEqualToString:@"webm"]) {
                NSString *m4aPath = [[audioPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"m4a"];
                if (uYouConvertWebmAudioToM4a(audioPath, m4aPath)) {
                    UYTPointItemAtConvertedAudio(uyouItem, audioPath, m4aPath);
                }
            }
        }
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] WebM pre-conversion in addMetadata failed: %@", e);
    }

    // Anti-hang guard: %orig would sit inside AVAssetExportSession forever
    // if the audio is still WebM - finish without metadata instead.
    if (UYTAudioStillWebm(item)) {
        UYTPatchWarn(@"[uYouCompatibility] Audio still WebM after conversion - skipping merge to avoid infinite hang");
        UYTFallbackToVideoOnly(item);
        return;
    }

    UYTArmStallWatchdog(item, 30.0);
    @try {
        %orig;
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] addMetadataToAudio failed: %@ for item: %@", e, item);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"uYouDownloadMetadataFailed" object:nil];
        });
    }
}
%end

// --- Audio/Video Merge with WebM Audio Fix (#1010, #241, #771, #465, #814) ---
// AVAssetExportSession can't merge mp4 + webm (hangs forever); convert to m4a,
// point the item at it via audioFormat, skip if still WebM, watchdog it.
%hook DownloadsManager
- (void)mergeAudioWithMP4VideoForDownloadItem:(id)item {
    @try {
        id ui = [item valueForKey:@"uYouItem"];
        UYTDebugInfo(@"[uYouCompatibility] mergeMP4 entered file=%@ audio=%@ video=%@",
                     [item valueForKey:@"filePath"],
                     ui ? [ui valueForKey:@"tmpAudioPath"] : nil,
                     ui ? [ui valueForKey:@"tmpVideoPath"] : nil);
    } @catch (NSException *e) {}
    if (!UYTAudioLegHasBytes(item)) {
        UYTFinalizeWithoutMerge(item, @"audio leg is empty/missing");
        return;
    }
    // Pre-fix: convert webm audio to m4a before the merge (#771, #465, #1010)
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (uyouItem) {
            NSString *audioPath = [uyouItem valueForKey:@"tmpAudioPath"];
            if (!audioPath) audioPath = [uyouItem valueForKey:@"cachedAudioPath"];
            if (audioPath && [[audioPath pathExtension] isEqualToString:@"webm"]) {
                NSString *m4aPath = [[audioPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"m4a"];
                if (uYouConvertWebmAudioToM4a(audioPath, m4aPath)) {
                    if (UYTPointItemAtConvertedAudio(uyouItem, audioPath, m4aPath)) {
                        UYTPatchInfo(@"[uYouCompatibility] Converted webm audio to m4a for merge: %@", m4aPath);
                    }
                } else {
                    UYTPatchWarn(@"[uYouCompatibility] WebM to M4A conversion failed, merge may hang: %@", audioPath);
                }
            }
        }
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] WebM pre-conversion in mergeMP4 failed: %@", e);
    }

    // Anti-hang (#452/#520/#830 family): if the audio is still WebM the merge
    // would sit at "Converting 0%" forever - finish video-only instead.
    if (UYTAudioStillWebm(item)) {
        UYTPatchWarn(@"[uYouCompatibility] Audio still WebM after conversion - skipping merge to avoid infinite hang");
        UYTFallbackToVideoOnly(item);
        return;
    }

    // Generic stall watchdog (covers non-webm hangs too).
    UYTArmStallWatchdog(item, 45.0);

    @try {
        %orig;
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] mergeAudioWithMP4Video failed: %@ for item: %@", e, item);
        // Fall back: use the video file as-is (without merged audio)
        @try {
            uYouItem *uyouItem2 = [item valueForKey:@"uYouItem"];
            if (uyouItem2) {
                NSString *cachedVideoPath = [uyouItem2 cachedVideoPath];
                NSString *filePath = [uyouItem2 filePath];
                if (cachedVideoPath && filePath) {
                    NSFileManager *fm = [NSFileManager defaultManager];
                    if ([fm fileExistsAtPath:cachedVideoPath]) {
                        [fm moveItemAtPath:cachedVideoPath toPath:filePath error:nil];
                    }
                }
            }
        } @catch (NSException *innerE) {
            UYTPatchWarn(@"[uYouCompatibility] Fallback merge recovery also failed: %@", innerE);
        }
    }
}

- (void)mergeAudioWithVideoForDownloadItem:(id)item {
    @try {
        id ui = [item valueForKey:@"uYouItem"];
        UYTDebugInfo(@"[uYouCompatibility] mergeAV entered file=%@ audio=%@ video=%@",
                     [item valueForKey:@"filePath"],
                     ui ? [ui valueForKey:@"tmpAudioPath"] : nil,
                     ui ? [ui valueForKey:@"tmpVideoPath"] : nil);
    } @catch (NSException *e) {}
    if (!UYTAudioLegHasBytes(item)) {
        UYTFinalizeWithoutMerge(item, @"audio leg is empty/missing");
        return;
    }
    // Pre-fix: convert webm audio to m4a before the merge (#771, #465, #1010)
    @try {
        uYouItem *uyouItem = [item valueForKey:@"uYouItem"];
        if (uyouItem) {
            NSString *audioPath = [uyouItem valueForKey:@"tmpAudioPath"];
            if (!audioPath) audioPath = [uyouItem valueForKey:@"cachedAudioPath"];
            if (audioPath && [[audioPath pathExtension] isEqualToString:@"webm"]) {
                NSString *m4aPath = [[audioPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"m4a"];
                if (uYouConvertWebmAudioToM4a(audioPath, m4aPath)) {
                    if (UYTPointItemAtConvertedAudio(uyouItem, audioPath, m4aPath)) {
                        UYTPatchInfo(@"[uYouCompatibility] Converted webm audio to m4a for merge: %@", m4aPath);
                    }
                } else {
                    UYTPatchWarn(@"[uYouCompatibility] WebM to M4A conversion failed, merge may hang: %@", audioPath);
                }
            }
        }
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] WebM pre-conversion in mergeAudio failed: %@", e);
    }

    // Anti-hang guard (same as above) for the generic audio+video merge path.
    if (UYTAudioStillWebm(item)) {
        UYTPatchWarn(@"[uYouCompatibility] Audio still WebM after conversion - skipping merge to avoid infinite hang");
        UYTFallbackToVideoOnly(item);
        return;
    }

    // Generic stall watchdog.
    UYTArmStallWatchdog(item, 45.0);

    @try {
        %orig;
    } @catch (NSException *e) {
        UYTPatchWarn(@"[uYouCompatibility] mergeAudioWithVideo failed: %@ for item: %@", e, item);
        @try {
            uYouItem *uyouItem2 = [item valueForKey:@"uYouItem"];
            if (uyouItem2) {
                NSString *cachedVideoPath = [uyouItem2 cachedVideoPath];
                NSString *filePath = [uyouItem2 filePath];
                if (cachedVideoPath && filePath) {
                    NSFileManager *fm = [NSFileManager defaultManager];
                    if ([fm fileExistsAtPath:cachedVideoPath]) {
                        [fm moveItemAtPath:cachedVideoPath toPath:filePath error:nil];
                    }
                }
            }
        } @catch (NSException *innerE) {
            UYTPatchWarn(@"[uYouCompatibility] Fallback merge recovery also failed: %@", innerE);
        }
    }
}
%end

// --- File Access / Entitlement Error Recovery (#520, #241, #735) ---
%hook NSFileManager
- (BOOL)moveItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error {
    BOOL result = %orig;

    if (!result && error && *error) {
        if ([*error code] == NSFileWriteNoPermissionError ||
            [*error code] == NSFileWriteFileExistsError ||
            [*error domain] == NSPOSIXErrorDomain) {

            NSString *docsDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject];
            NSString *fallbackName = [dstPath lastPathComponent];
            NSString *fallbackPath = [docsDir stringByAppendingPathComponent:@"uYouDownloads"];
            fallbackPath = [fallbackPath stringByAppendingPathComponent:fallbackName];

            [[NSFileManager defaultManager] createDirectoryAtPath:[fallbackPath stringByDeletingLastPathComponent]
                                   withIntermediateDirectories:YES
                                                    attributes:nil
                                                         error:nil];

            NSError *fallbackError = nil;
            result = [self moveItemAtPath:srcPath toPath:fallbackPath error:&fallbackError];
            if (result) {
                UYTPatchInfo(@"[uYouCompatibility] File moved to Documents fallback: %@", fallbackPath);
            } else {
                result = [self copyItemAtPath:srcPath toPath:fallbackPath error:&fallbackError];
                if (result) {
                    UYTPatchInfo(@"[uYouCompatibility] File copied to Documents fallback: %@", fallbackPath);
                }
            }
        }
    }

    return result;
}

- (BOOL)copyItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error {
    NSString *dstDir = [dstPath stringByDeletingLastPathComponent];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dstDir]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dstDir
                               withIntermediateDirectories:YES
                                                attributes:nil
                                                     error:nil];
    }
    return %orig;
}
%end

// --- Idle Timer Restore on App Background (#813) ---
%hook YTAppDelegate
- (void)applicationDidEnterBackground:(UIApplication *)application {
    if (uYouDownloadIsActive) {
        uYouDownloadIsActive = NO;
        uYouActiveDownloadCount = 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            [[UIApplication sharedApplication] setIdleTimerDisabled:NO];
        });
    }
    %orig;
}
%end

%end // gYouDownloadFixes

// --- Speed overlay / auto-fullscreen regressions (#795, #681, #917, #956) ---
// Persistent playback rate storage
static float uYouSavedPlaybackRate = 0.0f;

@protocol UYTPlaybackRateModelLike <NSObject>
@optional
- (float)effectivePlaybackRate;
- (float)activeRate;
- (float)rate;
@end

static void UYTSavePlaybackRate(float rate, BOOL isExplicitPick) {
    // Persist only explicit user choices (speed buttons / speed menu).
    // Auto-saving transient/system rates can lock playback speed unexpectedly (#1072).
    if (!isExplicitPick) return;
    if (rate <= 0.0f) return;

    if (rate == 1.0f) {
        // User explicitly chose normal speed: clear saved override.
        uYouSavedPlaybackRate = 0.0f;
        [[NSUserDefaults standardUserDefaults] setFloat:0.0f forKey:@"uYouSavedPlaybackRate"];
        return;
    }

    uYouSavedPlaybackRate = rate;
    [[NSUserDefaults standardUserDefaults] setFloat:rate forKey:@"uYouSavedPlaybackRate"];
}

static float UYTRateFromModel(id<UYTPlaybackRateModelLike> model) {
    if (!model) return 0.0f;
    @try {
        if ([model respondsToSelector:@selector(effectivePlaybackRate)]) {
            return [model effectivePlaybackRate];
        }
        if ([model respondsToSelector:@selector(activeRate)]) {
            return [model activeRate];
        }
        if ([model respondsToSelector:@selector(rate)]) {
            return [model rate];
        }
    } @catch (NSException *e) {}
    return 0.0f;
}

static float UYTHAMPlayerInternalRate(id player) {
    if (!player) return 0.0f;
    if ([player respondsToSelector:@selector(rate)]) {
        return [(HAMPlayerInternal *)player rate];
    }
    Ivar rateIvar = class_getInstanceVariable([player class], "_rate");
    if (rateIvar) {
        return *(const float *)((const char *)(__bridge const void *)player + ivar_getOffset(rateIvar));
    }
    return 0.0f;
}

// Set while one of uYou's own speed buttons (-, reset, +) is handled, so a
// pick of 1x there counts as the user's choice like in the native menu (#956).
// #487: suspend persistence overrides while fullscreen/orientation transitions settle.
static BOOL gUYTSpeedButtonPressed = NO;
static BOOL gUYTPlayerTransitioning = NO;
static NSUInteger gUYTPlayerTransitionGeneration = 0;

static BOOL UYTIsMainVideoPlayer(id playerVC) {
    if (!playerVC) return NO;
    @try {
        if ([playerVC respondsToSelector:@selector(contentVideoPlayerOverlay)]) {
            id overlay = [playerVC valueForKey:@"contentVideoPlayerOverlay"];
            Class mainOverlayClass = %c(YTMainAppVideoPlayerOverlayViewController);
            // No overlay / non-main overlay means this is not the main watch player.
            // Shorts players can report a nil overlay on YouTube 21.x (#1073).
            if (mainOverlayClass) {
                return overlay && [overlay isKindOfClass:mainOverlayClass];
            }
        }
    } @catch (NSException *e) {}
    // Fallback when overlay/type cannot be inspected: preserve legacy main-player behavior.
    return YES;
}

// Tracks whether the most recent speed/player event came from the main video player.
// Shorts players use the same VC/player classes for hold-to-speed; we must not persist
// their temporary 2x or block the 1x reset when the gesture ends (#1073).
static BOOL gUYTMainPlayerActive = YES;

static UIViewController *UYTSpeedViewControllerForView(id view) {
    // Walk responder chain starting from view if it is a UIView
    if ([view isKindOfClass:[UIView class]]) {
        UIResponder *responder = (UIView *)view;
        while (responder) {
            if ([responder isKindOfClass:[UIViewController class]]) return (UIViewController *)responder;
            responder = [responder nextResponder];
        }
    }
    // If view itself is a UIViewController
    if ([view isKindOfClass:[UIViewController class]]) return (UIViewController *)view;
    // Try next responder (handles YTPlayerOverlayManager and similar)
    if (view && [view respondsToSelector:@selector(nextResponder)]) {
        return UYTSpeedViewControllerForView([view nextResponder]);
    }
    return nil;
}

static NSUInteger UYTBeginPlayerTransition(void) {
    gUYTPlayerTransitioning = YES;
    return ++gUYTPlayerTransitionGeneration;
}

static void UYTFinishPlayerTransition(NSUInteger generation, id playerVC, id<UIViewControllerTransitionCoordinator> coordinator) {
    dispatch_block_t finish = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != gUYTPlayerTransitionGeneration) return;
            gUYTPlayerTransitioning = NO;
            float savedRate = [[NSUserDefaults standardUserDefaults] floatForKey:@"uYouSavedPlaybackRate"];
            if (savedRate <= 0.0f || savedRate == 1.0f || !UYTIsMainVideoPlayer(playerVC)) return;
            @try {
                CGFloat currentRate = [playerVC respondsToSelector:@selector(currentPlaybackRate)] ? ((CGFloat (*)(id, SEL))objc_msgSend)(playerVC, @selector(currentPlaybackRate)) : 0.0f;
                if (currentRate == 1.0f && [playerVC respondsToSelector:@selector(setPlaybackRate:)])
                    ((void (*)(id, SEL, float))objc_msgSend)(playerVC, @selector(setPlaybackRate:), savedRate);
            } @catch (NSException *exception) {
                UYTPatchWarn(@"[uYouCompatibility] Could not restore playback rate after fullscreen transition: %@", exception);
            }
        });
    };

    if (coordinator && [coordinator respondsToSelector:@selector(animateAlongsideTransition:completion:)]) {
        BOOL registered = [coordinator animateAlongsideTransition:nil completion:^(__unused id context) { finish(); }];
        if (registered) return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), finish);
}

%group gYouSpeedFixes

// --- Prevent Speed Reset During Video Transitions (#681) ---
%hook YTMainAppVideoPlayerOverlayViewController
- (void)setPlaybackRate:(CGFloat)rate {
    %orig(rate);
    // Do not auto-persist here; transient 1.0/transition values caused speed lock issues (#1072/#1073).
}

- (CGFloat)currentPlaybackRate {
    // Keep this getter side-effect free. YouTube queries it during fullscreen
    // layout; scheduling a setter from the getter can re-enter the varispeed
    // controller while its presentation transition is still active.
    return %orig;
}

// The overlay controller also receives UIKit size transitions for fullscreen
// gestures, including interactive iPad transitions that don't call the button.
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    NSUInteger generation = UYTBeginPlayerTransition();
    %orig(size, coordinator);
    UYTFinishPlayerTransition(generation, self, coordinator);
}
%end

// --- Enforce Speed on Player VC Level (#681, #795) ---
%hook YTPlayerViewController
- (void)setPlaybackRate:(float)rate {
    // Let YouTube complete its fullscreen/orientation transition without a
    // second varispeed write. The saved rate is restored once the transition ends.
    if (gUYTPlayerTransitioning) {
        %orig(rate);
        return;
    }

    // Shorts hold-to-speed uses the same player classes; don't persist that temporary rate.
    gUYTMainPlayerActive = UYTIsMainVideoPlayer(self);
    if (!gUYTMainPlayerActive) {
        %orig(rate);
        return;
    }

    if (gUYTSpeedButtonPressed) {
        UYTSavePlaybackRate(rate, YES);
    } else if (rate == 1.0f && uYouSavedPlaybackRate > 0.0f && uYouSavedPlaybackRate != 1.0f) {
        // Preserve the saved speed inline instead of recursively scheduling a
        // second setPlaybackRate: call during YouTube's player transition.
        rate = uYouSavedPlaybackRate;
    }
    %orig(rate);
    UYTSavePlaybackRate(rate, NO);
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    NSUInteger generation = UYTBeginPlayerTransition();
    %orig(size, coordinator);
    UYTFinishPlayerTransition(generation, self, coordinator);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig(animated);

    gUYTMainPlayerActive = UYTIsMainVideoPlayer(self);
    if (gUYTPlayerTransitioning || !gUYTMainPlayerActive) return;

    // Restore saved playback rate when player appears (on next runloop)
    float savedRate = [[NSUserDefaults standardUserDefaults] floatForKey:@"uYouSavedPlaybackRate"];
    if (savedRate > 0.0f && savedRate != 1.0f) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if (UYTIsMainVideoPlayer(self)) {
                    [self setPlaybackRate:savedRate];
                }
            } @catch (NSException *e) {
                UYTPatchWarn(@"[uYouCompatibility] Failed to restore playback rate on appear: %@", e);
            }
        });
    }
}
%end

// --- Hook the HAM Player to maintain rate (#681, #917) ---
%hook HAMPlayerInternal
- (void)setRate:(float)rate {
    if (gUYTMainPlayerActive && !gUYTPlayerTransitioning && rate == 1.0f && uYouSavedPlaybackRate > 0.0f && uYouSavedPlaybackRate != 1.0f) {
        // Only block the reset if the player is actively playing (not pausing/resuming)
        float currentRate = UYTHAMPlayerInternalRate(self);
        if (currentRate > 0.0f && currentRate != 1.0f) {
            %orig(uYouSavedPlaybackRate);
            return;
        }
    }
    %orig(rate);
}
%end

%end // gYouSpeedFixes

%group gUYouSpeedButtons
%hook YTMainAppControlsOverlayView
- (void)didPressDecreasePlaybackRate {
    BOOL wasPressed = gUYTSpeedButtonPressed;
    gUYTSpeedButtonPressed = YES;
    @try { %orig; } @finally { gUYTSpeedButtonPressed = wasPressed; }
}
- (void)didPressResetPlaybackRate {
    BOOL wasPressed = gUYTSpeedButtonPressed;
    gUYTSpeedButtonPressed = YES;
    @try { %orig; } @finally { gUYTSpeedButtonPressed = wasPressed; }
}
- (void)didPressIncreasePlaybackRate {
    BOOL wasPressed = gUYTSpeedButtonPressed;
    gUYTSpeedButtonPressed = YES;
    @try { %orig; } @finally { gUYTSpeedButtonPressed = wasPressed; }
}
%end
%end // gUYouSpeedButtons

%group gUYouFullscreenSpeedTransition
%hook YTMainAppControlsOverlayView
- (void)didPressToggleFullscreen {
    UIViewController *playerVC = UYTSpeedViewControllerForView(self);
    NSUInteger generation = UYTBeginPlayerTransition();
    id<UIViewControllerTransitionCoordinator> coordinator = playerVC.transitionCoordinator;
    @try {
        %orig;
    } @finally {
        coordinator = playerVC.transitionCoordinator ?: coordinator;
        UYTFinishPlayerTransition(generation, playerVC, coordinator);
    }
}
%end
%end // gUYouFullscreenSpeedTransition

// #487 (iPad): uYou's built-in playback speed controls can crash during fullscreen transitions.
// On iPad, suppress those controls/actions and provide a small native replacement above play/pause.
%group gUYouIPadSafeSpeedControls
static const void *kUYTIPadSpeedButtonKey = &kUYTIPadSpeedButtonKey;

static inline BOOL UYTSpeedControlsEnabledPref(void) {
    // uYouEnhanced replacement for uYou's broken iPad "Playback Speed Controls".
    // Default OFF so we don't surprise users; the option is in uYouEnhanced Settings
    // (Player controls > Playback speed) and replaces uYou's disabled Video Player row.
    @try {
        return [[NSUserDefaults standardUserDefaults] boolForKey:kUYEiPadSafeSpeedControls];
    } @catch (__unused NSException *e) {}
    return NO;
}

static float UYTCurrentRateForOverlay(id overlay) {
    @try {
        id delegate = [overlay respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(overlay, @selector(delegate)) : nil;
        if (delegate && [delegate respondsToSelector:@selector(currentPlaybackRate)]) {
            float r = (float)((CGFloat (*)(id, SEL))objc_msgSend)(delegate, @selector(currentPlaybackRate));
            if (r > 0.0f) return r;
        }
    } @catch (__unused NSException *e) {}
    return (uYouSavedPlaybackRate > 0.0f) ? uYouSavedPlaybackRate : 1.0f;
}

static void UYTApplyRateFromOverlay(id overlay, float rate) {
    @try {
        id target = nil;
        if ([overlay respondsToSelector:@selector(delegate)]) {
            id delegate = ((id (*)(id, SEL))objc_msgSend)(overlay, @selector(delegate));
            if ([delegate respondsToSelector:@selector(setPlaybackRate:)]) target = delegate;
        }
        if (!target) {
            for (UIResponder *r = [overlay isKindOfClass:[UIResponder class]] ? (UIResponder *)overlay : nil;
                 r && !target; r = r.nextResponder) {
                if ([r respondsToSelector:@selector(setPlaybackRate:)]) target = r;
            }
        }
        if (!target) return;

        BOOL wasPressed = gUYTSpeedButtonPressed;
        gUYTSpeedButtonPressed = YES;
        @try {
            // setPlaybackRate: takes CGFloat (double on arm64), not float.
            ((void (*)(id, SEL, CGFloat))objc_msgSend)(target, @selector(setPlaybackRate:), (CGFloat)rate);
        } @finally {
            gUYTSpeedButtonPressed = wasPressed;
        }
        UYTSavePlaybackRate(rate, YES);
    } @catch (__unused NSException *e) {}
}

static void UYTResizeIPadSpeedButton(UIButton *btn) {
    if (![btn isKindOfClass:[UIButton class]] || !btn.superview) return;
    CGSize s = btn.superview.bounds.size;
    CGFloat w = 52.0;
    @try {
        NSString *title = [btn titleForState:UIControlStateNormal] ?: @"";
        UIFont *font = btn.titleLabel.font ?: [UIFont boldSystemFontOfSize:13];
        w = MAX(52.0, [title sizeWithAttributes:@{NSFontAttributeName: font}].width + 20.0);
    } @catch (__unused NSException *e) {}
    w = MIN(w, MAX(44.0, s.width - 16.0));
    btn.frame = CGRectMake((s.width - w) / 2.0, (s.height / 2.0) - 72.0, w, 28.0);
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
}

static void UYTUpdateIPadSpeedButtonTitle(UIButton *btn, float rate) {
    if (!btn) return;
    NSString *title;
    if (rate > 0.99f && rate < 1.01f) {
        title = @"1x";
    } else {
        // Trim trailing zeros ("0.50x" -> "0.5x") while keeping two-decimal
        // steps like 0.25x/0.75x exact.
        NSString *number = [NSString stringWithFormat:@"%.2f", rate];
        while ([number hasSuffix:@"0"]) number = [number substringToIndex:number.length - 1];
        if ([number hasSuffix:@"."]) number = [number substringToIndex:number.length - 1];
        title = [number stringByAppendingString:@"x"];
    }
    [btn setTitle:title forState:UIControlStateNormal];
    // Resize immediately so cycling to a longer label never shows "..." even
    // before the next layoutSubviews pass.
    UYTResizeIPadSpeedButton(btn);
}

static void UYTStepIPadSpeed(id overlay, UIButton *btn, BOOL increase) {
    static float steps[] = {0.25f, 0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f, 2.5f, 3.0f};
    int count = (int)(sizeof(steps) / sizeof(steps[0]));
    float current = UYTCurrentRateForOverlay(overlay);
    int idx = 3; // 1.0
    float best = 999.0f;
    for (int i = 0; i < count; i++) {
        float d = steps[i] - current;
        if (d < 0) d = -d;
        if (d < best) { best = d; idx = i; }
    }
    int next;
    if (increase) {
        // Wrap so users can always get back to 1x/original speeds (no dead-end at max).
        next = (idx + 1) % count;
    } else {
        next = idx - 1;
        if (next < 0) next = count - 1;
    }
    float rate = steps[next];
    UYTApplyRateFromOverlay(overlay, rate);
    UYTUpdateIPadSpeedButtonTitle(btn, rate);
}

static void UYTSyncIPadSpeedButton(id self) {
    UIButton *btn = objc_getAssociatedObject(self, kUYTIPadSpeedButtonKey);
    if (!UYTIsIPadDeviceCompat()) {
        if (btn) btn.hidden = YES;
        return;
    }

    // Hide original uYou speed controls on iPad to avoid the known fullscreen crash (#487).
    @try {
        for (UIView *sub in [((UIView *)self).subviews copy]) {
            if (![sub isKindOfClass:[UIControl class]]) continue;
            UIControl *ctrl = (UIControl *)sub;
            if (ctrl == btn) continue;
            NSArray<NSString *> *actions = [ctrl actionsForTarget:self forControlEvent:UIControlEventTouchUpInside] ?: @[];
            BOOL isUYouSpeed = NO;
            for (NSString *a in actions) {
                if ([a isEqualToString:@"didPressDecreasePlaybackRate"] ||
                    [a isEqualToString:@"didPressIncreasePlaybackRate"] ||
                    [a isEqualToString:@"didPressResetPlaybackRate"]) {
                    isUYouSpeed = YES;
                    break;
                }
            }
            if (isUYouSpeed) {
                ctrl.hidden = YES;
                ctrl.alpha = 0.0;
                ctrl.userInteractionEnabled = NO;
            }
        }
        for (NSString *prop in @[@"decreasePlaybackRateButtonView",
                                 @"resetPlaybackRateButtonView",
                                 @"increasePlaybackRateButtonView"]) {
            if (![self respondsToSelector:NSSelectorFromString(prop)]) continue;
            UIView *speedView = nil;
            @try { speedView = [self valueForKey:prop]; } @catch (__unused NSException *e) { speedView = nil; }
            if ([speedView isKindOfClass:[UIView class]] && speedView != btn) {
                speedView.hidden = YES;
                speedView.alpha = 0.0;
                speedView.userInteractionEnabled = NO;
            }
        }
    } @catch (__unused NSException *e) {}

    // Respect the uYouEnhanced iPad-safe "Playback speed controls" setting.
    if (!UYTSpeedControlsEnabledPref()) {
        if (btn) { btn.hidden = YES; btn.userInteractionEnabled = NO; }
        return;
    }

    if (!btn) {
        btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.tag = 4871;
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        btn.titleLabel.textAlignment = NSTextAlignmentCenter;
        btn.titleLabel.lineBreakMode = NSLineBreakByClipping;
        btn.titleLabel.adjustsFontSizeToFitWidth = YES;
        btn.titleLabel.minimumScaleFactor = 0.85;
        [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        btn.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.35];
        btn.layer.cornerRadius = 14;
        btn.contentEdgeInsets = UIEdgeInsetsMake(4, 8, 4, 8);
        btn.accessibilityLabel = @"Playback speed";
        [btn addTarget:self action:@selector(uyt_ipadSpeedTapped:) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(uyt_ipadSpeedLongPressed:)];
        [btn addGestureRecognizer:lp];
        objc_setAssociatedObject(self, kUYTIPadSpeedButtonKey, btn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [(UIView *)self addSubview:btn];
    }

    UYTUpdateIPadSpeedButtonTitle(btn, UYTCurrentRateForOverlay(self));
    if (btn.superview != self) [(UIView *)self addSubview:btn];

    // Only show while player controls overlay is visible (play/pause screen),
    // not persistently over the video.
    BOOL overlayVisible = YES;
    @try {
        if ([self respondsToSelector:@selector(isOverlayVisible)]) {
            overlayVisible = ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isOverlayVisible));
        } else if ([self respondsToSelector:@selector(overlayVisible)]) {
            overlayVisible = ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(overlayVisible));
        }
    } @catch (__unused NSException *e) { overlayVisible = YES; }
    btn.hidden = !overlayVisible;
    btn.userInteractionEnabled = overlayVisible;

    if (!btn.hidden) {
        // Position above center play/pause area, sized to the label.
        UYTResizeIPadSpeedButton(btn);
        [(UIView *)self bringSubviewToFront:btn];
    }
}

%hook YTMainAppControlsOverlayView
- (void)layoutSubviews {
    %orig;
    UYTSyncIPadSpeedButton(self);
}

- (void)setOverlayVisible:(BOOL)visible {
    %orig;
    UYTSyncIPadSpeedButton(self);
}

%new
- (void)uyt_ipadSpeedTapped:(UIButton *)btn {
    @try { UYTStepIPadSpeed(self, btn, YES); } @catch (__unused NSException *e) {}
}

%new
- (void)uyt_ipadSpeedLongPressed:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    @try {
        UIButton *btn = (UIButton *)gr.view;
        // Long press resets to normal 1x (quick way back to original speed).
        UYTApplyRateFromOverlay(self, 1.0f);
        UYTUpdateIPadSpeedButtonTitle(btn, 1.0f);
    } @catch (__unused NSException *e) {}
}

// Prevent the original uYou iPad crash path even if triggered by other code.
// On iPad, ignore uYou's original broken handlers (crash on fullscreen). Only our
// safe replacement acts when "Playback Speed Controls" is enabled.
- (void)didPressDecreasePlaybackRate {
    if (UYTIsIPadDeviceCompat()) { 
        if (UYTSpeedControlsEnabledPref()) {
            @try { UIButton *btn = objc_getAssociatedObject(self, kUYTIPadSpeedButtonKey); UYTStepIPadSpeed(self, btn, NO); } @catch (__unused NSException *e) {}
        }
        return;
    }
    %orig;
}
- (void)didPressResetPlaybackRate {
    if (UYTIsIPadDeviceCompat()) { 
        if (UYTSpeedControlsEnabledPref()) {
            @try { UYTApplyRateFromOverlay(self, 1.0f); UIButton *btn = objc_getAssociatedObject(self, kUYTIPadSpeedButtonKey); UYTUpdateIPadSpeedButtonTitle(btn, 1.0f); } @catch (__unused NSException *e) {}
        }
        return;
    }
    %orig;
}
- (void)didPressIncreasePlaybackRate {
    if (UYTIsIPadDeviceCompat()) { 
        if (UYTSpeedControlsEnabledPref()) {
            @try { UIButton *btn = objc_getAssociatedObject(self, kUYTIPadSpeedButtonKey); UYTStepIPadSpeed(self, btn, YES); } @catch (__unused NSException *e) {}
        }
        return;
    }
    %orig;
}
%end
%end // gUYouIPadSafeSpeedControls

// Explicit user speed picks via native speed controls (#956): update the saved
// rate BEFORE %orig so HAMPlayerInternal -setRate: sees the new rate (including
// an explicit switch back to 1.0x Normal) and does not block it.
%group gVarispeedPersistence
%hook YTPlayerViewController
- (void)varispeedSwitchController:(id)controller didSelectRate:(float)rate {
    if (UYTIsMainVideoPlayer(self)) UYTSavePlaybackRate(rate, YES);
    %orig;
}
%end
%end // gVarispeedPersistence

%group gVarispeedOverlayPersistence
%hook YTPlayerOverlayManager
- (void)varispeedSwitchController:(id)controller didSelectRate:(float)rate {
    if (UYTIsMainVideoPlayer(UYTSpeedViewControllerForView(self))) UYTSavePlaybackRate(rate, YES);
    %orig;
}
%end
%end // gVarispeedOverlayPersistence

%group gVarispeedOverlayModelPersistence
%hook YTPlayerOverlayManager
- (void)varispeedSwitchController:(id)controller didSelectRateModel:(id)model {
    if (UYTIsMainVideoPlayer(UYTSpeedViewControllerForView(self))) UYTSavePlaybackRate(UYTRateFromModel(model), YES);
    %orig;
}
%end
%end // gVarispeedOverlayModelPersistence

%group gYouFullscreenFixes

// --- Fix Swipe-to-Exit Fullscreen When Related Videos Disabled (#57) ---
// Note: shouldShowAutonavEndscreen is already hooked in uYouEnhanced.xm (gSection5).
// Ensure the fullscreen engagement overlay doesn't block gestures
// when related videos are disabled
%hook YTFullscreenEngagementOverlayController
- (BOOL)isEnabled {
    // When noSuggestedVideo is enabled, completely disable the overlay
    // so it never appears and can't block swipe-to-dismiss
    if (UYTHideSuggestedVideoEnabled()) {
        return NO;
    }

    // Also check repeatVideo - existing behavior
    return IS_ENABLED(@"repeatVideo") ? NO : %orig;
}
%end

// Prevent the "More Videos" / "Related Videos" overlay from blocking
// user interaction when it has no content to show
%hook YTFullscreenEngagementOverlayView
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // If noSuggestedVideo is enabled, pass touches through (don't consume them)
    if (UYTHideSuggestedVideoEnabled()) {
        [self.nextResponder touchesBegan:touches withEvent:event];
        return;
    }
    %orig;
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (UYTHideSuggestedVideoEnabled()) {
        [self.nextResponder touchesMoved:touches withEvent:event];
        return;
    }
    %orig;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (UYTHideSuggestedVideoEnabled()) {
        [self.nextResponder touchesEnded:touches withEvent:event];
        return;
    }
    %orig;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (UYTHideSuggestedVideoEnabled()) {
        [self.nextResponder touchesCancelled:touches withEvent:event];
        return;
    }
    %orig;
}
%end

%end // gYouFullscreenFixes

// YouTube opens the related videos at the end of a video in fullscreen through
// these setters, which don't ask isEnabled above, so block them too (#1014).
%group gYouFullscreenEngagementSetters
%hook YTFullscreenEngagementOverlayController
- (void)setEnabled:(BOOL)enabled {
    %orig(UYTHideSuggestedVideoEnabled() ? NO : enabled);
}
- (void)setExpanded:(BOOL)expanded {
    %orig(UYTHideSuggestedVideoEnabled() ? NO : expanded);
}
- (void)setRelatedVideosVisible:(BOOL)visible {
    %orig(UYTHideSuggestedVideoEnabled() ? NO : visible);
}
%end
%end

// --- uYou "Reorder Tabs" integration ---------------------------------------
// Class is declared in uYouEnhancedThemes.h; category adds the init signature.
@interface settingsReorderTable (ReorderTabsIntegration)
- (instancetype)initWithTitle:(id)title items:(id)items defaultValues:(id)defaults key:(id)key header:(id)header footer:(id)footer;
@end

%group gReorderTabsIntegration
%hook settingsReorderTable
- (instancetype)initWithTitle:(id)title items:(id)items defaultValues:(id)defaults key:(id)key header:(id)header footer:(id)footer {
    if ([key isKindOfClass:[NSString class]] && [(NSString *)key isEqualToString:@"reorderedTabs"]) {
        @try {
            NSMutableArray *newItems = [items mutableCopy];
            NSMutableArray *newDefaults = [defaults mutableCopy];
            if (![newItems containsObject:@"Notifications"]) {
                [newItems addObject:@"Notifications"];
                [newDefaults addObject:@"FEnotifications_inbox"];
            }
            return %orig(title, newItems, newDefaults, key, header, footer);
        } @catch (NSException *e) {
            UYTPatchWarn(@"[uYouCompatibility] Reorder Tabs Notifications injection failed: %@", e);
        }
    }
    return %orig;
}
%end
%end

@interface YTFloatingPivotBarView : UIView
- (void)setRenderer:(id)renderer;
@end

// Private type for the item we inject. Keep uYou's historical 999 renderer
// alone so the legacy bar keeps whatever artwork uYou itself supplies.
static int const UYUPivotUYouIconType = 996;
static NSString * const UYUPivotUYouIdentifier = @"com.miro.uyou";
static NSString * const UYUPivotUYouLegacyIdentifier = @"uYou";
static NSString * const UYUPivotUYouTitle = @"uYou";

static id UYUPivotGet(id obj, NSString *name) {
    if (!obj || !name.length) return nil;
    SEL sel = NSSelectorFromString(name);
    if (![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static void UYUPivotSet(id obj, NSString *name, id value) {
    if (!obj || !name.length) return;
    SEL sel = NSSelectorFromString(name);
    if ([obj respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(obj, sel, value);
        return;
    }
    NSString *key = name;
    if ([key hasPrefix:@"set"] && key.length > 4) {
        key = [key substringFromIndex:3];
        if ([key hasSuffix:@":"]) key = [key substringToIndex:key.length - 1];
        key = [[key substringToIndex:1].lowercaseString stringByAppendingString:[key substringFromIndex:1]];
    }
    @try {
        [obj setValue:value forKey:key];
    } @catch (NSException *exception) {}
}

static void UYUPivotSetInt(id obj, NSString *name, int value) {
    if (!obj || !name.length) return;
    SEL sel = NSSelectorFromString(name);
    if ([obj respondsToSelector:sel]) {
        ((void (*)(id, SEL, int))objc_msgSend)(obj, sel, value);
        return;
    }
    NSString *key = name;
    if ([key hasPrefix:@"set"] && key.length > 4) {
        key = [key substringFromIndex:3];
        if ([key hasSuffix:@":"]) key = [key substringToIndex:key.length - 1];
        key = [[key substringToIndex:1].lowercaseString stringByAppendingString:[key substringFromIndex:1]];
    }
    @try {
        [obj setValue:@(value) forKey:key];
    } @catch (NSException *exception) {}
}

static NSArray *UYUPivotItems(id renderer, NSString **setterName) {
    static NSArray *getters;
    static NSArray *setters;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        getters = @[@"itemsArray", @"items", @"pivotBarItemsArray", @"pivotBarItems"];
        setters = @[@"setItemsArray:", @"setItems:", @"setPivotBarItemsArray:", @"setPivotBarItems:"];
    });
    for (NSUInteger i = 0; i < getters.count; i++) {
        id value = UYUPivotGet(renderer, getters[i]);
        if ([value isKindOfClass:NSArray.class]) {
            if (setterName) *setterName = setters[i];
            return value;
        }
    }
    return nil;
}

static NSString *UYUPivotToken(id item, NSUInteger depth) {
    if (!item || depth > 3) return @"";

    for (NSString *key in @[@"pivotIdentifier", @"tabIdentifier", @"browseId"]) {
        id value = UYUPivotGet(item, key);
        if ([value isKindOfClass:NSString.class] && [value length]) {
            return ((NSString *)value).lowercaseString;
        }
    }

    for (NSString *key in @[@"pivotBarItemRenderer", @"pivotBarIconOnlyItemRenderer", @"renderer", @"item", @"supportedRenderer"]) {
        id nested = UYUPivotGet(item, key);
        if (nested && nested != item) {
            NSString *token = UYUPivotToken(nested, depth + 1);
            if (token.length) return token;
        }
    }

    id endpoint = UYUPivotGet(item, @"navigationEndpoint") ?: UYUPivotGet(item, @"navEndpoint") ?: UYUPivotGet(item, @"_navEndpoint");
    id browse = UYUPivotGet(endpoint, @"browseEndpoint") ?: endpoint;
    id browseId = UYUPivotGet(browse, @"browseId");
    if ([browseId isKindOfClass:NSString.class] && [browseId length]) {
        return ((NSString *)browseId).lowercaseString;
    }
    return @"";
}

static BOOL UYUUsesIconOnlyPivotItems(NSArray *items) {
    NSUInteger iconOnlyCount = 0;
    NSUInteger fullCount = 0;
    for (id item in items) {
        if (UYUPivotGet(item, @"pivotBarIconOnlyItemRenderer")) iconOnlyCount++;
        else if (UYUPivotGet(item, @"pivotBarItemRenderer")) fullCount++;
    }
    return iconOnlyCount > fullCount;
}

static BOOL UYUIsUYouIdentifier(NSString *identifier) {
    NSString *token = identifier.lowercaseString;
    if (!token.length) return NO;
    return [token isEqualToString:UYUPivotUYouIdentifier.lowercaseString]
        || [token isEqualToString:UYUPivotUYouLegacyIdentifier.lowercaseString];
}

static NSString *UYUPivotTokenKey(NSString *token) {
    NSString *value = token.lowercaseString;
    if (!value.length) return nil;
    if ([value containsString:@"com.miro.uyou"] || [value isEqualToString:@"uyou"]) return @"uyou";
    if ([value containsString:@"fenotifications_inbox"] || [value isEqualToString:@"notifications"]) return @"fenotifications_inbox";
    if ([value containsString:@"feshorts"] || [value isEqualToString:@"shorts"]) return @"feshorts";
    if ([value containsString:@"feuploads"] || [value isEqualToString:@"create"]) return @"feuploads";
    if ([value containsString:@"feexplore"] || [value isEqualToString:@"explore"]) return @"feexplore";
    if ([value containsString:@"fesubscriptions"] || [value isEqualToString:@"subscriptions"]) return @"fesubscriptions";
    if ([value containsString:@"feaccount"] || [value containsString:@"library"] || [value isEqualToString:@"you"]) return @"feaccount";
    if ([value containsString:@"fetrending"] || [value isEqualToString:@"trending"]) return @"fetrending";
    // uYou stores Home as FEwhat_to_watch. Missing this mapping made every
    // unlisted item (including Home) fall through to the end of the bar after
    // the Floaty Pivot Bar compatibility reorder.
    NSString *compact = [value stringByReplacingOccurrencesOfString:@"_" withString:@""];
    if ([value containsString:@"fewhat_to_watch"] || [compact containsString:@"fewhattowatch"] ||
        [value containsString:@"fetopmost"] || [value isEqualToString:@"home"]) {
        return @"fetopmost";
    }
    return nil;
}

static NSArray<NSString *> *UYUPivotReorderTokens(void) {
    NSArray *order = [[NSUserDefaults standardUserDefaults] arrayForKey:@"reorderedTabs"];
    if (!order.count) return @[];

    NSMutableArray<NSString *> *tokens = [NSMutableArray arrayWithCapacity:order.count];
    for (id value in order) {
        NSString *candidate = nil;
        if ([value isKindOfClass:NSString.class]) {
            candidate = value;
        } else if ([value isKindOfClass:NSDictionary.class]) {
            candidate = value[@"id"] ?: value[@"value"] ?: value[@"identifier"] ?: value[@"title"];
        }
        NSString *token = UYUPivotTokenKey(candidate);
        if (token) [tokens addObject:token];
    }
    return tokens.copy;
}

static NSDictionary<NSString *, NSString *> *UYUPivotHiddenTabKeys(void) {
    static NSDictionary *keys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = @{
            @"uyou": @"hideUYouTab",
            @"feshorts": @"hideShortsTab",
            @"feuploads": @"hideCreateTab",
            @"feexplore": @"hideExploreTab",
            @"fesubscriptions": @"hideSubscriptionsTab",
            @"feaccount": @"hideLibraryTab",
            @"fetrending": @"hideTrendingTab"
        };
    });
    return keys;
}

static BOOL UYUIsPivotTabHidden(NSString *token) {
    NSString *key = UYUPivotHiddenTabKeys()[token];
    if (!key) return NO;
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static NSUInteger UYURemoveHiddenPivotTabs(NSMutableArray *items) {
    if (!items.count) return 0;
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
        NSString *token = UYUPivotTokenKey(UYUPivotToken(item, 0));
        if (token && UYUIsPivotTabHidden(token)) [indexes addIndex:idx];
    }];
    NSUInteger removed = indexes.count;
    if (removed) [items removeObjectsAtIndexes:indexes];
    return removed;
}

static NSArray *UYUPivotReorderedItems(NSArray *items) {
    NSArray<NSString *> *order = UYUPivotReorderTokens();
    if (!order.count) return items;

    NSMutableArray *result = [NSMutableArray arrayWithCapacity:items.count];
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    for (NSString *token in order) {
        [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
            if ([used containsIndex:idx]) return;
            if (![UYUPivotTokenKey(UYUPivotToken(item, 0)) isEqualToString:token]) return;
            [result addObject:item];
            [used addIndex:idx];
            *stop = YES;
        }];
    }
    [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
        if (![used containsIndex:idx]) [result addObject:item];
    }];
    return result;
}

static id UYUMakeUYouBrowseCommand(void) {
    Class endpointClass = %c(YTIBrowseEndpoint);
    Class commandClass = %c(YTICommand);
    if (!endpointClass || !commandClass) return nil;

    id endpoint = [[endpointClass alloc] init];
    UYUPivotSet(endpoint, @"setBrowseId:", UYUPivotUYouIdentifier);
    id command = [[commandClass alloc] init];
    UYUPivotSet(command, @"setBrowseEndpoint:", endpoint);
    return command;
}

static BOOL UYUHasUYouPivotItem(NSArray *items) {
    for (id item in items) {
        if (UYUIsUYouIdentifier(UYUPivotToken(item, 0))) return YES;
    }
    return NO;
}

static BOOL UYUUYouTabHidden(void) {
    return UYUIsPivotTabHidden(@"uyou");
}

UIImage *UYUUYouGlyphIcon(CGSize size, UIColor *color, BOOL filled) {
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouBundle" ofType:@"bundle"];
    if (!bundlePath.length) {
        for (NSString *candidate in @[@"/var/jb/Library/Application Support/uYouBundle.bundle",
                                      @"/Library/Application Support/uYouBundle.bundle"]) {
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
                bundlePath = candidate;
                break;
            }
        }
    }
    if (!bundlePath.length) return nil;

    NSBundle *bundle = [NSBundle bundleWithPath:bundlePath];
    // glyph = outlined uYou icon (unselected), glyph.filled = selected/filled variant
    // icon_clipped = solid blob fallback (used when neither glyph resource is available)
    NSString *resourceName = filled ? @"glyph.filled" : @"glyph";
    UIImage *icon = [UIImage imageWithContentsOfFile:[bundle pathForResource:resourceName ofType:@"png"]];
    if (!icon) {
        icon = [UIImage imageWithContentsOfFile:[bundle pathForResource:@"icon_clipped" ofType:@"png"]];
    }
    if (!icon) return nil;

    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    [icon drawInRect:CGRectMake(0, 0, size.width, size.height)];
    UIImage *resized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    UIImage *base = resized ?: icon;
    if (color) {
        if ([base respondsToSelector:@selector(imageWithTintColor:renderingMode:)]) {
            return [base imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        }
        return [%c(QTMIcon) tintImage:base color:color] ?: [base imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return [base imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static UIImage *UYUUYouPivotIcon(UIColor *color, BOOL isSelected) {
    return UYUUYouGlyphIcon(CGSizeMake(24, 24), color, isSelected);
}

static id UYUMakeUYouPivotItem(NSArray *items) {
    id supported = nil;

    if (UYUUsesIconOnlyPivotItems(items)) {
        id itemBar = [[%c(YTIPivotBarIconOnlyItemRenderer) alloc] init];
        UYUPivotSet(itemBar, @"setPivotIdentifier:", UYUPivotUYouIdentifier);
        id icon = [[%c(YTIIcon) alloc] init];
        UYUPivotSetInt(icon, @"setIconType:", UYUPivotUYouIconType);
        UYUPivotSet(itemBar, @"setIcon:", icon);
        supported = [[%c(YTIPivotBarSupportedRenderers) alloc] init];
        UYUPivotSet(supported, @"setPivotBarIconOnlyItemRenderer:", itemBar);
    }

    if (!supported) {
        Class rendererClass = %c(YTIPivotBarRenderer);
        SEL factory = @selector(pivotSupportedRenderersWithBrowseId:title:iconType:);
        if (rendererClass && [rendererClass respondsToSelector:factory]) {
            supported = ((id (*)(id, SEL, id, id, int))objc_msgSend)(
                rendererClass,
                factory,
                UYUPivotUYouIdentifier,
                UYUPivotUYouTitle,
                UYUPivotUYouIconType
            );
        }
    }

    if (!supported) {
        id itemBar = [[%c(YTIPivotBarItemRenderer) alloc] init];
        UYUPivotSet(itemBar, @"setPivotIdentifier:", UYUPivotUYouIdentifier);
        id icon = [[%c(YTIIcon) alloc] init];
        UYUPivotSetInt(icon, @"setIconType:", UYUPivotUYouIconType);
        UYUPivotSet(itemBar, @"setIcon:", icon);
        id command = UYUMakeUYouBrowseCommand();
        if (command) UYUPivotSet(itemBar, @"setNavigationEndpoint:", command);
        id formattedTitle = [%c(YTIFormattedString) formattedStringWithString:UYUPivotUYouTitle];
        UYUPivotSet(itemBar, @"setTitle:", formattedTitle);
        supported = [[%c(YTIPivotBarSupportedRenderers) alloc] init];
        UYUPivotSet(supported, @"setPivotBarItemRenderer:", itemBar);
    }

    id nested = UYUPivotGet(supported, @"pivotBarItemRenderer")
        ?: UYUPivotGet(supported, @"pivotBarIconOnlyItemRenderer");
    UYUPivotSet(nested, @"setPivotIdentifier:", UYUPivotUYouIdentifier);
    id icon = UYUPivotGet(nested, @"icon");
    if (!icon) {
        icon = [[%c(YTIIcon) alloc] init];
        UYUPivotSetInt(icon, @"setIconType:", UYUPivotUYouIconType);
        UYUPivotSet(nested, @"setIcon:", icon);
    }
    UYUPivotSetInt(icon, @"setIconType:", UYUPivotUYouIconType);

    if (nested && !UYUPivotGet(nested, @"navigationEndpoint") && !UYUPivotGet(nested, @"navEndpoint")) {
        id command = UYUMakeUYouBrowseCommand();
        if (command) UYUPivotSet(nested, @"setNavigationEndpoint:", command);
    }
    UYTDebugInfo(@"[uYouCompatibility] built uYou pivot item with browseId %@", UYUPivotUYouIdentifier);
    return supported;
}

static void UYUApplyUYouPivotItem(id bar, id renderer) {
    @try {
        NSString *setterName = nil;
        NSArray *items = UYUPivotItems(renderer, &setterName);
        if (!items) {
            UYTDebugInfo(@"[uYouCompatibility] no pivot item array on %@", NSStringFromClass([bar class]));
            return;
        }
        NSUInteger originalCount = items.count;

        NSMutableArray *working = [items mutableCopy];
        NSUInteger removed = UYURemoveHiddenPivotTabs(working);
        if (!UYUUYouTabHidden() && !UYUHasUYouPivotItem(working)) {
            id uYouItem = UYUMakeUYouPivotItem(working);
            if (uYouItem) [working addObject:uYouItem];
        }

        NSArray *finalItems = UYUPivotReorderedItems(working);
        BOOL changed = ![finalItems isEqualToArray:items];
        if (changed) {
            if ([items isKindOfClass:NSMutableArray.class]) {
                [(NSMutableArray *)items setArray:finalItems];
            } else if (setterName) {
                UYUPivotSet(renderer, setterName, finalItems);
            } else {
                UYTPatchWarn(@"[uYouCompatibility] could not persist pivot bar changes on %@",
                             NSStringFromClass([bar class]));
            }
        }

        UYTPatchInfo(@"[uYouCompatibility] %@: %lu -> %lu item(s), changed=%d, removed %lu hidden tab(s), uYou=%d",
                     NSStringFromClass([bar class]), (unsigned long)originalCount,
                     (unsigned long)finalItems.count, (int)changed, (unsigned long)removed,
                     (int)(UYUHasUYouPivotItem(finalItems) && !UYUUYouTabHidden()));
    } @catch (NSException *exception) {
        UYTPatchWarn(@"[uYouCompatibility] modern uYou tab injection failed on %@: %@",
                     NSStringFromClass([bar class]), exception.reason);
    }
}

%group gUYouPivotBarIcon
%hook YTAppPivotBarItemStyle
- (UIImage *)pivotBarItemIconImageWithIconType:(int)type color:(UIColor *)color useNewIcons:(BOOL)isNew selected:(BOOL)isSelected {
    if (type == UYUPivotUYouIconType) return UYUUYouPivotIcon(color, isSelected);
    return %orig;
}
- (UIImage *)pivotBarItemIconImageWithIconType:(int)type color:(UIColor *)color {
    if (type == UYUPivotUYouIconType) return UYUUYouPivotIcon(color, NO);
    return %orig;
}
%end
%end

// Only the Floaty Pivot Bar needs this compatibility pass. uYou itself already
// handles YTPivotBarView (tab injection, hide/reorder, and its own icon
// variants); hooking that class here replaced its behavior and broke Home
// placement on the legacy bar.
%group gUYouFloatingPivotBar
%hook YTFloatingPivotBarView
- (void)setRenderer:(id)renderer {
    UYUApplyUYouPivotItem(self, renderer);
    %orig(renderer);
}
%end
%end

// uYou starts non-Home pages by setting the initial pivot and replacing
// browseIDForHomeTab. Subscriptions can now be absent from the pivot bar.
static NSString * const UYUSubscriptionsPivot = @"FEsubscriptions";
static BOOL UYUInitializingPivot;
static BOOL UYUStartupSceneConnected;
static __weak UIScene *UYUSubscriptionsStartupScene;

@interface YTPivotBarViewController : UIViewController
- (instancetype)initWithParentResponder:(id)parentResponder;
- (void)setSelectedPivotIdentifier:(NSString *)identifier;
@end

%group gUYouSubscriptionsStartup
%hook YTPivotBarViewController
- (instancetype)initWithParentResponder:(id)parentResponder {
    BOOL wasInitializing = UYUInitializingPivot;
    UYUInitializingPivot = YES;
    @try {
        return %orig;
    } @finally {
        UYUInitializingPivot = wasInitializing;
    }
}

- (void)setSelectedPivotIdentifier:(NSString *)identifier {
    if (UYUInitializingPivot && [identifier isEqualToString:UYUSubscriptionsPivot]) return;
    %orig;
}
%end

%hook YTIBrowseRequest
+ (NSString *)browseIDForHomeTab {
    NSString *browseID = %orig;
    return [browseID isEqualToString:UYUSubscriptionsPivot] ? [self browseIDForWhatToWatch] : browseID;
}
%end

%hook YTSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    if (!UYUStartupSceneConnected) {
        UYUStartupSceneConnected = YES;
        if (!options.URLContexts.count && !options.userActivities.count &&
            !options.shortcutItem && !options.notificationResponse) {
            UYUSubscriptionsStartupScene = scene;
        }
    }
    %orig;
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    %orig;
    if (scene != UYUSubscriptionsStartupScene) return;
    UYUSubscriptionsStartupScene = nil;

    UIApplication *application = UIApplication.sharedApplication;
    NSURL *url = [NSURL URLWithString:@"youtube://www.youtube.com/feed/subscriptions"];
    // Use YouTube's own URL handler to keep routing inside this app.
    [application.delegate application:application openURL:url sourceApplication:nil annotation:@{}];
}
%end
%end

%group gUYouSubscriptionsStartupInstall
%hook YTAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    // Install after uYou's constructor has registered its startup hooks.
    %init(gUYouSubscriptionsStartup);
    return %orig;
}
%end
%end

static NSString *const kUYTPlaybackRateFixVersionKey = @"uYouSavedPlaybackRateFixVersion";

%ctor {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    // One-time clear of stale saved rates from the Shorts 2x lock bug (#1073).
    // Prevents an old bad value from persisting after updating.
    if ([defaults integerForKey:kUYTPlaybackRateFixVersionKey] < 1) {
        [defaults removeObjectForKey:@"uYouSavedPlaybackRate"];
        [defaults setInteger:1 forKey:kUYTPlaybackRateFixVersionKey];
    }

    // Load saved playback rate
    float savedRate = [defaults floatForKey:@"uYouSavedPlaybackRate"];
    if (savedRate > 0.0f) {
        uYouSavedPlaybackRate = savedRate;
    }

    // Always initialize core uYou fixes
    %init(gYouFixes);

    if ([[NSUserDefaults.standardUserDefaults stringForKey:@"startupPage"] isEqualToString:UYUSubscriptionsPivot] &&
        [%c(YTColdConfig) instancesRespondToSelector:NSSelectorFromString(@"mainAppCoreClientIosRemoveSubsFromMinimalPivotBar")] &&
        [%c(YTPivotBarViewController) instancesRespondToSelector:@selector(initWithParentResponder:)] &&
        [%c(YTPivotBarViewController) instancesRespondToSelector:@selector(setSelectedPivotIdentifier:)] &&
        [%c(YTIBrowseRequest) respondsToSelector:@selector(browseIDForHomeTab)] &&
        [%c(YTIBrowseRequest) respondsToSelector:@selector(browseIDForWhatToWatch)] &&
        [%c(YTSceneDelegate) instancesRespondToSelector:@selector(scene:willConnectToSession:options:)] &&
        [%c(YTSceneDelegate) instancesRespondToSelector:@selector(sceneDidBecomeActive:)] &&
        [%c(YTAppDelegate) instancesRespondToSelector:@selector(application:openURL:sourceApplication:annotation:)]) {
        %init(gUYouSubscriptionsStartupInstall);
    }

    // Delay this optional uYou class hook until its injected dylib has loaded.
    dispatch_async(dispatch_get_main_queue(), ^{
        Class socialCellClass = objc_getClass("UserButtonCell");
        Class accountsCellClass = objc_getClass("AccountsCell");
        if ((socialCellClass && [socialCellClass instancesRespondToSelector:@selector(layoutSubviews)]) ||
            (accountsCellClass && [accountsCellClass instancesRespondToSelector:@selector(layoutSubviews)])) {
            %init(gUYouSocialProfileImages);
        }
    });

    // uYou loads after this tweak's constructor on some installs. Install the
    // updater hooks (and retry briefly) before its SettingsVC is opened.
    UYTForceDisableIPadUYouSpeedControls();
    UYTInstallUpdaterHooks();

    // Notifications row in uYou's Reorder Tabs table
    if (%c(settingsReorderTable)) {
        %init(gReorderTabsIntegration);
    }

    // Inject uYou's own tab into the Floaty Pivot Bar. The legacy bar is left
    // entirely to uYou's own implementation.
    Class pivotStyleClass = %c(YTAppPivotBarItemStyle);
    if (pivotStyleClass && [pivotStyleClass instancesRespondToSelector:
        @selector(pivotBarItemIconImageWithIconType:color:useNewIcons:selected:)]) {
        %init(gUYouPivotBarIcon);
    }
    if (%c(YTFloatingPivotBarView) != Nil) {
        %init(gUYouFloatingPivotBar);
    }

    // Varispeed fallback: only when YTPlayerViewController really implements
    // varispeedController (otherwise %orig would be NULL -> null-IMP crash).
    Class playerVCClass = %c(YTPlayerViewController);
    if (playerVCClass && [playerVCClass instancesRespondToSelector:@selector(varispeedController)]) {
        %init(gVarispeedFallbackFix);
    }
    if (playerVCClass && [playerVCClass instancesRespondToSelector:
        @selector(varispeedSwitchController:didSelectRate:)]) {
        %init(gVarispeedPersistence);
    }
    Class overlayManagerClass = objc_getClass("YTPlayerOverlayManager");
    if (overlayManagerClass && [overlayManagerClass instancesRespondToSelector:
        @selector(varispeedSwitchController:didSelectRate:)]) {
        %init(gVarispeedOverlayPersistence);
    }

    // Always on: downloads flow through these hooks regardless of the
    // kReplaceYTDownloadWithuYou toggle (that toggle only reroutes the button).
    UYTPatchInfo(@"[uYouCompatibility] arming gYouDownloadFixes (toggle=%d)", (int)IS_ENABLED(kReplaceYTDownloadWithuYou));
    %init(gYouDownloadFixes);

    // Speed fixes: only register when hooked selectors exist on this YouTube
    // build, or respondsToSelector: lies and the next caller SIGABRTs.
    // Note: HAMPlayerInternal exposes _rate as an ivar (no -rate getter on
    // modern YouTube), so UYTHAMPlayerInternalRate reads it safely.
    Class overlayVCClass = %c(YTMainAppVideoPlayerOverlayViewController);
    Class hamPlayerClass = %c(HAMPlayerInternal);
    BOOL speedFixesSafe =
        overlayVCClass != nil &&
        [overlayVCClass instancesRespondToSelector:@selector(setPlaybackRate:)] &&
        [overlayVCClass instancesRespondToSelector:@selector(currentPlaybackRate)] &&
        playerVCClass != nil &&
        [playerVCClass instancesRespondToSelector:@selector(setPlaybackRate:)] &&
        hamPlayerClass != nil &&
        [hamPlayerClass instancesRespondToSelector:@selector(setRate:)];
    if (speedFixesSafe) {
        %init(gYouSpeedFixes);
        // uYou adds its speed buttons when it starts, which is after this.
        dispatch_async(dispatch_get_main_queue(), ^{
            Class overlayClass = %c(YTMainAppControlsOverlayView);
            if (!UYTIsIPadDeviceCompat() &&
                [overlayClass instancesRespondToSelector:@selector(didPressDecreasePlaybackRate)] &&
                [overlayClass instancesRespondToSelector:@selector(didPressResetPlaybackRate)] &&
                [overlayClass instancesRespondToSelector:@selector(didPressIncreasePlaybackRate)]) {
                %init(gUYouSpeedButtons);
            }
            if ([overlayClass instancesRespondToSelector:@selector(didPressToggleFullscreen)])
                %init(gUYouFullscreenSpeedTransition);
        });
    } else {
        UYTPatchWarn(@"[uYouCompatibility] Skipping gYouSpeedFixes: playback-rate selectors missing on this YouTube build");
    }

    // #487: on iPad, always replace uYou's closed-source playback speed controls,
    // even if the rate-persistence hooks were skipped for this YouTube build.
    if (UYTIsIPadDeviceCompat()) {
        %init(gUYouIPadSafeSpeedControls);
    }

    if (overlayManagerClass && [overlayManagerClass instancesRespondToSelector:@selector(varispeedSwitchController:didSelectRateModel:)]) {
        %init(gVarispeedOverlayModelPersistence);
    }

    // Initialize fullscreen fixes (always active when noSuggestedVideo is used)
    %init(gYouFullscreenFixes);
    Class engagementClass = %c(YTFullscreenEngagementOverlayController);
    if ([engagementClass instancesRespondToSelector:@selector(setEnabled:)] &&
        [engagementClass instancesRespondToSelector:@selector(setExpanded:)] &&
        [engagementClass instancesRespondToSelector:@selector(setRelatedVideosVisible:)]) {
        %init(gYouFullscreenEngagementSetters);
    }

    // Initialize thumbnail camera roll fix (Issue #87)
    if (%c(DownloadsManager)) {
        %init(gYouThumbnailFixes);
    }
}
