// Modern YouTube Settings (in-app overlay) section hiding.
// Reworked to match modern YouTube settings categories/sections (account, video &
// audio preferences, help & policies). Uses defensive hooks so unknown/moved
// selectors on a given YouTube version do not crash.
#import "uYouEnhanced.h"
#import "UYTLog.h"
#import <objc/message.h>

@interface YTSettingsSectionItemManager (UYTGeneralFallback)
- (void)updateTweakSectionWithEntry:(id)entry;
@end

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
    @try {
        if (UYTSectionHidden(kHideGeneralSection)) {
            UYTDebugInfo(@"[UYE] Hiding settings section: updateGeneralSectionWithEntry:");
            // When General is hidden, fall back to uYouEnhanced as the default section.
            if ([self respondsToSelector:@selector(updateTweakSectionWithEntry:)]) {
                @try { ((void (*)(id, SEL, id))objc_msgSend)(self, @selector(updateTweakSectionWithEntry:), entry); }
                @catch (__unused NSException *e) {}
            }
            return;
        }
        %orig;
    } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateGeneralSectionWithEntry: %@", e); }
}
- (void)updateMainSectionWithEntry:(id)entry {
    @try {
        if (UYTSectionHidden(kHideGeneralSection)) {
            UYTDebugInfo(@"[UYE] Hiding settings section: updateMainSectionWithEntry:");
            if ([self respondsToSelector:@selector(updateTweakSectionWithEntry:)]) {
                @try { ((void (*)(id, SEL, id))objc_msgSend)(self, @selector(updateTweakSectionWithEntry:), entry); }
                @catch (__unused NSException *e) {}
            }
            return;
        }
        %orig;
    } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateMainSectionWithEntry: %@", e); }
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
// YouTube has used multiple names for this section across versions; keep a small set of safe fallbacks.
- (void)updatePremiumSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePremiumPromos)) { UYTDebugInfo(@"[UYE] Hiding settings section: updatePremiumSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updatePremiumSectionWithEntry: %@", e); }
}
- (void)updateGetYouTubePremiumSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePremiumPromos)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateGetYouTubePremiumSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateGetYouTubePremiumSectionWithEntry: %@", e); }
}
- (void)updateYouTubePremiumSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePremiumPromos)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateYouTubePremiumSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateYouTubePremiumSectionWithEntry: %@", e); }
}
- (void)updateYouTubePremiumUpsellSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHidePremiumPromos)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateYouTubePremiumUpsellSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateYouTubePremiumUpsellSectionWithEntry: %@", e); }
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
- (void)updateLikenessSettingsSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideLikenessDetectionSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLikenessSettingsSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLikenessSettingsSectionWithEntry: %@", e); }
}
- (void)updateLikenessPreferencesSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideLikenessDetectionSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateLikenessPreferencesSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateLikenessPreferencesSectionWithEntry: %@", e); }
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
- (void)updateBadgesSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideBadgesSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateBadgesSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateBadgesSectionWithEntry: %@", e); }
}
- (void)updateAccountBadgesSectionWithEntry:(id)entry {
    @try { if (UYTSectionHidden(kHideBadgesSection)) { UYTDebugInfo(@"[UYE] Hiding settings section: updateAccountBadgesSectionWithEntry:"); return; } %orig; } @catch (NSException *e) { UYTDebugErr(@"[UYE] updateAccountBadgesSectionWithEntry: %@", e); }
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


%end
%end

%ctor {
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        BOOL any = [defaults boolForKey:kHideGeneralSection] ||
            [defaults boolForKey:kDisableAccountSection] ||
            [defaults boolForKey:kHideFamilyCenterSection] ||
            [defaults boolForKey:kHideTimeManagementSection] ||
            [defaults boolForKey:kDisableNotificationsSection] ||
            [defaults boolForKey:kHidePremiumPromos] ||
            [defaults boolForKey:kHidePurchasesAndMembershipsSection] ||
            [defaults boolForKey:kHideLanguagesSection] ||
            [defaults boolForKey:kDisableManageAllHistorySection] ||
            [defaults boolForKey:kHideBadgesSection] ||
            [defaults boolForKey:kDisableYourDataInYouTubeSection] ||
            [defaults boolForKey:kHideLikenessDetectionSection] ||
            [defaults boolForKey:kDisablePrivacySection] ||
            [defaults boolForKey:kHideConnectedAppsSection] ||
            [defaults boolForKey:kDisableVideoQualityPreferencesSection] ||
            [defaults boolForKey:kHidePlaybackSection] ||
            [defaults boolForKey:kHideUploadsSection] ||
            [defaults boolForKey:kDisableLiveChatSection] ||
            [defaults boolForKey:kHideWatchOnTVSection] ||
            [defaults boolForKey:kHideHelpSection] ||
            [defaults boolForKey:kHideSendFeedbackSection] ||
            [defaults boolForKey:kHideTermsOfServiceSection] ||
            [defaults boolForKey:kHideAboutSection] ||
            [defaults boolForKey:kDisableAutoplaySection] ||
            [defaults boolForKey:kDisableTryNewFeaturesSection];
        if (any) {
            %init(gAppSettingsOverlayOptions);
            UYTDebugInfo(@"[UYE] App Settings Overlay section hiding enabled");
        }
    } @catch (NSException *e) {
        UYTDebugErr(@"[UYE] AppSettingsOverlayOptions ctor exception: %@", e);
    }
}
