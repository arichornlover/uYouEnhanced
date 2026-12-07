#import "UYTFileSize.h"
#import "uYouPlusSettings.h"
#import "RootOptionsController.h"
#import "ColourOptionsController.h"
#import "ColourOptionsController2.h"
#import "SettingsKeys.h"
#import "AppIconOptionsController.h"
#import "UYTLog.h"

#define VERSION_STRING [[NSString stringWithFormat:@"%@", @(OS_STRINGIFY(TWEAK_VERSION))] stringByReplacingOccurrencesOfString:@"\"" withString:@""]
#define SHOW_RELAUNCH_YT_SNACKBAR [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:LOC(@"RESTART_YOUTUBE")]]

#define SECTION_HEADER(s) [sectionItems addObject:[%c(YTSettingsSectionItem) itemWithTitle:@"\t" titleDescription:[s uppercaseString] accessibilityIdentifier:nil detailTextBlock:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger sectionItemIndex) { return NO; }]]

#define SPOOFER_VERSION(version, index) \
    [YTSettingsSectionItemClass checkmarkItemWithTitle:version titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) { \
        [[NSUserDefaults standardUserDefaults] setInteger:index forKey:@"versionSpoofer"]; \
        [settingsViewController reloadData]; \
        return YES; \
    }]

#define SWITCH(title, description, key, ...) \
    [sectionItems addObject:[%c(YTSettingsSectionItem) \
        switchItemWithTitle:title \
        titleDescription:description \
        accessibilityIdentifier:nil \
        switchOn:IS_ENABLED(key) \
        switchBlock:^BOOL (YTSettingsCell *cell, BOOL enabled) { \
            [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:key]; \
            __VA_ARGS__; \
            return YES; \
        } \
        settingItemId:0 \
    ]]

#define SWITCH2(title, description, key) \
    SWITCH(title, description, key, SHOW_RELAUNCH_YT_SNACKBAR)

#define SWITCH3(title, description, key, code) \
    [sectionItems addObject:[%c(YTSettingsSectionItem) \
        switchItemWithTitle:title \
        titleDescription:description \
        accessibilityIdentifier:nil \
        switchOn:IS_ENABLED(key) \
        switchBlock:^BOOL (YTSettingsCell *cell, BOOL enable) { \
            code \
        } \
        settingItemId:0]]

static NSString *GetCacheSize() {
    NSString *cachePath = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    NSArray *filesArray = [[NSFileManager defaultManager] subpathsOfDirectoryAtPath:cachePath error:nil];

    unsigned long long int folderSize = 0;
    for (NSString *fileName in filesArray) {
        NSString *filePath = [cachePath stringByAppendingPathComponent:fileName];
        NSDictionary *fileAttributes = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:nil];
        folderSize += UYTSizeOfAttrs(fileAttributes);
    }

    NSByteCountFormatter *formatter = [[NSByteCountFormatter alloc] init];
    formatter.countStyle = NSByteCountFormatterCountStyleFile;

    return [formatter stringFromByteCount:folderSize];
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

static const NSInteger uYouPlusSection = 500;

@interface YTSettingsSectionItemManager (uYouPlus)
- (void)updateTweakSectionWithEntry:(id)entry;
@end

extern NSBundle *uYouPlusBundle();

%hook YTSettingsViewController
- (void)loadWithModel:(id)model fromView:(UIView *)view {
    %orig;
    if ([[self valueForKey:@"_detailsCategoryID"] integerValue] == uYouPlusSection)
        MSHookIvar<BOOL>(self, "_shouldShowSearchBar") = YES;
}
- (void)setSectionControllers {
    %orig;
    if (MSHookIvar<BOOL>(self, "_shouldShowSearchBar")) {
        YTSettingsSectionController *settingsSectionController = [self settingsSectionControllers][[self valueForKey:@"_detailsCategoryID"]];
        YTSearchableSettingsViewController *searchableVC = [self valueForKey:@"_searchableSettingsViewController"];
        if (settingsSectionController)
            [searchableVC storeCollectionViewSections:@[settingsSectionController]];
    }
}
%end

%hook YTAppSettingsPresentationData
+ (NSArray *)settingsCategoryOrder {
    NSArray *order = %orig;
    NSMutableArray *mutableOrder = [order mutableCopy];
    NSUInteger insertIndex = [order indexOfObject:@(1)];
    if (insertIndex != NSNotFound)
        [mutableOrder insertObject:@(uYouPlusSection) atIndex:insertIndex + 1];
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
    NSMutableArray *sectionItems = [NSMutableArray array];
    NSBundle *tweakBundle = uYouPlusBundle();
    Class YTSettingsSectionItemClass = %c(YTSettingsSectionItem);
    YTSettingsViewController *settingsViewController = [self valueForKey:@"_settingsViewControllerDelegate"];

    # pragma mark - About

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
    [sectionItems addObject:version];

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
    [sectionItems addObject:bug];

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
    [sectionItems addObject:developers];

# pragma mark - Copy/Export and Paste/Import Settings
    YTSettingsSectionItem *copySettings = [%c(YTSettingsSectionItem)
        itemWithTitle:IS_ENABLED(kReplaceCopyandPasteButtons) ? LOC(@"EXPORT_SETTINGS") : LOC(@"COPY_SETTINGS")
        titleDescription:IS_ENABLED(kReplaceCopyandPasteButtons) ? LOC(@"EXPORT_SETTINGS_DESC") : LOC(@"COPY_SETTINGS_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            if (IS_ENABLED(kReplaceCopyandPasteButtons)) {
                NSURL *tempFileURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"uYouEnhancedSettings.txt"]];
                NSMutableString *settingsString = [NSMutableString string];
                for (NSString *key in UYTAllSettingKeys()) {
                    id value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
                    if (value) {
                        [settingsString appendFormat:@"%@: %@\n", UYTExportedKey(key), value];
                    }
                }
                [settingsString writeToURL:tempFileURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
                UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithURL:tempFileURL inMode:UIDocumentPickerModeExportToService];
                documentPicker.allowsMultipleSelection = NO;
                [settingsViewController presentViewController:documentPicker animated:YES completion:nil];
            } else {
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
            }
            UIAlertController *exportAlert = [UIAlertController alertControllerWithTitle:@"Export Settings" message:@"Note: This feature cannot save iSponsorBlock and most YouTube settings.\n\nWould you like to also export your uYouEnhanced Settings?" preferredStyle:UIAlertControllerStyleAlert];
            [exportAlert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [exportAlert addAction:[UIAlertAction actionWithTitle:@"Export" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                [%c(YTLUserDefaults) exportYtlSettings];
            }]];
            [settingsViewController presentViewController:exportAlert animated:YES completion:nil];
            return YES;
        }
    ];
    [sectionItems addObject:copySettings];

    YTSettingsSectionItem *pasteSettings = [%c(YTSettingsSectionItem)
        itemWithTitle:IS_ENABLED(kReplaceCopyandPasteButtons) ? LOC(@"IMPORT_SETTINGS") : LOC(@"PASTE_SETTINGS")
        titleDescription:IS_ENABLED(kReplaceCopyandPasteButtons) ? LOC(@"IMPORT_SETTINGS_DESC") : LOC(@"PASTE_SETTINGS_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            if (IS_ENABLED(@"replaceCopyandPasteButtons_enabled")) {
                UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.text"] inMode:UIDocumentPickerModeImport];
                documentPicker.allowsMultipleSelection = NO;
                documentPicker.delegate = self;
                [settingsViewController presentViewController:documentPicker animated:YES completion:nil];
                return YES;
            } else {
                UIAlertController *confirmPasteAlert = [UIAlertController alertControllerWithTitle:LOC(@"MSG_CONFIRM_PASTE_SETTINGS") message:nil preferredStyle:UIAlertControllerStyleAlert];
                [confirmPasteAlert addAction:[UIAlertAction actionWithTitle:LOC(@"MSG_CANCEL") style:UIAlertActionStyleCancel handler:nil]];
                [confirmPasteAlert addAction:[UIAlertAction actionWithTitle:LOC(@"MSG_CONFIRM") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                    NSString *settingsString = [[UIPasteboard generalPasteboard] string];
                    NSUInteger applied = UYTApplySettingsString(settingsString);
                    if (applied > 0) {
                        [settingsViewController reloadData];
                        [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:@"Settings applied"]];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                    }
                }]];
                [settingsViewController presentViewController:confirmPasteAlert animated:YES completion:nil];
            }
            UIAlertController *reminderAlert = [UIAlertController alertControllerWithTitle:@"Reminder"
                                                                                message:@"Remember to import your uYouEnhanced settings as well."
                                                                            preferredStyle:UIAlertControllerStyleAlert];
            [reminderAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [settingsViewController presentViewController:reminderAlert animated:YES completion:nil];
            return YES;
        }
    ];
    [sectionItems addObject:pasteSettings];

    SWITCH(LOC(@"REPLACE_COPY_AND_PASTE_BUTTONS"), LOC(@"REPLACE_COPY_AND_PASTE_BUTTONS_DESC"), kReplaceCopyandPasteButtons);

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
            [settingsViewController presentViewController:logPicker animated:YES completion:nil];
            return YES;
        }
    ];
    [sectionItems addObject:debugLogs];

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
    [sectionItems addObject:exitYT];

    SECTION_HEADER(LOC(@"APP_PERSONALIZATION"));
    # pragma mark - uYouEnhanced Essential Menu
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
    [sectionItems addObject:customAppMenu];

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
    [sectionItems addObject:appIcon];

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
    [sectionItems addObject:clearCache];

    # pragma mark - App theme
    SECTION_HEADER(LOC(@"THEME_OPTIONS"));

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
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"OLD_DARK_THEME")
                    titleDescription:LOC(@"OLD_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:kAppTheme];
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"OLED_DARK_THEME")
                    titleDescription:LOC(@"OLED_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:kAppTheme];
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                        return YES;
                    }
                ],
                [YTSettingsSectionItemClass
                    checkmarkItemWithTitle:LOC(@"CUSTOM_DARK_THEME")
                    titleDescription:LOC(@"CUSTOM_DARK_THEME_DESC")
                    selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:3 forKey:kAppTheme];
                        [settingsViewController reloadData];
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
    [sectionItems addObject:themeGroup];

    # pragma mark - Video player options
    SECTION_HEADER(LOC(@"VIDEO_PLAYER_OPTIONS"));

    SWITCH2(LOC(@"ENABLE_PORTRAIT_FULLSCREEN"), LOC(@"ENABLE_PORTRAIT_FULLSCREEN_DESC"), kPortraitFullscreen);
    SWITCH2(LOC(@"FULLSCREEN_TO_THE_RIGHT"), LOC(@"FULLSCREEN_TO_THE_RIGHT_DESC"), kFullscreenToTheRight);
    SWITCH2(LOC(@"SLIDE_TO_SEEK"), LOC(@"SLIDE_TO_SEEK_DESC"), kSlideToSeek);
    SWITCH2(LOC(@"ENABLE_TAP_TO_SEEK"), LOC(@"ENABLE_TAP_TO_SEEK_DESC"), kYTTapToSeek);
    SWITCH(LOC(@"DISABLE_DOUBLE_TAP_TO_SEEK"), LOC(@"DISABLE_DOUBLE_TAP_TO_SEEK_DESC"), kDoubleTapToSeek);
    SWITCH(LOC(@"SNAP_TO_CHAPTER"), LOC(@"SNAP_TO_CHAPTER_DESC"), kSnapToChapter);
    SWITCH(LOC(@"FORCE_ORIGINAL_AUDIO_TRACK"), LOC(@"FORCE_ORIGINAL_AUDIO_TRACK_DESC"), kForceOriginalAudioTrack);
    SWITCH2(LOC(@"PINCH_TO_ZOOM"), LOC(@"PINCH_TO_ZOOM_DESC"), kPinchToZoom);
    SWITCH2(LOC(@"YT_MINIPLAYER"), LOC(@"YT_MINIPLAYER_DESC"), kYTMiniPlayer);
    SWITCH2(LOC(@"STOCK_VOLUME_HUD"), LOC(@"STOCK_VOLUME_HUD_DESC"), kStockVolumeHUD);
    SWITCH(LOC(@"REPLACE_YT_DOWNLOAD_WITH_UYOU"), LOC(@"REPLACE_YT_DOWNLOAD_WITH_UYOU_DESC"), kReplaceYTDownloadWithuYou);
    SWITCH2(LOC(@"DISABLE_PULL_TO_FULLSCREEN_GESTURE"), LOC(@"DISABLE_PULL_TO_FULLSCREEN_GESTURE_DESC"), kDisablePullToFull);
    SWITCH(LOC(@"DISABLE_DOUBLE_TAP_TO_SKIP_CHAPTER"), LOC(@"DISABLE_DOUBLE_TAP_TO_SKIP_CHAPTER_DESC"), kDisableChapterSkip);
    SWITCH(LOC(@"ALWAYS_USE_REMAINING_TIME"), LOC(@"ALWAYS_USE_REMAINING_TIME_DESC"), kAlwaysShowRemainingTime);
    SWITCH(LOC(@"DISABLE_TOGGLE_TIME_REMAINING"), LOC(@"DISABLE_TOGGLE_TIME_REMAINING_DESC"), kDisableRemainingTime);

    # pragma mark - Video controls overlay options
    SECTION_HEADER(LOC(@"VIDEO_CONTROLS_OVERLAY_OPTIONS"));

    SWITCH(LOC(@"ENABLE_SHARE_BUTTON"), LOC(@"ENABLE_SHARE_BUTTON_DESC"), kEnableShareButton);
    SWITCH(LOC(@"ENABLE_SAVE_TO_PLAYLIST_BUTTON"), LOC(@"ENABLE_SAVE_TO_PLAYLIST_BUTTON_DESC"), kEnableSaveToButton);
    SWITCH(LOC(@"HIDE_YTMUSIC_BUTTON"), LOC(@"HIDE_YTMUSIC_BUTTON_DESC"), kHideYTMusicButton);
    SWITCH(LOC(@"HIDE_AUTOPLAY_SWITCH"), LOC(@"HIDE_AUTOPLAY_SWITCH_DESC"), kHideAutoplaySwitch);
    SWITCH(LOC(@"HIDE_SUBTITLES_BUTTON"), LOC(@"HIDE_SUBTITLES_BUTTON_DESC"), kHideCC);
    SWITCH(LOC(@"HIDE_VIDEO_TITLE_IN_FULLSCREEN"), LOC(@"HIDE_VIDEO_TITLE_IN_FULLSCREEN_DESC"), kHideVideoTitle);
    SWITCH(LOC(@"HIDE_COLLAPSE_BUTTON"), LOC(@"HIDE_COLLAPSE_BUTTON_DESC"), kDisableCollapseButton);
    SWITCH(LOC(@"HIDE_FULLSCREEN_BUTTON"), LOC(@"HIDE_FULLSCREEN_BUTTON_DESC"), kDisableFullscreenButton);
    SWITCH(LOC(@"HIDE_HUD_MESSAGES"), LOC(@"HIDE_HUD_MESSAGES_DESC"), kHideHUD);
    SWITCH(LOC(@"HIDE_PAID_PROMOTION_CARDS"), LOC(@"HIDE_PAID_PROMOTION_CARDS_DESC"), kHidePaidPromotionCard);
    SWITCH2(LOC(@"HIDE_CHANNEL_WATERMARK"), LOC(@"HIDE_CHANNEL_WATERMARK_DESC"), kHideChannelWatermark);
    SWITCH2(LOC(@"HIDE_SHADOW_OVERLAY_BUTTONS"), LOC(@"HIDE_SHADOW_OVERLAY_BUTTONS_DESC"), kHideVideoPlayerShadowOverlayButtons);
    SWITCH2(LOC(@"HIDE_PREVIOUS_AND_NEXT_BUTTON"), LOC(@"HIDE_PREVIOUS_AND_NEXT_BUTTON_DESC"), kHidePreviousAndNextButton);
    SWITCH2(LOC(@"RED_PROGRESS_BAR"), LOC(@"RED_PROGRESS_BAR_DESC"), kRedProgressBar);
    SWITCH(LOC(@"HIDE_HOVER_CARD"), LOC(@"HIDE_HOVER_CARD_DESC"), kHideHoverCards);
    SWITCH2(LOC(@"HIDE_RIGHT_PANEL"), LOC(@"HIDE_RIGHT_PANEL_DESC"), kHideRightPanel);
    SWITCH2(LOC(@"HIDE_FULLSCREEN_ACTION_BUTTONS"), LOC(@"HIDE_FULLSCREEN_ACTION_BUTTONS_DESC"), kHideFullscreenActions);
    SWITCH2(LOC(@"HIDE_SUGGESTED_VIDEO"), LOC(@"HIDE_SUGGESTED_VIDEO_DESC"), kHideSuggestedVideo);
    SWITCH2(LOC(@"HIDE_HEATWAVES_BAR"), LOC(@"HIDE_HEATWAVES_BAR_DESC"), kHideHeatwaves);
    SWITCH2(LOC(@"HIDE_DARK_OVERLAY_BACKGROUND"), LOC(@"HIDE_DARK_OVERLAY_BACKGROUND_DESC"), kHideOverlayDarkBackground);
    SWITCH2(LOC(@"HIDE_AMBIENT_MODE_IN_FULLSCREEN"), LOC(@"HIDE_AMBIENT_MODE_IN_FULLSCREEN_DESC"), kDisableAmbientMode);
    SWITCH2(LOC(@"HIDE_SUGGESTED_VIDEOS_IN_FULLSCREEN"), LOC(@"HIDE_SUGGESTED_VIDEOS_IN_FULLSCREEN_DESC"), kHideVideosInFullscreen);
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
                    [settingsViewController presentViewController:alert animated:YES completion:nil];
                }
                [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kHideRelatedWatchNexts];
                [settingsViewController reloadData];
                SHOW_RELAUNCH_YT_SNACKBAR;
                return YES;
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kHideRelatedWatchNexts];
            [settingsViewController reloadData];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );

   # pragma mark - Shorts controls overlay options
    SECTION_HEADER(LOC(@"SHORTS_CONTROLS_OVERLAY_OPTIONS"));

    SWITCH(LOC(@"HIDE_SUPER_THANKS"), LOC(@"HIDE_SUPER_THANKS_DESC"), kHideBuySuperThanks);
    SWITCH(LOC(@"HIDE_SUBCRIPTIONS"), LOC(@"HIDE_SUBCRIPTIONS_DESC"), kHideSubscriptions);
    SWITCH(LOC(@"DISABLE_RESUME_TO_SHORTS"), LOC(@"DISABLE_RESUME_TO_SHORTS_DESC"), kDisableResumeToShorts);
    SWITCH2(LOC(@"SHORTS_QUALITY_PICKER"), LOC(@"SHORTS_QUALITY_PICKER_DESC"), kShortsQualityPicker);
    SWITCH2(LOC(@"SHORTS_PROGRESS_BAR"), LOC(@"SHORTS_PROGRESS_BAR_DESC"), kShortsProgressBar);
    SWITCH(LOC(@"HIDE_SHORTS_CLIP_BUTTON"), LOC(@"HIDE_SHORTS_CLIP_BUTTON_DESC"), kHideShortsClipButton);
    SWITCH(LOC(@"HIDE_SHORTS_DOWNLOAD_BUTTON"), LOC(@"HIDE_SHORTS_DOWNLOAD_BUTTON_DESC"), kHideShortsDownloadButton);
    SWITCH(LOC(@"HIDE_SHORTS_REMIX_BUTTON"), LOC(@"HIDE_SHORTS_REMIX_BUTTON_DESC"), kHideShortsRemixButton);
    SWITCH(LOC(@"HIDE_SHORTS_STATS_BUTTON"), LOC(@"HIDE_SHORTS_STATS_BUTTON_DESC"), kHideShortsStatsButton);

    # pragma mark - Video player button options
    SECTION_HEADER(LOC(@"VIDEO_PLAYER_BUTTON_OPTIONS"));

    SWITCH(LOC(@"HIDE_CONNECT_BUTTON"), LOC(@"HIDE_CONNECT_BUTTON_DESC"), kHideConnectButton);
    SWITCH(LOC(@"HIDE_SHARE_BUTTON"), LOC(@"HIDE_SHARE_BUTTON_DESC"), kHideShareButton);
    SWITCH(LOC(@"HIDE_REMIX_BUTTON"), LOC(@"HIDE_REMIX_BUTTON_DESC"), kHideRemixButton);
    SWITCH(LOC(@"HIDE_THANKS_BUTTON"), LOC(@"HIDE_THANKS_BUTTON_DESC"), kHideThanksButton);
    SWITCH(LOC(@"HIDE_DOWNLOAD_BUTTON"), LOC(@"HIDE_DOWNLOAD_BUTTON_DESC"), kHideDownloadButton);
    SWITCH(LOC(@"HIDE_CLIP_BUTTON"), LOC(@"HIDE_CLIP_BUTTON_DESC"), kHideClipButton);
    SWITCH(LOC(@"HIDE_SAVE_BUTTON"), LOC(@"HIDE_SAVE_BUTTON_DESC"), kHideSaveToPlaylistButton);
    SWITCH(LOC(@"HIDE_REPORT_BUTTON"), LOC(@"HIDE_REPORT_BUTTON_DESC"), kHideReportButton);
    SWITCH(LOC(@"HIDE_COMMENT_PREVIEWS_UNDER_PLAYER"), LOC(@"HIDE_COMMENT_PREVIEWS_UNDER_PLAYER_DESC"), kHidePreviewCommentSection);
    SWITCH(LOC(@"HIDE_COMMENT_SECTION_BUTTON"), LOC(@"HIDE_COMMENT_SECTION_BUTTON_DESC"), kHideCommentSection);

# pragma mark - App settings overlay options
    SECTION_HEADER(LOC(@"APP_SETTINGS_OVERLAY_OPTIONS"));

    SWITCH2(LOC(@"HIDE_ACCOUNT_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableAccountSection);
    SWITCH2(LOC(@"HIDE_AUTOPLAY_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableAutoplaySection);
    SWITCH2(LOC(@"HIDE_TRY_NEW_FEATURES_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableTryNewFeaturesSection);
    SWITCH2(LOC(@"HIDE_VIDEO_QUALITY_PREFERENCES_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableVideoQualityPreferencesSection);
    SWITCH2(LOC(@"HIDE_NOTIFICATIONS_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableNotificationsSection);
    SWITCH2(LOC(@"HIDE_MANAGE_ALL_HISTORY_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableManageAllHistorySection);
    SWITCH2(LOC(@"HIDE_YOUR_DATA_IN_YOUTUBE_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableYourDataInYouTubeSection);
    SWITCH2(LOC(@"HIDE_PRIVACY_SECTION"), LOC(@"RESTART_REQUIRED"), kDisablePrivacySection);
    SWITCH2(LOC(@"HIDE_LIVE_CHAT_SECTION"), LOC(@"RESTART_REQUIRED"), kDisableLiveChatSection);
    SWITCH2(LOC(@"HIDE_GET_YOUTUBE_PREMIUM_SECTION"), LOC(@"RESTART_REQUIRED"), kHidePremiumPromos);

    # pragma mark - UI interface options
    SECTION_HEADER(LOC(@"UI_INTERFACE_OPTIONS"));

    SWITCH2(LOC(@"HIDE_HOME_TAB"), LOC(@"RESTART_REQUIRED"), kHideHomeTab);
    SWITCH3(
        LOC(@"LOW_CONTRAST_MODE"),
        LOC(@"LOW_CONTRAST_MODE_DESC"),
        kLowContrastMode,
        ({
            if (enable) {
                if (@available(iOS 16.0, *)) {
                } else {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Outdated iOS Version" message:@"LowContrastMode is designed for iOS 16 or higher. You are running an older iOS version. Enable anyway?" preferredStyle:UIAlertControllerStyleAlert];
                    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"Enable" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                        [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kLowContrastMode];
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                    }];
                    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil];
                    [alert addAction:okAction];
                    [alert addAction:cancelAction];
                    [settingsViewController presentViewController:alert animated:YES completion:nil];
                    return NO;
                }
                Class YTVersionUtilsClass = %c(YTVersionUtils);
                NSString *appVersion = [YTVersionUtilsClass performSelector:@selector(appVersion)];
                NSComparisonResult result1 = [appVersion compare:@"19.01.1" options:NSNumericSearch];
                NSComparisonResult result2 = [appVersion compare:@"20.33.2" options:NSNumericSearch];
                if (result1 == NSOrderedAscending) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Discontinued YouTube Version" message:[NSString stringWithFormat:@"You are using v%@, a discontinued version of YouTube that may not work with LowContrastMode. Supported versions are v19.01.1-v20.33.2. Enable anyway?", appVersion] preferredStyle:UIAlertControllerStyleAlert];
                    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"Enable" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                        [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kLowContrastMode];
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                    }];
                    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil];
                    [alert addAction:okAction];
                    [alert addAction:cancelAction];
                    [settingsViewController presentViewController:alert animated:YES completion:nil];
                    return NO;
                } else if (result2 == NSOrderedDescending) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Incompatible YouTube Version" message:[NSString stringWithFormat:@"LowContrastMode is only available for app versions v19.01.1-v20.33.2. You are using v%@. Enable anyway?", appVersion] preferredStyle:UIAlertControllerStyleAlert];
                    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"Enable" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                        [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kLowContrastMode];
                        [settingsViewController reloadData];
                        SHOW_RELAUNCH_YT_SNACKBAR;
                    }];
                    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil];
                    [alert addAction:okAction];
                    [alert addAction:cancelAction];
                    [settingsViewController presentViewController:alert animated:YES completion:nil];
                    return NO;
                } else if (UIScreen.mainScreen.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Light Mode Detected" message:@"LowContrastMode is only designed for Dark Mode in mind. Please enable Dark Mode to be able to use LowContrastMode." preferredStyle:UIAlertControllerStyleAlert];
                    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil];
                    [alert addAction:okAction];
                    [settingsViewController presentViewController:alert animated:YES completion:nil];
                    return NO;
                }
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kLowContrastMode];
            [settingsViewController reloadData];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );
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
            if (contrastMode() == 0) {
                Class YTVersionUtilsClass = %c(YTVersionUtils);
                NSString *appVersion = [YTVersionUtilsClass performSelector:@selector(appVersion)];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Incompatible YouTube Version" message:[NSString stringWithFormat:@"LowContrastMode is only available for app versions v19.01.1-v20.33.2. You are using v%@. Enable anyway?", appVersion] preferredStyle:UIAlertControllerStyleAlert];
                UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil];
                [alert addAction:okAction];
                [settingsViewController presentViewController:alert animated:YES completion:nil];
                return NO;
            } else {
                NSArray <YTSettingsSectionItem *> *rows = @[
                    [YTSettingsSectionItemClass checkmarkItemWithTitle:LOC(@"DEFAULT") titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"lcm"];
                        [settingsViewController reloadData];
                        return YES;
                    }],
                    [YTSettingsSectionItemClass checkmarkItemWithTitle:LOC(@"CUSTOM_COLOR") titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                        [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"lcm"];
                        [settingsViewController reloadData];
                        return YES;
                    }]
                ];
                YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"LOW_CONTRAST_MODE_SELECTOR") pickerSectionTitle:nil rows:rows selectedItemIndex:contrastMode() parentResponder:[self parentResponder]];
                [settingsViewController pushViewController:picker];
                return YES;
            }
        }
    ];
    [sectionItems addObject:lowContrastModeButton];
    SWITCH2(LOC(@"CLASSIC_VIDEO_PLAYER"), LOC(@"CLASSIC_VIDEO_PLAYER_DESC"), kClassicVideoPlayer);
    SWITCH2(LOC(@"ENABLE_APP_VERSION_SPOOFER"), LOC(@"ENABLE_APP_VERSION_SPOOFER_DESC"), kEnableVersionSpoofer);
    YTSettingsSectionItem *versionSpoofer = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"VERSION_SPOOFER_SELECTOR")
        accessibilityIdentifier:nil
        detailTextBlock:^NSString *() {
            switch (appVersionSpoofer()) {
                case 0: return @"v21.47.6";
                case 1: return @"v21.46.3";
                case 2: return @"v21.45.4";
                case 3: return @"v21.44.4";
                case 4: return @"v21.43.5";
                case 5: return @"v21.42.4";
                case 6: return @"v21.41.5";
                case 7: return @"v21.40.5";
                case 8: return @"v21.39.4";
                case 9: return @"v21.38.2";
                case 10: return @"v21.37.5";
                case 11: return @"v21.37.4";
                case 12: return @"v21.36.6";
                case 13: return @"v21.35.3";
                case 14: return @"v21.34.3";
                case 15: return @"v21.33.6";
                case 16: return @"v21.33.5";
                case 17: return @"v21.32.4";
                case 18: return @"v21.31.3";
                case 19: return @"v21.30.5";
                case 20: return @"v21.29.3";
                case 21: return @"v21.28.3";
                case 22: return @"v21.26.4";
                case 23: return @"v21.25.5";
                case 24: return @"v21.24.3";
                case 25: return @"v21.22.4";
                case 26: return @"v21.21.3";
                case 27: return @"v21.20.4";
                case 28: return @"v21.19.2";
                case 29: return @"v21.18.4";
                case 30: return @"v21.17.3";
                case 31: return @"v21.16.2";
                case 32: return @"v21.15.5";
                case 33: return @"v21.15.4";
                case 34: return @"v21.14.4";
                case 35: return @"v21.13.6";
                case 36: return @"v21.12.4";
                case 37: return @"v21.11.4";
                case 38: return @"v21.10.2";
                case 39: return @"v21.09.3";
                case 40: return @"v21.09.2";
                case 41: return @"v21.08.3";
                case 42: return @"v21.07.4";
                case 43: return @"v21.06.2";
                case 44: return @"v21.05.3";
                case 45: return @"v21.04.2";
                case 46: return @"v21.03.2";
                case 47: return @"v21.02.3";
                case 48: return @"v20.50.10";
                case 49: return @"v20.50.9";
                case 50: return @"v20.50.6";
                case 51: return @"v20.49.5";
                case 52: return @"v20.47.3";
                case 53: return @"v20.46.3";
                case 54: return @"v20.46.2";
                case 55: return @"v20.45.3";
                case 56: return @"v20.44.2";
                case 57: return @"v20.43.3";
                case 58: return @"v20.42.3";
                case 59: return @"v20.41.5";
                case 60: return @"v20.41.4";
                case 61: return @"v20.40.4";
                case 62: return @"v20.39.6";
                case 63: return @"v20.39.5";
                case 64: return @"v20.39.4";
                case 65: return @"v20.38.4";
                case 66: return @"v20.38.3";
                case 67: return @"v20.37.5";
                case 68: return @"v20.37.3";
                case 69: return @"v20.36.3";
                case 70: return @"v20.35.2";
                case 71: return @"v20.34.2";
                case 72: return @"v20.33.2";
                case 73: return @"v20.32.5";
                case 74: return @"v20.32.4";
                case 75: return @"v20.31.6";
                case 76: return @"v20.31.5";
                case 77: return @"v20.30.5";
                case 78: return @"v20.29.3";
                case 79: return @"v20.28.2";
                case 80: return @"v20.26.7";
                case 81: return @"v20.25.4";
                case 82: return @"v20.24.5";
                case 83: return @"v20.24.4";
                case 84: return @"v20.23.3 (Deprecated)";
                case 85: return @"v20.22.1 (Deprecated)";
                case 86: return @"v20.21.6 (Deprecated)";
                case 87: return @"v20.20.7 (Deprecated)";
                case 88: return @"v20.20.5 (Deprecated)";
                case 89: return @"v20.19.3 (Deprecated)";
                case 90: return @"v20.19.2 (Deprecated)";
                case 91: return @"v20.18.5 (Deprecated)";
                case 92: return @"v20.18.4 (Deprecated)";
                case 93: return @"v20.16.7 (Deprecated)";
                case 94: return @"v20.15.1 (Deprecated)";
                case 95: return @"v20.14.2 (Deprecated)";
                case 96: return @"v20.13.5 (Deprecated)";
                case 97: return @"v20.12.4 (Deprecated)";
                case 98: return @"v20.11.6 (Deprecated)";
                case 99: return @"v20.10.4 (Deprecated)";
                case 100: return @"v20.10.3 (Deprecated)";
                case 101: return @"v20.09.3 (Deprecated)";
                case 102: return @"v20.08.3 (Deprecated)";
                case 103: return @"v20.07.6 (Deprecated)";
                case 104: return @"v20.06.03 (Deprecated)";
                case 105: return @"v20.05.4 (Deprecated)";
                case 106: return @"v20.03.1 (Deprecated)";
                case 107: return @"v20.03.02 (Deprecated)";
                case 108: return @"v20.02.3 (Deprecated)";
                default: return @"v21.47.6";
            }
        }
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            NSArray <YTSettingsSectionItem *> *rows = @[
                SPOOFER_VERSION(@"v21.47.6", 0),
                SPOOFER_VERSION(@"v21.46.3", 1),
                SPOOFER_VERSION(@"v21.45.4", 2),
                SPOOFER_VERSION(@"v21.44.4", 3),
                SPOOFER_VERSION(@"v21.43.5", 4),
                SPOOFER_VERSION(@"v21.42.4", 5),
                SPOOFER_VERSION(@"v21.41.5", 6),
                SPOOFER_VERSION(@"v21.40.5", 7),
                SPOOFER_VERSION(@"v21.39.4", 8),
                SPOOFER_VERSION(@"v21.38.2", 9),
                SPOOFER_VERSION(@"v21.37.5", 10),
                SPOOFER_VERSION(@"v21.37.4", 11),
                SPOOFER_VERSION(@"v21.36.6", 12),
                SPOOFER_VERSION(@"v21.35.3", 13),
                SPOOFER_VERSION(@"v21.34.3", 14),
                SPOOFER_VERSION(@"v21.33.6", 15),
                SPOOFER_VERSION(@"v21.33.5", 16),
                SPOOFER_VERSION(@"v21.32.4", 17),
                SPOOFER_VERSION(@"v21.31.3", 18),
                SPOOFER_VERSION(@"v21.30.5", 19),
                SPOOFER_VERSION(@"v21.29.3", 20),
                SPOOFER_VERSION(@"v21.28.3", 21),
                SPOOFER_VERSION(@"v21.26.4", 22),
                SPOOFER_VERSION(@"v21.25.5", 23),
                SPOOFER_VERSION(@"v21.24.3", 24),
                SPOOFER_VERSION(@"v21.22.4", 25),
                SPOOFER_VERSION(@"v21.21.3", 26),
                SPOOFER_VERSION(@"v21.20.4", 27),
                SPOOFER_VERSION(@"v21.19.2", 28),
                SPOOFER_VERSION(@"v21.18.4", 29),
                SPOOFER_VERSION(@"v21.17.3", 30),
                SPOOFER_VERSION(@"v21.16.2", 31),
                SPOOFER_VERSION(@"v21.15.5", 32),
                SPOOFER_VERSION(@"v21.15.4", 33),
                SPOOFER_VERSION(@"v21.14.4", 34),
                SPOOFER_VERSION(@"v21.13.6", 35),
                SPOOFER_VERSION(@"v21.12.4", 36),
                SPOOFER_VERSION(@"v21.11.4", 37),
                SPOOFER_VERSION(@"v21.10.2", 38),
                SPOOFER_VERSION(@"v21.09.3", 39),
                SPOOFER_VERSION(@"v21.09.2", 40),
                SPOOFER_VERSION(@"v21.08.3", 41),
                SPOOFER_VERSION(@"v21.07.4", 42),
                SPOOFER_VERSION(@"v21.06.2", 43),
                SPOOFER_VERSION(@"v21.05.3", 44),
                SPOOFER_VERSION(@"v21.04.2", 45),
                SPOOFER_VERSION(@"v21.03.2", 46),
                SPOOFER_VERSION(@"v21.02.3", 47),
                SPOOFER_VERSION(@"v20.50.10", 48),
                SPOOFER_VERSION(@"v20.50.9", 49),
                SPOOFER_VERSION(@"v20.50.6", 50),
                SPOOFER_VERSION(@"v20.49.5", 51),
                SPOOFER_VERSION(@"v20.47.3", 52),
                SPOOFER_VERSION(@"v20.46.3", 53),
                SPOOFER_VERSION(@"v20.46.2", 54),
                SPOOFER_VERSION(@"v20.45.3", 55),
                SPOOFER_VERSION(@"v20.44.2", 56),
                SPOOFER_VERSION(@"v20.43.3", 57),
                SPOOFER_VERSION(@"v20.42.3", 58),
                SPOOFER_VERSION(@"v20.41.5", 59),
                SPOOFER_VERSION(@"v20.41.4", 60),
                SPOOFER_VERSION(@"v20.40.4", 61),
                SPOOFER_VERSION(@"v20.39.6", 62),
                SPOOFER_VERSION(@"v20.39.5", 63),
                SPOOFER_VERSION(@"v20.39.4", 64),
                SPOOFER_VERSION(@"v20.38.4", 65),
                SPOOFER_VERSION(@"v20.38.3", 66),
                SPOOFER_VERSION(@"v20.37.5", 67),
                SPOOFER_VERSION(@"v20.37.3", 68),
                SPOOFER_VERSION(@"v20.36.3", 69),
                SPOOFER_VERSION(@"v20.35.2", 70),
                SPOOFER_VERSION(@"v20.34.2", 71),
                SPOOFER_VERSION(@"v20.33.2", 72),
                SPOOFER_VERSION(@"v20.32.5", 73),
                SPOOFER_VERSION(@"v20.32.4", 74),
                SPOOFER_VERSION(@"v20.31.6", 75),
                SPOOFER_VERSION(@"v20.31.5", 76),
                SPOOFER_VERSION(@"v20.30.5", 77),
                SPOOFER_VERSION(@"v20.29.3", 78),
                SPOOFER_VERSION(@"v20.28.2", 79),
                SPOOFER_VERSION(@"v20.26.7", 80),
                SPOOFER_VERSION(@"v20.25.4", 81),
                SPOOFER_VERSION(@"v20.24.5", 82),
                SPOOFER_VERSION(@"v20.24.4", 83),
                SPOOFER_VERSION(@"v20.23.3 (Deprecated)", 84),
                SPOOFER_VERSION(@"v20.22.1 (Deprecated)", 85),
                SPOOFER_VERSION(@"v20.21.6 (Deprecated)", 86),
                SPOOFER_VERSION(@"v20.20.7 (Deprecated)", 87),
                SPOOFER_VERSION(@"v20.20.5 (Deprecated)", 88),
                SPOOFER_VERSION(@"v20.19.3 (Deprecated)", 89),
                SPOOFER_VERSION(@"v20.19.2 (Deprecated)", 90),
                SPOOFER_VERSION(@"v20.18.5 (Deprecated)", 91),
                SPOOFER_VERSION(@"v20.18.4 (Deprecated)", 92),
                SPOOFER_VERSION(@"v20.16.7 (Deprecated)", 93),
                SPOOFER_VERSION(@"v20.15.1 (Deprecated)", 94),
                SPOOFER_VERSION(@"v20.14.2 (Deprecated)", 95),
                SPOOFER_VERSION(@"v20.13.5 (Deprecated)", 96),
                SPOOFER_VERSION(@"v20.12.4 (Deprecated)", 97),
                SPOOFER_VERSION(@"v20.11.6 (Deprecated)", 98),
                SPOOFER_VERSION(@"v20.10.4 (Deprecated)", 99),
                SPOOFER_VERSION(@"v20.10.3 (Deprecated)", 100),
                SPOOFER_VERSION(@"v20.09.3 (Deprecated)", 101),
                SPOOFER_VERSION(@"v20.08.3 (Deprecated)", 102),
                SPOOFER_VERSION(@"v20.07.6 (Deprecated)", 103),
                SPOOFER_VERSION(@"v20.06.03 (Deprecated)", 104),
                SPOOFER_VERSION(@"v20.05.4 (Deprecated)", 105),
                SPOOFER_VERSION(@"v20.03.1 (Deprecated)", 106),
                SPOOFER_VERSION(@"v20.03.02 (Deprecated)", 107),
                SPOOFER_VERSION(@"v20.02.3 (Deprecated)", 108)
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"VERSION_SPOOFER_SELECTOR") pickerSectionTitle:nil rows:rows selectedItemIndex:appVersionSpoofer() parentResponder:[self parentResponder]];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];
    [sectionItems addObject:versionSpoofer];

    # pragma mark - Miscellaneous
    SECTION_HEADER(LOC(@"MISCELLANEOUS"));

    SWITCH2(LOC(@"ENABLE_DYNAMIC_ISLAND_FIX"), LOC(@"ENABLE_DYNAMIC_ISLAND_FIX_DESC"), kEnableDynamicIslandFix);
    SWITCH2(LOC(@"ADBLOCK_WORKAROUND_LITE"), LOC(@"ADBLOCK_WORKAROUND_LITE_DESC"), kAdBlockWorkaroundLite);
    SWITCH2(LOC(@"ADBLOCK_WORKAROUND"), LOC(@"ADBLOCK_WORKAROUND_DESC"), kAdBlockWorkaround);
    SWITCH2(LOC(@"FIX_PLAYBACK_ISSUES"), LOC(@"FIX_PLAYBACK_ISSUES_DESC"), kFixPlaybackIssues);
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
                [settingsViewController presentViewController:alert animated:YES completion:nil];
            }
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kDisableAnimatedYouTubeLogo];
            [[NSUserDefaults standardUserDefaults] setBool:enable forKey:kYTPremiumLogo];
            [settingsViewController reloadData];
            SHOW_RELAUNCH_YT_SNACKBAR;
            return YES;
        });
    );
    SWITCH(LOC(@"DISABLE_ANIMATED_YOUTUBE_LOGO"), nil, kDisableAnimatedYouTubeLogo);
    SWITCH(LOC(@"CENTER_YOUTUBE_LOGO"), LOC(@"CENTER_YOUTUBE_LOGO_DESC"), kCenterYouTubeLogo);
    SWITCH(LOC(@"HIDE_YOUTUBE_LOGO"), LOC(@"HIDE_YOUTUBE_LOGO_DESC"), kHideYouTubeLogo);
    SWITCH2(LOC(@"ENABLE_YT_STARTUP_ANIMATION"), LOC(@"ENABLE_YT_STARTUP_ANIMATION_DESC"), kYTStartupAnimation);
    SWITCH(LOC(@"DISABLE_HINTS"), LOC(@"DISABLE_HINTS_DESC"), kDisableHints);
    SWITCH(LOC(@"STICK_NAVIGATION_BAR"), LOC(@"STICK_NAVIGATION_BAR_DESC"), kStickNavigationBar);
    SWITCH(LOC(@"HIDE_CHIP_BAR"), LOC(@"HIDE_CHIP_BAR_DESC"), kHideChipBar);
    // Show the toggle whenever iSponsorBlock is present at runtime, including
    // builds where it is injected as a separate dylib instead of being built in.
    if (objc_getClass("SponsorBlockSettingsController") != Nil ||
        objc_getClass("SponsorBlockViewController") != Nil) {
        SWITCH(LOC(@"HIDE_ISPONSORBLOCK"), nil, kHideiSponsorBlockButton);
    }
    SWITCH2(LOC(@"HIDE_MESSAGES_BUTTON"), LOC(@"HIDE_MESSAGES_BUTTON_DESC"), kHideMessagesButton);
    SWITCH2(LOC(@"SHOW_NOTIFICATIONS_TAB"), LOC(@"SHOW_NOTIFICATIONS_TAB_DESC"), kShowNotificationsTab);
    // The Floaty Pivot Bar does not exist on older YouTube builds, where the
    // flags below are missing and the switch would silently do nothing.
    Class coldConfigClass = objc_getClass("YTColdConfig");
    BOOL floatyPivotSupported = NSClassFromString(@"YTFloatingPivotBarView") != Nil ||
        (coldConfigClass && [coldConfigClass instancesRespondToSelector:NSSelectorFromString(@"mainAppCoreClientIosEnablePositionedFloatyBars")]);
    if (floatyPivotSupported) {
        SWITCH2(LOC(@"FLOATY_PIVOT_BAR"), LOC(@"FLOATY_PIVOT_BAR_DESC"), kFloatyPivotBar);
    }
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
                    [settingsViewController reloadData];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Bold Outline (2024+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"notificationIconStyle"];
                    [settingsViewController reloadData];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Thin Outline (2020+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"notificationIconStyle"];
                    [settingsViewController reloadData];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Filled (2018+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:3 forKey:@"notificationIconStyle"];
                    [settingsViewController reloadData];
                    return YES;
                }],
                [YTSettingsSectionItemClass checkmarkItemWithTitle:@"Classic/Inbox (2014+)" titleDescription:nil selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
                    [[NSUserDefaults standardUserDefaults] setInteger:4 forKey:@"notificationIconStyle"];
                    [settingsViewController reloadData];
                    return YES;
                }]
            ];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:LOC(@"NOTIFICATIONS_TAB_CUSTOMIZATION") pickerSectionTitle:nil rows:rows selectedItemIndex:getNotificationIconStyle() parentResponder:[self parentResponder]];
            [settingsViewController pushViewController:picker];
            return YES;
        }
    ];
    [sectionItems addObject:notificationIconStyle];
    SWITCH(LOC(@"HIDE_PLAY_NEXT_IN_QUEUE"), LOC(@"HIDE_PLAY_NEXT_IN_QUEUE_DESC"), kHidePlayNextInQueue);
    SWITCH2(LOC(@"HIDE_COMMUNITY_POSTS"), LOC(@"HIDE_COMMUNITY_POSTS_DESC"), kHideCommunityPosts);
    SWITCH2(LOC(@"HIDE_WATCH_MORE_SHORTS"), LOC(@"HIDE_WATCH_MORE_SHORTS_DESC"), kHideWatchMoreShorts);
    SWITCH2(LOC(@"HIDE_UPCOMING_STREAMS"), LOC(@"HIDE_UPCOMING_STREAMS_DESC"), kHideUpcomingStreams);
    SWITCH2(LOC(@"HIDE_HEADER_LINKS_UNDER_PROFILE"), LOC(@"HIDE_HEADER_LINKS_UNDER_PROFILE_DESC"), kHideChannelHeaderLinks);
    SWITCH2(LOC(@"IPHONE_LAYOUT"), LOC(@"IPHONE_LAYOUT_DESC"), kiPhoneLayout);
    SWITCH2(LOC(@"NEW_MINIPLAYER_STYLE"), LOC(@"NEW_MINIPLAYER_STYLE_DESC"), kBigYTMiniPlayer);
    SWITCH2(LOC(@"AUTO_HIDE_HOME_INDICATOR"), LOC(@"AUTO_HIDE_HOME_INDICATOR_DESC"), kAutoHideHomeBar);
    SWITCH2(LOC(@"HIDE_INDICATORS"), LOC(@"HIDE_INDICATORS_DESC"), kHideSubscriptionsNotificationBadge);
    SWITCH2(LOC(@"NEW_SETTINGS_UI"), LOC(@"NEW_SETTINGS_UI_DESC"), kNewSettingsUI);
    YTSettingsSectionItem *youModGitHub = [%c(YTSettingsSectionItem)
        itemWithTitle:LOC(@"YOU_MOD_GITHUB")
        titleDescription:LOC(@"YOU_MOD_GITHUB_DESC")
        accessibilityIdentifier:nil
        detailTextBlock:nil
        selectBlock:^BOOL (YTSettingsCell *cell, NSUInteger arg1) {
            return [%c(YTUIUtils) openURL:[NSURL URLWithString:@"https://github.com/Tonwalter888/YouMod"]];
        }
    ];
    [sectionItems addObject:youModGitHub];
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
    [sectionItems addObject:migrateToYouMod];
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
    [sectionItems addObject:migrateAndReset];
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
    [sectionItems addObject:notifPosition];
    SWITCH(LOC(@"ENABLE_FLEX"), LOC(@"ENABLE_FLEX_DESC"), kFlex);

    if ([settingsViewController respondsToSelector:@selector(setSectionItems:forCategory:title:icon:titleDescription:headerHidden:)])
        [settingsViewController setSectionItems:sectionItems forCategory:uYouPlusSection title:LOC(@"APP_NAME") icon:nil titleDescription:LOC(@"UYOUENHANCED_SECTION_DESC") headerHidden:YES];
    else
        [settingsViewController setSectionItems:sectionItems forCategory:uYouPlusSection title:LOC(@"APP_NAME") titleDescription:LOC(@"UYOUENHANCED_SECTION_DESC") headerHidden:YES];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) return;

    NSURL *url = urls.firstObject;
    // #809: files returned by the document picker are security-scoped. Read
    // them while access is held, otherwise the import silently fails.
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *error = nil;
    NSString *settingsString = [NSString stringWithContentsOfURL:url
                                                       encoding:NSUTF8StringEncoding
                                                          error:&error];
    if (scoped) [url stopAccessingSecurityScopedResource];

    YTSettingsViewController *settingsVC = [self valueForKey:@"_settingsViewControllerDelegate"];
    UIViewController *presenter = settingsVC ?: controller;
    if (error || settingsString.length == 0) {
        UYTDebugErr(@"uYouPlusSettings error reading file: %@", error.localizedDescription ?: @"empty file");
        UIAlertController *errorAlert = [UIAlertController alertControllerWithTitle:@"Error"
                                                                            message:@"Failed to read the settings file."
                                                                     preferredStyle:UIAlertControllerStyleAlert];
        [errorAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        dispatch_async(dispatch_get_main_queue(), ^{
            [presenter presentViewController:errorAlert animated:YES completion:nil];
        });
        return;
    }

    NSUInteger applied = UYTApplySettingsString(settingsString);
    if (applied == 0) {
        UYTDebugWarn(@"[uYouSettings] import file contained no settings");
        UIAlertController *errorAlert = [UIAlertController alertControllerWithTitle:@"Error"
                                                                            message:@"No uYouEnhanced settings were found in that file."
                                                                     preferredStyle:UIAlertControllerStyleAlert];
        [errorAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        dispatch_async(dispatch_get_main_queue(), ^{
            [presenter presentViewController:errorAlert animated:YES completion:nil];
        });
        return;
    }

    [settingsVC reloadData];
    [[%c(GOOHUDManagerInternal) sharedInstance] showMessageMainThread:[%c(YTHUDMessage) messageWithText:@"Settings imported"]];
    SHOW_RELAUNCH_YT_SNACKBAR;
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    UYTDebugInfo(@"uYouPlusSettings document picker was cancelled");
}

- (void)updateSectionForCategory:(NSUInteger)category withEntry:(id)entry {
    if (category == uYouPlusSection) {
        [self updateTweakSectionWithEntry:entry];
        return;
    }
    %orig;
}
%end

