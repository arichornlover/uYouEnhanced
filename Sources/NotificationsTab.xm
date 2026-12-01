#import "uYouPlus.h"
#import "UYTLog.h"
#import <objc/message.h>

@interface YTPivotBarItemView : UIView
@end

@interface YTFloatingPivotBarView : UIView
- (void)setRenderer:(id)renderer;
@end

UIImage *resizeImage(UIImage *image, CGSize newSize) {
    UIGraphicsBeginImageContextWithOptions(newSize, NO, 0.0);
    [image drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *resizedImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return resizedImage;
}

static int getNotificationIconStyle() {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"notificationIconStyle"];
}

static NSInteger _notificationsBadgeCount = 0;

static id UYEGet(id obj, NSString *name) {
    if (!obj || !name.length) return nil;
    SEL sel = NSSelectorFromString(name);
    if (![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static id UYEKVValue(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *exception) {
        return nil;
    }
}

static NSString *UYEPropertyKeyFromSetter(NSString *setterName) {
    if (![setterName hasPrefix:@"set"] || setterName.length <= 4) return nil;
    NSString *key = [setterName substringFromIndex:3];
    if ([key hasSuffix:@":"]) key = [key substringToIndex:key.length - 1];
    if (!key.length) return nil;
    return [[key substringToIndex:1].lowercaseString stringByAppendingString:[key substringFromIndex:1]];
}

static void UYESet(id obj, NSString *name, id value) {
    if (!obj || !name.length) return;
    SEL sel = NSSelectorFromString(name);
    if ([obj respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(obj, sel, value);
        return;
    }
    NSString *key = UYEPropertyKeyFromSetter(name);
    if (key) {
        @try {
            [obj setValue:value forKey:key];
        } @catch (NSException *exception) {}
    }
}

static NSArray *UYEPivotItems(id renderer, NSString **setterName) {
    static NSArray *getters;
    static NSArray *setters;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        getters = @[@"itemsArray", @"items", @"pivotBarItemsArray", @"pivotBarItems"];
        setters = @[@"setItemsArray:", @"setItems:", @"setPivotBarItemsArray:", @"setPivotBarItems:"];
    });
    for (NSUInteger i = 0; i < getters.count; i++) {
        id value = UYEGet(renderer, getters[i]);
        if ([value isKindOfClass:NSArray.class]) {
            if (setterName) *setterName = setters[i];
            return value;
        }
    }
    return nil;
}

static NSString *UYEPivotToken(id item, NSUInteger depth) {
    if (!item || depth > 3) return @"";

    for (NSString *key in @[@"pivotIdentifier", @"tabIdentifier", @"browseId"]) {
        id value = UYEGet(item, key);
        if ([value isKindOfClass:NSString.class] && [value length]) {
            return ((NSString *)value).lowercaseString;
        }
    }

    for (NSString *key in @[@"pivotBarItemRenderer", @"pivotBarIconOnlyItemRenderer", @"renderer", @"item", @"supportedRenderer"]) {
        id nested = UYEGet(item, key);
        if (nested && nested != item) {
            NSString *token = UYEPivotToken(nested, depth + 1);
            if (token.length) return token;
        }
    }

    id endpoint = UYEGet(item, @"navigationEndpoint") ?: UYEGet(item, @"navEndpoint") ?: UYEGet(item, @"_navEndpoint");
    id browse = UYEGet(endpoint, @"browseEndpoint") ?: endpoint;
    id browseId = UYEGet(browse, @"browseId");
    if ([browseId isKindOfClass:NSString.class] && [browseId length]) {
        return ((NSString *)browseId).lowercaseString;
    }
    return @"";
}

static BOOL UYEHasNotificationsTab(NSArray *items) {
    for (id item in items) {
        NSString *token = UYEPivotToken(item, 0);
        if ([token containsString:@"fenotifications_inbox"] || [token containsString:@"notifications_inbox"]) {
            return YES;
        }
    }
    return NO;
}

static BOOL UYEUsesIconOnlyPivotItems(NSArray *items) {
    NSUInteger iconOnlyCount = 0;
    NSUInteger fullCount = 0;
    for (id item in items) {
        if (UYEGet(item, @"pivotBarIconOnlyItemRenderer")) iconOnlyCount++;
        else if (UYEGet(item, @"pivotBarItemRenderer")) fullCount++;
    }
    return iconOnlyCount > fullCount;
}

static YTIIcon *UYENotificationsIcon(void) {
    YTIIcon *icon = [[%c(YTIIcon) alloc] init];
    @try {
        [icon setIconType:YT_NOTIFICATIONS];
    } @catch (NSException *exception) {}
    return icon;
}

static id UYEMakeNotificationsBrowseCommand(void) {
    Class endpointClass = %c(YTIBrowseEndpoint);
    Class commandClass = %c(YTICommand);
    if (!endpointClass || !commandClass) return nil;

    YTIBrowseEndpoint *endPoint = [[endpointClass alloc] init];
    [endPoint setBrowseId:@"FEnotifications_inbox"];
    YTICommand *command = [[commandClass alloc] init];
    [command setBrowseEndpoint:endPoint];
    return command;
}

static id UYEMakeNotificationsItem(NSArray *items) {
    NSString *title = getNotificationIconStyle() == 3 ? @"Inbox" : @"Notifications";

    if (UYEUsesIconOnlyPivotItems(items)) {
        YTIPivotBarIconOnlyItemRenderer *itemBar = [[%c(YTIPivotBarIconOnlyItemRenderer) alloc] init];
        [itemBar setPivotIdentifier:@"FEnotifications_inbox"];
        [itemBar setIcon:UYENotificationsIcon()];
        id command = UYEMakeNotificationsBrowseCommand();
        if (command) UYESet(itemBar, @"setNavigationEndpoint:", command);

        YTIPivotBarSupportedRenderers *supported = [[%c(YTIPivotBarSupportedRenderers) alloc] init];
        [supported setPivotBarIconOnlyItemRenderer:itemBar];
        UYTDebugInfo(@"NotificationsTab: built icon-only item with browseId FEnotifications_inbox");
        return supported;
    }

    id supported = nil;
    Class rendererClass = %c(YTIPivotBarRenderer);
    SEL factory = @selector(pivotSupportedRenderersWithBrowseId:title:iconType:);
    if (rendererClass && [rendererClass respondsToSelector:factory]) {
        supported = ((id (*)(id, SEL, id, id, int))objc_msgSend)(
            rendererClass,
            factory,
            @"FEnotifications_inbox",
            title,
            (int)YT_NOTIFICATIONS
        );
    }

    if (!supported) {
        YTIPivotBarItemRenderer *itemBar = [[%c(YTIPivotBarItemRenderer) alloc] init];
        [itemBar setPivotIdentifier:@"FEnotifications_inbox"];
        [itemBar setIcon:UYENotificationsIcon()];
        id command = UYEMakeNotificationsBrowseCommand();
        if (command) [itemBar setNavigationEndpoint:command];
        UYESet(itemBar, @"setTitle:", [%c(YTIFormattedString) formattedStringWithString:title]);

        supported = [[%c(YTIPivotBarSupportedRenderers) alloc] init];
        [supported setPivotBarItemRenderer:itemBar];
    }

    id nested = UYEGet(supported, @"pivotBarItemRenderer") ?: UYEGet(supported, @"pivotBarIconOnlyItemRenderer");
    UYESet(nested, @"setPivotIdentifier:", @"FEnotifications_inbox");

    id icon = UYEGet(nested, @"icon");
    if (!icon) {
        icon = UYENotificationsIcon();
        UYESet(nested, @"setIcon:", icon);
    }
    SEL setIconType = NSSelectorFromString(@"setIconType:");
    if (icon && [icon respondsToSelector:setIconType]) {
        ((void (*)(id, SEL, int))objc_msgSend)(icon, setIconType, (int)YT_NOTIFICATIONS);
    }
    if (nested && !UYEGet(nested, @"navigationEndpoint") && !UYEGet(nested, @"navEndpoint")) {
        id command = UYEMakeNotificationsBrowseCommand();
        if (command) UYESet(nested, @"setNavigationEndpoint:", command);
    }
    return supported;
}

static void UYEUpdateBadgeCount(NSArray *items) {
    @try {
        for (id item in items) {
            id nested = UYEGet(item, @"pivotBarItemRenderer") ?: UYEGet(item, @"pivotBarIconOnlyItemRenderer") ?: item;
            id badgeData = UYEKVValue(nested, @"notificationCount") ?: UYEKVValue(nested, @"badgeCount");
            if (!badgeData && nested != item) {
                badgeData = UYEKVValue(item, @"notificationCount") ?: UYEKVValue(item, @"badgeCount");
            }
            if (badgeData && [badgeData respondsToSelector:@selector(integerValue)]) {
                NSInteger count = [badgeData integerValue];
                if (count > _notificationsBadgeCount) _notificationsBadgeCount = count;
            }
        }
    } @catch (NSException *exception) {}
}

static void UYEApplyNotificationsTab(id bar, id renderer) {
    @try {
        NSString *setterName = nil;
        NSArray *items = UYEPivotItems(renderer, &setterName);
        if (!items) {
            UYTDebugInfo(@"NotificationsTab: no recognized pivot item array on %@", NSStringFromClass([bar class]));
            return;
        }

        UYEUpdateBadgeCount(items);
        if (UYEHasNotificationsTab(items)) {
            UYTDebugInfo(@"NotificationsTab: already present on %@ (%lu items)",
                         NSStringFromClass([bar class]), (unsigned long)items.count);
            return;
        }

        NSMutableArray *mutableItems = [items isKindOfClass:NSMutableArray.class]
            ? (NSMutableArray *)items
            : [items mutableCopy];
        id notificationItem = UYEMakeNotificationsItem(items);
        if (!notificationItem) return;

        NSInteger preferred = [[NSUserDefaults standardUserDefaults] integerForKey:@"FENotificationsTabIndex"];
        NSUInteger insertIndex = mutableItems.count;
        if (preferred >= 0 && (NSUInteger)preferred < mutableItems.count) {
            insertIndex = (NSUInteger)preferred;
        }
        [mutableItems insertObject:notificationItem atIndex:insertIndex];
        UYTDebugInfo(@"NotificationsTab: injected at %lu on %@ via %@ (%lu items)",
                     (unsigned long)insertIndex, NSStringFromClass([bar class]),
                     setterName ?: @"in-place", (unsigned long)mutableItems.count);

        if (mutableItems != items && setterName) {
            UYESet(renderer, setterName, mutableItems);
        }
    } @catch (NSException *exception) {
        UYTDebugErr(@"NotificationsTab apply error on %@: %@", NSStringFromClass([bar class]), exception.reason);
    }
}

static BOOL UYEItemViewIsNotifications(id view) {
    id item = nil;
    for (NSString *key in @[@"renderer", @"item", @"itemRenderer", @"pivotBarItemRenderer", @"pivotBarIconOnlyItemRenderer"]) {
        item = UYEGet(view, key);
        if (item) break;
    }
    NSString *token = UYEPivotToken(item ?: view, 0);
    return [token containsString:@"fenotifications_inbox"] || [token containsString:@"notifications_inbox"];
}

static void UYELayoutNotificationsBadge(UIView *view) {
    if (!IS_ENABLED(kShowNotificationsTab)) return;

    @try {
        if (!UYEItemViewIsNotifications(view) || _notificationsBadgeCount <= 0) {
            for (UIView *subview in view.subviews) {
                if (subview.tag == 9999) [subview removeFromSuperview];
            }
            return;
        }

        UILabel *badgeLabel = nil;
        for (UIView *subview in view.subviews) {
            if (subview.tag == 9999) {
                badgeLabel = (UILabel *)subview;
                break;
            }
        }

        if (!badgeLabel) {
            badgeLabel = [[UILabel alloc] init];
            badgeLabel.tag = 9999;
            badgeLabel.textColor = [UIColor whiteColor];
            badgeLabel.backgroundColor = [UIColor redColor];
            badgeLabel.font = [UIFont boldSystemFontOfSize:10];
            badgeLabel.textAlignment = NSTextAlignmentCenter;
            badgeLabel.clipsToBounds = YES;
            [view addSubview:badgeLabel];
        }

        NSString *badgeText = _notificationsBadgeCount > 99
            ? @"99+"
            : [NSString stringWithFormat:@"%ld", (long)_notificationsBadgeCount];
        badgeLabel.text = badgeText;

        NSDictionary *attrs = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:10]};
        CGSize textSize = [badgeText sizeWithAttributes:attrs];
        CGFloat badgeWidth = MAX(textSize.width + 8, 18);
        CGFloat badgeHeight = 16;
        badgeLabel.frame = CGRectMake(
            view.bounds.size.width - badgeWidth / 2,
            -badgeHeight / 2,
            badgeWidth,
            badgeHeight
        );
        badgeLabel.layer.cornerRadius = badgeHeight / 2;
    } @catch (NSException *exception) {
        UYTDebugErr(@"NotificationsTab badge error: %@", exception);
    }
}

%group gShowNotificationsTab
%hook YTAppPivotBarItemStyle
- (UIImage *)pivotBarItemIconImageWithIconType:(int)type color:(UIColor *)color useNewIcons:(BOOL)isNew selected:(BOOL)isSelected {
    NSString *imageName;
    UIColor *iconColor;
    switch (getNotificationIconStyle()) {
        case 1:
            imageName = isSelected ? @"notifications_selected" : @"notifications_unselected";
            iconColor = [%c(YTColor) white1];
            break;
        case 2:
            imageName = isSelected ? @"notifications_selected" : @"notifications_24pt";
            iconColor = [%c(YTColor) white1];
            break;
        case 3:
            imageName = @"notifications_selected";
            iconColor = isSelected ? [%c(YTColor) white1] : [UIColor grayColor];
            break;
        case 4:
            imageName = @"inbox_selected";
            iconColor = isSelected ? [%c(YTColor) white1] : [UIColor grayColor];
            break;
        default:
            imageName = isSelected ? @"notifications_selected_2025" : @"notifications_unselected_2025";
            iconColor = [%c(YTColor) white1];
            break;
    }
    NSString *imagePath = [tweakBundle pathForResource:imageName ofType:@"png" inDirectory:@"UI"];
    UIImage *image = [UIImage imageWithContentsOfFile:imagePath];
    CGSize newSize = CGSizeMake(24, 24);
    image = resizeImage(image, newSize);
    image = [%c(QTMIcon) tintImage:image color:iconColor];
    return type == YT_NOTIFICATIONS ? image : %orig;
}
%end

%hook YTPivotBarView
- (void)setRenderer:(YTIPivotBarRenderer *)renderer {
    UYEApplyNotificationsTab(self, renderer);
    %orig(renderer);
}
%end

%hook YTPivotBarItemView
- (void)layoutSubviews {
    %orig;
    UYELayoutNotificationsBadge(self);
}
%end
%end

%group gFloatingPivotBar
%hook YTFloatingPivotBarView
- (void)setRenderer:(id)renderer {
    UYEApplyNotificationsTab(self, renderer);
    %orig(renderer);
}
%end
%end

// The pill/floating Pivot Bar is server/config-driven, not iOS 18-gated.
%ctor {
    if (IS_ENABLED(kShowNotificationsTab)) {
        %init(gShowNotificationsTab);
        if (%c(YTFloatingPivotBarView) != Nil) %init(gFloatingPivotBar);
        UYTDebugInfo(@"NotificationsTab: legacy hooks on, floating=%d, native notifications route kept",
                     (int)(%c(YTFloatingPivotBarView) != Nil));
    } else {
        UYTDebugInfo(@"NotificationsTab: disabled by kShowNotificationsTab");
    }
}
