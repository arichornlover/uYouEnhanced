#import "UYTFileSize.h"
#import "RootOptionsController.h"
#import "AppIconOptionsController.h"
#import "ColourOptionsController.h"
#import "ColourOptionsController2.h"
#import "uYouEnhanced.h"
#import <objc/message.h>
#import <objc/runtime.h>

// This menu is our own controller, so YouTube's palette never reaches it.
// Resolve the same keys AppIconOptionsController uses so both screens match.
static UIColor *ROTStoredColor(NSString *key) {
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        id raw = [defaults objectForKey:key];
        if ([raw isKindOfClass:[UIColor class]]) return raw;
        if (![raw isKindOfClass:[NSData class]] || [(NSData *)raw length] == 0) return nil;

        NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:raw error:nil];
        unarchiver.requiresSecureCoding = NO;
        id decoded = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarchiver finishDecoding];
        return [decoded isKindOfClass:[UIColor class]] ? decoded : nil;
    } @catch (NSException *exception) {
        return nil;
    }
}

static CGFloat ROTLuminance(UIColor *color) {
    if (!color) return 0.5;
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
    CGFloat white = 0.0;
    if ([color getWhite:&white alpha:&a]) return white;
    return 0.5;
}

static UIColor *ROTMixColor(UIColor *base, UIColor *other, CGFloat amount) {
    CGFloat r1 = 0.0, g1 = 0.0, b1 = 0.0, a1 = 1.0;
    CGFloat r2 = 0.0, g2 = 0.0, b2 = 0.0, a2 = 1.0;
    if (![base getRed:&r1 green:&g1 blue:&b1 alpha:&a1]) return base;
    if (![other getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) return base;
    amount = MAX(0.0, MIN(1.0, amount));
    return [UIColor colorWithRed:r1 + (r2 - r1) * amount
                           green:g1 + (g2 - g1) * amount
                            blue:b1 + (b2 - b1) * amount
                           alpha:a1];
}

static UIFont *ROTTitleFont(CGFloat size) {
    UIFont *font = [UIFont fontWithName:@"YTSans-Bold" size:size];
    return font ?: [UIFont systemFontOfSize:size weight:UIFontWeightBold];
}

static UIVisualEffect *UYTLiquidGlassEffect(void) {
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (glassClass == nil) {
        return nil;
    }
    UIVisualEffect *glass = nil;
    SEL factory = NSSelectorFromString(@"effectWithStyle:");
    if ([glassClass respondsToSelector:factory]) {
        glass = ((UIVisualEffect *(*)(id, SEL, NSInteger))objc_msgSend)(glassClass, factory, 0);
    }

    if (glass == nil) {
        glass = [[glassClass alloc] init];
    }
    if (glass == nil) {
        return nil;
    }

    if ([glass respondsToSelector:NSSelectorFromString(@"setIsInteractive:")]) {
        [glass setValue:@YES forKey:@"isInteractive"];
    }

    return glass;
}

@interface RootOptionsController ()

@property (strong, nonatomic) UIButton *backButton;
@property (assign, nonatomic) UIUserInterfaceStyle pageStyle;
@property (strong, nonatomic) UIView *floatingTabBar;
@property (copy, nonatomic) NSArray<UIButton *> *floatingTabBarButtons;
@property (strong, nonatomic) UIColor *cachedCustomThemeColor;
@property (assign, nonatomic) BOOL resolvedCustomThemeColor;
@property (strong, nonatomic) UIColor *cachedAccentColor;
@property (assign, nonatomic) BOOL resolvedAccentColor;

@end

@implementation RootOptionsController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = LOC(@"UYOUENHANCED_ESSENTIAL_MENU");

    if (@available(iOS 18.0, *)) {
        self.navigationController.navigationBar.prefersLargeTitles = YES;
    }

    [self setupBackButton];
    [self setupTableView];
    [self uyt_applyThemeColors];
}

- (void)setupBackButton {
    self.backButton = [UIButton buttonWithType:UIButtonTypeSystem];
    NSBundle *backIcon = [NSBundle bundleWithPath:[[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"]];
    UIImage *backImage = [UIImage imageNamed:@"Back.png" inBundle:backIcon compatibleWithTraitCollection:nil];
    backImage = [self resizeImage:backImage newSize:CGSizeMake(24, 24)];
    backImage = [backImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self.backButton setTintColor:[UIColor systemBlueColor]];
    [self.backButton setImage:backImage forState:UIControlStateNormal];
    [self.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    UIBarButtonItem *customBackButton = [[UIBarButtonItem alloc] initWithCustomView:self.backButton];
    self.navigationItem.leftBarButtonItem = customBackButton;
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    if (@available(iOS 18.0, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }

    if (@available(iOS 18.0, *)) {
        [self setupFloatingTabBar];
    }
}

- (void)setupFloatingTabBar {
    UIVisualEffect *glass = UYTLiquidGlassEffect();

    UIView *pill = nil;
    UIView *host = nil;
    if (glass != nil) {
        UIVisualEffectView *glassView = [[UIVisualEffectView alloc] initWithEffect:glass];
        pill = glassView;
        host = glassView.contentView;
    } else {
        pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 280, 52)];
        pill.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        host = pill;
    }

    self.floatingTabBar = pill;

    pill.layer.cornerRadius = 26;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.layer.shadowColor = UIColor.blackColor.CGColor;
    pill.layer.shadowOpacity = 0.18;
    pill.layer.shadowRadius = 12;
    pill.layer.shadowOffset = CGSizeMake(0, 4);

    NSArray *icons = @[@"slider.horizontal.3", @"drop.fill", @"app.badge", @"trash"];
    NSArray *actions = @[@"openThemeColor", @"openTintColor", @"openAppIcon", @"clearCacheTapped"];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    CGFloat pillWidth = 280.0;
    CGFloat bw = pillWidth / icons.count;
    for (NSUInteger i = 0; i < icons.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(bw * i, 0, bw, 52);
        [b setImage:[UIImage systemImageNamed:icons[i]] forState:UIControlStateNormal];
        b.tintColor = [UIColor labelColor];
        [b addTarget:self action:NSSelectorFromString(actions[i]) forControlEvents:UIControlEventTouchUpInside];
        [host addSubview:b];
        [buttons addObject:b];
    }
    self.floatingTabBarButtons = buttons;

    [self.view addSubview:pill];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [pill.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [pill.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [pill.widthAnchor constraintEqualToConstant:pillWidth],
        [pill.heightAnchor constraintEqualToConstant:52]
    ]];
}

- (void)updateFloatingTabBarColors {
    if (!self.floatingTabBar) return;
    // A UIGlassEffect already provides its own material; only the plain fallback
    // pill needs a solid fill. Icons follow the theme text color either way.
    if (![self.floatingTabBar isKindOfClass:[UIVisualEffectView class]]) {
        self.floatingTabBar.backgroundColor = [self ytTileColor];
    }
    UIColor *tint = [self ytTextColor];
    for (UIButton *button in self.floatingTabBarButtons) button.tintColor = tint;
}

- (void)openThemeColor {
    ColourOptionsController *vc = [[ColourOptionsController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openTintColor {
    ColourOptionsController2 *vc = [[ColourOptionsController2 alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openAppIcon {
    AppIconOptionsController *vc = [[AppIconOptionsController alloc] init];
    if (self.navigationController) {
        [self.navigationController pushViewController:vc animated:YES];
    } else {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationFormSheet;
        [self presentViewController:nav animated:YES completion:nil];
    }
}

- (void)clearCacheTapped {
    [self tableView:self.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
}

- (UIImage *)resizeImage:(UIImage *)image newSize:(CGSize)newSize {
    UIGraphicsBeginImageContextWithOptions(newSize, NO, [UIScreen mainScreen].scale);
    [image drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *newImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return newImage;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (section == 0) ? 3 : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *CellIdentifier = @"RootTableViewCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:CellIdentifier];

    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:CellIdentifier];
    }

    [self configureCell:cell atIndexPath:indexPath];
    return cell;
}

- (void)configureCell:(UITableViewCell *)cell atIndexPath:(NSIndexPath *)indexPath {
    cell.textLabel.adjustsFontSizeToFitWidth = YES;
    cell.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightRegular];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    BOOL isPortrait = UIDevice.currentDevice.orientation == UIDeviceOrientationPortrait;
    BOOL isPhone = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Custom Theme Color";
            cell.detailTextLabel.text = isPortrait && isPhone ? @"" : @"Go to Dark Mode settings → Custom Dark Mode";
            cell.imageView.image = [UIImage systemImageNamed:@"slider.horizontal.3"];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Custom Tint Color";
            cell.detailTextLabel.text = isPortrait && isPhone ? @"" : @"Enable LowContrastMode → Custom";
            cell.imageView.image = [UIImage systemImageNamed:@"drop.fill"];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = LOC(@"CHANGE_APP_ICON");
            cell.detailTextLabel.text = isPortrait && isPhone ? @"" : @"Premium, Classic & Custom icons";
            cell.imageView.image = [UIImage systemImageNamed:@"app.badge"];
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Clear Cache";
            cell.detailTextLabel.text = [self getCacheSize];
            cell.imageView.image = [UIImage systemImageNamed:@"trash"];
            cell.accessoryType = UITableViewCellAccessoryNone;
        }
    }

    [self applyColorSchemeForCell:cell];
}

- (void)applyColorSchemeForCell:(UITableViewCell *)cell {
    cell.backgroundColor = [self ytTileColor];
    cell.textLabel.textColor = [self ytTextColor];
    cell.detailTextLabel.textColor = [self ytDetailTextColor];
    cell.imageView.tintColor = [self ytAccentColor];
}

- (NSString *)getCacheSize {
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

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            ColourOptionsController *vc = [[ColourOptionsController alloc] init];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
            nav.modalPresentationStyle = UIModalPresentationFormSheet;
            [self presentViewController:nav animated:YES completion:nil];
        } else if (indexPath.row == 1) {
            ColourOptionsController2 *vc = [[ColourOptionsController2 alloc] init];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
            nav.modalPresentationStyle = UIModalPresentationFormSheet;
            [self presentViewController:nav animated:YES completion:nil];
        } else if (indexPath.row == 2) {
            AppIconOptionsController *vc = [[AppIconOptionsController alloc] init];
            if (self.navigationController) {
                [self.navigationController pushViewController:vc animated:YES];
            } else {
                UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
                nav.modalPresentationStyle = UIModalPresentationFormSheet;
                [self presentViewController:nav animated:YES completion:nil];
            }
        }
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        UIActivityIndicatorView *indicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        indicator.color = [self ytTextColor];
        [indicator startAnimating];
        UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
        cell.accessoryView = indicator;

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSString *cachePath = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            [[NSFileManager defaultManager] removeItemAtPath:cachePath error:nil];

            dispatch_async(dispatch_get_main_queue(), ^{
                [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:0 inSection:1]] withRowAnimation:UITableViewRowAnimationNone];
            });
        });
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!self.isViewLoaded) return;
    [self uyt_applyThemeColors];
}

#pragma mark - YouTube theme support

- (void)uyt_applyThemeColors {
    self.resolvedCustomThemeColor = NO;
    self.cachedCustomThemeColor = nil;
    self.resolvedAccentColor = NO;
    self.cachedAccentColor = nil;

    UIColor *background = [self ytBackgroundColor];
    self.view.backgroundColor = background;
    self.tableView.backgroundColor = background;

    [self.navigationController.navigationBar setTitleTextAttributes:@{
        NSFontAttributeName: ROTTitleFont(22.0),
        NSForegroundColorAttributeName: [self ytTextColor]
    }];
    self.navigationController.navigationBar.largeTitleTextAttributes = @{
        NSFontAttributeName: ROTTitleFont(34.0),
        NSForegroundColorAttributeName: [self ytTextColor]
    };

    self.backButton.tintColor = [self ytAccentColor];
    [self updateFloatingTabBarColors];
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        [self applyColorSchemeForCell:cell];
    }
}

- (UIColor *)ytCustomThemeColor {
    // Theme 3 is YouTube's "Custom Dark" mode. It is the only theme whose color
    // is stored in kCustomThemeColor; themes 0/1/2 keep YouTube's own palette.
    if (!self.resolvedCustomThemeColor) {
        self.resolvedCustomThemeColor = YES;
        self.cachedCustomThemeColor = (APP_THEME_IDX == 3) ? ROTStoredColor(@"kCustomThemeColor") : nil;
    }
    return self.cachedCustomThemeColor;
}

- (UIColor *)ytBackgroundColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) return custom;
    if (APP_THEME_IDX == 2) return [UIColor blackColor];
    if (APP_THEME_IDX == 1) return [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0];
    return [UIColor systemBackgroundColor];
}

- (UIColor *)ytTileColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) {
        // Keep the inset-grouped cells just distinct enough from the background.
        return ROTLuminance(custom) < 0.5 ? ROTMixColor(custom, [UIColor whiteColor], 0.10)
                                          : ROTMixColor(custom, [UIColor blackColor], 0.06);
    }
    if (APP_THEME_IDX == 2) return [UIColor colorWithWhite:0.13 alpha:1.0];
    if (APP_THEME_IDX == 1) return [UIColor colorWithWhite:0.20 alpha:1.0];
    return [UIColor secondarySystemGroupedBackgroundColor];
}

- (UIColor *)ytTextColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) {
        return ROTLuminance(custom) < 0.55 ? [UIColor colorWithWhite:0.96 alpha:1.0]
                                           : [UIColor colorWithWhite:0.08 alpha:1.0];
    }
    if (APP_THEME_IDX == 1 || APP_THEME_IDX == 2) return [UIColor colorWithWhite:0.96 alpha:1.0];
    return [UIColor labelColor];
}

- (UIColor *)ytDetailTextColor {
    return [[self ytTextColor] colorWithAlphaComponent:0.65];
}

- (UIColor *)ytAccentColor {
    if (!self.resolvedAccentColor) {
        self.resolvedAccentColor = YES;
        self.cachedAccentColor = ROTStoredColor(@"kCustomUIColor");
    }
    return self.cachedAccentColor ?: [UIColor systemBlueColor];
}

@end

@implementation RootOptionsController (Privates)

- (void)back {
    [self.navigationController popViewControllerAnimated:YES];
}

@end