#import "AppIconOptionsController.h"
#import "uYouEnhanced.h"
#import "UYTLog.h"
#import <notify.h>
#import <math.h>

static NSString *const kPrefDomain = @"com.arichornlover.uYouEnhanced";
static NSString *const kPrefEnableIconOverride = @"appIconCustomization_enabled";
static NSString *const kPrefIconName = @"customAppIcon_name";
static NSString *const kPrefNotifyName = @"com.arichornlover.uYouEnhanced.prefschanged";

static const CGFloat kUYTSideInset = 20.0;
static const CGFloat kUYTInteritemSpacing = 12.0;
static const CGFloat kUYTHeaderHeight = 30.0;
static const CGFloat kUYTTileLabelHeight = 34.0;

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
    id icons = mainInfo[@"CFBundleIcons"];
    id primaryIcon = [icons isKindOfClass:[NSDictionary class]] ? icons[@"CFBundlePrimaryIcon"] : nil;
    id iconFiles = [primaryIcon isKindOfClass:[NSDictionary class]] ? primaryIcon[@"CFBundleIconFiles"] : nil;
    NSArray *files = [iconFiles isKindOfClass:[NSArray class]] ? iconFiles : @[];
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

static BOOL UYTYouTubeHasPremiumIcons(void) {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    id rawVersion = info[@"CFBundleShortVersionString"] ?: info[@"CFBundleVersion"];
    if (![rawVersion isKindOfClass:[NSString class]] || ![(NSString *)rawVersion length]) return NO;
    return [(NSString *)rawVersion compare:@"21.49.0" options:NSNumericSearch] != NSOrderedAscending;
}

// The only colors the theme settings actually store are kCustomThemeColor (dark
// mode background) and kCustomUIColor (LowContrastMode tint). Everything else
// that older code looked up was never written, so resolve the real keys.
static UIColor *UYTStoredColor(NSString *key) {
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

static CGFloat UYTLuminance(UIColor *color) {
    if (!color) return 0.5;
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
    CGFloat white = 0.0;
    if ([color getWhite:&white alpha:&a]) return white;
    return 0.5;
}

static UIColor *UYTMixColor(UIColor *base, UIColor *other, CGFloat amount) {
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

static NSString *const kUYTTileKindKey = @"kind";
static NSString *const kUYTTileNameKey = @"name";
static NSString *const kUYTTileTitleKey = @"title";
static NSString *const kUYTTileKindHeader = @"header";
static NSString *const kUYTTileKindIcon = @"icon";

// Section titles are ordinary full-width rows instead of collection view
// supplementary headers. Flow-layout headers were the one structure this picker
// added before it started crashing, and a single section keeps the data source
// indices simple no matter what iOS does with the layout.
@interface UYTSectionHeaderCell : UICollectionViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@end

@implementation UYTSectionHeaderCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = YTFont(13.5, @"Bold");
        _titleLabel.adjustsFontSizeToFitWidth = YES;
        _titleLabel.minimumScaleFactor = 0.8;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];
        self.isAccessibilityElement = NO;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    CGFloat height = MIN(22.0, MAX(0.0, bounds.size.height));
    _titleLabel.frame = CGRectMake(0.0, MAX(0.0, bounds.size.height - height), MAX(0.0, bounds.size.width), height);
}

@end

@interface UYTIconCell : UICollectionViewCell
@property (nonatomic, strong) UIView *tileView;
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *badgeView;
@property (nonatomic, strong) UIImageView *checkView;
@end

@implementation UYTIconCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _tileView = [[UIView alloc] initWithFrame:CGRectZero];
        _tileView.layer.cornerRadius = 18.0;
        _tileView.layer.cornerCurve = kCACornerCurveContinuous;
        _tileView.clipsToBounds = YES;
        [self.contentView addSubview:_tileView];

        _previewView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _previewView.contentMode = UIViewContentModeScaleAspectFill;
        _previewView.clipsToBounds = YES;
        _previewView.layer.cornerRadius = 12.0;
        _previewView.layer.cornerCurve = kCACornerCurveContinuous;
        [_tileView addSubview:_previewView];

        _badgeView = [[UIView alloc] initWithFrame:CGRectZero];
        _badgeView.layer.cornerRadius = 11.0;
        _badgeView.hidden = YES;
        [_tileView addSubview:_badgeView];

        _checkView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12.0 weight:UIFontWeightBold]]];
        _checkView.contentMode = UIViewContentModeCenter;
        _checkView.tintColor = UIColor.whiteColor;
        [_badgeView addSubview:_checkView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = YTFont(13.0, @"Medium");
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.adjustsFontSizeToFitWidth = YES;
        _titleLabel.minimumScaleFactor = 0.7;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    CGFloat width = MAX(1.0, bounds.size.width);
    CGFloat height = MAX(1.0, bounds.size.height);
    CGFloat side = MIN(width, MAX(1.0, height - kUYTTileLabelHeight));

    _tileView.frame = CGRectMake((width - side) * 0.5, 0.0, side, side);
    CGFloat previewInset = MIN(12.0, side * 0.18);
    _previewView.frame = CGRectInset(_tileView.bounds, previewInset, previewInset);
    _titleLabel.frame = CGRectMake(0.0, CGRectGetMaxY(_tileView.frame) + 6.0, width, 20.0);
    _badgeView.frame = CGRectMake(MAX(0.0, side - 30.0), 10.0, 22.0, 22.0);
    _checkView.frame = _badgeView.bounds;
}

@end

@interface AppIconOptionsController ()
@property (strong, nonatomic) UICollectionView *collectionView;
@property (strong, nonatomic) NSArray<NSDictionary *> *tiles;
@property (copy, nonatomic) NSString *selectedIconName;
@property (assign, nonatomic) CGFloat lastLayoutWidth;
@property (strong, nonatomic) UIColor *cachedCustomThemeColor;
@property (assign, nonatomic) BOOL resolvedCustomThemeColor;
@property (strong, nonatomic) UIColor *cachedAccentColor;
@property (assign, nonatomic) BOOL resolvedAccentColor;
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
    [self uyt_applyThemeColors];

    [self.navigationController.navigationBar setTitleTextAttributes:@{
        NSFontAttributeName: YTFont(22, @"Bold"),
        NSForegroundColorAttributeName: [self ytTextColor]
    }];

    NSDictionary *mainInfo = [[NSBundle mainBundle] infoDictionary];
    NSDictionary *iconsDict = [mainInfo[@"CFBundleIcons"] isKindOfClass:[NSDictionary class]] ? mainInfo[@"CFBundleIcons"] : @{};
    NSDictionary *altDict = [iconsDict[@"CFBundleAlternateIcons"] isKindOfClass:[NSDictionary class]] ? iconsDict[@"CFBundleAlternateIcons"] : @{};
    NSDictionary *padInfo = [mainInfo[@"CFBundleIcons~ipad"] isKindOfClass:[NSDictionary class]] ? mainInfo[@"CFBundleIcons~ipad"] : @{};
    NSDictionary *altDictPad = [padInfo[@"CFBundleAlternateIcons"] isKindOfClass:[NSDictionary class]] ? padInfo[@"CFBundleAlternateIcons"] : @{};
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

    // PREMIUM: YouTube 21.49+ ships five official themes. Keep the version gate
    // as well as runtime plist/image checks so older apps never expose missing icons.
    NSMutableArray<NSString *> *premium = [NSMutableArray array];
    if (UYTYouTubeHasPremiumIcons()) {
        for (NSString *key in @[@"icon1", @"icon2", @"icon3", @"icon4", @"icon5"]) {
            if ([altHere objectForKey:key] && [UIImage imageNamed:key]) [premium addObject:key];
        }
    }

    // CLASSIC: the original icon plus YouTube's old logos.
    NSMutableArray<NSString *> *classic = [NSMutableArray arrayWithObject:@""];
    for (NSString *key in @[@"icon7", @"icon6"]) {
        if ([altHere objectForKey:key] && [UIImage imageNamed:key] && ![classic containsObject:key]) [classic addObject:key];
    }
    for (NSString *key in @[@"2007", @"2012", @"2013"]) {
        if ([kept containsObject:key] && ![classic containsObject:key]) [classic addObject:key];
    }

    // CUSTOM: every validated icon from uYouPlus.bundle/AppIcons that no other
    // section already shows.
    NSMutableSet *claimed = [NSMutableSet setWithSet:builtInKeys];
    [claimed addObjectsFromArray:classic];
    [claimed addObjectsFromArray:premium];
    NSMutableArray<NSString *> *custom = [NSMutableArray array];
    for (NSString *key in kept) {
        if (![claimed containsObject:key]) [custom addObject:key];
    }
    [custom sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];

    NSMutableArray *sections = [NSMutableArray array];
    if (premium.count) [sections addObject:@{kUYTTileTitleKey: @"PREMIUM", @"items": premium}];
    if (classic.count) [sections addObject:@{kUYTTileTitleKey: @"CLASSIC", @"items": classic}];
    if (custom.count)  [sections addObject:@{kUYTTileTitleKey: @"CUSTOM",  @"items": custom}];

    NSMutableArray<NSDictionary *> *tiles = [NSMutableArray array];
    for (NSDictionary *section in sections) {
        NSString *title = section[kUYTTileTitleKey];
        if (title.length) [tiles addObject:@{kUYTTileKindKey: kUYTTileKindHeader, kUYTTileTitleKey: title}];
        NSArray *items = section[@"items"];
        if (![items isKindOfClass:[NSArray class]]) continue;
        for (NSString *name in items) {
            [tiles addObject:@{kUYTTileKindKey: kUYTTileKindIcon, kUYTTileNameKey: (name ?: @"")}];
        }
    }
    self.tiles = tiles;

    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", kPrefDomain]] ?: @{};
    NSString *saved = prefs[kPrefIconName];
    self.selectedIconName = ([saved isKindOfClass:[NSString class]] && saved.length > 0) ? saved : nil;

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = kUYTInteritemSpacing;
    layout.minimumLineSpacing = 18.0;
    layout.sectionInset = [self gridInsets];
    layout.itemSize = CGSizeMake(96.0, 96.0 + kUYTTileLabelHeight);
    layout.estimatedItemSize = CGSizeZero;

    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collectionView.backgroundColor = UIColor.clearColor;
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    [self.collectionView registerClass:[UYTIconCell class] forCellWithReuseIdentifier:@"tile"];
    [self.collectionView registerClass:[UYTSectionHeaderCell class] forCellWithReuseIdentifier:@"header"];
    [self.view addSubview:self.collectionView];
    self.collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.collectionView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
}

- (UIEdgeInsets)gridInsets {
    return UIEdgeInsetsMake(12.0, kUYTSideInset, 32.0, kUYTSideInset);
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.collectionView.bounds);
    if (isfinite(width) && width > 1.0 && fabs(width - self.lastLayoutWidth) > 0.5) {
        self.lastLayoutWidth = width;
        [self.collectionView.collectionViewLayout invalidateLayout];
    }
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)self.tiles.count;
}

- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat width = CGRectGetWidth(cv.bounds);
    if (!isfinite(width) || width <= 1.0) width = CGRectGetWidth(self.view.bounds);
    if (!isfinite(width) || width <= 1.0) width = 390.0;

    UIEdgeInsets insets = [self gridInsets];
    CGFloat available = MAX(width - insets.left - insets.right, 120.0);

    BOOL isHeader = NO;
    if (indexPath.item < (NSInteger)self.tiles.count) {
        isHeader = [self.tiles[indexPath.item][kUYTTileKindKey] isEqualToString:kUYTTileKindHeader];
    }
    if (isHeader) {
        return CGSizeMake(MAX(available - 1.0, 1.0), kUYTHeaderHeight);
    }

    NSInteger columns = (NSInteger)floor((available + kUYTInteritemSpacing) / (96.0 + kUYTInteritemSpacing));
    columns = MIN(MAX(columns, 3), 6);
    CGFloat side = floor((available - kUYTInteritemSpacing * (CGFloat)(columns - 1)) / (CGFloat)columns);
    side = MAX(side, 56.0);
    return CGSizeMake(side, side + kUYTTileLabelHeight);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *tile = (indexPath.item < (NSInteger)self.tiles.count) ? self.tiles[indexPath.item] : nil;

    if ([tile[kUYTTileKindKey] isEqualToString:kUYTTileKindHeader]) {
        UYTSectionHeaderCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"header" forIndexPath:indexPath];
        cell.titleLabel.text = tile[kUYTTileTitleKey] ?: @"";
        cell.titleLabel.textColor = [[self ytTextColor] colorWithAlphaComponent:0.7];
        return cell;
    }

    UYTIconCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"tile" forIndexPath:indexPath];
    if (![tile[kUYTTileKindKey] isEqualToString:kUYTTileKindIcon]) {
        cell.previewView.image = nil;
        cell.titleLabel.text = nil;
        cell.badgeView.hidden = YES;
        return cell;
    }

    NSString *name = tile[kUYTTileNameKey];
    [self configureIconCell:cell iconName:([name isKindOfClass:[NSString class]] ? name : @"")];
    return cell;
}

- (void)configureIconCell:(UYTIconCell *)cell iconName:(NSString *)iconName {
    BOOL isDefault = (iconName.length == 0);
    BOOL selected = isDefault ? (self.selectedIconName.length == 0) : [self.selectedIconName isEqualToString:iconName];

    cell.tileView.backgroundColor = [self ytTileColor];
    cell.titleLabel.text = isDefault ? LOC(@"DEFAULT") : (UYTYouTubeIcons()[iconName] ?: iconName);
    cell.titleLabel.textColor = [self ytTextColor];
    cell.badgeView.backgroundColor = [self ytAccentColor];
    cell.badgeView.hidden = !selected;

    UIImage *image = nil;
    if (isDefault) {
        image = YTDefaultAppIcon();
    } else {
        NSString *path = UYTIconFilePath(iconName);
        image = path ? [UIImage imageWithContentsOfFile:path] : [UIImage imageNamed:iconName];
    }

    if (image) {
        cell.previewView.contentMode = UIViewContentModeScaleAspectFill;
        cell.previewView.tintColor = nil;
        cell.previewView.image = image;
    } else {
        cell.previewView.contentMode = UIViewContentModeCenter;
        cell.previewView.tintColor = [[self ytTextColor] colorWithAlphaComponent:0.5];
        cell.previewView.image = [UIImage systemImageNamed:@"app.badge"];
    }

    cell.isAccessibilityElement = YES;
    cell.accessibilityLabel = cell.titleLabel.text;
    cell.accessibilityTraits = selected ? (UIAccessibilityTraits)(UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [cv deselectItemAtIndexPath:indexPath animated:YES];
    if (indexPath.item >= (NSInteger)self.tiles.count) {
        UYTDebugErr(@"[uYouEnhanced] icon tap out of range (section %lu, cell %lu, %lu icons) - ignoring",
                    (unsigned long)0, (unsigned long)indexPath.item, (unsigned long)self.tiles.count);
        return;
    }

    NSDictionary *tile = self.tiles[indexPath.item];
    if (![tile[kUYTTileKindKey] isEqualToString:kUYTTileKindIcon]) return;

    NSString *entry = tile[kUYTTileNameKey];
    BOOL isDefault = (![entry isKindOfClass:[NSString class]] || entry.length == 0);
    NSString *iconName = isDefault ? nil : entry;

    if (@available(iOS 10.3, *)) {
        UIApplication *application = [UIApplication sharedApplication];
        if (![application respondsToSelector:@selector(setAlternateIconName:completionHandler:)] || !application.supportsAlternateIcons) {
            UYTDebugWarn(@"[uYouEnhanced] App icon change skipped: YouTube's installed Info.plist does not advertise usable alternate icons.");
            [self showAlertWithTitle:LOC(@"FAILED") message:@"This YouTube build does not expose alternate icons. Rebuild with the current app-icon registration step, then reinstall the IPA."];
            return;
        }
    }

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

- (void)uyt_applyThemeColors {
    self.resolvedCustomThemeColor = NO;
    self.cachedCustomThemeColor = nil;
    self.resolvedAccentColor = NO;
    self.cachedAccentColor = nil;
    self.view.backgroundColor = [self ytBackgroundColor];
    if (self.collectionView) [self.collectionView reloadData];
}

- (UIColor *)ytCustomThemeColor {
    // Theme 3 is YouTube's "Custom Dark" mode. It is the only theme whose color
    // is stored in kCustomThemeColor; themes 0/1/2 keep YouTube's own palette.
    if (!self.resolvedCustomThemeColor) {
        self.resolvedCustomThemeColor = YES;
        self.cachedCustomThemeColor = (APP_THEME_IDX == 3) ? UYTStoredColor(@"kCustomThemeColor") : nil;
    }
    return self.cachedCustomThemeColor;
}

- (UIColor *)ytBackgroundColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) return custom;
    if (APP_THEME_IDX == 2) return [UIColor blackColor];
    if (APP_THEME_IDX == 1) return [UIColor colorWithRed:0.129 green:0.129 blue:0.129 alpha:1.0];
    return [UIColor systemGroupedBackgroundColor];
}

- (UIColor *)ytTileColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) {
        // Keep the tiles just distinct enough from the custom background.
        return UYTLuminance(custom) < 0.5 ? UYTMixColor(custom, [UIColor whiteColor], 0.10)
                                          : UYTMixColor(custom, [UIColor blackColor], 0.06);
    }
    if (APP_THEME_IDX == 2) return [UIColor colorWithWhite:0.13 alpha:1.0];
    if (APP_THEME_IDX == 1) return [UIColor colorWithWhite:0.20 alpha:1.0];
    return [UIColor secondarySystemGroupedBackgroundColor];
}

- (UIColor *)ytTextColor {
    UIColor *custom = [self ytCustomThemeColor];
    if (custom) {
        return UYTLuminance(custom) < 0.55 ? [UIColor colorWithWhite:0.96 alpha:1.0]
                                           : [UIColor colorWithWhite:0.08 alpha:1.0];
    }
    if (APP_THEME_IDX == 1 || APP_THEME_IDX == 2) return [UIColor colorWithWhite:0.96 alpha:1.0];
    return [UIColor labelColor];
}

- (UIColor *)ytAccentColor {
    if (!self.resolvedAccentColor) {
        self.resolvedAccentColor = YES;
        self.cachedAccentColor = UYTStoredColor(@"kCustomUIColor");
    }
    return self.cachedAccentColor ?: [UIColor systemBlueColor];
}

@end
