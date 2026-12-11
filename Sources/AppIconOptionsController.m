#import "AppIconOptionsController.h"
#import "uYouPlus.h"
#import "UYTLog.h"
#import <notify.h>

static NSString *const kPrefDomain = @"com.arichornlover.uYouEnhanced";
static NSString *const kPrefEnableIconOverride = @"appIconCustomization_enabled";
static NSString *const kPrefIconName = @"customAppIcon_name";
static NSString *const kPrefNotifyName = @"com.arichornlover.uYouEnhanced.prefschanged";

static UIFont *YTFont(CGFloat size, NSString *weight) {
    UIFont *font = [UIFont fontWithName:[NSString stringWithFormat:@"YTSans-%@", weight] size:size];
    if (font) return font;
    UIFontWeight sysWeight = UIFontWeightRegular;
    if ([weight isEqualToString:@"Bold"]) sysWeight = UIFontWeightBold;
    else if ([weight isEqualToString:@"Medium"]) sysWeight = UIFontWeightMedium;
    else if ([weight isEqualToString:@"Semibold"]) sysWeight = UIFontWeightSemibold;
    return [UIFont systemFontOfSize:size weight:sysWeight];
}
static UIImage *YTDefaultAppIcon(void) {
    NSDictionary *mainInfo = [[NSBundle mainBundle] infoDictionary];
    NSDictionary *primary = mainInfo[@"CFBundleIcons"][@"CFBundlePrimaryIcon"];
    NSArray *files = primary[@"CFBundleIconFiles"];
    for (NSString *name in files) {
        for (NSString *suffix in @[@"", @"@2x", @"@3x"]) {
            UIImage *img = [UIImage imageNamed:[name stringByAppendingString:suffix]];
            if (img) return img;
        }
    }
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"];
    NSBundle *bundle = bundlePath ? [NSBundle bundleWithPath:bundlePath] : [NSBundle mainBundle];
    UIImage *logo = [UIImage imageNamed:@"youtube_logo.png" inBundle:bundle compatibleWithTraitCollection:nil];
    if (logo) return logo;
    return [UIImage systemImageNamed:@"play.rectangle.fill"];
}

static NSString *UYTIconFilePath(NSString *name) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"];
    if (bundlePath.length) {
        NSString *inBundle = [[[bundlePath stringByAppendingPathComponent:@"AppIcons"] stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"png"];
        if ([fm fileExistsAtPath:inBundle]) return inBundle;
    }
    NSString *fallback = [[@"/Library/Application Support/uYouEnhanced/AppIcons" stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"png"];
    if ([fm fileExistsAtPath:fallback]) return fallback;
    return nil;
}

static BOOL UYTIconSpecOK(NSString *name, NSString **reasonOut) {
    NSString *path = UYTIconFilePath(name);
    if (!path) {
        if (reasonOut) *reasonOut = @"no PNG found in uYouPlus.bundle/AppIcons";
        return NO;
    }
    CGImageRef cg = [UIImage imageWithContentsOfFile:path].CGImage;
    if (!cg) {
        if (reasonOut) *reasonOut = @"PNG is unreadable";
        return NO;
    }
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (w != 1024 || h != 1024) {
        if (reasonOut) *reasonOut = [NSString stringWithFormat:@"%zux%zu px, iOS requires exactly 1024x1024", w, h];
        return NO;
    }
    CGImageAlphaInfo alpha = CGImageGetAlphaInfo(cg);
    if (alpha != kCGImageAlphaNone && alpha != kCGImageAlphaNoneSkipFirst && alpha != kCGImageAlphaNoneSkipLast) {
        if (reasonOut) *reasonOut = [NSString stringWithFormat:@"alpha channel %d, iOS requires an opaque icon", (int)alpha];
        return NO;
    }
    return YES;

static NSString *const kSectionClassic = @"kSectionClassic";
static NSString *const kSectionPremium = @"kSectionPremium";
static NSString *const kSectionCustom = @"kSectionCustom";

static NSString *const kSectionClassicTitle = @"CLASSIC";
static NSString *const kSectionPremiumTitle = @"PREMIUM";
static NSString *const kSectionCustomTitle = @"CUSTOM";

static NSArray<NSString *> *const kClassicIconNames = @[@"default", @"_2007", @"_2012", @"_2013"];
static NSArray<NSString *> *const kPremiumIconNames = @[@"premium1", @"premium2", @"premium3", @"premium4", @"premium5"];
static NSArray<NSString *> *const kCustomIconNames = @[@"custom1", @"custom2", @"custom3", @"custom4", @"custom5"];

// YouTube 21.49 ships seven icons of its own for Premium members. These are the ones uYouEnhanced doesn't
// already have something like (icon6 is the classic logo, icon7 the old TV), with names for the picker.
static NSDictionary<NSString *, NSString *> *UYTYouTubeIcons(void) {
    return @{@"icon1": @"Neon", @"icon2": @"Paint", @"icon3": @"Glass", @"icon4": @"Fluffy", @"icon5": @"Watercolor"};
}

@interface AppIconOptionsController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (strong, nonatomic) UICollectionView *collectionView;
@property (strong, nonatomic) NSArray<NSString *> *appIcons;
@property (assign, nonatomic) NSInteger selectedIconIndex;
@property (strong, nonatomic) NSArray<NSString *> *sectionIconNames[3];
@end

@implementation UIImage (CustomImages)

+ (UIImage *)customBackButtonImage {
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"];
    NSBundle *bundle = [NSBundle bundleWithPath:bundlePath] ?: [NSBundle mainBundle];
    return [UIImage imageNamed:@"Back.png" inBundle:bundle compatibleWithTraitCollection:nil];
}

@end

@implementation AppIconOptionsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = LOC(@"CHANGE_APP_ICON");
    self.view.backgroundColor = [self ytBackgroundColor];

    [self.navigationController.navigationBar setTitleTextAttributes:@{
        NSFontAttributeName: YTFont(22, @"Bold"),
        NSForegroundColorAttributeName: [UIColor labelColor]
    }];

    NSDictionary *mainInfo = [[NSBundle mainBundle] infoDictionary];
    NSDictionary *iconsDict = mainInfo[@"CFBundleIcons"];
    NSDictionary *altDict = [iconsDict objectForKey:@"CFBundleAlternateIcons"];
    NSDictionary *altDictPad = [mainInfo[@"CFBundleIcons~ipad"] objectForKey:@"CFBundleAlternateIcons"];
    NSMutableSet *registered = [NSMutableSet set];
    NSMutableSet *declaredWithIconName = [NSMutableSet set];
    for (NSString *k in altDict) {
        [registered addObject:k];
        if ([altDict[k] isKindOfClass:[NSDictionary class]] && altDict[k][@"CFBundleIconName"]) {
            [declaredWithIconName addObject:k];
        }
    }
    for (NSString *k in altDictPad) {
        [registered addObject:k];
        if ([altDictPad[k] isKindOfClass:[NSDictionary class]] && altDictPad[k][@"CFBundleIconName"]) {
            [declaredWithIconName addObject:k];
        }
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"];
    NSMutableArray *iconDirs = [NSMutableArray array];
    if (bundlePath.length) [iconDirs addObject:[bundlePath stringByAppendingPathComponent:@"AppIcons"]];
    [iconDirs addObject:@"/Library/Application Support/uYouEnhanced/AppIcons"];
    // YouTube's own icons only need to be declared for this kind of device and be in the app.
    NSDictionary *altHere = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? altDictPad : altDict;
    NSMutableArray *youtubeIcons = [NSMutableArray array];
    for (NSString *k in [UYTYouTubeIcons().allKeys sortedArrayUsingSelector:@selector(compare:)])
        if (altHere[k] && [UIImage imageNamed:k]) [youtubeIcons addObject:k];
    [registered minusSet:[NSSet setWithArray:[UYTYouTubeIcons().allKeys arrayByAddingObjectsFromArray:@[@"icon6", @"icon7"]]]];

    NSMutableSet *candidates = [registered mutableCopy];
    for (NSString *dir in iconDirs)
        for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil] ?: @[])
            if ([f.pathExtension.lowercaseString isEqualToString:@"png"]) [candidates addObject:[f stringByDeletingPathExtension]];

    NSMutableSet *kept = [NSMutableSet set];
    NSMutableDictionary *drops = [NSMutableDictionary dictionary];
    for (NSString *k in candidates) {
        NSString *reason = nil;
        if (![registered containsObject:k])
            reason = @"not declared in the main bundle CFBundleAlternateIcons";
        else if (![declaredWithIconName containsObject:k])
            reason = @"declared without CFBundleIconName (iOS rejects it with OSStatus -54)";
        else if (!UYTIconSpecOK(k, &reason)) { }
        if (reason.length) drops[reason] = @([drops[reason] integerValue] + 1);
        else [kept addObject:k];
    }
    NSUInteger scannedBeforePrune = [candidates count];
    NSUInteger keptCount = [kept count];
    for (NSString *bucket in drops)
        UYTDebugWarn(@"[uYouEnhanced] AppIcon prune: dropped %@ -> %@", drops[bucket], bucket);
    UYTDebugInfo(@"[uYouEnhanced] AppIcon picker: %lu candidates, %lu usable (dropped %lu that iOS rejects with OSStatus -54)",
                 (unsigned long)scannedBeforePrune, (unsigned long)keptCount,
                 (unsigned long)(scannedBeforePrune - keptCount));
    if (keptCount == 0 && scannedBeforePrune)
        UYTDebugErr(@"[uYouEnhanced] AppIcon: nothing usable. iOS only accepts alternate icons declared in the main app Info.plist CFBundleAlternateIcons, as 1024x1024 opaque PNGs inside the main bundle.");
    NSArray *alternateAll = [kept allObjects];
    self.appIcons = [youtubeIcons arrayByAddingObjectsFromArray:[alternateAll sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]];

    // Set up section icon names for the three thematic sections
    self.sectionIconNames[0] = @[@"default", @"_2007", @"_2012", @"_2013"]; // CLASSIC
    self.sectionIconNames[1] = @[@"premium1", @"premium2", @"premium3", @"premium4", @"premium5"]; // PREMIUM
    self.sectionIconNames[2] = @[@"custom1", @"custom2", @"custom3", @"custom4", @"custom5"]; // CUSTOM

    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", kPrefDomain]] ?: @{};
    NSString *saved = prefs[kPrefIconName];
    self.selectedIconIndex = saved ? [self.appIcons indexOfObject:saved] : -1;

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 16;
    layout.minimumLineSpacing = 28;
    layout.sectionInset = UIEdgeInsetsMake(20, 20, 28, 20);

    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collectionView.backgroundColor = UIColor.clearColor;
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    [self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"tile"];
    [self.view addSubview:self.collectionView];
    self.collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.collectionView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)self.collectionView.collectionViewLayout;
    CGFloat width = self.collectionView.bounds.size.width - layout.sectionInset.left - layout.sectionInset.right;
    NSUInteger columns = MAX(3, MIN(6, (NSUInteger)(width / 140.0)));
    CGFloat spacing = layout.minimumInteritemSpacing * (columns - 1);
    CGFloat side = floorf((width - spacing) / columns);
    CGSize newSize = CGSizeMake(side, side + 34);
    if (!CGSizeEqualToSize(layout.itemSize, newSize)) {
        layout.itemSize = newSize;
        [layout invalidateLayout];
    }
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv {
    return 3; // CLASSIC, PREMIUM, CUSTOM
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    // Section 0 (CLASSIC): default + _2007, _2012, _2013 = 4 items
    // Section 1 (PREMIUM): 5 premium icons
    // Section 2 (CUSTOM): 5 custom icons
    if (section == 0) return 4; // default + 3 classic years
    return 5; // 5 icons per section
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"tile" forIndexPath:indexPath];
    [[cell.contentView subviews] makeObjectsPerformSelector:@selector(removeFromSuperview)];

    NSInteger section = indexPath.section;
    NSInteger itemInSection = indexPath.item;

    // Determine if this is the default icon (only in CLASSIC section, first item)
    BOOL isDefault = (section == 0 && itemInSection == 0);
    NSString *iconName = nil;
    BOOL selected;

    if (isDefault) {
        iconName = nil;
        selected = (self.selectedIconIndex == -1);
    } else if (section == 0) {
        // CLASSIC section: items 1-3 = _2007, _2012, _2013
        iconName = kClassicIconNames[itemInSection - 1];
        selected = (self.selectedIconIndex == itemInSection - 1);
    } else if (section == 1) {
        // PREMIUM section: items 0-4 = premium1-5
        iconName = kPremiumIconNames[itemInSection];
        selected = (self.selectedIconIndex == (4 + itemInSection));
    } else {
        // CUSTOM section: items 0-4 = custom1-5
        iconName = kCustomIconNames[itemInSection];
        selected = (self.selectedIconIndex == (9 + itemInSection));
    }

    CGFloat tileSize = cell.contentView.bounds.size.width;
    UIView *tileView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tileSize, tileSize)];
    tileView.backgroundColor = [self ytTileColor];
    tileView.layer.cornerRadius = 20;
    tileView.layer.cornerCurve = kCACornerCurveContinuous;
    tileView.clipsToBounds = YES;
    [cell.contentView addSubview:tileView];

    UIImageView *preview = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, tileSize - 32, tileSize - 32)];
    preview.contentMode = UIViewContentModeScaleAspectFill;
    preview.clipsToBounds = YES;
    preview.layer.cornerRadius = 14;
    preview.layer.cornerCurve = kCACornerCurveContinuous;

    UIImage *img = nil;
    if (isDefault) {
        img = YTDefaultAppIcon();
    } else {
        NSString *path = UYTIconFilePath(iconName);
        UIImage *full = path ? [UIImage imageWithContentsOfFile:path] : nil;
        if (full) {
            CGSize box = CGSizeMake(tileSize - 32, tileSize - 32);
            UIGraphicsBeginImageContextWithOptions(box, NO, 1.0);
            [[UIColor blackColor] setFill];
            UIRectFill(CGRectMake(0, 0, box.width, box.height));
            [full drawInRect:CGRectMake(0, 0, box.width, box.height)];
            img = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
        }
    }
    preview.image = img ?: [UIImage systemImageNamed:@"photo"];
    preview.tintColor = [UIColor secondaryLabelColor];
    [tileView addSubview:preview];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, tileSize + 8, cell.contentView.bounds.size.width, 20)];
    if (isDefault) {
        label.text = LOC(@"DEFAULT");
    } else {
        label.text = iconName;
    }
    label.font = YTFont(13, @"Medium");
    label.textColor = [UIColor labelColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    [cell.contentView addSubview:label];

    if (selected) {
        UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(tileSize - 30, 10, 22, 22)];
        badge.backgroundColor = [UIColor systemBlueColor];
        badge.layer.cornerRadius = 11;
        [tileView addSubview:badge];
        UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIFontWeightBold]]];
        check.tintColor = UIColor.whiteColor;
        check.frame = badge.bounds;
        check.center = badge.center;
        [tileView addSubview:check];
    }
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [cv deselectItemAtIndexPath:indexPath animated:YES];

    NSInteger section = indexPath.section;
    NSInteger itemInSection = indexPath.item;

    // Determine the icon name based on section and item
    NSString *iconName = nil;
    BOOL isDefault = (section == 0 && itemInSection == 0);

    if (isDefault) {
        // Default icon - reset to default
        iconName = nil;
    } else if (section == 0) {
        // CLASSIC section: _2007, _2012, _2013
        iconName = kClassicIconNames[itemInSection - 1];
    } else if (section == 1) {
        // PREMIUM section: premium1-5
        iconName = kPremiumIconNames[itemInSection];
    } else {
        // CUSTOM section: custom1-5
        iconName = kCustomIconNames[itemInSection];
    }

    NSString *prefsPath = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", kPrefDomain];
    NSMutableDictionary *prefs = [[NSMutableDictionary alloc] initWithContentsOfFile:prefsPath] ?: [NSMutableDictionary dictionary];
    NSInteger previousIndex = self.selectedIconIndex;
    NSString *previousPrefIcon = prefs[kPrefIconName];
    BOOL previousEnabled = [prefs[kPrefEnableIconOverride] boolValue];
    prefs[kPrefEnableIconOverride] = @(YES);
    prefs[kPrefIconName] = iconName ?: @"";
    [prefs writeToFile:prefsPath atomically:YES];
    notify_post([kPrefNotifyName UTF8String]);

    // Calculate selected icon index
    if (isDefault) {
        self.selectedIconIndex = -1;
    } else if (section == 0) {
        self.selectedIconIndex = itemInSection - 1;
    } else if (section == 1) {
        self.selectedIconIndex = (4 + itemInSection); // 4 classic icons + itemInSection
    } else {
        self.selectedIconIndex = (9 + itemInSection); // 4 classic + 5 premium + itemInSection
    }
    [cv reloadData];

    if (@available(iOS 10.3, *)) {
        if ([[UIApplication sharedApplication] respondsToSelector:@selector(setAlternateIconName:completionHandler:)]) {
            BOOL resetting = (iconName.length == 0);
            NSString *label = resetting ? @"<default>" : iconName;
            UYTDebugInfo(@"[uYouEnhanced] applying alternate icon %@", label);
            [[UIApplication sharedApplication] setAlternateIconName:iconName completionHandler:^(NSError * _Nullable error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (error) {
                        UYTDebugWarn(@"[uYouEnhanced] icon '%@' rejected (OSStatus %ld): %@", label, (long)error.code, error.localizedDescription);
                        if (error.code == -54) {
                            UYTDebugErr(@"[uYouEnhanced] OSStatus -54 means IconServices could not find the icon resource. The installed Info.plist must declare BOTH CFBundleIconFiles and CFBundleIconName for '%@'; rebuild with the current workflow.", label);
                        }
                        // The system kept the previous icon, so undo the optimistic
                        // selection instead of showing an icon that was not applied.
                        self.selectedIconIndex = previousIndex;
                        NSMutableDictionary *rollback = [[NSMutableDictionary alloc] initWithContentsOfFile:prefsPath] ?: [NSMutableDictionary dictionary];
                        if ([previousPrefIcon isKindOfClass:[NSString class]] && previousPrefIcon.length) {
                            rollback[kPrefIconName] = previousPrefIcon;
                            rollback[kPrefEnableIconOverride] = @YES;
                        } else {
                            [rollback removeObjectForKey:kPrefIconName];
                            rollback[kPrefEnableIconOverride] = @(previousEnabled);
                        }
                        [rollback writeToFile:prefsPath atomically:YES];
                        notify_post([kPrefNotifyName UTF8String]);
                        [cv reloadData];
                        [self showAlertWithTitle:LOC(@"FAILED") message:error.localizedDescription];
                    } else {
                        UYTDebugInfo(@"[uYouEnhanced] alternate icon applied: %@", label);
                    }
                });
            }];
        } else {
            UYTDebugErr(@"[uYouEnhanced] setAlternateIconName:completionHandler: unavailable - icon not applied");
        }
    }
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:LOC(@"OK") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)back {
    [self.navigationController popViewControllerAnimated:YES];
}

#pragma mark - YouTube theme support

- (UIColor *)ytBackgroundColor {
    if (APP_THEME_IDX == 2) return [UIColor blackColor];
    return [UIColor systemGroupedBackgroundColor];
}

- (UIColor *)ytTileColor {
    if (APP_THEME_IDX == 2) return [UIColor colorWithWhite:0.13 alpha:1.0];
    return [UIColor secondarySystemGroupedBackgroundColor];
}

@end

