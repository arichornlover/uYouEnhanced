#import <YouTubeHeader/YTSettingsSectionItem.h>
#import <YouTubeHeader/YTSearchableSettingsViewController.h>
#import <YouTubeHeader/YTSettingsViewController.h>

@interface UYESettingsGroup : NSObject
@property(nonatomic, copy) NSString *note;
// Give short labels like "Share" their context back outside this group.
@property(nonatomic, copy) NSString *searchFormat;
- (void)addLink:(YTSettingsSectionItem *)item;
- (void)addItem:(YTSettingsSectionItem *)item;
- (void)addSwitch:(NSString *)title description:(NSString *)description key:(NSString *)key
           action:(BOOL (^)(YTSettingsCell *, BOOL))action;
@end

@interface UYESettingsPage : NSObject
+ (instancetype)pageWithTitle:(NSString *)title subtitle:(NSString *)subtitle icon:(YTIcon)icon;
- (UYESettingsGroup *)addGroup:(NSString *)title;
+ (NSMutableArray *)menuForPages:(NSArray<UYESettingsPage *> *)pages controller:(YTSettingsViewController *)controller;
+ (void)reloadSettings:(YTSettingsViewController *)controller;
+ (void)indexMenu:(YTSettingsSectionController *)menu inSearch:(YTSearchableSettingsViewController *)search;
@end
