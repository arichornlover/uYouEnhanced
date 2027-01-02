#import "UYTFileSize.h"
#import "uYouEnhancedSettings.h"
#import "RootOptionsController.h"
#import "ColourOptionsController.h"
#import "ColourOptionsController2.h"
#import "SettingsKeys.h"
#import "AppIconOptionsController.h"
#import "UYTLog.h"
#import "UYESettingsPage.h"

#define VERSION_STRING [[NSString stringWithFormat:@"%@", @(OS_STRINGIFY(TWEAK_VERSION))] stringByReplacingOccurrencesOfString:@"\"" withString:@""]
#define SHOW_RELAUNCH_YT_SNACKBAR [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:LOC(@"RESTART_YOUTUBE")]]

#define SPOOFER_VERSION(version, index) \
    [YTSettingsSectionItemClass checkmarkItemWithTitle:version titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) { \
        [[NSUserDefaults standardUserDefaults] setInteger:index forKey:@"versionSpoofer"]; \
        [UYESettingsPage reloadSettings:settingsViewController]; \
        return YES; \
    }]

#define SWITCH(title, subtitle, preference, ...) \
    [group addSwitch:title description:subtitle key:preference action:^BOOL (YTSettingsCell *cell, BOOL enabled) { \
        [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:preference]; \
        __VA_ARGS__; \
        return YES; \
    }]

#define SWITCH2(title, subtitle, preference) \
    SWITCH(title, subtitle, preference, SHOW_RELAUNCH_YT_SNACKBAR)

#define SWITCH3(title, subtitle, preference, code) \
    [group addSwitch:title description:subtitle key:preference action:^BOOL (YTSettingsCell *cell, BOOL enable) { \
        code \
    }]

static UIViewController *UYEPresenter(YTSettingsViewController *controller) {
    return controller.navigationController.topViewController ?: controller;
}

static NSString *GetCacheSize() {
    unsigned long long folderSize = 0;
    @try {
        NSString *cachePath = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (cachePath.length > 0) {
            NSURL *cacheURL = [NSURL fileURLWithPath:cachePath];
            NSArray<NSURLResourceKey> *keys = @[NSURLIsRegularFileKey, NSURLFileSizeKey];
            NSDirectoryEnumerator<NSURL *> *enumerator = [[NSFileManager defaultManager]
                enumeratorAtURL:cacheURL
                includingPropertiesForKeys:keys
                options:0
                errorHandler:^BOOL(NSURL *url, NSError *error) {
                    return YES;
                }];
            for (NSURL *fileURL in enumerator) {
                @autoreleasepool {
                    id isRegularFile = nil;
                    if ([fileURL getResourceValue:&isRegularFile forKey:NSURLIsRegularFileKey error:nil] &&
                        [isRegularFile isKindOfClass:[NSNumber class]] &&
                        [(NSNumber *)isRegularFile boolValue]) {
                        id fileSize = nil;
                        if ([fileURL getResourceValue:&fileSize forKey:NSURLFileSizeKey error:nil] &&
                            [fileSize isKindOfClass:[NSNumber class]]) {
                            folderSize += [(NSNumber *)fileSize unsignedLongLongValue];
                        }
                    }
                }
            }
        }
    } @catch (NSException *exception) {}

    NSByteCountFormatter *formatter = [[NSByteCountFormatter alloc] init];
    formatter.countStyle = NSByteCountFormatterCountStyleFile;

    return [formatter stringFromByteCount:(long long)folderSize];
}
static int contrastMode() {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"lcm"];
}
static int appVersionSpoofer() {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"versionSpoofer"];
}
static int getNotificationIconStyle() {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"notificationIconStyle"];
}
static NSString * const UYTEnhancedKeyPrefix = @"Enhanced.";
static NSString * const UYTuYouKeyPrefix = @"uYou.";
static NSString * const UYTYouPiPKeyPrefix = @"YouPiP.";

static NSString *UYTExportedKey(NSString *key) {
    if ([UYETweakSettingKeys containsObject:key]) {
        return [UYTEnhancedKeyPrefix stringByAppendingString:key];
    }
    if ([uYouTweakSettingKeys containsObject:key]) {
        return [UYTuYouKeyPrefix stringByAppendingString:key];
    }
    if ([YouPiPTweakSettingKeys containsObject:key]) {
        return [UYTYouPiPKeyPrefix stringByAppendingString:key];
    }
    return key;
}

static NSString *UYTImportedKey(NSString *key) {
    NSDictionary *prefixes = @{
        UYTEnhancedKeyPrefix: UYETweakSettingKeys,
        UYTuYouKeyPrefix: uYouTweakSettingKeys,
        UYTYouPiPKeyPrefix: YouPiPTweakSettingKeys,
    };
    for (NSString *prefix in prefixes) {
        if ([key hasPrefix:prefix]) {
            NSString *bareKey = [key substringFromIndex:prefix.length];
            if ([prefixes[prefix] containsObject:bareKey]) {
                return bareKey;
            }
        }
    }
    return key;
}

// #809: shared importer for paste and document-picker paths. Returns the
// number of settings applied so callers can report an empty/invalid file.
static NSUInteger UYTApplySettingsString(NSString *settingsString) {
    if (settingsString.length == 0) return 0;
    NSUInteger applied = 0;
    NSArray *lines = [settingsString componentsSeparatedByCharactersInSet:
        [NSCharacterSet newlineCharacterSet]];
    for (NSString *rawLine in lines) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if (line.length == 0 || [line hasPrefix:@"#"]) continue;
        NSRange separator = [line rangeOfString:@": "];
        if (separator.location == NSNotFound) continue;
        NSString *key = UYTImportedKey([line substringToIndex:separator.location]);
        NSString *value = [line substringFromIndex:NSMaxRange(separator)];
        if (key.length == 0) continue;
        [[NSUserDefaults standardUserDefaults] setObject:value forKey:key];
        applied++;
    }
    [[NSUserDefaults standardUserDefaults] synchronize];
    return applied;
}

static const NSInteger uYouEnhancedSection = 500;

@interface YTSettingsSectionItemManager (uYouEnhanced)
- (void)updateTweakSectionWithEntry:(id)entry;
@end

@interface YTSearchableSettingsViewController (UYE)
- (void)storeCollectionViewSections:(NSArray *)sections;
- (void)setSearching:(BOOL)searching;
@end

extern NSBundle *uYouEnhancedBundle();

// Only the uYouEnhanced row gets this artwork. YouTube supplies the current theme's tint.
%subclass UYESettingsIcon : YTIIcon
- (UIImage *)iconImageWithColor:(UIColor *)color {
    UIImage *image = [UIImage imageNamed:@"UI/uye_settings_24pt.png" inBundle:uYouEnhancedBundle() compatibleWithTraitCollection:nil];
    if (!image) return %orig;
    return [image imageWithTintColor:color ?: UIColor.labelColor renderingMode:UIImageRenderingModeAlwaysOriginal];
}
%end

@interface YTSettingsSectionController (UYESearch)
- (instancetype)initWithTitle:(NSString *)title items:(NSArray *)items;
@end

// The redesigned menu is stored in the search controller as the "original"
// layout. Flattening it there makes clearing search (or returning from a
// category page) restore a flat list of toggles instead of the categories.
// Keep the originals so we can put them back when search ends.
static char UYEOriginalSectionsKey;
static BOOL UYERestoringOriginalSections = NO;
static BOOL UYEForceFlattenForSearch = NO;

static BOOL UYESectionsContainRedesignedMenu(NSArray *sections) {
    if (![sections isKindOfClass:[NSArray class]]) return NO;
    Class sectionClass = NSClassFromString(@"YTSettingsSectionController");
    for (id section in sections) {
        if (sectionClass && [section isKindOfClass:sectionClass] &&
            [UYESettingsPage searchItemsForMenu:section].count > 0) return YES;
    }
    return NO;
}

static BOOL UYEIsSearching(YTSearchableSettingsViewController *searchableVC) {
    @try {
        return [[searchableVC valueForKey:@"searching"] boolValue];
    } @catch (NSException *exception) {
        return NO;
    }
}

static NSString *UYESearchText(YTSearchableSettingsViewController *searchableVC) {
    @try {
        id searchController = nil;
        @try { searchController = [searchableVC valueForKey:@"_searchController"]; } @catch (__unused NSException *e) {}
        if (!searchController) { @try { searchController = [searchableVC valueForKey:@"searchController"]; } @catch (__unused NSException *e) {} }
        if (searchController && [searchController respondsToSelector:@selector(searchBar)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            UISearchBar *searchBar = (UISearchBar *)[searchController performSelector:@selector(searchBar)];
#pragma clang diagnostic pop
            if ([searchBar isKindOfClass:[UISearchBar class]]) return searchBar.text ?: @"";
        }
        UISearchBar *searchBar = nil;
        @try { searchBar = [searchableVC valueForKey:@"_searchBar"]; } @catch (__unused NSException *e) {}
        if (!searchBar) { @try { searchBar = [searchableVC valueForKey:@"searchBar"]; } @catch (__unused NSException *e) {} }
        if ([searchBar isKindOfClass:[UISearchBar class]]) return searchBar.text ?: @"";
    } @catch (__unused NSException *e) {}
    return @"";
}

static BOOL UYEHasActiveSearchQuery(YTSearchableSettingsViewController *searchableVC) {
    return UYESearchText(searchableVC).length > 0;
}

static BOOL UYEDeviceHasHomeIndicator(void) {
    if (@available(iOS 11.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *window in ws.windows) {
                if (window.safeAreaInsets.bottom > 20.0f) return YES;
            }
        }
        UIWindow *keyWindow = nil;
        @try { keyWindow = UIApplication.sharedApplication.keyWindow; } @catch (__unused NSException *e) { keyWindow = nil; }
        if (keyWindow && keyWindow.safeAreaInsets.bottom > 20.0f) return YES;
    }
    return NO;
}

static NSArray *UYEFlattenedSearchSections(NSArray *sections);

// Re-store the categorized menu as the display layout (or its flat form as the
// search index) without recursively invoking the normal flattening path.
static void UYERestoreSections(YTSearchableSettingsViewController *searchableVC, BOOL forSearch) {
    NSArray *original = objc_getAssociatedObject(searchableVC, &UYEOriginalSectionsKey);
    if (!original || ![searchableVC respondsToSelector:@selector(storeCollectionViewSections:)]) return;
    if (forSearch) {
        UYEForceFlattenForSearch = YES;
    } else {
        UYERestoringOriginalSections = YES;
    }
    [searchableVC storeCollectionViewSections:original];
}

static NSArray *UYEFlattenedSearchSections(NSArray *sections) {
    if (![sections isKindOfClass:[NSArray class]]) return sections;
    BOOL changed = NO;
    NSMutableArray *flattened = [NSMutableArray arrayWithCapacity:sections.count];
    for (id section in sections) {
        if (![section isKindOfClass:%c(YTSettingsSectionController)]) {
            [flattened addObject:section];
            continue;
        }
        YTSettingsSectionController *menu = (YTSettingsSectionController *)section;
        NSArray<YTSettingsSectionItem *> *rows = [UYESettingsPage searchItemsForMenu:menu];
        if (!rows.count) {
            [flattened addObject:menu];
            continue;
        }
        Class sectionClass = NSClassFromString(@"YTSettingsSectionController");
        if ([sectionClass instancesRespondToSelector:@selector(initWithTitle:items:)]) {
            YTSettingsSectionController *searchSection =
                [(YTSettingsSectionController *)[sectionClass alloc] initWithTitle:nil items:rows];
            if (searchSection) {
                [flattened addObject:searchSection];
                changed = YES;
                continue;
            }
        }
        [flattened addObject:menu];
    }
    return changed ? flattened : sections;
}

%hook YTSettingsViewController
- (void)loadWithModel:(id)model fromView:(UIView *)view {
    %orig;
    @try {
        if ([[self valueForKey:@"_detailsCategoryID"] integerValue] == uYouEnhancedSection)
            [self setValue:@(YES) forKey:@"_shouldShowSearchBar"];
    } @catch (NSException *exception) {}
}
- (void)setSectionControllers {
    %orig;
    @try {
        if (![[self valueForKey:@"_shouldShowSearchBar"] boolValue]) return;
        NSNumber *detailsCategoryID = [self valueForKey:@"_detailsCategoryID"];
        if (!detailsCategoryID || [detailsCategoryID integerValue] != uYouEnhancedSection) return;
        if (![self respondsToSelector:@selector(settingsSectionControllers)]) return;
        NSDictionary *sectionControllers = [self settingsSectionControllers];
        if (![sectionControllers isKindOfClass:[NSDictionary class]]) return;
        YTSettingsSectionController *settingsSectionController = sectionControllers[detailsCategoryID];
        YTSearchableSettingsViewController *searchableVC = [self valueForKey:@"_searchableSettingsViewController"];
        if (!settingsSectionController || !searchableVC) return;
        if ([[searchableVC valueForKey:@"searching"] boolValue]) return;
        if ([searchableVC respondsToSelector:@selector(storeCollectionViewSections:)])
            [UYESettingsPage indexMenu:settingsSectionController inSearch:searchableVC];
    } @catch (NSException *exception) {}
}
- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    // Returning from a category page must show the categorized menu, not the
    // flat toggle list left behind by a previous search. But if the user still
    // has a search query typed, keep the flat/search mode so results stay
    // consistent (and tapping/backing doesn't break the grouped menu state).
    @try {
        if ([[self valueForKey:@"_detailsCategoryID"] integerValue] != uYouEnhancedSection) return;
        YTSearchableSettingsViewController *searchableVC = [self valueForKey:@"_searchableSettingsViewController"];
        if (!searchableVC || UYEIsSearching(searchableVC) || UYEHasActiveSearchQuery(searchableVC)) return;
        UYERestoreSections(searchableVC, NO);
    } @catch (NSException *exception) {}
}
%end

%hook YTSearchableSettingsViewController
- (void)storeCollectionViewSections:(NSArray *)sections {
    // A restoration call must go through untouched, otherwise we flatten the
    // very layout we are trying to restore.
    if (UYERestoringOriginalSections) {
        UYERestoringOriginalSections = NO;
        %orig(sections);
        return;
    }
    if (UYEForceFlattenForSearch) {
        UYEForceFlattenForSearch = NO;
        %orig(UYEFlattenedSearchSections(sections));
        return;
    }

    // Remember the real (categorized) menu before it is flattened for search.
    if (UYESectionsContainRedesignedMenu(sections)) {
        objc_setAssociatedObject(self, &UYEOriginalSectionsKey, sections, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // Flatten while search is active OR while a query is typed. This keeps
    // search results consistent when navigating into/back from a category and
    // prevents the categorized layout from replacing the search index.
    BOOL searchActive = UYEIsSearching(self) || UYEHasActiveSearchQuery(self);
    NSArray *storedSections = searchActive ? UYEFlattenedSearchSections(sections) : sections;
    %orig(storedSections);
}

- (void)setSearching:(BOOL)searching {
    %orig(searching);
    // Search is about to filter the stored sections: make sure they are flat
    // even if a prior restore put the categorized menu back.
    UYERestoreSections(self, searching);
}
%end

%hook YTAppSettingsPresentationData
+ (NSArray *)settingsCategoryOrder {
    NSArray *order = %orig;
    NSMutableArray *mutableOrder = [order mutableCopy];
    NSUInteger insertIndex = [order indexOfObject:@(1)];
    if (insertIndex != NSNotFound)
        [mutableOrder insertObject:@(uYouEnhancedSection) atIndex:insertIndex + 1];
    return mutableOrder;
}
%end

%hook YTSettingsSectionController
- (void)setSelectedItem:(NSUInteger)selectedItem {
    if (selectedItem != NSNotFound) %orig;
}
%end

%hook YTSettingsSectionItemManager
%new(v@:@)
- (void)updateTweakSectionWithEntry:(id)entry {
    NSBundle *tweakBundle = uYouEnhancedBundle();
    Class YTSettingsSectionItemClass = %c(YTSettingsSectionItem);
    __weak YTSettingsViewController *settingsViewController = nil;
    @try {
        settingsViewController = [self valueForKey:@"_settingsViewControllerDelegate"];
    } @catch (NSException *exception) {}
    if (!settingsViewController) return;

    #pragma mark - Actions and pickers

    YTSettingsSectionItem *version = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"APP_NAME")
        titleDescription:nil
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            return VERSION_STRING;
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            return [%c(YTUIUtils) openURL:[NSURL URLWithString:@""]];
        }
    ];

    YTSettingsSectionItem *bug = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"REPORT_AN_ISSUE")
        titleDescription:nil
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSString *url = [NSString stringWithFormat:@"https://github.com/arichornlover/uYouEnhanced/issues/new?assignees=&labels=bug&projects=&template=bug.yaml&title=[v%@] %@", VERSION_STRING, LOC(@"ADD_TITLE")];

            return [%c(YTUIUtils) openURL:[NSURL URLWithString:[url stringByReplacingOccurrencesOfString:@" " withString:@"%20"]]];
        }
    ];

    YTSettingsSectionItem *developers = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"SUPPORT_THE_DEVELOPERS")
        titleDescription:LOC(@"SUPPORT_THE_DEVELOPERS_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            return nil;
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            return [%c(YTUIUtils) openURL:[NSURL URLWithString:@"https://github.com/arichornlover/uYouEnhanced/blob/main/README.md#support-the-developers"]];
        }
    ];

    YTSettingsSectionItem *copySettings = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"COPY_SETTINGS")
        titleDescription:LOC(@"COPY_SETTINGS_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
            NSMutableString *settingsString = [NSMutableString string];
            for (NSString *key in UYTAllSettingKeys()) {
                id value = [userDefaults objectForKey:key];
                id defaultValue = NSUserDefaultsCopyKeysDefaults[key];

                if (value && (!defaultValue || ![value isEqual:defaultValue])) {
                    [settingsString appendFormat:@"%@: %@\n", UYTExportedKey(key), value];
                }
            }
            [[UIPasteboard generalPasteboard] setString:settingsString];
            [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:@"Settings copied"]];
            return YES;
        }
    ];

    YTSettingsSectionItem *pasteSettings = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"PASTE_SETTINGS")
        titleDescription:LOC(@"PASTE_SETTINGS_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            UIAlertController *confirmPasteAlert = [UIAlertController alertControllerWithTitle:LOC(@"MSG_CONFIRM_PASTE_SETTINGS") message:nil preferredStyle:UIAlertControllerStyleAlert];
            [confirmPasteAlert addAction:[UIAlertAction actionWithTitle:LOC(@"MSG_CANCEL") style:UIAlertActionStyleCancel handler:nil]];
            [confirmPasteAlert addAction:[UIAlertAction actionWithTitle:LOC(@"MSG_CONFIRM") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                NSString *settingsString = [[UIPasteboard generalPasteboard] string];
                NSUInteger applied = UYTApplySettingsString(settingsString);
                if (applied > 0) {
                    [UYESettingsPage reloadSettings:settingsViewController];
                    [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:@"Settings applied"]];
                    SHOW_RELAUNCH_YT_SNACKBAR;
                } else {
                    UIAlertController *emptyAlert = [UIAlertController alertControllerWithTitle:LOC(@"MSG_NO_SETTINGS_TITLE") message:LOC(@"MSG_NO_SETTINGS_DESC") preferredStyle:UIAlertControllerStyleAlert];
                    [emptyAlert addAction:[UIAlertAction actionWithTitle:LOC(@"OK") style:UIAlertActionStyleDefault handler:nil]];
                    [UYEPresenter(settingsViewController) presentViewController:emptyAlert animated:YES completion:nil];
                }
            }]];
            [UYEPresenter(settingsViewController) presentViewController:confirmPasteAlert animated:YES completion:nil];
            return YES;
        }
    ];

    YTSettingsSectionItem *debugLogs = [%c(YTSettingsSectionItem)
        itemWithTitle:@"uYouEnhanced Debug Logs"
        titleDescription:[NSString stringWithFormat:@"Pipeline errors tracked: %lu — tap to export the log file", (unsigned long)UYTDebugErrorCount()]
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSURL *logFileURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"uYouEnhancedDebugReport.txt"]];
            UYTDebugInfo(@"[uYouEnhanced] exporting debug report (%lu line(s), %lu error(s))", (unsigned long)UYTDebugLineCount(), (unsigned long)UYTDebugErrorCount());
            [UYTDebugFullReport() writeToURL:logFileURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
            UIDocumentPickerViewController *logPicker = [[UIDocumentPickerViewController alloc] initWithURL:logFileURL inMode:UIDocumentPickerModeExportToService];
            logPicker.allowsMultipleSelection = NO;
            [UYEPresenter(settingsViewController) presentViewController:logPicker animated:YES completion:nil];
            return YES;
        }
    ];

    YTSettingsSectionItem *exitYT = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"QUIT_YOUTUBE")
        titleDescription:nil
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            [[UIApplication sharedApplication] performSelector:@selector(suspend)];
            [NSThread sleepForTimeInterval:0.5];
            exit(0);
        }
    ];

    YTSettingsSectionItem *customAppMenu = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"UYOUENHANCED_ESSENTIAL_MENU")
        titleDescription:LOC(@"UYOUENHANCED_ESSENTIAL_MENU_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            RootOptionsController *rootOptionsController = [[RootOptionsController alloc] init];
            [settingsViewController.navigationController pushViewController:rootOptionsController animated:YES];
            return YES;
        }
    ];

    YTSettingsSectionItem *appIcon = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"CHANGE_APP_ICON")
        titleDescription:nil
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            AppIconOptionsController *appIconController = [[AppIconOptionsController alloc] init];
            [settingsViewController.navigationController pushViewController:appIconController animated:YES];
            return YES;
        }
    ];

NSString *cacheDescription = [NSString stringWithFormat:@"%@", GetCacheSize()];
    YTSettingsSectionItem *clearCache = [%c(YTSettingsSectionItem)
        itemWithTitle:@"Clear Cache"
        titleDescription:cacheDescription
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                NSString *cachePath = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
                [[NSFileManager defaultManager] removeItemAtPath:cachePath error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[%c(YTToastResponderEvent) eventWithMessage:LOC(@"MSG_DONE") firstResponder:[self parentResponder]] send];
                });
            });
            return YES;
        }
    ];

    YTSettingsSectionItem *themeGroup = [YTSettingsSectionItemClass
        itemWithTitle:LOC(@"DARK_THEME")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            switch (APP_THEME_IDX) {
                case 1:
                    return LOC(@"OLD_DARK_THEME");
                case 2:
                    return LOC(@"OLED_DARK_THEME_2");
                case 0:
                default:
                    return LOC(@"DEFAULT_THEME");
            }
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSArray <YTSettingsSectionItem *> *rows = @[
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"DEFAULT_THEME")
                    titleDescription:LOC(@"DEFAULT_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:kAppTheme];
                        [UYESettingsPage reloadSettings:settingsViewController];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"OLD_DARK_THEME")
                    titleDescription:LOC(@"OLD_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:kAppTheme];
                        [UYESettingsPage reloadSettings:settingsViewController];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"OLED_DARK_THEME")
                    titleDescription:LOC(@"OLED_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:kAppTheme];
                        [UYESettingsPage reloadSettings:settingsViewController];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"CUSTOM_DARK_THEME")
                    titleDescription:LOC(@"CUSTOM_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:3 forKey:kAppTheme];
                        [UYESettingsPage reloadSettings:settingsViewController];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    switchItemWithTitle:LOC(@"OLED_KEYBOARD")
                    titleDescription:LOC(@"OLED_KEYBOARD_DESC")
                    accessibilityIdentifier:nil
                    switchOn:IS_ENABLED(kOLEDKeyboard)
                    switchBlock:^BOOL (YTSettingsCell *cell, BOOL enabled) {
                        [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kOLEDKeyboard];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                    settingItemId:0
                ]
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc]
                initWithNavTitle:LOC(@"THEME_OPTIONS")
                pickerSectionTitle:[LOC(@"THEME_OPTIONS") uppercaseString]
                rows:rows selectedItemIndex:APP_THEME_IDX
                parentResponder:[self parentResponder]
            ];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];

    YTSettingsSectionItem *lowContrastModeButton = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"LOW_CONTRAST_MODE_SELECTOR")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            switch (contrastMode()) {
                case 1:
                    return LOC(@"CUSTOM_COLOR");
                case 0:
                default:
                    return LOC(@"DEFAULT");
            }
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSArray <YTSettingsSectionItem *> *rows = @[
                [YTSettingsSectionItemClass checkmarkItemWithTitle:LOC(@"DEFAULT") titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"lcm"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:LOC(@"CUSTOM_COLOR") titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"lcm"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }]
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"LOW_CONTRAST_MODE_SELECTOR") pickerSectionTitle:nil rows:rows selectedItemIndex:contrastMode() parentResponder:[self parentResponder]];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];

    YTSettingsSectionItem *versionSpoofer = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"VERSION_SPOOFER_SELECTOR")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            switch (appVersionSpoofer()) {
                case 0: return @"v21.50.4";
                case 1: return @"v21.49.5";
                case 2: return @"v21.47.6";
                case 3: return @"v21.46.3";
                case 4: return @"v21.45.4";
                case 5: return @"v21.44.4";
                case 6: return @"v21.43.5";
                case 7: return @"v21.42.4";
                case 8: return @"v21.41.5";
                case 9: return @"v21.40.5";
                case 10: return @"v21.39.4";
                case 11: return @"v21.38.2";
                case 12: return @"v21.37.5";
                case 13: return @"v21.37.4";
                case 14: return @"v21.36.6";
                case 15: return @"v21.35.3";
                case 16: return @"v21.34.3";
                case 17: return @"v21.33.6";
                case 18: return @"v21.33.5";
                case 19: return @"v21.32.4";
                case 20: return @"v21.31.3";
                case 21: return @"v21.30.5";
                case 22: return @"v21.29.3";
                case 23: return @"v21.28.3";
                case 24: return @"v21.26.4";
                case 25: return @"v21.25.5";
                case 26: return @"v21.24.3";
                case 27: return @"v21.22.4";
                case 28: return @"v21.21.3";
                case 29: return @"v21.20.4";
                case 30: return @"v21.19.2";
                case 31: return @"v21.18.4";
                case 32: return @"v21.17.3";
                case 33: return @"v21.16.2";
                case 34: return @"v21.15.5";
                case 35: return @"v21.15.4";
                case 36: return @"v21.14.4";
                case 37: return @"v21.13.6";
                case 38: return @"v21.12.4";
                case 39: return @"v21.11.4";
                case 40: return @"v21.10.2";
                case 41: return @"v21.09.3";
                case 42: return @"v21.09.2";
                case 43: return @"v21.08.3";
                case 44: return @"v21.07.4";
                case 45: return @"v21.06.2";
                case 46: return @"v21.05.3";
                case 47: return @"v21.04.2";
                case 48: return @"v21.03.2";
                case 49: return @"v21.02.3";
                case 50: return @"v20.50.10";
                case 51: return @"v20.50.9";
                case 52: return @"v20.50.6";
                case 53: return @"v20.49.5";
                case 54: return @"v20.47.3";
                case 55: return @"v20.46.3";
                case 56: return @"v20.46.2";
                case 57: return @"v20.45.3";
                case 58: return @"v20.44.2";
                case 59: return @"v20.43.3";
                case 60: return @"v20.42.3";
                case 61: return @"v20.41.5";
                case 62: return @"v20.41.4";
                case 63: return @"v20.40.4";
                case 64: return @"v20.39.6";
                case 65: return @"v20.39.5";
                case 66: return @"v20.39.4";
                case 67: return @"v20.38.4";
                case 68: return @"v20.38.3";
                case 69: return @"v20.37.5";
                case 70: return @"v20.37.3";
                case 71: return @"v20.36.3";
                case 72: return @"v20.35.2";
                case 73: return @"v20.34.2";
                case 74: return @"v20.33.2";
                case 75: return @"v20.32.5";
                case 76: return @"v20.32.4";
                case 77: return @"v20.31.6";
                case 78: return @"v20.31.5";
                case 79: return @"v20.30.5";
                case 80: return @"v20.29.3";
                case 81: return @"v20.28.2";
                case 82: return @"v20.26.7";
                case 83: return @"v20.25.4";
                case 84: return @"v20.24.5";
                case 85: return @"v20.24.4";
                case 86: return @"v20.23.3 (Deprecated)";
                case 87: return @"v20.22.1 (Deprecated)";
                case 88: return @"v20.21.6 (Deprecated)";
                case 89: return @"v20.20.7 (Deprecated)";
                case 90: return @"v20.20.5 (Deprecated)";
                case 91: return @"v20.19.3 (Deprecated)";
                case 92: return @"v20.19.2 (Deprecated)";
                case 93: return @"v20.18.5 (Deprecated)";
                case 94: return @"v20.18.4 (Deprecated)";
                case 95: return @"v20.16.7 (Deprecated)";
                case 96: return @"v20.15.1 (Deprecated)";
                case 97: return @"v20.14.2 (Deprecated)";
                case 98: return @"v20.13.5 (Deprecated)";
                case 99: return @"v20.12.4 (Deprecated)";
                case 100: return @"v20.11.6 (Deprecated)";
                case 101: return @"v20.10.4 (Deprecated)";
                case 102: return @"v20.10.3 (Deprecated)";
                case 103: return @"v20.09.3 (Deprecated)";
                case 104: return @"v20.08.3 (Deprecated)";
                case 105: return @"v20.07.6 (Deprecated)";
                case 106: return @"v20.06.03 (Deprecated)";
                case 107: return @"v20.05.4 (Deprecated)";
                case 108: return @"v20.03.1 (Deprecated)";
                case 109: return @"v20.03.02 (Deprecated)";
                case 110: return @"v20.02.3 (Deprecated)";
                default: return @"v21.50.4";
            }
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSArray <YTSettingsSectionItem *> *rows = @[
                SPOOFER_VERSION(@"v21.50.4", 0),
                SPOOFER_VERSION(@"v21.49.5", 1),
                SPOOFER_VERSION(@"v21.47.6", 2),
                SPOOFER_VERSION(@"v21.46.3", 3),
                SPOOFER_VERSION(@"v21.45.4", 4),
                SPOOFER_VERSION(@"v21.44.4", 5),
                SPOOFER_VERSION(@"v21.43.5", 6),
                SPOOFER_VERSION(@"v21.42.4", 7),
                SPOOFER_VERSION(@"v21.41.5", 8),
                SPOOFER_VERSION(@"v21.40.5", 9),
                SPOOFER_VERSION(@"v21.39.4", 10),
                SPOOFER_VERSION(@"v21.38.2", 11),
                SPOOFER_VERSION(@"v21.37.5", 12),
                SPOOFER_VERSION(@"v21.37.4", 13),
                SPOOFER_VERSION(@"v21.36.6", 14),
                SPOOFER_VERSION(@"v21.35.3", 15),
                SPOOFER_VERSION(@"v21.34.3", 16),
                SPOOFER_VERSION(@"v21.33.6", 17),
                SPOOFER_VERSION(@"v21.33.5", 18),
                SPOOFER_VERSION(@"v21.32.4", 19),
                SPOOFER_VERSION(@"v21.31.3", 20),
                SPOOFER_VERSION(@"v21.30.5", 21),
                SPOOFER_VERSION(@"v21.29.3", 22),
                SPOOFER_VERSION(@"v21.28.3", 23),
                SPOOFER_VERSION(@"v21.26.4", 24),
                SPOOFER_VERSION(@"v21.25.5", 25),
                SPOOFER_VERSION(@"v21.24.3", 26),
                SPOOFER_VERSION(@"v21.22.4", 27),
                SPOOFER_VERSION(@"v21.21.3", 28),
                SPOOFER_VERSION(@"v21.20.4", 29),
                SPOOFER_VERSION(@"v21.19.2", 30),
                SPOOFER_VERSION(@"v21.18.4", 31),
                SPOOFER_VERSION(@"v21.17.3", 32),
                SPOOFER_VERSION(@"v21.16.2", 33),
                SPOOFER_VERSION(@"v21.15.5", 34),
                SPOOFER_VERSION(@"v21.15.4", 35),
                SPOOFER_VERSION(@"v21.14.4", 36),
                SPOOFER_VERSION(@"v21.13.6", 37),
                SPOOFER_VERSION(@"v21.12.4", 38),
                SPOOFER_VERSION(@"v21.11.4", 39),
                SPOOFER_VERSION(@"v21.10.2", 40),
                SPOOFER_VERSION(@"v21.09.3", 41),
                SPOOFER_VERSION(@"v21.09.2", 42),
                SPOOFER_VERSION(@"v21.08.3", 43),
                SPOOFER_VERSION(@"v21.07.4", 44),
                SPOOFER_VERSION(@"v21.06.2", 45),
                SPOOFER_VERSION(@"v21.05.3", 46),
                SPOOFER_VERSION(@"v21.04.2", 47),
                SPOOFER_VERSION(@"v21.03.2", 48),
                SPOOFER_VERSION(@"v21.02.3", 49),
                SPOOFER_VERSION(@"v20.50.10", 50),
                SPOOFER_VERSION(@"v20.50.9", 51),
                SPOOFER_VERSION(@"v20.50.6", 52),
                SPOOFER_VERSION(@"v20.49.5", 53),
                SPOOFER_VERSION(@"v20.47.3", 54),
                SPOOFER_VERSION(@"v20.46.3", 55),
                SPOOFER_VERSION(@"v20.46.2", 56),
                SPOOFER_VERSION(@"v20.45.3", 57),
                SPOOFER_VERSION(@"v20.44.2", 58),
                SPOOFER_VERSION(@"v20.43.3", 59),
                SPOOFER_VERSION(@"v20.42.3", 60),
                SPOOFER_VERSION(@"v20.41.5", 61),
                SPOOFER_VERSION(@"v20.41.4", 62),
                SPOOFER_VERSION(@"v20.40.4", 63),
                SPOOFER_VERSION(@"v20.39.6", 64),
                SPOOFER_VERSION(@"v20.39.5", 65),
                SPOOFER_VERSION(@"v20.39.4", 66),
                SPOOFER_VERSION(@"v20.38.4", 67),
                SPOOFER_VERSION(@"v20.38.3", 68),
                SPOOFER_VERSION(@"v20.37.5", 69),
                SPOOFER_VERSION(@"v20.37.3", 70),
                SPOOFER_VERSION(@"v20.36.3", 71),
                SPOOFER_VERSION(@"v20.35.2", 72),
                SPOOFER_VERSION(@"v20.34.2", 73),
                SPOOFER_VERSION(@"v20.33.2", 74),
                SPOOFER_VERSION(@"v20.32.5", 75),
                SPOOFER_VERSION(@"v20.32.4", 76),
                SPOOFER_VERSION(@"v20.31.6", 77),
                SPOOFER_VERSION(@"v20.31.5", 78),
                SPOOFER_VERSION(@"v20.30.5", 79),
                SPOOFER_VERSION(@"v20.29.3", 80),
                SPOOFER_VERSION(@"v20.28.2", 81),
                SPOOFER_VERSION(@"v20.26.7", 82),
                SPOOFER_VERSION(@"v20.25.4", 83),
                SPOOFER_VERSION(@"v20.24.5", 84),
                SPOOFER_VERSION(@"v20.24.4", 85),
                SPOOFER_VERSION(@"v20.23.3 (Deprecated)", 86),
                SPOOFER_VERSION(@"v20.22.1 (Deprecated)", 87),
                SPOOFER_VERSION(@"v20.21.6 (Deprecated)", 88),
                SPOOFER_VERSION(@"v20.20.7 (Deprecated)", 89),
                SPOOFER_VERSION(@"v20.20.5 (Deprecated)", 90),
                SPOOFER_VERSION(@"v20.19.3 (Deprecated)", 91),
                SPOOFER_VERSION(@"v20.19.2 (Deprecated)", 92),
                SPOOFER_VERSION(@"v20.18.5 (Deprecated)", 93),
                SPOOFER_VERSION(@"v20.18.4 (Deprecated)", 94),
                SPOOFER_VERSION(@"v20.16.7 (Deprecated)", 95),
                SPOOFER_VERSION(@"v20.15.1 (Deprecated)", 96),
                SPOOFER_VERSION(@"v20.14.2 (Deprecated)", 97),
                SPOOFER_VERSION(@"v20.13.5 (Deprecated)", 98),
                SPOOFER_VERSION(@"v20.12.4 (Deprecated)", 99),
                SPOOFER_VERSION(@"v20.11.6 (Deprecated)", 100),
                SPOOFER_VERSION(@"v20.10.4 (Deprecated)", 101),
                SPOOFER_VERSION(@"v20.10.3 (Deprecated)", 102),
                SPOOFER_VERSION(@"v20.09.3 (Deprecated)", 103),
                SPOOFER_VERSION(@"v20.08.3 (Deprecated)", 104),
                SPOOFER_VERSION(@"v20.07.6 (Deprecated)", 105),
                SPOOFER_VERSION(@"v20.06.03 (Deprecated)", 106),
                SPOOFER_VERSION(@"v20.05.4 (Deprecated)", 107),
                SPOOFER_VERSION(@"v20.03.1 (Deprecated)", 108),
                SPOOFER_VERSION(@"v20.03.02 (Deprecated)", 109),
                SPOOFER_VERSION(@"v20.02.3 (Deprecated)", 110)
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"VERSION_SPOOFER_SELECTOR") pickerSectionTitle:nil rows:rows selectedItemIndex:appVersionSpoofer() parentResponder:[self parentResponder]];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];

    YTSettingsSectionItem *notificationIconStyle = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"NOTIFICATIONS_TAB_CUSTOMIZATION")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            switch (getNotificationIconStyle()) {
                case 1:
                    return @"Bold Outline (2024+)";
                case 2:
                    return @"Thin Outline (2020+)";
                case 3:
                    return @"Filled (2018+)";
                case 4:
                    return @"Classic/Inbox (2014+)";
                case 0:
                default:
                    return @"Default (2025+)";
            }
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSArray <YTSettingsSectionItem *> *rows = @[
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Default (2025+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"notificationIconStyle"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Bold Outline (2024+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"notificationIconStyle"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Thin Outline (2020+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"notificationIconStyle"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Filled (2018+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:3 forKey:@"notificationIconStyle"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Classic/Inbox (2014+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:4 forKey:@"notificationIconStyle"];
                    [UYESettingsPage reloadSettings:settingsViewController];
                    return YES;
                }]
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"NOTIFICATIONS_TAB_CUSTOMIZATION") pickerSectionTitle:nil rows:rows selectedItemIndex:getNotificationIconStyle() parentResponder:[self parentResponder]];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];

    YTSettingsSectionItem *youModGitHub = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"YOU_MOD_GITHUB")
        titleDescription:LOC(@"YOU_MOD_GITHUB_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            return [%c(YTUIUtils) openURL:[NSURL URLWithString:@"https://github.com/Tonwalter888/YouMod"]];
        }
    ];

    YTSettingsSectionItem *migrateToYouMod = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"MIGRATE_TO_YOU_MOD")
        titleDescription:LOC(@"MIGRATE_TO_YOU_MOD_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            [[YouModMigrationManager sharedManager] migrateToYouModWithReset:NO];
            return YES;
        }
    ];

    YTSettingsSectionItem *migrateAndReset = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"MIGRATE_TO_YOU_MOD_RESET")
        titleDescription:LOC(@"MIGRATE_TO_YOU_MOD_RESET_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            [[YouModMigrationManager sharedManager] migrateToYouModWithReset:YES];
            return YES;
        }
    ];

    NSInteger notifPos = [[NSUserDefaults standardUserDefaults] integerForKey:@"FENotificationsTabIndex"];
    NSString *notifPosLabel = (notifPos < 0 || notifPos > 4)
        ? @"End"
        : @[@"1st", @"2nd", @"3rd", @"4th", @"5th"][notifPos];
    YTSettingsSectionItem *notifPosition = [%c(YTSettingsSectionItem)
        itemWithTitle:@"Notifications Tab Position"
        titleDescription:[NSString stringWithFormat:@"Currently: %@ — tap to cycle (reopen settings to refresh). Reorderable via uYouEnhanced, no conflict with uYou's Reorder Tabs.", notifPosLabel]
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSInteger pos = [[NSUserDefaults standardUserDefaults] integerForKey:@"FENotificationsTabIndex"];
            pos = (pos + 1) % 6;
            [[NSUserDefaults standardUserDefaults] setInteger:(pos == 5 ? -1 : pos) forKey:@"FENotificationsTabIndex"];
            return YES;
        }
    ];

    #pragma mark - Categories

    NSMutableArray *pages = [NSMutableArray array];
    UYESettingsPage *page;
    UYESettingsGroup *group;

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_PLAYBACK") subtitle:LOC(@"SETTINGS_PLAYBACK_DESC") icon:YT_PLAY_ARROW_OUTLINED];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_AUDIO_TIME")];
    SWITCH(LOC(@"FORCE_ORIGINAL_AUDIO_TRACK"), LOC(@"FORCE_ORIGINAL_AUDIO_TRACK_DESC"), kForceOriginalAudioTrack);
    SWITCH2(LOC(@"STOCK_VOLUME_HUD"), LOC(@"STOCK_VOLUME_HUD_DESC"), kStockVolumeHUD);
    SWITCH(LOC(@"ALWAYS_USE_REMAINING_TIME"), LOC(@"ALWAYS_USE_REMAINING_TIME_DESC"), kAlwaysShowRemainingTime);
    SWITCH(LOC(@"DISABLE_TOGGLE_TIME_REMAINING"), LOC(@"DISABLE_TOGGLE_TIME_REMAINING_DESC"), kDisableRemainingTime);

    group = [page addGroup:LOC(@"SETTINGS_MINIPLAYER")];
    SWITCH2(LOC(@"YT_MINIPLAYER"), LOC(@"YT_MINIPLAYER_DESC"), kYTMiniPlayer);
    SWITCH2(LOC(@"NEW_MINIPLAYER_STYLE"), LOC(@"NEW_MINIPLAYER_STYLE_DESC"), kBigYTMiniPlayer);

    group = [page addGroup:LOC(@"SETTINGS_SEEKING")];
    SWITCH2(LOC(@"ENABLE_TAP_TO_SEEK"), LOC(@"ENABLE_TAP_TO_SEEK_DESC"), kYTTapToSeek);
    SWITCH2(LOC(@"SLIDE_TO_SEEK"), LOC(@"SLIDE_TO_SEEK_DESC"), kSlideToSeek);
    SWITCH(LOC(@"DISABLE_DOUBLE_TAP_TO_SEEK"), LOC(@"DISABLE_DOUBLE_TAP_TO_SEEK_DESC"), kDoubleTapToSeek);
    SWITCH2(LOC(@"SNAP_TO_CHAPTER"), LOC(@"SNAP_TO_CHAPTER_DESC"), kSnapToChapter);
    SWITCH(LOC(@"DISABLE_DOUBLE_TAP_TO_SKIP_CHAPTER"), LOC(@"DISABLE_DOUBLE_TAP_TO_SKIP_CHAPTER_DESC"), kDisableChapterSkip);

    group = [page addGroup:LOC(@"SETTINGS_FULLSCREEN")];
    SWITCH2(LOC(@"ENABLE_PORTRAIT_FULLSCREEN"), LOC(@"ENABLE_PORTRAIT_FULLSCREEN_DESC"), kPortraitFullscreen);
    SWITCH2(LOC(@"FULLSCREEN_TO_THE_RIGHT"), LOC(@"FULLSCREEN_TO_THE_RIGHT_DESC"), kFullscreenToTheRight);
    SWITCH2(LOC(@"DISABLE_PULL_TO_FULLSCREEN_GESTURE"), LOC(@"DISABLE_PULL_TO_FULLSCREEN_GESTURE_DESC"), kDisablePullToFull);
    SWITCH2(LOC(@"PINCH_TO_ZOOM"), LOC(@"PINCH_TO_ZOOM_DESC"), kPinchToZoom);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_PLAYER_CONTROLS") subtitle:LOC(@"SETTINGS_PLAYER_CONTROLS_DESC") icon:YT_TUNE];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_BUTTONS")];
    SWITCH(LOC(@"ENABLE_SHARE_BUTTON"), LOC(@"ENABLE_SHARE_BUTTON_DESC"), kEnableShareButton);
    SWITCH(LOC(@"ENABLE_SAVE_TO_PLAYLIST_BUTTON"), LOC(@"ENABLE_SAVE_TO_PLAYLIST_BUTTON_DESC"), kEnableSaveToButton);
    SWITCH(LOC(@"HIDE_AUTOPLAY_SWITCH"), LOC(@"HIDE_AUTOPLAY_SWITCH_DESC"), kHideAutoplaySwitch);
    SWITCH(LOC(@"HIDE_SUBTITLES_BUTTON"), LOC(@"HIDE_SUBTITLES_BUTTON_DESC"), kHideCC);
    SWITCH(LOC(@"HIDE_YTMUSIC_BUTTON"), LOC(@"HIDE_YTMUSIC_BUTTON_DESC"), kHideYTMusicButton);
    // Show these toggles whenever the corresponding tweak is present at runtime,
    // including builds where it is injected as a separate dylib instead of being built in.
    if (objc_getClass("SponsorBlockSettingsController") != Nil ||
        objc_getClass("SponsorBlockViewController") != Nil) {
        SWITCH(LOC(@"HIDE_ISPONSORBLOCK"), nil, kHideiSponsorBlockButton);
    }
    if (objc_getClass("GonerinoSettingsSection") != Nil ||
        objc_getClass("WordManager") != Nil ||
        NSClassFromString(@"GonerinoSettingsSection") != Nil) {
        SWITCH(LOC(@"HIDE_GONERINO"), nil, kHideGonerinoButton);
    }
    SWITCH2(LOC(@"HIDE_PREVIOUS_AND_NEXT_BUTTON"), LOC(@"HIDE_PREVIOUS_AND_NEXT_BUTTON_DESC"), kHidePreviousAndNextButton);
    SWITCH(LOC(@"HIDE_COLLAPSE_BUTTON"), LOC(@"HIDE_COLLAPSE_BUTTON_DESC"), kDisableCollapseButton);
    SWITCH(LOC(@"HIDE_FULLSCREEN_BUTTON"), LOC(@"HIDE_FULLSCREEN_BUTTON_DESC"), kDisableFullscreenButton);

    // Replacement for uYou's broken iPad "Playback Speed Controls" (removed from
    // uYou Settings >> Video Player on iPad).
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) {
        group = [page addGroup:LOC(@"SETTINGS_PLAYBACK_SPEED")];
        SWITCH(LOC(@"UYE_IPAD_SAFE_SPEED_CONTROLS"), LOC(@"UYE_IPAD_SAFE_SPEED_CONTROLS_DESC"), kUYEiPadSafeSpeedControls);
    }

    group = [page addGroup:LOC(@"SETTINGS_PROGRESS")];
    SWITCH2(LOC(@"RED_PROGRESS_BAR"), LOC(@"RED_PROGRESS_BAR_DESC"), kRedProgressBar);
    SWITCH2(LOC(@"HIDE_HEATWAVES_BAR"), LOC(@"HIDE_HEATWAVES_BAR_DESC"), kHideHeatwaves);

    group = [page addGroup:LOC(@"SETTINGS_OVERLAYS")];
    SWITCH2(LOC(@"HIDE_SHADOW_OVERLAY_BUTTONS"), LOC(@"HIDE_SHADOW_OVERLAY_BUTTONS_DESC"), kHideVideoPlayerShadowOverlayButtons);
    SWITCH2(LOC(@"HIDE_DARK_OVERLAY_BACKGROUND"), LOC(@"HIDE_DARK_OVERLAY_BACKGROUND_DESC"), kHideOverlayDarkBackground);
    SWITCH(LOC(@"HIDE_HUD_MESSAGES"), LOC(@"HIDE_HUD_MESSAGES_DESC"), kHideHUD);
    SWITCH(LOC(@"HIDE_PAID_PROMOTION_CARDS"), LOC(@"HIDE_PAID_PROMOTION_CARDS_DESC"), kHidePaidPromotionCard);
    SWITCH2(LOC(@"HIDE_CHANNEL_WATERMARK"), LOC(@"HIDE_CHANNEL_WATERMARK_DESC"), kHideChannelWatermark);
    SWITCH(LOC(@"HIDE_HOVER_CARD"), LOC(@"HIDE_HOVER_CARD_DESC"), kHideHoverCards);
    SWITCH2(LOC(@"HIDE_SUGGESTED_VIDEO"), LOC(@"HIDE_SUGGESTED_VIDEO_DESC"), kHideSuggestedVideo);

    group = [page addGroup:LOC(@"SETTINGS_FULLSCREEN")];
    SWITCH(LOC(@"HIDE_VIDEO_TITLE_IN_FULLSCREEN"), LOC(@"HIDE_VIDEO_TITLE_IN_FULLSCREEN_DESC"), kHideVideoTitle);
    SWITCH2(LOC(@"HIDE_RIGHT_PANEL"), LOC(@"HIDE_RIGHT_PANEL_DESC"), kHideRightPanel);
    SWITCH2(LOC(@"HIDE_FULLSCREEN_ACTION_BUTTONS"), LOC(@"HIDE_FULLSCREEN_ACTION_BUTTONS_DESC"), kHideFullscreenActions);
    SWITCH2(LOC(@"HIDE_AMBIENT_MODE_IN_FULLSCREEN"), LOC(@"HIDE_AMBIENT_MODE_IN_FULLSCREEN_DESC"), kDisableAmbientMode);
    SWITCH2(LOC(@"HIDE_SUGGESTED_VIDEOS_IN_FULLSCREEN"), LOC(@"HIDE_SUGGESTED_VIDEOS_IN_FULLSCREEN_DESC"), kHideVideosInFullscreen);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_BELOW_VIDEO") subtitle:LOC(@"SETTINGS_BELOW_VIDEO_DESC") icon:(YTIcon)243];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_VIDEO_PAGE")];
    SWITCH(LOC(@"REPLACE_YT_DOWNLOAD_WITH_UYOU"), LOC(@"REPLACE_YT_DOWNLOAD_WITH_UYOU_DESC"), kReplaceYTDownloadWithuYou);
    SWITCH(LOC(@"HIDE_COMMENT_PREVIEWS_UNDER_PLAYER"), LOC(@"HIDE_COMMENT_PREVIEWS_UNDER_PLAYER_DESC"), kHidePreviewCommentSection);
    SWITCH(LOC(@"HIDE_COMMENT_SECTION_BUTTON"), LOC(@"HIDE_COMMENT_SECTION_BUTTON_DESC"), kHideCommentSection);
    SWITCH3(
        LOC(@"HIDE_ALL_VIDEOS_UNDER_PLAYER"),
        LOC(@"HIDE_ALL_VIDEOS_UNDER_PLAYER_DESC"),
        kHideRelatedWatchNexts,
        ({
            if (enable) {
                if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad && UIDeviceOrientationIsLandscape([UIDevice currentDevice].orientation)) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Warning" message:@"Enabling this option will not hide the videos under the player on an iPad while being in Landscape Mode." preferredStyle:UIAlertControllerStyleAlert];
                    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil];
                    [alert addAction:okAction];
                    [UYEPresenter(settingsViewController) presentViewController:alert animated:YES completion:nil];
                }
                [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kHideRelatedWatchNexts];
                [UYESettingsPage reloadSettings:settingsViewController];
                SHOW_RELAUNCH_YT_SNACKBAR;
                return YES;
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kHideRelatedWatchNexts];
            [UYESettingsPage reloadSettings:settingsViewController];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );

    group = [page addGroup:LOC(@"SETTINGS_HIDE_BUTTONS")];
    SWITCH(LOC(@"HIDE_LIKE_BUTTON"), LOC(@"HIDE_LIKE_BUTTON_DESC"), kHideLikeButton);
    SWITCH(LOC(@"HIDE_DISLIKE_BUTTON"), LOC(@"HIDE_DISLIKE_BUTTON_DESC"), kHideDislikeButton);
    SWITCH(LOC(@"HIDE_CONNECT_BUTTON"), LOC(@"HIDE_CONNECT_BUTTON_DESC"), kHideConnectButton);
    SWITCH(LOC(@"HIDE_SHARE_BUTTON"), LOC(@"HIDE_SHARE_BUTTON_DESC"), kHideShareButton);
    SWITCH(LOC(@"HIDE_REMIX_BUTTON"), LOC(@"HIDE_REMIX_BUTTON_DESC"), kHideRemixButton);
    SWITCH(LOC(@"HIDE_THANKS_BUTTON"), LOC(@"HIDE_THANKS_BUTTON_DESC"), kHideThanksButton);
    SWITCH(LOC(@"HIDE_DOWNLOAD_BUTTON"), LOC(@"HIDE_DOWNLOAD_BUTTON_DESC"), kHideDownloadButton);
    SWITCH(LOC(@"HIDE_CLIP_BUTTON"), LOC(@"HIDE_CLIP_BUTTON_DESC"), kHideClipButton);
    SWITCH(LOC(@"HIDE_SAVE_BUTTON"), LOC(@"HIDE_SAVE_BUTTON_DESC"), kHideSaveToPlaylistButton);
    SWITCH(LOC(@"HIDE_ASK_BUTTON"), LOC(@"HIDE_ASK_BUTTON_DESC"), kHideAskButton);
    if ([[UIDevice currentDevice] userInterfaceIdiom] != UIUserInterfaceIdiomPad) {
        SWITCH(LOC(@"REPLACE_ASK_WITH_SAVE_BUTTON"), LOC(@"REPLACE_ASK_WITH_SAVE_BUTTON_DESC"), kReplaceAskWithSaveButton);
    }
    SWITCH(LOC(@"HIDE_HYPE_BUTTON"), LOC(@"HIDE_HYPE_BUTTON_DESC"), kHideHypeButton);
    SWITCH(LOC(@"HIDE_REPORT_BUTTON"), LOC(@"HIDE_REPORT_BUTTON_DESC"), kHideReportButton);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_SHORTS") subtitle:LOC(@"SETTINGS_SHORTS_DESC") icon:(YTIcon)769];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_PLAYBACK")];
    SWITCH(LOC(@"DISABLE_RESUME_TO_SHORTS"), LOC(@"DISABLE_RESUME_TO_SHORTS_DESC"), kDisableResumeToShorts);
    SWITCH2(LOC(@"SHORTS_QUALITY_PICKER"), LOC(@"SHORTS_QUALITY_PICKER_DESC"), kShortsQualityPicker);
    SWITCH2(LOC(@"SHORTS_PROGRESS_BAR"), LOC(@"SHORTS_PROGRESS_BAR_DESC"), kShortsProgressBar);

    group = [page addGroup:LOC(@"SETTINGS_HIDE_SHORTS")];
    SWITCH(LOC(@"HIDE_SUPER_THANKS"), LOC(@"HIDE_SUPER_THANKS_DESC"), kHideBuySuperThanks);
    SWITCH(LOC(@"HIDE_SUBCRIPTIONS"), LOC(@"HIDE_SUBCRIPTIONS_DESC"), kHideSubscriptions);
    SWITCH(LOC(@"HIDE_SHORTS_CLIP_BUTTON"), LOC(@"HIDE_SHORTS_CLIP_BUTTON_DESC"), kHideShortsClipButton);
    SWITCH(LOC(@"HIDE_SHORTS_DOWNLOAD_BUTTON"), LOC(@"HIDE_SHORTS_DOWNLOAD_BUTTON_DESC"), kHideShortsDownloadButton);
    SWITCH(LOC(@"HIDE_SHORTS_REMIX_BUTTON"), LOC(@"HIDE_SHORTS_REMIX_BUTTON_DESC"), kHideShortsRemixButton);
    SWITCH(LOC(@"HIDE_SHORTS_STATS_BUTTON"), LOC(@"HIDE_SHORTS_STATS_BUTTON_DESC"), kHideShortsStatsButton);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_FEED") subtitle:LOC(@"SETTINGS_FEED_DESC") icon:YT_TAB_HOME];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_THUMBNAILS")];
    SWITCH(LOC(@"SHOW_UPLOAD_DATE_IN_HISTORY"), LOC(@"SHOW_UPLOAD_DATE_IN_HISTORY_DESC"), kShowUploadDateInHistory);
    SWITCH2(LOC(@"REPLACE_THUMBNAILS_WITH_STILL_FRAMES"), LOC(@"REPLACE_THUMBNAILS_WITH_STILL_FRAMES_DESC"), kReplaceThumbnailsWithStillFrames);

    group = [page addGroup:LOC(@"SETTINGS_FEED_FILTERS")];
    SWITCH2(LOC(@"HIDE_COMMUNITY_POSTS"), LOC(@"HIDE_COMMUNITY_POSTS_DESC"), kHideCommunityPosts);
    SWITCH2(LOC(@"HIDE_WATCH_MORE_SHORTS"), LOC(@"HIDE_WATCH_MORE_SHORTS_DESC"), kHideWatchMoreShorts);
    SWITCH2(LOC(@"HIDE_UPCOMING_STREAMS"), LOC(@"HIDE_UPCOMING_STREAMS_DESC"), kHideUpcomingStreams);
    SWITCH(LOC(@"HIDE_CHIP_BAR"), LOC(@"HIDE_CHIP_BAR_DESC"), kHideChipBar);

    group = [page addGroup:LOC(@"SETTINGS_MENUS_CHANNELS")];
    SWITCH(LOC(@"HIDE_PLAY_NEXT_IN_QUEUE"), LOC(@"HIDE_PLAY_NEXT_IN_QUEUE_DESC"), kHidePlayNextInQueue);
    SWITCH2(LOC(@"HIDE_HEADER_LINKS_UNDER_PROFILE"), LOC(@"HIDE_HEADER_LINKS_UNDER_PROFILE_DESC"), kHideChannelHeaderLinks);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_NAVIGATION") subtitle:LOC(@"SETTINGS_NAVIGATION_DESC") icon:(YTIcon)185];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_BOTTOM_BAR")];
    // The Floaty Pivot Bar does not exist on older YouTube builds, where the
    // flags below are missing and the switch would silently do nothing.
    // YouTube 21.51.1+ removed the old pivot bar code, so the floaty bar is
    // always used and this toggle is no longer meaningful there.
    Class coldConfigClass = objc_getClass("YTColdConfig");
    BOOL floatyPivotSupported = NSClassFromString(@"YTFloatingPivotBarView") != Nil ||
        (coldConfigClass && [coldConfigClass instancesRespondToSelector:NSSelectorFromString(@"mainAppCoreClientIosEnablePositionedFloatyBars")]);
    NSString *ytVersion = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    Class ytVersionUtilsClass = objc_getClass("YTVersionUtils");
    if (ytVersionUtilsClass && [ytVersionUtilsClass respondsToSelector:@selector(appVersion)]) {
        @try {
            NSString *resolved = [ytVersionUtilsClass performSelector:@selector(appVersion)];
            if ([resolved isKindOfClass:[NSString class]] && resolved.length) ytVersion = resolved;
        } @catch (__unused NSException *e) {}
    }
    BOOL floatyPivotOnly = ytVersion.length > 0 &&
        [ytVersion compare:@"21.51.1" options:NSNumericSearch] != NSOrderedAscending;
    if (floatyPivotSupported && !floatyPivotOnly) {
        SWITCH2(LOC(@"FLOATY_PIVOT_BAR"), LOC(@"FLOATY_PIVOT_BAR_DESC"), kFloatyPivotBar);
    }
    SWITCH2(LOC(@"HIDE_HOME_TAB"), LOC(@"RESTART_REQUIRED"), kHideHomeTab);
    SWITCH2(LOC(@"HIDE_INDICATORS"), LOC(@"HIDE_INDICATORS_DESC"), kHideSubscriptionsNotificationBadge);

    group = [page addGroup:LOC(@"SETTINGS_NOTIFICATIONS_TAB")];
    SWITCH2(LOC(@"SHOW_NOTIFICATIONS_TAB"), LOC(@"SHOW_NOTIFICATIONS_TAB_DESC"), kShowNotificationsTab);
    [group addItem:notificationIconStyle];
    [group addItem:notifPosition];

    group = [page addGroup:LOC(@"SETTINGS_OTHER_CONTROLS")];
    SWITCH(LOC(@"STICK_NAVIGATION_BAR"), LOC(@"STICK_NAVIGATION_BAR_DESC"), kStickNavigationBar);
    SWITCH2(LOC(@"HIDE_MESSAGES_BUTTON"), LOC(@"HIDE_MESSAGES_BUTTON_DESC"), kHideMessagesButton);
    if (UYEDeviceHasHomeIndicator()) {
        SWITCH2(LOC(@"AUTO_HIDE_HOME_INDICATOR"), LOC(@"AUTO_HIDE_HOME_INDICATOR_DESC"), kAutoHideHomeBar);
    }
    SWITCH(LOC(@"DISABLE_HINTS"), LOC(@"DISABLE_HINTS_DESC"), kDisableHints);

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_APPEARANCE") subtitle:LOC(@"SETTINGS_APPEARANCE_DESC") icon:YT_BRIGHTNESS];
    [pages addObject:page];

    group = [page addGroup:LOC(@"THEME_OPTIONS")];
    [group addItem:themeGroup];
    [group addLink:customAppMenu];
    SWITCH3(
        LOC(@"LOW_CONTRAST_MODE"),
        LOC(@"LOW_CONTRAST_MODE_DESC"),
        kLowContrastMode,
        ({
            if (enable &&
                UIScreen.mainScreen.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Light Mode Detected" message:@"LowContrastMode is only designed for Dark Mode in mind. Please enable Dark Mode to be able to use LowContrastMode." preferredStyle:UIAlertControllerStyleAlert];
                UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil];
                [alert addAction:okAction];
                [UYEPresenter(settingsViewController) presentViewController:alert animated:YES completion:nil];
                return NO;
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kLowContrastMode];
            [UYESettingsPage reloadSettings:settingsViewController];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );
    [group addItem:lowContrastModeButton];

    group = [page addGroup:LOC(@"SETTINGS_APP")];
    [group addLink:appIcon];
    SWITCH2(LOC(@"ENABLE_YT_STARTUP_ANIMATION"), LOC(@"ENABLE_YT_STARTUP_ANIMATION_DESC"), kYTStartupAnimation);
    SWITCH2(LOC(@"IPHONE_LAYOUT"), LOC(@"RESTART_REQUIRED"), kiPhoneLayout);

    group = [page addGroup:LOC(@"SETTINGS_LOGO")];
    SWITCH(LOC(@"HIDE_YOUTUBE_LOGO"), LOC(@"HIDE_YOUTUBE_LOGO_DESC"), kHideYouTubeLogo);
    SWITCH(LOC(@"CENTER_YOUTUBE_LOGO"), LOC(@"CENTER_YOUTUBE_LOGO_DESC"), kCenterYouTubeLogo);
    SWITCH(LOC(@"DISABLE_ANIMATED_YOUTUBE_LOGO"), nil, kDisableAnimatedYouTubeLogo);
    SWITCH3(
        LOC(@"FAKE_PREMIUM"),
        LOC(@"FAKE_PREMIUM_DESC"),
        kYTPremiumLogo,
        ({
            Class YTVersionUtilsClass = %c(YTVersionUtils);
            NSString *appVersion = [YTVersionUtilsClass performSelector:@selector(appVersion)];
            NSComparisonResult result = [appVersion compare:@"18.35.4" options:NSNumericSearch];
            if (enable && result == NSOrderedAscending) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Warning" message:[NSString stringWithFormat:@"The \"You\" Tab doesn't exist in v%@, fake buttons will not be created.\nBut the \"Fake Premium Logo\" will still work.", appVersion] preferredStyle:UIAlertControllerStyleAlert];
                UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil];
                [alert addAction:okAction];
                [UYEPresenter(settingsViewController) presentViewController:alert animated:YES completion:nil];
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kDisableAnimatedYouTubeLogo];
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kYTPremiumLogo];
            [UYESettingsPage reloadSettings:settingsViewController];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_YOUTUBE") subtitle:LOC(@"SETTINGS_YOUTUBE_DESC") icon:(YTIcon)426];
    [pages addObject:page];

    group = [page addGroup:LOC(@"ACCOUNT")];
    SWITCH2(LOC(@"HIDE_GENERAL_SECTION"), LOC(@"RESTART_REQUIRED"), kHideGeneralSection);
    SWITCH2(LOC(@"HIDE_SWITCH_MANAGE_ACCOUNT_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableAccountSection);
    SWITCH2(LOC(@"HIDE_FAMILY_CENTER_SECTION"), LOC(@"RESTART_REQUIRED"), kHideFamilyCenterSection);
    SWITCH2(LOC(@"HIDE_TIME_MANAGEMENT_SECTION"), LOC(@"RESTART_REQUIRED"), kHideTimeManagementSection);
    SWITCH2(LOC(@"HIDE_NOTIFICATIONS_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableNotificationsSection);
    SWITCH2(LOC(@"HIDE_GET_YOUTUBE_PREMIUM_SECTION"), LOC(@"RESTART_REQUIRED"), kHidePremiumPromos);
    SWITCH2(LOC(@"HIDE_PURCHASES_MEMBERSHIPS_SECTION"), LOC(@"RESTART_REQUIRED"), kHidePurchasesAndMembershipsSection);
    SWITCH2(LOC(@"HIDE_LANGUAGES_SECTION"), LOC(@"RESTART_REQUIRED"), kHideLanguagesSection);
    SWITCH2(LOC(@"HIDE_MANAGE_ALL_HISTORY_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableManageAllHistorySection);
    SWITCH2(LOC(@"HIDE_BADGES_SECTION"), LOC(@"RESTART_REQUIRED"), kHideBadgesSection);
    SWITCH2(LOC(@"HIDE_YOUR_DATA_IN_YOUTUBE_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableYourDataInYouTubeSection);
    SWITCH2(LOC(@"HIDE_LIKENESS_DETECTION_SECTION"), LOC(@"RESTART_REQUIRED"), kHideLikenessDetectionSection);
    SWITCH2(LOC(@"HIDE_PRIVACY_SECTION"), LOC(@"RESTART_REQUIRED"), kDisablePrivacySection);
    SWITCH2(LOC(@"HIDE_CONNECTED_APPS_SECTION"), LOC(@"RESTART_REQUIRED"), kHideConnectedAppsSection);

    group = [page addGroup:LOC(@"VIDEO_AND_AUDIO_PREFERENCES")];
    SWITCH2(LOC(@"HIDE_VIDEO_QUALITY_PREFERENCES_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableVideoQualityPreferencesSection);
    SWITCH2(LOC(@"HIDE_PLAYBACK_SECTION"), LOC(@"RESTART_REQUIRED"), kHidePlaybackSection);
    SWITCH2(LOC(@"HIDE_UPLOADS_SECTION"), LOC(@"RESTART_REQUIRED"), kHideUploadsSection);
    SWITCH2(LOC(@"HIDE_LIVE_CHAT_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableLiveChatSection);
    SWITCH2(LOC(@"HIDE_WATCH_ON_TV_SECTION"), LOC(@"RESTART_REQUIRED"), kHideWatchOnTVSection);

    group = [page addGroup:LOC(@"HELP_AND_POLICIES")];
    SWITCH2(LOC(@"HIDE_HELP_SECTION"), LOC(@"RESTART_REQUIRED"), kHideHelpSection);
    SWITCH2(LOC(@"HIDE_SEND_FEEDBACK_SECTION"), LOC(@"RESTART_REQUIRED"), kHideSendFeedbackSection);
    SWITCH2(LOC(@"HIDE_TERMS_OF_SERVICE_SECTION"), LOC(@"RESTART_REQUIRED"), kHideTermsOfServiceSection);
    SWITCH2(LOC(@"HIDE_ABOUT_SECTION"), LOC(@"RESTART_REQUIRED"), kHideAboutSection);



    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_ADVANCED") subtitle:nil icon:YT_SETTINGS];
    [pages addObject:page];

    group = [page addGroup:LOC(@"SETTINGS_SETTINGS")];
    [group addItem:copySettings];
    [group addItem:pasteSettings];
    [group addItem:clearCache];

    group = [page addGroup:LOC(@"SETTINGS_TROUBLESHOOTING")];
    SWITCH2(LOC(@"FIX_PLAYBACK_ISSUES"), LOC(@"FIX_PLAYBACK_ISSUES_DESC"), kFixPlaybackIssues);
    SWITCH2(LOC(@"ENABLE_DYNAMIC_ISLAND_FIX"), LOC(@"ENABLE_DYNAMIC_ISLAND_FIX_DESC"), kEnableDynamicIslandFix);
    SWITCH2(LOC(@"ADBLOCK_WORKAROUND_LITE"), LOC(@"ADBLOCK_WORKAROUND_LITE_DESC"), kAdBlockWorkaroundLite);
    SWITCH2(LOC(@"ADBLOCK_WORKAROUND"), LOC(@"ADBLOCK_WORKAROUND_DESC"), kAdBlockWorkaround);
    SWITCH2(LOC(@"ENABLE_APP_VERSION_SPOOFER"), LOC(@"ENABLE_APP_VERSION_SPOOFER_DESC"), kEnableVersionSpoofer);
    [group addItem:versionSpoofer];
    if (%c(FLEXManager)) {
        SWITCH(LOC(@"ENABLE_FLEX"), LOC(@"ENABLE_FLEX_DESC"), kFlex);
    }

    group = [page addGroup:LOC(@"SETTINGS_MOVE_TO_YOUMOD")];
    [group addLink:youModGitHub];
    [group addItem:migrateToYouMod];
    [group addItem:migrateAndReset];

    group = [page addGroup:LOC(@"SETTINGS_APP")];
    [group addItem:exitYT];

    page = [UYESettingsPage pageWithTitle:LOC(@"SETTINGS_HELP") subtitle:nil icon:(YTIcon)1101];
    [pages addObject:page];

    group = [page addGroup:LOC(@"APP_NAME")];
    [group addItem:version];
    [group addItem:bug];
    [group addItem:debugLogs];
    [group addItem:developers];

    NSMutableArray *sectionItems = [UYESettingsPage menuForPages:pages controller:settingsViewController];
    if ([settingsViewController respondsToSelector:@selector(setSectionItems:forCategory:title:icon:titleDescription:headerHidden:)]) {
        YTIIcon *icon = [%c(UYESettingsIcon) new];
        icon.iconType = YT_SETTINGS;
        [settingsViewController setSectionItems:sectionItems forCategory:uYouEnhancedSection title:LOC(@"APP_NAME") icon:icon titleDescription:LOC(@"UYOUENHANCED_SECTION_DESC") headerHidden:YES];
    } else
        [settingsViewController setSectionItems:sectionItems forCategory:uYouEnhancedSection title:LOC(@"APP_NAME") titleDescription:LOC(@"UYOUENHANCED_SECTION_DESC") headerHidden:YES];
}

- (void)updateSectionForCategory:(NSUInteger)category withEntry:(id)entry {
    if (category == uYouEnhancedSection) {
        [self updateTweakSectionWithEntry:entry];
        return;
    }
    %orig;
}
%end

