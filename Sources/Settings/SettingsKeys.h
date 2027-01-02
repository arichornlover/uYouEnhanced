#import "uYouEnhanced.h"
#import "uYouEnhancedSettings.h"

static NSArray * const UYETweakSettingKeys = @[
    kReplaceCopyandPasteButtons, kAppTheme, kOLEDKeyboard,
    kPortraitFullscreen, kFullscreenToTheRight, kSlideToSeek,
    kYTTapToSeek, kDoubleTapToSeek, kSnapToChapter, kForceOriginalAudioTrack, kPinchToZoom,
    kYTMiniPlayer, kStockVolumeHUD, kReplaceYTDownloadWithuYou,
    kDisablePullToFull, kDisableChapterSkip, kAlwaysShowRemainingTime,
    kDisableRemainingTime, kEnableShareButton, kEnableSaveToButton,
    kHideYTMusicButton, kHideAutoplaySwitch, kHideCC, kHideVideoTitle,
    kDisableCollapseButton, kDisableFullscreenButton, kHideHUD,
    kHidePaidPromotionCard, kHideChannelWatermark,
    kHideVideoPlayerShadowOverlayButtons, kHidePreviousAndNextButton,
    kRedProgressBar, kHideHoverCards, kHideRightPanel,
    kHideFullscreenActions, kHideSuggestedVideo, kHideHeatwaves,
    kHideOverlayDarkBackground, kDisableAmbientMode,
    kHideVideosInFullscreen, kHideRelatedWatchNexts,
    kHideBuySuperThanks, kHideSubscriptions, kShortsQualityPicker,
    kHideShortsClipButton, kHideShortsDownloadButton, kHideShortsRemixButton, kHideShortsStatsButton,
    kDisableResumeToShorts,
    kRedSubscribeButton, kHideButtonContainers, kHideConnectButton,
    kHideShareButton, kHideRemixButton, kHideThanksButton,
    kHideLikeButton, kHideDislikeButton,
    kHideDownloadButton, kHideClipButton, kHideSaveToPlaylistButton,
    kHideAskButton, kReplaceAskWithSaveButton, kHideHypeButton,
    kHideReportButton, kHidePreviewCommentSection, kHideCommentSection,
    kHideGeneralSection, kDisableAccountSection, kHideFamilyCenterSection,
    kHideTimeManagementSection, kDisableNotificationsSection,
    kHidePurchasesAndMembershipsSection, kHideLanguagesSection,
    kDisableManageAllHistorySection, kHideBadgesSection,
    kDisableYourDataInYouTubeSection, kHideLikenessDetectionSection,
    kDisablePrivacySection, kHideConnectedAppsSection,
    kDisableVideoQualityPreferencesSection, kHidePlaybackSection,
    kHideUploadsSection, kDisableLiveChatSection, kHideWatchOnTVSection,
    kHideHelpSection, kHideSendFeedbackSection, kHideTermsOfServiceSection,
    kHideAboutSection,
    kDisableAutoplaySection, kDisableTryNewFeaturesSection,
    kHidePremiumPromos, kHideHomeTab,
    kLowContrastMode, kDisableModernButtons,
    kDisableModernFlags, kEnableVersionSpoofer, kGoogleSignInPatch,
    kEnableDynamicIslandFix, kAdBlockWorkaroundLite, kAdBlockWorkaround, kFixPlaybackIssues,
    kShortsProgressBar,
    kYTPremiumLogo, kDisableAnimatedYouTubeLogo, kCenterYouTubeLogo,
    kHideYouTubeLogo, kYTStartupAnimation, kDisableHints,
    kHideiSponsorBlockButton, kHideGonerinoButton, kHideMessagesButton, kStickNavigationBar, kHideChipBar,
    kShowNotificationsTab, kHidePlayNextInQueue, kShowUploadDateInHistory, kHideCommunityPosts,
    kHideChannelHeaderLinks, kiPhoneLayout, kBigYTMiniPlayer,
    kAutoHideHomeBar, kHideSubscriptionsNotificationBadge,
    kFlex, kGoogleSigninFix,
    kHideWatchMoreShorts,
    kHideUpcomingStreams,
    kReplaceThumbnailsWithStillFrames,
    kFloatyPivotBar,
    kUYEiPadSafeSpeedControls,
    @"showedWelcomeVC",
];

static NSArray * const uYouTweakSettingKeys = @[
    // uYou core/menu keys (best-effort coverage for Copy/Paste Settings)
    @"showedWelcomeVC",
    @"hideShortsTab", @"hideCreateTab", @"hideCastButton",
    @"relatedVideosAtTheEndOfYTVideos",
    @"removeYouTubeAds", @"backgroundPlayback", @"disableAgeRestriction",
    @"iPadLayout", @"noSuggestedVideoAtEnd", @"shortsProgressBar",
    @"hideShortsCells", @"removeShortsCell", @"startupPage",
    @"RYouTube", @"RYouTubeAds", @"RYouTubeTrackers",
    @"RYTVideoAds", @"RYTInlineAds", @"RYTFeedAds",
    @"RYTShortsAds", @"RYTMustBeWatchedAds", @"RYTAllowShortsAds",
    @"allowAudioAndVideoMixing", @"autoSkipAds", @"blockAllAds",
    @"speedControls", @"disableCasting", @"allowHDOnCellularData",
    @"disableHints", @"alwaysShowRemainingTime",
    @"hideHoverCards", @"hideEndScreenCards", @"disableYouTubeKidsPopup",
    @"YTMiniPlayerEnabled", @"hideiSponsorBlockButton", @"disableAutoPlay",
    @"fullscreenToTheLeft", @"fullscreenToTheRight",
    @"hideReels", @"PIPEnabled", @"OAHPIPEnabled",
];

static NSArray * const YouPiPTweakSettingKeys = @[
    @"YouPiPPosition", @"CompatibilityModeKey", @"PiPActivationMethodKey",
    @"PiPActivationMethod2Key", @"NoMiniPlayerPiPKey", @"NonBackgroundableKey",
];

static NSArray * const DEMCTweakSettingKeys = @[
    @"DEMC_enabled", @"DEMC_colorViewsEnabled", @"DEMC_safeAreaConstant",
    @"DEMC_disableAmbientMode", @"DEMC_limitZoomToFill",
    @"DEMC_enableForAllVideos",
];

static NSArray * const RYDTweakSettingKeys = @[
    @"RYD-ENABLED", @"RYD-VOTE-SUBMISSION", @"RYD-EXACT-LIKE-NUMBER",
    @"RYD-EXACT-NUMBER",
];

static NSArray * const YTVideoOverlayTweakSettingKeys = @[
    @"YTVideoOverlay-YouLoop-Enabled", @"YTVideoOverlay-YouTimeStamp-Enabled",
    @"YTVideoOverlay-YouMute-Enabled", @"YTVideoOverlay-YouQuality-Enabled",
    @"YTVideoOverlay-YouLoop-Position", @"YTVideoOverlay-YouTimeStamp-Position",
    @"YTVideoOverlay-YouMute-Position", @"YTVideoOverlay-YouQuality-Position",
];

static NSArray * const YTUHDTweakSettingKeys = @[
    @"EnableVP9", @"AllVP9",
];

static NSArray * const UYTMiscSettingKeys = @[
    @"inline_muted_playback_enabled",
];

static NSArray *UYTAllSettingKeys(void) {
    NSMutableArray *keys = [NSMutableArray array];
    [keys addObjectsFromArray:UYETweakSettingKeys];
    [keys addObjectsFromArray:uYouTweakSettingKeys];
    [keys addObjectsFromArray:YouPiPTweakSettingKeys];
    [keys addObjectsFromArray:DEMCTweakSettingKeys];
    [keys addObjectsFromArray:RYDTweakSettingKeys];
    [keys addObjectsFromArray:YTVideoOverlayTweakSettingKeys];
    [keys addObjectsFromArray:YTUHDTweakSettingKeys];
    [keys addObjectsFromArray:UYTMiscSettingKeys];
    return keys.copy;
}

static NSDictionary * const NSUserDefaultsCopyKeysDefaults = @{
    @"fixCasting_enabled": @1,
    @"inline_muted_playback_enabled": @5,
    @"DEMC_safeAreaConstant": @21.5,
    @"RYD-ENABLED": @1,
    @"RYD-VOTE-SUBMISSION": @1,
};
