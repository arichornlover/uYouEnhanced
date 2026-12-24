// Modern YouTube Settings (in-app overlay) section hiding.
// Reworked to match modern YouTube settings categories/sections (account, video &
// audio preferences, help & policies). Uses defensive hooks so unknown/moved
// selectors on a given YouTube version do not crash.
#import "uYouEnhanced.h"
#import "UYTLog.h"

static inline BOOL UYTSectionHidden(NSString *key) {
    @try {
        return IS_ENABLED(key);
    } @catch (__unused NSException *e) {
        return NO;
    }
}

%group gAppSettingsOverlayOptions
%hook YTSettingsSectionItemManager

// Account
- (void)updateGeneralSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideGeneralSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateGeneralSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateGeneralSectionWithEntry: %@", e); }
}
- (void)updateMainSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideGeneralSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateMainSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateMainSectionWithEntry: %@", e); }
}
- (void)updateAccountSwitcherSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableAccountSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateAccountSwitcherSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateAccountSwitcherSectionWithEntry: %@", e); }
}
- (void)updateParentSettingsSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideFamilyCenterSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateParentSettingsSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateParentSettingsSectionWithEntry: %@", e); }
}
- (void)updateTimeManagementSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideTimeManagementSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateTimeManagementSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateTimeManagementSectionWithEntry: %@", e); }
}
- (void)updateNotificationSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableNotificationsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateNotificationSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateNotificationSectionWithEntry: %@", e); }
}
- (void)updatePremiumPromosSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePremiumPromos)) { UYTDebugInfo(@"[UYE] Hiding settings section: updatePremiumPromosSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updatePremiumPromosSectionWithEntry: %@", e); }
}
- (void)updateSubscriptionProductsSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePurchasesAndMembershipsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateSubscriptionProductsSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateSubscriptionProductsSectionWithEntry: %@", e); }
}
- (void)updateLanguagesSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideLanguagesSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLanguagesSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLanguagesSectionWithEntry: %@", e); }
}
- (void)updateHistorySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableManageAllHistorySection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateHistorySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateHistorySectionWithEntry: %@", e); }
}
- (void)updateYourDataSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableYourDataInYouTubeSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateYourDataSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateYourDataSectionWithEntry: %@", e); }
}
- (void)updateLikenessDetectionSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideLikenessDetectionSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLikenessDetectionSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLikenessDetectionSectionWithEntry: %@", e); }
}
- (void)updateLikenessSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideLikenessDetectionSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLikenessSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLikenessSectionWithEntry: %@", e); }
}
- (void)updatePrivacySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisablePrivacySection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updatePrivacySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updatePrivacySectionWithEntry: %@", e); }
}
- (void)updateGamingThirdPartySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideConnectedAppsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateGamingThirdPartySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateGamingThirdPartySectionWithEntry: %@", e); }
}
- (void)updateThirdPartySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideConnectedAppsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateThirdPartySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateThirdPartySectionWithEntry: %@", e); }
}
- (id)accountBadgesSettingsItemWithEntry:(id)entry {
    @try {
        if (UYTSectionHidden(kHideBadgesSection)) {
            UYTDebugInfo(@"[UYE] Hiding settings section: accountBadgesSettingsItemWithEntry:");
            return nil;
        }
        return %orig;
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] accountBadgesSettingsItemWithEntry: %@", e);
        return %orig;
    }
}

// Video and audio preferences
- (void)updateVideoQualitySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableVideoQualityPreferencesSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateVideoQualitySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateVideoQualitySectionWithEntry: %@", e); }
}
- (void)updatePlaybackSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePlaybackSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updatePlaybackSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updatePlaybackSectionWithEntry: %@", e); }
}
- (void)updateLiveChatSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableLiveChatSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLiveChatSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLiveChatSectionWithEntry: %@", e); }
}
- (void)createUploadSection {
    @try { if (UYTSectionHidden(kHideUploadsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: createUploadSection"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] createUploadSection: %@", e); }
}
- (void)updateUploadsSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideUploadsSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateUploadsSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateUploadsSectionWithEntry: %@", e); }
}
- (void)createWatchOnTvSection {
    @try { if (UYTSectionHidden(kHideWatchOnTVSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: createWatchOnTvSection"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] createWatchOnTvSection: %@", e); }
}
- (void)updateWatchOnTvSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideWatchOnTVSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateWatchOnTvSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateWatchOnTvSectionWithEntry: %@", e); }
}

// Help and policies
- (void)updateHelpSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideHelpSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateHelpSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateHelpSectionWithEntry: %@", e); }
}
- (void)updateSendFeedbackSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideSendFeedbackSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateSendFeedbackSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateSendFeedbackSectionWithEntry: %@", e); }
}
- (void)updateTermsOfServiceSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideTermsOfServiceSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateTermsOfServiceSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateTermsOfServiceSectionWithEntry: %@", e); }
}
- (void)createAboutSection {
    @try { if (UYTSectionHidden(kHideAboutSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: createAboutSection"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] createAboutSection: %@", e); }
}
- (void)updateAboutSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideAboutSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateAboutSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateAboutSectionWithEntry: %@", e); }
}

// Legacy/other toggles still exposed
- (void)updateAutoplaySectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableAutoplaySection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateAutoplaySectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateAutoplaySectionWithEntry: %@", e); }
}
- (void)updatePremiumEarlyAccessSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kDisableTryNewFeaturesSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updatePremiumEarlyAccessSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updatePremiumEarlyAccessSectionWithEntry: %@", e); }
}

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
