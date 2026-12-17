#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Issue #945: stop iSponsorBlock's in-player button toggle from resetting itself.
static NSString * const UYISBInPlayerButtonKey = @"showButtonsInPlayer";
static char UYISBChangedSettingKey;

@interface SponsorBlockSettingsController : UIViewController
@property (nonatomic, strong) NSMutableDictionary *settings;
@property (nonatomic, copy) NSString *settingsPath;
@property (nonatomic, strong) UITableView *tableView;
- (void)switchToggled:(UISwitch *)sender;
- (void)enabledSwitchToggled:(UISwitch *)sender;
- (void)categorySegmentSelected:(UISegmentedControl *)sender;
- (void)textFieldDidEndEditing:(UITextField *)textField;
- (void)writeSettings;
@end

static NSArray *UYISBSwitchNames(void) {
    return @[
        @"showSkipNotice", UYISBInPlayerButtonKey, @"hideStartEndButtonInPlayer",
        @"showModifiedTime", @"skipAudioNotification", @"enableSkipCountTracking",
    ];
}

static NSMutableDictionary *UYISBDiskSettings(NSString *path) {
    if (path.length == 0) return nil;
    return [NSMutableDictionary dictionaryWithContentsOfFile:path];
}

static NSString *UYISBChangedKeyForSwitch(SponsorBlockSettingsController *controller, UISwitch *sender) {
    UITableViewCell *cell = (UITableViewCell *)sender.superview;
    NSIndexPath *indexPath = [controller.tableView indexPathForCell:cell];
    if (!indexPath || indexPath.section < 15 || indexPath.section > 20) return nil;

    NSArray *names = UYISBSwitchNames();
    NSUInteger index = indexPath.section - 15;
    return index < names.count ? names[index] : nil;
}

%group UYISBPersistence
%hook SponsorBlockSettingsController
- (void)viewDidLoad {
    %orig;

    NSMutableDictionary *diskSettings = UYISBDiskSettings(self.settingsPath);
    if (!diskSettings) return;

    NSMutableDictionary *merged = [diskSettings mutableCopy];
    if ([self.settings isKindOfClass:[NSDictionary class]]) {
        [merged addEntriesFromDictionary:self.settings];
    }
    id savedValue = diskSettings[UYISBInPlayerButtonKey];
    if (savedValue) {
        merged[UYISBInPlayerButtonKey] = savedValue;
    }
    self.settings = merged;
}

- (void)switchToggled:(UISwitch *)sender {
    NSString *key = UYISBChangedKeyForSwitch(self, sender);
    objc_setAssociatedObject(self, &UYISBChangedSettingKey, key ?: @"", OBJC_ASSOCIATION_COPY_NONATOMIC);
    %orig;
}

- (void)enabledSwitchToggled:(UISwitch *)sender {
    objc_setAssociatedObject(self, &UYISBChangedSettingKey, @"enabled", OBJC_ASSOCIATION_COPY_NONATOMIC);
    %orig;
}

- (void)categorySegmentSelected:(UISegmentedControl *)sender {
    objc_setAssociatedObject(self, &UYISBChangedSettingKey, @"categorySettings", OBJC_ASSOCIATION_COPY_NONATOMIC);
    %orig;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    objc_setAssociatedObject(self, &UYISBChangedSettingKey, @"textField", OBJC_ASSOCIATION_COPY_NONATOMIC);
    %orig;
}

- (void)writeSettings {
    NSString *changedKey = objc_getAssociatedObject(self, &UYISBChangedSettingKey);
    if (![changedKey isEqualToString:UYISBInPlayerButtonKey]) {
        NSDictionary *diskSettings = UYISBDiskSettings(self.settingsPath);
        id savedValue = diskSettings[UYISBInPlayerButtonKey];
        if (savedValue && [self.settings isKindOfClass:[NSMutableDictionary class]]) {
            [self.settings setObject:savedValue forKey:UYISBInPlayerButtonKey];
        }
    }

    %orig;
    objc_setAssociatedObject(self, &UYISBChangedSettingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
%end
%end

%ctor {
    if (objc_getClass("SponsorBlockSettingsController")) {
        %init(UYISBPersistence);
    }
}
