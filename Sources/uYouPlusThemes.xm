#import "uYouPlus.h"
#import "AppIconOptionsController.h"
#import "RootOptionsController.h"

#define IS_DARK_APPEARANCE_ENABLED ([[NSUserDefaults standardUserDefaults] integerForKey:@"page_style"] == 1)
#define IS_OLD_DARK_THEME_SELECTED (APP_THEME_IDX == 1)
#define IS_OLED_DARK_THEME_SELECTED (APP_THEME_IDX == 2)
#define IS_CUSTOM_DARK_THEME_SELECTED (APP_THEME_IDX == 3)

@interface YTFloatingPivotBarView : UIView
@end

static inline BOOL themePageStyleIsDark(id palette) {
    if (palette && [palette respondsToSelector:@selector(pageStyle)]) {
        SEL sel = @selector(pageStyle);
        Method pageStyleMethod = class_getInstanceMethod(object_getClass(palette), sel);
        if (pageStyleMethod) {
            NSInteger (*pageStyleIMP)(id, SEL) = (NSInteger (*)(id, SEL))method_getImplementation(pageStyleMethod);
            return pageStyleIMP(palette, sel) == 1;
        }
    }
    return UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

# pragma mark - Old dark theme (lighter grey)

%group gOldDarkTheme
%hook YTCommonColorPalette
- (UIColor *)background1 {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)background2 {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)background3 {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)baseBackground {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)brandBackgroundSolid {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)brandBackgroundPrimary {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)brandBackgroundSecondary {
    return themePageStyleIsDark(self) ? [[UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] colorWithAlphaComponent:0.9] : %orig;
}
- (UIColor *)raisedBackground {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)staticBrandBlack {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)generalBackgroundA {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)generalBackgroundB {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
- (UIColor *)menuBackground {
    return themePageStyleIsDark(self) ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
%end

%hook YTNavigationBar
- (UIColor *)backgroundColor:(NSInteger)pageStyle {
    return pageStyle == 1 ? [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0] : %orig;
}
%end

%hook YTColdConfig
- (BOOL)uiSystemsClientGlobalConfigUseDarkerPaletteBgColorForNative { return NO; }
- (BOOL)uiSystemsClientGlobalConfigUseDarkerPaletteTextColorForNative { return NO; }
- (BOOL)enableCinematicContainerOnClient { return NO; }
%end

%hook _ASDisplayView
- (void)didMoveToWindow {
    %orig;
    if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.comment_composer"]) { self.backgroundColor = [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0]; }
    if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.video_list_entry"]) { self.backgroundColor = [UIColor clearColor]; }
    if ([self.accessibilityIdentifier isEqualToString:@"id.comment.timed_comments_welcome"]) { self.superview.backgroundColor = self.backgroundColor = [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0]; }
    if ([self.accessibilityIdentifier isEqualToString:@"id.comment.channel_guidelines_entry_banner_container"]) { self.superview.backgroundColor = self.backgroundColor = [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0]; }
}
%end

%hook ASCollectionView
- (void)didMoveToWindow {
    %orig;
    self.superview.backgroundColor = [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0];
}
%end

%hook YTFullscreenEngagementOverlayView
- (void)didMoveToWindow {
    %orig;
    self.subviews[0].backgroundColor = [UIColor clearColor];
}
%end

%hook YTRelatedVideosView
- (void)didMoveToWindow {
    %orig;
    self.subviews[0].backgroundColor = [UIColor clearColor];
}
%end
%end

# pragma mark - OLED dark mode by BandarHL

UIColor* raisedColor = [UIColor colorWithRed:0.035 green:0.035 blue:0.035 alpha:1.0];

%group gOLED
%hook YTColor
+ (UIColor *)black0 {
    return [UIColor blackColor];
}
+ (UIColor *)black1 {
    return [UIColor blackColor];
}
+ (UIColor *)black2 {
    return [UIColor blackColor];
}
+ (UIColor *)black3 {
    return [UIColor blackColor];
}
+ (UIColor *)black4 {
    return [UIColor blackColor];
}
%end

%hook YTCommonColorPalette
- (UIColor *)baseBackground {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
- (UIColor *)brandBackgroundSolid {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
- (UIColor *)brandBackgroundPrimary {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
- (UIColor *)brandBackgroundSecondary {
    return themePageStyleIsDark(self) ? [[UIColor blackColor] colorWithAlphaComponent:0.9] : %orig;
}
- (UIColor *)raisedBackground {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
- (UIColor *)staticBrandBlack {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
- (UIColor *)generalBackgroundA {
    return themePageStyleIsDark(self) ? [UIColor blackColor] : %orig;
}
%end

%hook settingsReorderTable
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = [UIColor blackColor];
}
%end

%hook FRPSelectListTable
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = [UIColor blackColor];
}
%end

%hook FRPreferences
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = [UIColor blackColor];
}
%end

%hook YTInnerTubeCollectionViewController
- (UIColor *)backgroundColor:(NSInteger)pageStyle {
    return pageStyle == 1 ? [UIColor blackColor] : %orig;
}
%end

%hook YTNavigationBar
- (UIColor *)backgroundColor:(NSInteger)pageStyle {
    return pageStyle == 1 ? [UIColor blackColor] : %orig;
}
%end

%hook ASScrollView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        self.backgroundColor = [UIColor clearColor];
    }
}
%end

%hook GOODialogView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            [UIColor blackColor]
        );
    } else {
        %orig;
    }
}
%end

%hook ASCollectionView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED && [self.nextResponder isKindOfClass:%c(_ASDisplayView)]) {
        self.superview.backgroundColor = [UIColor blackColor];
        self.backgroundColor = [UIColor clearColor];
    }
}
%end

%hook UIApplication
- (void)applicationDidFinishLaunching:(UIApplication *)application {
    if (@available(iOS 14.0, *)) {
        NSArray<UIWindow *> *windows = application.windows;
        if (windows.count > 0) {
            windows[0].backgroundColor = [UIColor blackColor];
        }
    }
    %orig;
}
%end

%hook _ASDisplayView
- (void)layoutSubviews {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
    UIResponder *responder = [self nextResponder];
    while (responder != nil) {
        if ([responder isKindOfClass:NSClassFromString(@"YTActionSheetDialogViewController")]) {
            self.backgroundColor = [UIColor blackColor];
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTPanelLoadingStrategyViewController")]) {
            self.backgroundColor = [UIColor blackColor];
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTTabHeaderElementsViewController")]) {
            self.backgroundColor = [UIColor blackColor];
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTEditSheetControllerElementsContentViewController")]) {
            self.backgroundColor = [UIColor blackColor];
        }
        responder = [responder nextResponder];
      }
   }
}
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        UIResponder *responder = self.nextResponder;
        UIViewController *closestViewController = nil;

        while (responder != nil) {
            if ([responder isKindOfClass:[UIViewController class]]) {
                closestViewController = (UIViewController *)responder;
                break;
            }
            responder = responder.nextResponder;
        }

        if ([NSStringFromClass([closestViewController class]) isEqualToString:@"YTActionSheetDialogViewController"] &&
            (([NSStringFromClass([self.superview class]) isEqualToString:@"YTELMView"]) ||
            [NSStringFromClass([self.superview class]) isEqualToString:@"_ASDisplayView"] ||
            [NSStringFromClass([self.superview class]) isEqualToString:@"ELMView"])) {

            self.backgroundColor = [UIColor clearColor];
        }

        if ([NSStringFromClass([closestViewController class]) isEqualToString:@"YTBottomSheetController"]) { self.backgroundColor = [UIColor clearColor]; }

        if ([NSStringFromClass([closestViewController class]) isEqualToString:@"YTMySubsFilterHeaderViewController"] &&
            ([NSStringFromClass([self.superview class]) isEqualToString:@"YTELMView"])) {
            self.backgroundColor = [UIColor clearColor];
        }
        if ([self.accessibilityIdentifier isEqualToString:@"brand_promo.view"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"eml.topic_channel_details"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"eml.live_chat_text_message"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.ui.comment_cell"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.ui.comment_thread"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.comment_composer"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.filter_chip_bar"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.video_list_entry"]) { self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.guidelines_text"]) { self.superview.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.timed_comments_welcome"]) { self.superview.backgroundColor = self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.channel_guidelines_entry_banner_container"]) { self.superview.backgroundColor = self.backgroundColor = [UIColor blackColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.comment_group_detail_container"]) { self.backgroundColor = [UIColor clearColor]; }
    }
}
%end

%hook ASWAppSwitchingSheetHeaderView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            raisedColor
        );
    } else {
        %orig;
    }
}
%end

%hook ASWAppSwitchingSheetFooterView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            raisedColor
        );
    } else {
        %orig;
    }
}
%end

%hook ASWAppSwitcherCollectionViewCell
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        self.backgroundColor = raisedColor;
        self.superview.backgroundColor = raisedColor;
    }
}
%end

%hook YTColdConfig
- (BOOL)uiSystemsClientGlobalConfigUseDarkerPaletteBgColorForNative { return NO; }
%end
%end

# pragma mark - Custom dark mode by BandarHL

UIColor *customHexColor;

%group gCustomTheme
%hook YTCommonColorPalette
- (UIColor *)baseBackground {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)brandBackgroundSolid {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)brandBackgroundPrimary {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)brandBackgroundSecondary {
    return themePageStyleIsDark(self) ? [customHexColor colorWithAlphaComponent:0.9] : %orig;
}
- (UIColor *)raisedBackground {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)staticBrandBlack {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)generalBackgroundA {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
// #1025: modern comment sheets/ELM panels use the newer palette selectors,
// not the legacy ones above. Override both so comments follow the custom color.
- (UIColor *)background1 {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)background2 {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)background3 {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)generalBackgroundB {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)generalBackgroundC {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)menuBackground {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)overlayBackgroundSolid {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)overlayBackgroundHeavy {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)overlayBackgroundMedium {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)overlayBackgroundMediumLight {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)overlayBackgroundLight {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
- (UIColor *)themedOverlayBackground {
    return themePageStyleIsDark(self) ? customHexColor : %orig;
}
%end

%hook settingsReorderTable
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = customHexColor;
}
%end

%hook FRPSelectListTable
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = customHexColor;
}
%end

%hook FRPreferences
- (void)viewDidLayoutSubviews {
    %orig;
    self.tableView.backgroundColor = customHexColor;
}
%end

// The App Icon picker and the uYouEnhanced Essential Menu are our own view
// controllers, so YouTube's palette never reaches them. Give both the custom
// background color directly.
%hook AppIconOptionsController
- (void)viewDidLoad {
    %orig;
    [self uyt_applyThemeColors];
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self uyt_applyThemeColors];
}
%end

%hook RootOptionsController
- (void)viewDidLoad {
    %orig;
    if (customHexColor) {
        self.view.backgroundColor = customHexColor;
        self.tableView.backgroundColor = customHexColor;
    }
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (customHexColor) {
        self.view.backgroundColor = customHexColor;
        self.tableView.backgroundColor = customHexColor;
    }
}
%end

%hook YTInnerTubeCollectionViewController
- (UIColor *)backgroundColor:(NSInteger)pageStyle {
    return pageStyle == 1 ? customHexColor : %orig;
}
%end

%hook YTNavigationBar
- (UIColor *)backgroundColor:(NSInteger)pageStyle {
    return pageStyle == 1 ? customHexColor : %orig;
}
%end

%hook ASScrollView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        self.backgroundColor = [UIColor clearColor];
    }
}
%end

%hook ASCollectionView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED && [self.nextResponder isKindOfClass:%c(_ASDisplayView)]) {
        self.superview.backgroundColor = customHexColor;
    }
}
%end

%hook ELMView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
    }
}
%end

%hook YTSearchBarView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTSearchBoxView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTCommentView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTCreateCommentAccessoryView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTCreateCommentTextView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
- (void)setTextColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            [UIColor whiteColor]
        );
    } else {
        %orig;
    }
}
%end

%hook YTCommentDetailHeaderCell
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
    }
}
%end

%hook YTFormattedStringLabel
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            [UIColor clearColor]
        );
    } else {
        %orig;
    }
}
%end

%hook YCHLiveChatActionPanelView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTEmojiTextView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YCHLiveChatView
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
    }
}
%end

%hook YTCollectionView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook YTBackstageCreateRepostDetailView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            customHexColor
        );
    } else {
        %orig;
    }
}
%end

%hook UIApplication
- (void)applicationDidFinishLaunching:(UIApplication *)application {
    if (@available(iOS 14.0, *)) {
        NSArray<UIWindow *> *windows = application.windows;
        if (windows.count > 0) {
            windows[0].backgroundColor = customHexColor;
        }
    }
    %orig;
}
%end

%hook _ASDisplayView
- (void)layoutSubviews {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
    UIResponder *responder = [self nextResponder];
    while (responder != nil) {
        if ([responder isKindOfClass:NSClassFromString(@"YTActionSheetDialogViewController")]) {
            self.backgroundColor = customHexColor;
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTPanelLoadingStrategyViewController")]) {
            self.backgroundColor = customHexColor;
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTTabHeaderElementsViewController")]) {
            self.backgroundColor = customHexColor;
        }
        if ([responder isKindOfClass:NSClassFromString(@"YTEditSheetControllerElementsContentViewController")]) {
            self.backgroundColor = customHexColor;
        }
        responder = [responder nextResponder];
      }
   }
}
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        if ([self.nextResponder isKindOfClass:%c(ASScrollView)]) { self.backgroundColor = [UIColor clearColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"brand_promo.view"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"eml.cvr"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"eml.topic_channel_details"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"eml.live_chat_text_message"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"rich_header"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.ui.comment_cell"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.ui.comment_thread"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.ui.cancel.button"]) { self.superview.backgroundColor = [UIColor clearColor]; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.comment_composer"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.filter_chip_bar"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.elements.components.video_list_entry"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.guidelines_text"]) { self.superview.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.timed_comments_welcome"]) { self.superview.backgroundColor = self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.channel_guidelines_bottom_sheet_container"]) { self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.channel_guidelines_entry_banner_container"]) { self.superview.backgroundColor = self.backgroundColor = customHexColor; }
        if ([self.accessibilityIdentifier isEqualToString:@"id.comment.comment_group_detail_container"]) { self.backgroundColor = [UIColor clearColor]; }
        if ([self.accessibilityIdentifier hasPrefix:@"id.elements.components.overflow_menu_item_"]) { self.backgroundColor = [UIColor clearColor]; }
    }
}
%end

%hook ASWAppSwitchingSheetHeaderView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            raisedColor
        );
    } else {
        %orig;
    }
}
%end

%hook ASWAppSwitchingSheetFooterView
- (void)setBackgroundColor:(UIColor *)color {
    if (IS_DARK_APPEARANCE_ENABLED) {
        %orig(
            raisedColor
        );
    } else {
        %orig;
    }
}
%end

%hook ASWAppSwitcherCollectionViewCell
- (void)didMoveToWindow {
    %orig;
    if (IS_DARK_APPEARANCE_ENABLED) {
        self.backgroundColor = raisedColor;
        self.superview.backgroundColor = raisedColor;
    }
}
%end

%hook YTColdConfig
- (BOOL)uiSystemsClientGlobalConfigUseDarkerPaletteBgColorForNative { return NO; }
%end
%end

# pragma mark - OLED keyboard

@interface UIKeyboard : UIView
+ (UIKeyboard *)activeKeyboard;
@end

@interface UIKBVisualEffectView : UIView
@property (nonatomic, copy) NSArray *backgroundEffects;
@end

static inline BOOL oledKBDarkMode(UIView *view) {
    UIResponder *responder = view;
    while (responder != nil) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            return ((UIViewController *)responder).traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        }
        responder = [responder nextResponder];
    }
    if (view.window != nil) {
        return view.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

%group gOLEDKB
%hook UIKeyboard
- (void)displayLayer:(id)arg1 {
    %orig;
    self.backgroundColor = oledKBDarkMode(self) ? [UIColor blackColor] : [UIColor clearColor];
}
%end

%hook UIPredictionViewController
- (id)_currentTextSuggestions {
    UIKeyboard *keyboard = [%c(UIKeyboard) activeKeyboard];
    if (oledKBDarkMode(keyboard)) {
        [self.view setBackgroundColor:[UIColor blackColor]];
        keyboard.backgroundColor = [UIColor blackColor];
    } else {
        [self.view setBackgroundColor:[UIColor clearColor]];
        keyboard.backgroundColor = [UIColor clearColor];
    }
    return %orig;
}
%end

%hook UIKeyboardDockView
- (void)layoutSubviews {
    %orig;
    self.backgroundColor = oledKBDarkMode(self) ? [UIColor blackColor] : [UIColor clearColor];
}
%end

%hook UIInputView
- (void)layoutSubviews {
    %orig;
    if ([self isKindOfClass:NSClassFromString(@"TUIEmojiSearchInputView")]
     || [self isKindOfClass:NSClassFromString(@"_SFAutoFillInputView")]) {
        self.backgroundColor = oledKBDarkMode(self) ? [UIColor blackColor] : [UIColor clearColor];
    }
}
%end

%hook UIKBVisualEffectView
- (void)layoutSubviews {
    %orig;
    if (oledKBDarkMode(self)) {
        if ([self respondsToSelector:@selector(setBackgroundEffects:)]) {
            @try { self.backgroundEffects = nil; } @catch (NSException *e) {}
        }
        self.backgroundColor = [UIColor blackColor];
    }
}
%end
%end

static void UYTApplyCellBackgroundColor(id cell, UIColor *color) {
    if (!cell || !color) return;
    @try {
        UIView *backgroundView = [cell valueForKey:@"_systemBackgroundView"];
        if (![backgroundView isKindOfClass:[UIView class]]) return;
        for (NSString *key in @[@"_colorView", @"_backgroundView"]) {
            @try {
                UIView *tintView = [backgroundView valueForKey:key];
                if ([tintView isKindOfClass:[UIView class]]) {
                    tintView.backgroundColor = color;
                    return;
                }
            } @catch (NSException *e) {}
        }
    } @catch (NSException *e) {}
}

%group gOLEDCellTint
%hook UITableViewCell
- (void)_layoutSystemBackgroundView {
    %orig;
    UYTApplyCellBackgroundColor(self, [UIColor blackColor]);
}
- (void)_layoutSystemBackgroundView:(BOOL)arg1 {
    %orig;
    UYTApplyCellBackgroundColor(self, [UIColor blackColor]);
}
%end
%end

%group gCustomCellTint
%hook UITableViewCell
- (void)_layoutSystemBackgroundView {
    %orig;
    UYTApplyCellBackgroundColor(self, customHexColor);
}
- (void)_layoutSystemBackgroundView:(BOOL)arg1 {
    %orig;
    UYTApplyCellBackgroundColor(self, customHexColor);
}
%end
%end

static UIColor *UYTFloatingPivotBarThemeColor(void) {
    if (IS_OLD_DARK_THEME_SELECTED) return [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0];
    if (IS_OLED_DARK_THEME_SELECTED) return [UIColor blackColor];
    if (IS_CUSTOM_DARK_THEME_SELECTED) return customHexColor;
    return nil;
}

static void UYTTintFloatingPivotBar(UIView *view, UIColor *themeColor) {
    if (!view || !themeColor) return;
    UIColor *tint = [themeColor colorWithAlphaComponent:0.85];
    @try {
        for (UIView *subview in view.subviews) {
            if ([subview isKindOfClass:[UIVisualEffectView class]]) {
                ((UIVisualEffectView *)subview).contentView.backgroundColor = tint;
            } else if ([subview respondsToSelector:@selector(setOverlayColor:)]) {
                [subview performSelector:@selector(setOverlayColor:) withObject:tint];
            }
            UYTTintFloatingPivotBar(subview, themeColor);
        }
    } @catch (NSException *e) {}
}

%group gFloatingPivotBarTheme
%hook YTFloatingPivotBarView
- (void)setBackgroundColor:(UIColor *)color {
    UIColor *themeColor = UYTFloatingPivotBarThemeColor();
    %orig(themeColor ? [themeColor colorWithAlphaComponent:0.85] : color);
}

- (void)layoutSubviews {
    %orig;
    UIColor *themeColor = UYTFloatingPivotBarThemeColor();
    if (!themeColor) return;
    self.backgroundColor = [themeColor colorWithAlphaComponent:0.85];
    UYTTintFloatingPivotBar(self, themeColor);
}
%end
%end

%ctor {
    Class paletteClass = %c(YTCommonColorPalette);
    BOOL pageStyleAvailable = paletteClass && [paletteClass instancesRespondToSelector:@selector(pageStyle)];

    Class cellClass = %c(UITableViewCell);
    BOOL cellLayoutAPIPresent = cellClass && ([cellClass instancesRespondToSelector:@selector(_layoutSystemBackgroundView)]
                                           || [cellClass instancesRespondToSelector:@selector(_layoutSystemBackgroundView:)]);

    if (IS_OLED_DARK_THEME_SELECTED && pageStyleAvailable) {
        %init(gOLED);
        if (cellLayoutAPIPresent) {
            %init(gOLEDCellTint);
        }
    }
    if (IS_OLD_DARK_THEME_SELECTED && pageStyleAvailable) {
        %init(gOldDarkTheme)
    }
    if (IS_CUSTOM_DARK_THEME_SELECTED && pageStyleAvailable) {
        UIColor *decodedCustomColor = nil;
        @try {
            NSData *colorData = [[NSUserDefaults standardUserDefaults] objectForKey:@"kCustomThemeColor"];
            if ([colorData isKindOfClass:[NSData class]] && colorData.length) {
                NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:colorData error:nil];
                [unarchiver setRequiresSecureCoding:NO];
                id decoded = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
                [unarchiver finishDecoding];
                if ([decoded isKindOfClass:[UIColor class]]) decodedCustomColor = decoded;
            }
        } @catch (NSException *exception) {
            decodedCustomColor = nil;
        }
        if (decodedCustomColor) {
            customHexColor = decodedCustomColor;
            %init(gCustomTheme);
            if (cellLayoutAPIPresent) {
                %init(gCustomCellTint);
            }
        }
    }

    // The pivot bar draws on a frosted-glass surface rather than the shared
    // palette, so tint it separately and independently of -pageStyle.
    if ((IS_OLD_DARK_THEME_SELECTED || IS_OLED_DARK_THEME_SELECTED || IS_CUSTOM_DARK_THEME_SELECTED)
        && %c(YTFloatingPivotBarView) != Nil) {
        %init(gFloatingPivotBarTheme);
    }

    if (IS_ENABLED(@"oledKeyBoard_enabled")) {
        %init(gOLEDKB);
    }
}

