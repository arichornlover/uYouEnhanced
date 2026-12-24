// Modern YouTube Settings (in-app overlay) section hiding.
// Reworked to match modern YouTube settings categories/sections (account, video &
// audio preferences, help & policies). Uses defensive hooks (try/catch + %orig
// fallback) so unknown/moved selectors on a given YouTube version do not crash.
#import "uYouEnhanced.h"
#import "UYTLog.h"

static inline BOOL UYTSectionHidden(NSString *key) {
    @try {
        return IS_ENABLED(key);
    } @catch (__unused NSException *e) {
        return NO;
    }
}

// Suppress the section when enabled. Keep %orig behavior when not hiding.
#define UYT_HIDE_SECTION(methodName, keyConst) \
- (void)methodName:(id)entry { \
    @try { \
        if (UYTSectionHidden(keyConst)) { \
            UYTDebugInfo(@"[UYE] Hiding settings section: %s", #methodName); \
            return; \
        } \
        %orig; \
    } @catch (NSException *e) { \
        UYTDebugErr(@"[UYE] %s exception: %@", #methodName, e); \
    } \
}

#define UYT_HIDE_SECTION_NOARG(methodName, keyConst) \
- (void)methodName { \
    @try { \
        if (UYTSectionHidden(keyConst)) { \
            UYTDebugInfo(@"[UYE] Hiding settings section: %s", #methodName); \
            return; \
        } \
        %orig; \
    } @catch (NSException *e) { \
        UYTDebugErr(@"[UYE] %s exception: %@", #methodName, e); \
    } \
}

%group gAppSettingsOverlayOptions
%hook YTSettingsSectionItemManager

// Account
UYT_HIDE_SECTION(updateGeneralSectionWithEntry, kHideGeneralSection)
UYT_HIDE_SECTION(updateMainSectionWithEntry, kHideGeneralSection) // fallback/older naming guess
UYT_HIDE_SECTION(updateAccountSwitcherSectionWithEntry, kDisableAccountSection) // "Switch or manage account"
UYT_HIDE_SECTION(updateParentSettingsSectionWithEntry, kHideFamilyCenterSection)
UYT_HIDE_SECTION(updateTimeManagementSectionWithEntry, kHideTimeManagementSection)
UYT_HIDE_SECTION(updateNotificationSectionWithEntry, kDisableNotificationsSection)
UYT_HIDE_SECTION(updatePremiumPromosSectionWithEntry, kHidePremiumPromos)
UYT_HIDE_SECTION(updateSubscriptionProductsSectionWithEntry, kHidePurchasesAndMembershipsSection)
UYT_HIDE_SECTION(updateLanguagesSectionWithEntry, kHideLanguagesSection)
UYT_HIDE_SECTION(updateHistorySectionWithEntry, kDisableManageAllHistorySection)
UYT_HIDE_SECTION(updateYourDataSectionWithEntry, kDisableYourDataInYouTubeSection)
UYT_HIDE_SECTION(updateLikenessDetectionSectionWithEntry, kHideLikenessDetectionSection)
UYT_HIDE_SECTION(updateLikenessSectionWithEntry, kHideLikenessDetectionSection) // fallback guess
UYT_HIDE_SECTION(updatePrivacySectionWithEntry, kDisablePrivacySection)
UYT_HIDE_SECTION(updateGamingThirdPartySectionWithEntry, kHideConnectedAppsSection)
UYT_HIDE_SECTION(updateThirdPartySectionWithEntry, kHideConnectedAppsSection) // fallback name seen in some builds

- (id)accountBadgesSettingsItemWithEntry:(id)entry {
    @try {
        if (UYTSectionHidden(kHideBadgesSection)) {
            UYTDebugInfo(@"[UYE] Hiding settings section: accountBadgesSettingsItemWithEntry:");
            return nil;
        }
        return %orig;
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] accountBadgesSettingsItemWithEntry: exception: %@", e);
        return %orig;
    }
}

// Video and audio preferences
UYT_HIDE_SECTION(updateVideoQualitySectionWithEntry, kDisableVideoQualityPreferencesSection)
UYT_HIDE_SECTION(updatePlaybackSectionWithEntry, kHidePlaybackSection)
UYT_HIDE_SECTION(updateLiveChatSectionWithEntry, kDisableLiveChatSection)
UYT_HIDE_SECTION_NOARG(createUploadSection, kHideUploadsSection)
UYT_HIDE_SECTION(updateUploadsSectionWithEntry, kHideUploadsSection) // fallback if selector exists
UYT_HIDE_SECTION_NOARG(createWatchOnTvSection, kHideWatchOnTVSection)
UYT_HIDE_SECTION(updateWatchOnTvSectionWithEntry, kHideWatchOnTVSection) // fallback if selector exists

// Help and policies
UYT_HIDE_SECTION(updateHelpSectionWithEntry, kHideHelpSection)
UYT_HIDE_SECTION(updateSendFeedbackSectionWithEntry, kHideSendFeedbackSection)
UYT_HIDE_SECTION(updateTermsOfServiceSectionWithEntry, kHideTermsOfServiceSection)
UYT_HIDE_SECTION_NOARG(createAboutSection, kHideAboutSection)
UYT_HIDE_SECTION(updateAboutSectionWithEntry, kHideAboutSection) // fallback if selector exists

// Legacy/other toggles still exposed
UYT_HIDE_SECTION(updateAutoplaySectionWithEntry, kDisableAutoplaySection)
UYT_HIDE_SECTION(updatePremiumEarlyAccessSectionWithEntry, kDisableTryNewFeaturesSection)

%end
%end

%ctor {
    @try {
        if (IS_ENABLED(kHideGeneralSection) ||
            IS_ENABLED(kDisableAccountSection) ||
            IS_ENABLED(kHideFamilyCenterSection) ||
            IS_ENABLED(kHideTimeManagementSection) ||
            IS_ENABLED(kDisableNotificationsSection) ||
            IS_ENABLED(kHidePremiumPromos) ||
            IS_ENABLED(kHidePurchasesAndMembershipsSection) ||
            IS_ENABLED(kHideLanguagesSection) ||
            IS_ENABLED(kDisableManageAllHistorySection) ||
            IS_ENABLED(kHideBadgesSection) ||
            IS_ENABLED(kDisableYourDataInYouTubeSection) ||
            IS_ENABLED(kHideLikenessDetectionSection) ||
            IS_ENABLED(kDisablePrivacySection) ||
            IS_ENABLED(kHideConnectedAppsSection) ||
            IS_ENABLED(kDisableVideoQualityPreferencesSection) ||
            IS_ENABLED(kHidePlaybackSection) ||
            IS_ENABLED(kHideUploadsSection) ||
            IS_ENABLED(kDisableLiveChatSection) ||
            IS_ENABLED(kHideWatchOnTVSection) ||
            IS_ENABLED(kHideHelpSection) ||
            IS_ENABLED(kHideSendFeedbackSection) ||
            IS_ENABLED(kHideTermsOfServiceSection) ||
            IS_ENABLED(kHideAboutSection) ||
            IS_ENABLED(kDisableAutoplaySection) ||
            IS_ENABLED(kDisableTryNewFeaturesSection)) {
            %init(gAppSettingsOverlayOptions);
            UYTDebugInfo(@"[UYE] App Settings Overlay section hiding enabled");
        }
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] AppSettingsOverlayOptions ctor exception: %@", e);
    }
}
