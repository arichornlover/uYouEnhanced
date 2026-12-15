#import "UYESettingsPage.h"
#import <YouTubeHeader/YTSettingsPickerViewController.h>
#import <objc/runtime.h>

@interface YTSettingsSectionController (UYESettings)
- (instancetype)initWithTitle:(NSString *)title items:(NSArray *)items;
@end

@protocol UYESettingsList <NSObject>
- (void)reloadData;
- (void)setSectionControllers:(NSArray *)sections reloadData:(BOOL)reload;
@end

@interface UYESettingsGroup ()
@property(nonatomic, copy) NSString *title;
@property(nonatomic, strong) NSMutableArray<YTSettingsSectionItem *> *items;
@end

static char UYEPreferenceKey;
static char UYEPageKey;

@implementation UYESettingsGroup
- (void)addLink:(YTSettingsSectionItem *)item {
    if ([item respondsToSelector:@selector(setIndicatorIconType:)]) item.indicatorIconType = YT_CHEVRON_RIGHT;
    [self addItem:item];
}

- (void)addItem:(YTSettingsSectionItem *)item {
    [self.items addObject:item];
}

- (void)addSwitch:(NSString *)title description:(NSString *)description key:(NSString *)key
           action:(BOOL (^)(YTSettingsCell *, BOOL))action {
    Class itemClass = NSClassFromString(@"YTSettingsSectionItem");
    BOOL on = [[NSUserDefaults standardUserDefaults] boolForKey:key];
    // YouTube updates the visible cell but reuses the original model when
    // reopening a page or repeating a search. Keep it in sync on success.
    __block __weak YTSettingsSectionItem *row;
    BOOL (^toggle)(YTSettingsCell *, BOOL) = ^BOOL(YTSettingsCell *cell, BOOL enabled) {
        if (!action(cell, enabled)) return NO;
        row.on = enabled;
        return YES;
    };
    YTSettingsSectionItem *item = [itemClass switchItemWithTitle:title titleDescription:description
        accessibilityIdentifier:nil switchOn:on switchBlock:toggle settingItemId:0];
    row = item;
    objc_setAssociatedObject(item, &UYEPreferenceKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self addItem:item];
}
@end

@interface UYESettingsPage ()
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *subtitle;
@property(nonatomic) YTIcon icon;
@property(nonatomic, strong) NSMutableArray<UYESettingsGroup *> *groups;
@end

@implementation UYESettingsPage
// Changes made in a nested picker or a confirmation alert can affect other rows.
+ (void)reloadSettings:(YTSettingsViewController *)controller {
    [controller reloadData];
    for (UIViewController *picker in controller.navigationController.viewControllers) {
        UYESettingsPage *page = objc_getAssociatedObject(picker, &UYEPageKey);
        if (!page) continue;
        for (UYESettingsGroup *group in page.groups) {
            for (YTSettingsSectionItem *row in group.items) {
                NSString *key = objc_getAssociatedObject(row, &UYEPreferenceKey);
                if (key) row.on = [[NSUserDefaults standardUserDefaults] boolForKey:key];
            }
        }
        for (UIViewController *child in picker.childViewControllers) {
            if ([child respondsToSelector:@selector(reloadData)]) [(id<UYESettingsList>)child reloadData];
        }
    }
}

+ (instancetype)pageWithTitle:(NSString *)title subtitle:(NSString *)subtitle icon:(YTIcon)icon {
    UYESettingsPage *page = [self new];
    page.title = title;
    page.subtitle = subtitle;
    page.icon = icon;
    page.groups = [NSMutableArray array];
    return page;
}

- (UYESettingsGroup *)addGroup:(NSString *)title {
    UYESettingsGroup *group = [UYESettingsGroup new];
    group.title = title;
    group.items = [NSMutableArray array];
    [self.groups addObject:group];
    return group;
}

- (BOOL)openInController:(YTSettingsViewController *)controller {
    Class pickerClass = NSClassFromString(@"YTSettingsPickerViewController");
    UYESettingsGroup *first = self.groups.firstObject;
    YTSettingsPickerViewController *picker = [[pickerClass alloc] initWithNavTitle:self.title
        pickerSectionTitle:first.title rows:first.items selectedItemIndex:NSNotFound parentResponder:controller.parentResponder];
    [picker loadViewIfNeeded];
    for (UIViewController *child in picker.childViewControllers) {
        if (![child respondsToSelector:@selector(setSectionControllers:reloadData:)]) continue;
        NSMutableArray *sections = [NSMutableArray array];
        for (UYESettingsGroup *group in self.groups) {
            [sections addObject:[[NSClassFromString(@"YTSettingsSectionController") alloc]
                initWithTitle:group.title items:group.items]];
        }
        [(id<UYESettingsList>)child setSectionControllers:sections reloadData:YES];
        objc_setAssociatedObject(picker, &UYEPageKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [controller pushViewController:picker];
        return YES;
    }
    // Older pickers may only support a single section.
    NSMutableArray *items = [NSMutableArray array];
    for (UYESettingsGroup *group in self.groups) [items addObjectsFromArray:group.items];
    picker = [[pickerClass alloc] initWithNavTitle:self.title pickerSectionTitle:nil rows:items
        selectedItemIndex:NSNotFound parentResponder:controller.parentResponder];
    [controller pushViewController:picker];
    return YES;
}

- (YTSettingsSectionItem *)linkForController:(YTSettingsViewController *)controller {
    __weak YTSettingsViewController *weakController = controller;
    YTSettingsSectionItem *link = [NSClassFromString(@"YTSettingsSectionItem") itemWithTitle:self.title
        titleDescription:self.subtitle accessibilityIdentifier:nil detailTextBlock:nil
        selectBlock:^BOOL(YTSettingsCell *cell, NSUInteger index) {
            return [self openInController:weakController];
        }];
    if ([link respondsToSelector:@selector(setSettingIcon:)]) {
        YTIIcon *icon = [NSClassFromString(@"YTIIcon") new];
        icon.iconType = self.icon;
        link.settingIcon = icon;
    }
    if ([link respondsToSelector:@selector(setIndicatorIconType:)]) link.indicatorIconType = YT_CHEVRON_RIGHT;
    return link;
}

static char UYESearchItemsKey;
static __weak YTSettingsSectionController *UYEIndexedMenuController = nil;
static NSArray<YTSettingsSectionItem *> *UYEIndexedSearchRows = nil;

static NSArray<YTSettingsSectionItem *> *UYESearchRowsForMenu(YTSettingsSectionController *menu) {
    Class sectionClass = NSClassFromString(@"YTSettingsSectionController");
    if (!sectionClass || ![menu isKindOfClass:sectionClass]) return nil;

    if (UYEIndexedMenuController == menu && [UYEIndexedSearchRows isKindOfClass:[NSArray class]] && UYEIndexedSearchRows.count > 0) {
        return UYEIndexedSearchRows;
    }

    NSMutableArray<YTSettingsSectionItem *> *rows = [NSMutableArray array];
    BOOL foundTaggedLink = NO;
    for (YTSettingsSectionItem *link in menu.items) {
        NSArray *items = objc_getAssociatedObject(link, &UYESearchItemsKey);
        if ([items isKindOfClass:[NSArray class]]) {
            foundTaggedLink = YES;
            Class itemClass = NSClassFromString(@"YTSettingsSectionItem");
            for (id item in items) {
                if (itemClass && [item isKindOfClass:itemClass]) [rows addObject:item];
            }
        }
    }
    if (foundTaggedLink && rows.count > 0) return rows;

    // Fallback: if this is our known menu but associations were lost, use cached rows.
    if (UYEIndexedMenuController == menu && [UYEIndexedSearchRows isKindOfClass:[NSArray class]] && UYEIndexedSearchRows.count > 0) {
        return UYEIndexedSearchRows;
    }
    return nil;
}

+ (NSMutableArray *)menuForPages:(NSArray<UYESettingsPage *> *)pages controller:(YTSettingsViewController *)controller {
    BOOL supportsPages = [NSClassFromString(@"YTSettingsPickerViewController") instancesRespondToSelector:
        @selector(initWithNavTitle:pickerSectionTitle:rows:selectedItemIndex:parentResponder:)] &&
        [NSClassFromString(@"YTSettingsSectionController") instancesRespondToSelector:@selector(initWithTitle:items:)] &&
        [controller respondsToSelector:@selector(pushViewController:)];
    NSMutableArray *items = [NSMutableArray array];
    for (UYESettingsPage *page in pages) {
        NSMutableArray *rows = [NSMutableArray array];
        for (UYESettingsGroup *group in page.groups) [rows addObjectsFromArray:group.items];
        if (!rows.count) continue;
        if (supportsPages) {
            YTSettingsSectionItem *link = [page linkForController:controller];
            objc_setAssociatedObject(link, &UYESearchItemsKey, rows, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [items addObject:link];
        } else {
            [items addObject:[NSClassFromString(@"YTSettingsSectionItem") itemWithTitle:@"\t"
                titleDescription:page.title accessibilityIdentifier:nil detailTextBlock:nil selectBlock:nil]];
            [items addObjectsFromArray:rows];
        }
    }
    return items;
}

+ (NSArray<YTSettingsSectionItem *> *)searchItemsForMenu:(YTSettingsSectionController *)menu {
    return UYESearchRowsForMenu(menu);
}

// Fallback/manual indexing path. Primary path is the YTSearchableSettingsViewController
// hook below, which also catches YouTube-initiated refreshes.
+ (void)indexMenu:(YTSettingsSectionController *)menu inSearch:(YTSearchableSettingsViewController *)search {
    if (!menu || !search) return;
    NSArray<YTSettingsSectionItem *> *rows = UYESearchRowsForMenu(menu);
    if (!rows.count) {
        [search storeCollectionViewSections:@[menu]];
        return;
    }
    UYEIndexedMenuController = menu;
    UYEIndexedSearchRows = [rows copy];

    Class sectionClass = NSClassFromString(@"YTSettingsSectionController");
    if ([sectionClass instancesRespondToSelector:@selector(initWithTitle:items:)]) {
        YTSettingsSectionController *searchSection =
            [(YTSettingsSectionController *)[sectionClass alloc] initWithTitle:nil items:rows];
        if (searchSection) {
            [search storeCollectionViewSections:@[searchSection]];
            return;
        }
    }
    [search storeCollectionViewSections:@[menu]];
}
@end
