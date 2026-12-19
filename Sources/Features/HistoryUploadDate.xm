#import "uYouEnhanced.h"
#import "UYTLog.h"
#import <objc/message.h>

// Show upload date in History: a badge at the bottom left of each History thumbnail that says
// how old the video is ("3 days ago"), next to the duration badge at the bottom right.
// YouTube doesn't send upload dates for History, so we ask youtube.com, with the small request
// its website uses to refresh the date on a video page (about 2 KB, without the account).
// Dates are kept until the app quits.

@interface UYTUploadDateBadge : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation UYTUploadDateBadge
@end

static NSMutableDictionary<NSString *, NSDate *> *gUploadDates;   // video ID -> upload date
static NSMutableDictionary<NSString *, NSDate *> *gAskedAt;       // video ID -> when we asked (in flight or failed)
static NSMapTable<UIView *, NSString *> *gWaiting;                // thumbnail -> video ID whose date it waits for
static const void *kBadgeKey = &kBadgeKey;

static id UYTUDCall(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return object && [object respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static id UYTUDIvar(id object, const char *name) {
    Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
    return ivar ? object_getIvar(object, ivar) : nil;
}

static id UYTUDJSON(id object, NSString *key) {
    return [object isKindOfClass:[NSDictionary class]] ? object[key] : nil;
}

// History, and the History shelf on the You tab.
static BOOL UYTUDInHistory(UIView *view) {
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:[UIViewController class]]) continue;
        NSString *page = UYTUDCall(responder, @"browseID");
        if ([page isKindOfClass:[NSString class]] && page.length)
            return [page isEqualToString:@"FEhistory"] || [page isEqualToString:@"FElibrary"];
    }
    return NO;
}

// "Dec 4, 2026", "Premiered Dec 4, 2026", "Streamed live on Feb 22, 2020", "11 hours ago"
static NSDate *UYTUDParseDate(NSString *text) {
    static NSRegularExpression *dateExpression, *agoExpression;
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dateExpression = [NSRegularExpression regularExpressionWithPattern:@"[A-Z][a-z]{2} \\d{1,2}, \\d{4}" options:0 error:nil];
        agoExpression = [NSRegularExpression regularExpressionWithPattern:@"(\\d+) (second|minute|hour|day|week|month|year)s? ago" options:0 error:nil];
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"MMM d, yyyy";
    });
    if (![text isKindOfClass:[NSString class]]) return nil;
    NSRange all = NSMakeRange(0, text.length);
    NSTextCheckingResult *match = [dateExpression firstMatchInString:text options:0 range:all];
    if (match) return [formatter dateFromString:[text substringWithRange:match.range]];
    match = [agoExpression firstMatchInString:text options:0 range:all];
    if (!match) return nil;
    NSDictionary *seconds = @{@"second": @1, @"minute": @60, @"hour": @3600, @"day": @86400,
                              @"week": @604800, @"month": @2629800, @"year": @31557600};
    NSInteger count = [[text substringWithRange:[match rangeAtIndex:1]] integerValue];
    return [NSDate dateWithTimeIntervalSinceNow:-count * [seconds[[text substringWithRange:[match rangeAtIndex:2]]] doubleValue]];
}

// "8 months ago", or "8 mo. ago" when short
static NSString *UYTUDAgeText(NSDate *date, BOOL shortForm) {
    static NSRelativeDateTimeFormatter *full, *abbreviated;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        full = [NSRelativeDateTimeFormatter new];
        full.unitsStyle = NSRelativeDateTimeFormatterUnitsStyleFull;
        abbreviated = [NSRelativeDateTimeFormatter new];
        abbreviated.unitsStyle = NSRelativeDateTimeFormatterUnitsStyleAbbreviated;
    });
    NSDate *now = [NSDate date];
    return [shortForm ? abbreviated : full localizedStringForDate:[date earlierDate:now] relativeToDate:now];
}

static void UYTUDShow(UIView *thumbnail, NSString *videoID);

// A request that fails is tried twice more, after 5 and 10 seconds; after that only when
// the video shows up again, a minute later at the earliest.
static void UYTUDFetch(NSString *videoID, NSUInteger attempt) {
    NSDate *askedAt = gAskedAt[videoID];
    if (attempt == 0 && askedAt && -askedAt.timeIntervalSinceNow < 60) return;
    gAskedAt[videoID] = [NSDate date];

    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        configuration.HTTPMaximumConnectionsPerHost = 4;
        configuration.timeoutIntervalForRequest = 20;
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.youtube.com/youtubei/v1/updated_metadata?prettyPrint=false"]];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *client = @{@"clientName": @"WEB", @"clientVersion": @"2.20261201.00.00", @"hl": @"en", @"gl": @"US"};
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"videoId": videoID, @"context": @{@"client": client}} options:0 error:nil];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDate *date = nil;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id actions = UYTUDJSON(json, @"actions");
        for (id action in [actions isKindOfClass:[NSArray class]] ? actions : @[]) {
            id dateText = UYTUDJSON(UYTUDJSON(action, @"updateDateTextAction"), @"dateText");
            if (!dateText) continue;
            NSString *text = UYTUDJSON(dateText, @"simpleText");
            id runs = UYTUDJSON(dateText, @"runs");
            if (!text && [runs isKindOfClass:[NSArray class]]) {
                NSMutableString *joined = [NSMutableString string];
                for (id run in runs) {
                    id part = UYTUDJSON(run, @"text");
                    if ([part isKindOfClass:[NSString class]]) [joined appendString:part];
                }
                text = joined;
            }
            date = UYTUDParseDate(text);
            break;
        }
        if (!date) {
            UYTDebugWarn(@"[uYouEnhanced] no upload date for %@ (try %lu): HTTP %ld %@", videoID, (unsigned long)attempt + 1,
                         (long)([response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0),
                         error.localizedDescription ?: @"");
            if (attempt < 2) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((attempt + 1) * 5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UYTUDFetch(videoID, attempt + 1);
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            gUploadDates[videoID] = date;
            [gAskedAt removeObjectForKey:videoID];
            for (UIView *thumbnail in [[gWaiting keyEnumerator] allObjects])
                if ([[gWaiting objectForKey:thumbnail] isEqualToString:videoID]) UYTUDShow(thumbnail, videoID);
        });
    }] resume];
}

static void UYTUDRemove(UIView *thumbnail) {
    if (!thumbnail) return;
    [gWaiting removeObjectForKey:thumbnail];
    UIView *badge = objc_getAssociatedObject(thumbnail, kBadgeKey);
    badge.hidden = YES;
}

// The duration badge at the bottom right: on the History page it has an identifier,
// on the You tab's cards it's the frosted glass one.
static UIView *UYTUDDurationBadge(UIView *thumbnail, UIView *view, int depth) {
    CGSize size = thumbnail.bounds.size;
    for (UIView *subview in view.subviews) {
        if (subview.hidden || [subview isKindOfClass:[UYTUploadDateBadge class]]) continue;
        if ([subview.accessibilityIdentifier isEqualToString:@"id.time.status.overlay.badge"] || [subview isKindOfClass:%c(YTFrostedGlassView)]) {
            CGRect frame = [subview convertRect:subview.bounds toView:thumbnail];
            if (frame.size.height > 0 && CGRectGetMidX(frame) > size.width / 2 && CGRectGetMidY(frame) > size.height / 2) return subview;
        }
        UIView *found = depth < 2 ? UYTUDDurationBadge(thumbnail, subview, depth + 1) : nil;
        if (found) return found;
    }
    return nil;
}

// Mirrors the duration badge: same size and distance from the edge, same look.
static void UYTUDShow(UIView *thumbnail, NSString *videoID) {
    UYTUploadDateBadge *badge = objc_getAssociatedObject(thumbnail, kBadgeKey);
    NSDate *date = gUploadDates[videoID];
    if (!date) {
        badge.hidden = YES;
        [gWaiting setObject:videoID forKey:thumbnail];
        UYTUDFetch(videoID, 0);
        return;
    }
    [gWaiting removeObjectForKey:thumbnail];

    // The History page's duration badge is a plain dark box; the You tab's cards use frosted glass.
    BOOL plain = [thumbnail isKindOfClass:%c(YTVideoThumbnailView)];
    if (!badge) {
        badge = [UYTUploadDateBadge new];
        badge.userInteractionEnabled = NO;
        badge.clipsToBounds = YES;
        if (plain) {
            badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
            badge.layer.cornerRadius = 4;
        } else {
            UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
            glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [badge addSubview:glass];
            badge.layer.cornerRadius = 10;
        }
        badge.label = [UILabel new];
        badge.label.font = [UIFont systemFontOfSize:12 weight:plain ? UIFontWeightMedium : UIFontWeightSemibold];
        badge.label.textColor = [UIColor whiteColor];
        badge.label.textAlignment = NSTextAlignmentCenter;
        badge.label.adjustsFontSizeToFitWidth = YES;
        badge.label.minimumScaleFactor = 0.7;
        [badge addSubview:badge.label];
        objc_setAssociatedObject(thumbnail, kBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (badge.superview != thumbnail) [thumbnail addSubview:badge];
    else [thumbnail bringSubviewToFront:badge];
    badge.hidden = NO;

    CGSize size = thumbnail.bounds.size;
    CGFloat inset = 8, height = 20, bottom = size.height - inset, room = size.width - 2 * inset;
    UIView *duration = UYTUDDurationBadge(thumbnail, thumbnail, 0);
    if (duration) {
        CGRect frame = [duration convertRect:duration.bounds toView:thumbnail];
        inset = size.width - CGRectGetMaxX(frame);
        height = frame.size.height;
        bottom = CGRectGetMaxY(frame);
        room = CGRectGetMinX(frame) - inset - 4;
    }
    CGFloat padding = 12;
    NSString *text = UYTUDAgeText(date, NO);
    if (ceil([text sizeWithAttributes:@{NSFontAttributeName: badge.label.font}].width) + padding > room) text = UYTUDAgeText(date, YES);
    badge.label.text = text;
    CGFloat width = MIN(ceil([badge.label sizeThatFits:CGSizeMake(CGFLOAT_MAX, height)].width) + padding, MAX(room, 0));
    badge.frame = CGRectMake(inset, bottom - height, width, height);
    badge.subviews.firstObject.frame = badge.bounds;
    badge.label.frame = badge.bounds;
}

// History page rows
static void UYTUDUpdateRow(UIView *row) {
    UIView *thumbnail = UYTUDIvar(row, "_videoThumbnailView");
    if (![thumbnail isKindOfClass:[UIView class]]) return;
    id entry = UYTUDCall(row, @"entry");
    NSString *videoID = UYTUDCall(entry, @"videoId");
    BOOL datePresent = [entry respondsToSelector:@selector(hasPublishedTimeText)] && ((BOOL (*)(id, SEL))objc_msgSend)(entry, @selector(hasPublishedTimeText));
    if (IS_ENABLED(kShowUploadDateInHistory) && [videoID isKindOfClass:[NSString class]] && videoID.length && !datePresent && UYTUDInHistory(row)) {
        [thumbnail layoutIfNeeded];
        UYTUDShow(thumbnail, videoID);
    } else {
        UYTUDRemove(thumbnail);
    }
}

// The You tab's History shelf: video cards built from YouTube's elements, whose thumbnail
// image (i.ytimg.com/vi/<video ID>/...) tells which video it is. One cell can hold one card
// or, in YouTube's newer You tab, the whole shelf.
static void UYTUDFindViews(UIView *view, NSString *identifier, NSMutableArray<UIView *> *found) {
    if ([view.accessibilityIdentifier isEqualToString:identifier]) {
        [found addObject:view];
        return;
    }
    if ([view isKindOfClass:[UICollectionView class]]) return;  // other cells handle themselves
    for (UIView *subview in view.subviews) UYTUDFindViews(subview, identifier, found);
}

static NSString *UYTUDVideoIDFromURL(NSURL *url) {
    if (![url isKindOfClass:[NSURL class]] || ![url.host hasSuffix:@"ytimg.com"]) return nil;
    NSArray<NSString *> *parts = url.pathComponents;
    for (NSUInteger i = 0; i + 1 < parts.count; i++)
        if ([parts[i] isEqualToString:@"vi"] || [parts[i] isEqualToString:@"vi_webp"]) return parts[i + 1];
    return nil;
}

static NSString *UYTUDVideoIDFromNode(id node, int depth) {
    NSString *found = [node respondsToSelector:@selector(URL)] ? UYTUDVideoIDFromURL(UYTUDCall(node, @"URL")) : nil;
    if (found) return found;
    if (depth > 3) return nil;
    id subnodes = UYTUDCall(node, @"subnodes");
    for (id subnode in [subnodes isKindOfClass:[NSArray class]] ? subnodes : @[]) {
        NSString *videoID = UYTUDVideoIDFromNode(subnode, depth + 1);
        if (videoID) return videoID;
    }
    return nil;
}

static void UYTUDUpdateThumbnail(UIView *thumbnail, NSString *videoID) {
    if (IS_ENABLED(kShowUploadDateInHistory) && videoID.length) UYTUDShow(thumbnail, videoID);
    else UYTUDRemove(thumbnail);
}

static void UYTUDUpdateCards(ASDisplayNode *cellNode) {
    if (![NSThread isMainThread] || !cellNode.isNodeLoaded) return;
    UIView *view = cellNode.view;
    if (!view.window || !UYTUDInHistory(view)) return;
    NSMutableArray<UIView *> *cards = [NSMutableArray array];
    UYTUDFindViews(view, @"eml.video_card", cards);
    for (UIView *card in cards) {
        NSMutableArray<UIView *> *thumbnails = [NSMutableArray array];
        UYTUDFindViews(card, @"eml.thumbnail", thumbnails);
        UIView *thumbnail = thumbnails.firstObject;
        if (thumbnail) UYTUDUpdateThumbnail(thumbnail, UYTUDVideoIDFromNode(UYTUDCall(thumbnail, @"asyncdisplaykit_node"), 0));
    }
}

// A card's thumbnail image coming into view, wherever its card is.
static void UYTUDUpdateImage(ASDisplayNode *imageNode) {
    if (![NSThread isMainThread]) return;
    NSString *videoID = UYTUDVideoIDFromURL(UYTUDCall(imageNode, @"URL"));
    if (!videoID) return;
    ASDisplayNode *node = UYTUDCall(imageNode, @"supernode");
    for (int depth = 0; node && depth < 4; depth++, node = UYTUDCall(node, @"supernode")) {
        if (!node.isNodeLoaded || node.isLayerBacked) continue;
        UIView *view = node.view;
        if (![view.accessibilityIdentifier isEqualToString:@"eml.thumbnail"]) continue;
        if (view.window && UYTUDInHistory(view)) UYTUDUpdateThumbnail(view, videoID);
        return;
    }
}

%hook YTGridVideoView
- (void)setEntry:(id)entry {
    %orig;
    UYTUDUpdateRow((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    UYTUDUpdateRow((UIView *)self);
}
- (void)didMoveToWindow {  // back from Settings, where the switch may have changed
    %orig;
    if (((UIView *)self).window) UYTUDUpdateRow((UIView *)self);
}
%end

%hook ELMCellNode
- (void)didEnterHierarchy {
    %orig;
    UYTUDUpdateCards(self);
}
- (void)layoutDidFinish {
    %orig;
    UYTUDUpdateCards(self);
}
%end

%hook ELMImageNode
- (void)didEnterVisibleState {
    %orig;
    UYTUDUpdateImage((ASDisplayNode *)self);
}
%end

%ctor {
    gUploadDates = [NSMutableDictionary dictionary];
    gAskedAt = [NSMutableDictionary dictionary];
    gWaiting = [NSMapTable weakToStrongObjectsMapTable];
    %init;
}
