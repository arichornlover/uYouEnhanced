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
}

// YouTube 21.49 ships seven icons of its own: icon1-5 are Premium themes, while icon6 (2013) and icon7 (2007) go into Classic.
static NSDictionary<NSString *, NSString *> *UYTYouTubeIcons(void) {
    return @{
        @"icon1": @"Neon", @"icon2": @"Paint", @"icon3": @"Glass",
        @"icon4": @"Fluffy", @"icon5": @"Watercolor",
        @"icon6": @"Classic", @"icon7": @"Retro TV"
    };
}

static UIColor *UYTThemeColor(NSString *key, UIColor *fallback) {
    @try {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        if (![ud boolForKey:@"kCustomThemeEnabled"]) return fallback;
        id raw = [ud objectForKey:key];
        if ([raw isKindOfClass:[UIColor class]]) return raw;
        if ([raw isKindOfClass:[NSData class]]) {
            NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:raw error:nil];
            unarchiver.requiresSecureCoding = NO;
            UIColor *color = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
            [unarchiver finishDecoding];
            if ([color isKindOfClass:[UIColor class]]) return color;
        }
    } @catch (NSException *e) { }
    return fallback;
}

@interface AppIconOptionsController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (strong, nonatomic) UICollectionView *collectionView;
@property (strong, nonatomic) NSArray<NSDictionary *> *iconSections;
@property (copy, nonatomic) NSString *selectedIconName;
@end

@implementation UIImage (CustomImages)

+ (UIImage *)customBackButtonImage {
    NSString *bundlePath = [[NSBundle mainBundle] pathForResource:@"uYouPlus" ofType:@"bundle"];
    NSBundle *bundle = [NSBundle bundleWithPath:bundlePath] ?: [NSBundle mainBundle];
    return [UIImage imageNamed:@"Back.png" inBundle:bundle compatibleWithTraitCollection:nil];
}

@end

// iOS only says "OSStatus error -54" in the description. The reason and the check
// that refused the change are in userInfo, so show those too (#1016).
static NSString *UYTIconErrorDetails(NSError *error) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSError *e = error; [e isKindOfClass:[NSError class]] && parts.count < 4; e = e.userInfo[NSUnderlyingErrorKey]) {
        NSMutableString *part = [NSMutableString stringWithFormat:@"%@ %ld", e.domain, (long)e.code];
        id reason = e.userInfo[NSDebugDescriptionErrorKey] ?: e.userInfo[NSLocalizedFailureReasonErrorKey];
        if (reason) [part appendFormat:@": %@", reason];
        id function = e.userInfo[@"_LSFunction"] ?: e.userInfo[@"FunctionName"];
        id line = e.userInfo[@"_LSLine"] ?: e.userInfo[@"SourceFileLine"];
        if (function) [part appendFormat:@" (%@%@)", function, line ? [NSString stringWithFormat:@":%@", line] : @""];
        [parts addObject:part];
    }
    return [parts componentsJoinedByString:@"\n"];
}

@implementation AppIconOptionsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = LOC(@"CHANGE_APP_ICON");
    self.view.backgroundColor = [self ytBackgroundColor];

    [self.navigationController.navigationBar setTitleTextAttributes:@{
        NSFontAttributeName: YTFont(22, @"Bold"),
        NSForegroundColorAttributeName: [self ytTextColor]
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

    NSDictionary *altHere = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? altDictPad : altDict;
    NSSet *builtInKeys = [NSSet setWithArray:@[@"icon1", @"icon2", @"icon3", @"icon4", @"icon5", @"icon6", @"icon7"]];
    [registered minusSet:builtInKeys];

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

    // Duplicate guard set across CLASSIC, PREMIUM, and CUSTOM
    NSMutableSet *claimed = [NSMutableSet setWithSet:builtInKeys];

    // 1. CLASSIC: Default + 2007, 2012, 2013
    NSMutableArray *classic = [NSMutableArray arrayWithObject:@""];
    for (NSString *k in @[@"icon7", @"icon6", @"2007", @"2012", @"2013"]) {
        if ((altHere[k] && [UIImage imageNamed:k]) || [kept containsObject:k]) {
            [classic addObject:k];
            [claimed addObject:k];
        }
    }

    // 2. PREMIUM: Official YouTube 21.49+ Premium icons (Neon, Paint, Glass, Fluffy, Watercolor)
    NSMutableArray *premium = [NSMutableArray array];
    for (NSString *k in @[@"icon1", @"icon2", @"icon3", @"icon4", @"icon5"]) {
        if (altHere[k] && [UIImage imageNamed:k]) {
            [premium addObject:k];
            [claimed addObject:k];
        }
    }

    // 3. CUSTOM: All remaining validated custom icons (excluding Classic & Premium)
    NSPredicate *onlyCustom = [NSPredicate predicateWithBlock:^BOOL(NSString *k, id b) {
        return ![claimed containsObject:k];
    }];
    NSArray *custom = [[[kept allObjects] filteredArrayUsingPredicate:onlyCustom]
                       sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];

    NSMutableArray *sections = [NSMutableArray array];
    if (classic.count) [sections addObject:@{@"title": @"CLASSIC", @"items": classic}];
    if (premium.count) [sections addObject:@{@"title": @"PREMIUM", @"items": premium}];
    if (custom.count)  [sections addObject:@{@"title": @"CUSTOM",  @"items": custom}];
    self.iconSections = sections;

    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", kPrefDomain]] ?: @{};
    NSString *saved = prefs[kPrefIconName];
    self.selectedIconName = (saved.length > 0) ? saved : nil;

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 16;
    layout.minimumLineSpacing = 28;
    layout.sectionInset = UIEdgeInsetsMake(12, 20, 28, 20);
    layout.headerReferenceSize = CGSizeMake(0, 36);

    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collectionView.backgroundColor = UIColor.clearColor;
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    [self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"tile"];
    [self.collectionView registerClass:[UICollectionReusableView class]
            forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                   withReuseIdentifier:@"sectionHeader"];
    [self.view addSubview:self.collectionView];
    self.collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.collectionView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
}

// After layout, so the collection view already has its width. Before that it is 0, which made
// the tiles negative in size and crashed drawing their previews.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)self.collectionView.collectionViewLayout;
    CGFloat width = self.collectionView.bounds.size.width - layout.sectionInset.left - layout.sectionInset.right;
    if (width <= 0) return;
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
    return self.iconSections.count;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    NSArray *items = self.iconSections[section][@"items"];
    return items.count;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    UICollectionReusableView *header = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"sectionHeader" forIndexPath:indexPath];
    [[header subviews] makeObjectsPerformSelector:@selector(removeFromSuperview)];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 8, header.bounds.size.width - 40, 24)];
    title.text = self.iconSections[indexPath.section][@"title"];
    title.font = YTFont(14, @"Bold");
    title.textColor = [[self ytTextColor] colorWithAlphaComponent:0.75];
    [header addSubview:title];
    return header;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"tile" forIndexPath:indexPath];
    [[cell.contentView subviews] makeObjectsPerformSelector:@selector(removeFromSuperview)];

    NSArray *items = self.iconSections[indexPath.section][@"items"];
    NSString *entry = items[indexPath.item];
    BOOL isDefault = (entry.length == 0);
    NSString *name = isDefault ? nil : entry;
    BOOL selected = isDefault ? (self.selectedIconName.length == 0) : [self.selectedIconName isEqualToString:name];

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
        NSString *path = UYTIconFilePath(name);
        UIImage *full = path ? [UIImage imageWithContentsOfFile:path] : [UIImage imageNamed:name];
        CGSize box = CGSizeMake(tileSize - 32, tileSize - 32);
        if (full && box.width > 0) {
            UIGraphicsBeginImageContextWithOptions(box, NO, 1.0);
            [[UIColor blackColor] setFill];
            UIRectFill(CGRectMake(0, 0, box.width, box.height));
            [full drawInRect:CGRectMake(0, 0, box.width, box.height)];
            img = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
        }
    }
    preview.image = img ?: [UIImage systemImageNamed:@"photo"];
    preview.tintColor = [[self ytTextColor] colorWithAlphaComponent:0.5];
    [tileView addSubview:preview];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, tileSize + 8, cell.contentView.bounds.size.width, 20)];
    label.text = isDefault ? LOC(@"DEFAULT") : (UYTYouTubeIcons()[name] ?: name);
    label.font = YTFont(13, @"Medium");
    label.textColor = [self ytTextColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    [cell.contentView addSubview:label];

    if (selected) {
        UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(tileSize - 30, 10, 22, 22)];
        badge.backgroundColor = [self ytAccentColor];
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
    if (indexPath.section >= self.iconSections.count) return;
    NSArray *items = self.iconSections[indexPath.section][@"items"];
    if (indexPath.item >= items.count) {
        UYTDebugErr(@"[uYouEnhanced] icon tap out of range (section %lu, cell %lu, %lu icons) - ignoring",
                    (unsigned long)indexPath.section, (unsigned long)indexPath.item, (unsigned long)items.count);
        return;
    }

    NSString *entry = items[indexPath.item];
    BOOL isDefault = (entry.length == 0);
    NSString *iconName = isDefault ? nil : entry;

    NSString *prefsPath = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", kPrefDomain];
    NSMutableDictionary *prefs = [[NSMutableDictionary alloc] initWithContentsOfFile:prefsPath] ?: [NSMutableDictionary dictionary];
    NSString *previousSelectedName = self.selectedIconName;
    NSString *previousPrefIcon = prefs[kPrefIconName];
    BOOL previousEnabled = [prefs[kPrefEnableIconOverride] boolValue];
    prefs[kPrefEnableIconOverride] = @(YES);
    prefs[kPrefIconName] = iconName ?: @"";
    [prefs writeToFile:prefsPath atomically:YES];
    notify_post([kPrefNotifyName UTF8String]);

    self.selectedIconName = iconName;
    [cv reloadData];

    if (@available(iOS 10.3, *)) {
        if ([[UIApplication sharedApplication] respondsToSelector:@selector(setAlternateIconName:completionHandler:)]) {
            BOOL resetting = (iconName.length == 0);
            NSString *label = resetting ? @"<default>" : iconName;
            UYTDebugInfo(@"[uYouEnhanced] applying alternate icon %@", label);
            [[UIApplication sharedApplication] setAlternateIconName:iconName completionHandler:^(NSError * _Nullable error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (error) {
                        NSString *details = UYTIconErrorDetails(error);
                        UYTDebugWarn(@"[uYouEnhanced] icon '%@' rejected: %@\n%@", label, error.localizedDescription, details);
                        // The system kept the previous icon, so undo the optimistic
                        // selection instead of showing an icon that was not applied.
                        self.selectedIconName = previousSelectedName;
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
                        [self showAlertWithTitle:LOC(@"FAILED") message:[NSString stringWithFormat:@"%@\n\n%@", error.localizedDescription, details]];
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
    return UYTThemeColor(@"kCustomBgColor", APP_THEME_IDX == 2 ? [UIColor blackColor] : [UIColor systemGroupedBackgroundColor]);
}

- (UIColor *)ytTileColor {
    return UYTThemeColor(@"kCustomCellColor", APP_THEME_IDX == 2 ? [UIColor colorWithWhite:0.13 alpha:1.0] : [UIColor secondarySystemGroupedBackgroundColor]);
}

- (UIColor *)ytTextColor {
    return UYTThemeColor(@"kCustomTextColor", [UIColor labelColor]);
}

- (UIColor *)ytAccentColor {
    return UYTThemeColor(@"kCustomTintColor", [UIColor systemBlueColor]);
}

@end
