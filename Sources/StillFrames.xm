#import "uYouPlus.h"
#import "UYTLog.h"

// Issue #1061: replace creator covers with one of YouTube's own auto-generated
// still frames. i.ytimg.com exposes three landscape frames per video (hq1/hq2/
// hq3 at 25/50/75%), portrait Shorts frames (oar1/oar2/oar3) and high-resolution
// frames (maxres1/maxres2/maxres3) when the upload has them. This mirrors the
// URL swap Clickbait Remover performs in the browser, so no extra network calls
// or DeArrow account are needed. Opt-in only; the original cover is untouched
// while the toggle is off.
//
// The frame names are the ones the browser extension recognises. Chapter covers
// ("hqdefault_26000.jpg") and live-stream covers are left alone because they do
// not match this pattern; YouTube has no frames for a stream that has not ended.

static NSRegularExpression *UYTStillFrameExpression(void) {
    static NSRegularExpression *expression;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        expression = [NSRegularExpression regularExpressionWithPattern:
            @"^(https?://i[0-9]?\\.ytimg\\.com/(?:vi|vi_webp)/[^/]+/)"
             "(default|hqdefault|mqdefault|sddefault|hq720|hq[123]"
             "|oardefault|sardefault|oar[123]|maxresdefault|maxres[123])"
             "(_custom_[0-9]+)?\\.(jpg|jpeg|webp)(\\?.*)?$"
            options:NSRegularExpressionCaseInsensitive
              error:nil];
    });
    return expression;
}

static NSString *UYTStillFrameURLString(NSString *string) {
    if (![string isKindOfClass:[NSString class]] || string.length < 24) return nil;
    if (![string hasPrefix:@"http"]) return nil;
    if ([string rangeOfString:@"ytimg.com/" options:NSCaseInsensitiveSearch].location == NSNotFound) return nil;

    NSTextCheckingResult *match = [UYTStillFrameExpression() firstMatchInString:string
                                                                        options:0
                                                                          range:NSMakeRange(0, string.length)];
    if (!match) return nil;

    NSString *name = [[string substringWithRange:[match rangeAtIndex:2]] lowercaseString];
    // Already a still frame: leave it alone (also keeps a second rewrite a no-op).
    if ([name rangeOfString:@"^(hq|oar|maxres)[123]$" options:NSRegularExpressionSearch].location != NSNotFound) {
        return nil;
    }

    NSString *kind = @"hq";
    if ([name hasPrefix:@"oar"] || [name hasPrefix:@"sar"]) {
        kind = @"oar";           // Shorts, portrait
    } else if ([name hasPrefix:@"maxres"]) {
        kind = @"maxres";        // 1280x720 covers
    }

    NSString *prefix = [string substringWithRange:[match rangeAtIndex:1]];
    NSString *extension = [string substringWithRange:[match rangeAtIndex:4]];
    NSString *query = @"";
    NSRange queryRange = [match rangeAtIndex:5];
    if (queryRange.location != NSNotFound) {
        query = [string substringWithRange:queryRange];
    }

    // Frame 2 is the middle of the video, which avoids black intros and the
    // first-scene spoilers of frame 1.
    return [NSString stringWithFormat:@"%@%@2.%@%@", prefix, kind, extension, query];
}

%hook NSURL

+ (instancetype)URLWithString:(NSString *)URLString {
    if (IS_ENABLED(kReplaceThumbnailsWithStillFrames)) {
        NSString *replacement = UYTStillFrameURLString(URLString);
        if (replacement) {
            static BOOL logged;
            if (!logged) {
                logged = YES;
                UYTDebugInfo(@"[StillFrames] rewriting thumbnails, e.g. %@ -> %@", URLString, replacement);
            }
            return %orig(replacement);
        }
    }
    return %orig;
}

%end
