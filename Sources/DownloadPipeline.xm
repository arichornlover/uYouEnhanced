
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "DownloadPipeline.h"
#import "UYTFileSize.h"
#import <UIKit/UIKit.h>

@interface DownloadsManager : NSObject
+ (instancetype)sharedInstance;
@end

@interface AFHTTPSessionManager : NSObject
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request
                                             progress:(void (^)(NSProgress *progress))progressPtr
                                          destination:(NSURL *(^)(NSURL *targetPath, NSURLResponse *response))destination
                                    completionHandler:(void (^)(NSURLResponse *response, NSURL *filePath, NSError *error))completionHandler;
@end

@interface DownloadItem : NSObject
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSString *filePath;
@property (nonatomic, strong) NSString *cachedPath;
- (void)setRemoteURL:(NSURL *)url;
@end

static NSString * const UYTInnertubeURL = @"https://www.youtube.com/youtubei/v1/player?key=AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc";
static NSString * const UYTFallbackAppVersion = @"20.10.4"; // never reuse as an ANDROID clientVersion (HTTP 400 -> -1002, #1010)

static NSString *UYTAppVersion(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        if (!v.length) v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
        cached = v.length ? v : UYTFallbackAppVersion;
    });
    return cached;
}

static NSString *UYTIOSVersion(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cached = [[UIDevice currentDevice] systemVersion] ?: @"0.0";
    });
    return cached;
}

static NSString *UYTIOSModel(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cached = [[UIDevice currentDevice] model] ?: @"iPhone";
    });
    return cached;
}

#import "UYTLog.h"
#import "YTSigDecipher.h"

@implementation UYTStreamFormat
- (instancetype)init {
    self = [super init];
    if (self) {
        _containerRank = -1;
        _codecRank = -1;
    }
    return self;
}
@end

// hasVideo/hasAudio come from WHICH LIST the format arrived in, not a
// qualityLabel probe (raw adaptiveFormats have none - the old test misflagged
// video-only formats, so the audio slot could get the whole video).
static UYTStreamFormat *UYTStreamFormatFromDict(NSDictionary *f, NSString *url, BOOL fromMuxedList) {
    UYTStreamFormat *sf = [[UYTStreamFormat alloc] init];
    sf.url = url;
    sf.itag = [f[@"itag"] integerValue];
    sf.mimeType = f[@"mimeType"];
    sf.bitrate = [f[@"bitrate"] longLongValue];
    sf.qualityLabel = f[@"qualityLabel"];
    // Videos with auto-dubbed languages list one audio stream per language, all
    // with the same itag/bitrate. Without this the first one (often a dub) wins.
    NSString *xtags = @"";
    NSURLComponents *urlParts = [NSURLComponents componentsWithString:url ?: @""];
    for (NSURLQueryItem *q in urlParts.queryItems ?: @[]) {
        if ([q.name isEqualToString:@"xtags"]) { xtags = q.value ?: @""; break; }
    }
    NSDictionary *track = [f[@"audioTrack"] isKindOfClass:[NSDictionary class]] ? f[@"audioTrack"] : nil;
    BOOL isDefault = [track[@"audioIsDefault"] boolValue];
    BOOL isDubbed = [track[@"isAutoDubbed"] boolValue] || [xtags containsString:@"acont=dubbed"];
    sf.isOriginalAudio = !isDubbed && (isDefault || !track || [xtags containsString:@"acont=original"]);
    sf.isDRCAudio = [xtags containsString:@"drc=1"];
    NSString *m = (sf.mimeType ?: @"").lowercaseString;
    if (fromMuxedList) {
        sf.hasVideo = YES;
        sf.hasAudio = YES;
    } else if ([m hasPrefix:@"audio/"]) {
        sf.hasVideo = NO;
        sf.hasAudio = YES;
    } else {
        sf.hasVideo = YES;
        sf.hasAudio = NO;
    }
    return sf;
}

// Lightweight media-host probe: cancels immediately once HTTP response headers
// arrive, so we catch googlevideo.com HTTP 403 without downloading body bytes.
// Asks for the whole file: a blocked URL still answers a small Range with 206.
@interface UYTProbeSessionDelegate : NSObject <NSURLSessionDataDelegate>
- (void)registerCallback:(void (^)(NSInteger statusCode, NSError *error))cb forTaskID:(NSUInteger)taskID;
@end

@implementation UYTProbeSessionDelegate {
    NSMutableDictionary<NSNumber *, void (^)(NSInteger statusCode, NSError *error)> *_callbacks;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _callbacks = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)registerCallback:(void (^)(NSInteger, NSError *))cb forTaskID:(NSUInteger)taskID {
    if (!cb) return;
    @synchronized(self) {
        _callbacks[@(taskID)] = [cb copy];
    }
}

- (void (^)(NSInteger, NSError *))takeCallbackForTaskID:(NSUInteger)taskID {
    @synchronized(self) {
        NSNumber *key = @(taskID);
        void (^cb)(NSInteger, NSError *) = _callbacks[key];
        if (cb) [_callbacks removeObjectForKey:key];
        return cb;
    }
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition disposition))completionHandler {
    NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]]
        ? (NSInteger)((NSHTTPURLResponse *)response).statusCode : 0;
    void (^cb)(NSInteger, NSError *) = [self takeCallbackForTaskID:dataTask.taskIdentifier];
    completionHandler(NSURLSessionResponseCancel);
    if (cb) cb(status, nil);
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(NSError *)error {
    void (^cb)(NSInteger, NSError *) = [self takeCallbackForTaskID:task.taskIdentifier];
    if (cb) cb(0, error);
}

@end

static void UYTProbeMediaURL(NSString *urlString, void (^completion)(NSInteger statusCode, NSError *error)) {
    NSURL *url = urlString.length ? [NSURL URLWithString:urlString] : nil;
    if (!url) {
        if (completion) completion(0, nil);
        return;
    }
    static UYTProbeSessionDelegate *delegate = nil;
    static NSURLSession *probeSession = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        delegate = [UYTProbeSessionDelegate new];
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 8.0;
        cfg.timeoutIntervalForResource = 10.0;
        probeSession = [NSURLSession sessionWithConfiguration:cfg delegate:delegate delegateQueue:nil];
    });
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:8.0];
    req.HTTPMethod = @"GET";
    NSURLSessionDataTask *task = [probeSession dataTaskWithRequest:req];
    if (!task) {
        if (completion) completion(0, nil);
        return;
    }
    [delegate registerCallback:completion forTaskID:task.taskIdentifier];
    [task resume];
}

static NSInteger UYTFormatContainerRank(UYTStreamFormat *f);
static NSInteger UYTFormatCodecRank(UYTStreamFormat *f);
static BOOL UYTFormatIsBetter(UYTStreamFormat *candidate, UYTStreamFormat *current);
static NSString *UYTFormatDesc(UYTStreamFormat *f);
static void UYTResolvedEntrySet(NSString *vid, NSString *key, id value);

@implementation UYTDownloadPipeline

// ============================================================================
// Innertube client table
// ============================================================================
// One record per client keeps clientName + clientVersion + User-Agent a
// self-consistent triple (a mismatched triple answers HTTP 400).

static NSArray<NSDictionary *> *UYTClientProfiles(void) {
    static NSArray *profiles = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *iosVersion = UYTAppVersion();
        NSString *iosUA = [NSString stringWithFormat:
            @"com.google.ios.youtube/%@ (%@; U; CPU iPhone OS %@ like Mac OS X; en_US)",
            iosVersion, UYTIOSModel(),
            [UYTIOSVersion() stringByReplacingOccurrencesOfString:@"." withString:@"_"]];

        // Ordered best -> worst. PO-token-free, JS-less clients go first so
        // adaptive media URLs do not 403 on googlevideo.com (#1024).
        NSArray *rows = @[
            // 0 - visionOS: no JS player or GVS PO token required; full format ladder.
            //     "Made for kids" videos are unavailable here, so IOS_PRODUCER follows.
            @{@"name": @"VISIONOS", @"clientId": @"101", @"version": @"1.02",
              @"ua": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
              @"make": @"Apple", @"model": @"RealityDevice17,1",
              @"osName": @"visionOS", @"osVersion": @"26.5.23O471"},

            // 1 - iOS Producer: no JS player or GVS PO token required, works on
            //     "Made for kids" videos, and returns H.264 + mp4a streams.
            @{@"name": @"IOS_PRODUCER", @"clientId": @"92", @"version": @"0.147.945",
              @"ua": @"com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
              @"make": @"Apple", @"model": @"iPhone16,2",
              @"osName": @"iPhone", @"osVersion": @"18.3.2.22D82"},

            // 2 - running app's own iOS identity (fallback: adaptive streams
            //     currently require a GVS PO token and return HTTP 403 without one).
            @{@"name": @"IOS", @"clientId": @"5", @"version": iosVersion, @"ua": iosUA,
              @"make": @"Apple", @"model": UYTIOSModel(),
              @"osName": @"iPhone", @"osVersion": UYTIOSVersion()},

            // 3 - current Android release fallback.
            @{@"name": @"ANDROID", @"clientId": @"3", @"version": @"21.26.364",
              @"ua": @"com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip",
              @"make": @"Google", @"model": @"Pixel 7",
              @"osName": @"Android", @"osVersion": @"11", @"androidSdkVersion": @30},

            // 4 - Android VR fallback.
            @{@"name": @"ANDROID_VR", @"clientId": @"28", @"version": @"1.65.10",
              @"ua": @"com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
              @"make": @"Oculus", @"model": @"Quest 3",
              @"osName": @"Android", @"osVersion": @"12L", @"androidSdkVersion": @32},
        ];

        NSMutableArray *built = [NSMutableArray arrayWithCapacity:rows.count];
        for (NSDictionary *r in rows) {
            NSMutableDictionary *client = [@{
                @"clientName": r[@"name"],
                @"clientVersion": r[@"version"],
                @"deviceMake": r[@"make"],
                @"deviceModel": r[@"model"],
                @"osName": r[@"osName"],
                @"osVersion": r[@"osVersion"],
                @"userAgent": r[@"ua"],
                @"hl": @"en",
                @"timeZone": @"UTC",
                @"utcOffsetMinutes": @0
            } mutableCopy];
            if (r[@"androidSdkVersion"]) client[@"androidSdkVersion"] = r[@"androidSdkVersion"];
            [built addObject:@{
                @"name": r[@"name"],
                @"clientId": r[@"clientId"],
                @"version": r[@"version"],
                @"userAgent": r[@"ua"],
                @"context": @{
                    @"context": @{@"client": [client copy]},
                    @"contentCheckOk": @YES,
                    @"racyCheckOk": @YES
                }
            }];
        }
        profiles = built;
    });
    return profiles;
}

// ============================================================================
// Per-client health
// ============================================================================
// A 400/403 kills a client for a while; remember and skip it so retries rotate
// onto a working client instead of re-paying the same doomed round-trip.

static const NSTimeInterval UYTClientCooldown = 120.0;

static NSMutableDictionary<NSNumber *, NSNumber *> *UYTClientStrikes; // idx -> strikes
static NSMutableDictionary<NSNumber *, NSDate *> *UYTClientRetryAfter; // idx -> date
static NSObject *UYTClientHealthLock;
static int UYTLastGoodClient = 0;

static void UYTEnsureClientHealth(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UYTClientStrikes = [NSMutableDictionary dictionary];
        UYTClientRetryAfter = [NSMutableDictionary dictionary];
        UYTClientHealthLock = [NSObject new];
    });
}

static void UYTPenalizeClient(int idx, NSInteger weight) {
    UYTEnsureClientHealth();
    @synchronized(UYTClientHealthLock) {
        NSNumber *k = @(idx);
        NSInteger strikes = UYTClientStrikes[k].integerValue + weight;
        UYTClientStrikes[k] = @(strikes);
        // Exponential backoff, capped at 4 strikes: a transient blip recovers
        // in ~2 min, a client YouTube retired is only re-probed every ~16 min.
        NSInteger shift = strikes - 1;
        if (shift < 0) shift = 0;
        if (shift > 3) shift = 3;
        UYTClientRetryAfter[k] = [NSDate dateWithTimeIntervalSinceNow:UYTClientCooldown * (1 << shift)];
    }
}

static void UYTRewardClient(int idx) {
    UYTEnsureClientHealth();
    @synchronized(UYTClientHealthLock) {
        [UYTClientStrikes removeObjectForKey:@(idx)];
        [UYTClientRetryAfter removeObjectForKey:@(idx)];
        UYTLastGoodClient = idx;
    }
}

static int UYTLastGoodClientIndex(void) {
    UYTEnsureClientHealth();
    @synchronized(UYTClientHealthLock) {
        return UYTLastGoodClient;
    }
}

static BOOL UYTClientInCooldown(int idx) {
    UYTEnsureClientHealth();
    @synchronized(UYTClientHealthLock) {
        NSNumber *k = @(idx);
        NSDate *retry = UYTClientRetryAfter[k];
        if (!retry) return NO;
        if ([retry timeIntervalSinceNow] <= 0) {
            // Cooldown expired: forget the strikes so a recovered client
            // starts from a clean slate.
            [UYTClientRetryAfter removeObjectForKey:k];
            [UYTClientStrikes removeObjectForKey:k];
            return NO;
        }
        return YES;
    }
}

// Rotation order: the client that worked last goes first, then every client
// that is not in cooldown, then - only when nothing else is left - the ones
// still cooling down. Degraded clients are kept, just pushed to the back.
static NSArray<NSNumber *> *UYTClientOrder(void) {
    NSInteger count = (NSInteger)UYTClientProfiles().count;
    NSMutableArray<NSNumber *> *ready = [NSMutableArray array];
    NSMutableArray<NSNumber *> *cooling = [NSMutableArray array];

    int lastGood = UYTLastGoodClientIndex();
    if (lastGood >= 0 && lastGood < count && !UYTClientInCooldown(lastGood)) {
        [ready addObject:@(lastGood)];
    } else {
        lastGood = -1;
    }
    for (NSInteger i = 0; i < count; i++) {
        if (i == lastGood) continue;
        if (UYTClientInCooldown((int)i)) [cooling addObject:@(i)];
        else [ready addObject:@(i)];
    }
    [ready addObjectsFromArray:cooling];
    return ready;
}

+ (NSDictionary *)clientProfileForIndex:(int)idx {
    NSArray *profiles = UYTClientProfiles();
    return profiles[idx >= 0 && idx < (int)profiles.count ? idx : 0];
}

+ (NSDictionary *)clientContextForIndex:(int)idx {
    return [self clientProfileForIndex:idx][@"context"];
}

+ (NSString *)userAgentForClientIndex:(int)idx {
    return [self clientProfileForIndex:idx][@"userAgent"];
}

+ (NSString *)clientNameForIndex:(int)idx {
    NSString *n = [self clientProfileForIndex:idx][@"name"];
    return n.length ? n : @"?";
}

// Innertube reports *why* it refused in the body; surface it for the log.
+ (NSString *)hintFromResponseData:(NSData *)data {
    if (!data.length) return @"empty body";
    @try {
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:[NSDictionary class]]) return @"unparseable body";
        id play = ((NSDictionary *)json)[@"playabilityStatus"];
        if ([play isKindOfClass:[NSDictionary class]]) {
            NSString *status = ((NSDictionary *)play)[@"status"];
            NSString *reason = ((NSDictionary *)play)[@"reason"];
            if (status.length) return reason.length
                ? [NSString stringWithFormat:@"%@ (%@)", status, reason] : status;
        }
        id errors = nil;
        id top = ((NSDictionary *)json)[@"error"];
        if ([top isKindOfClass:[NSDictionary class]]) errors = ((NSDictionary *)top)[@"errors"];
        if ([errors isKindOfClass:[NSArray class]] && ((NSArray *)errors).count) {
            id msg = ((NSDictionary *)((NSArray *)errors).firstObject)[@"message"];
            if ([msg isKindOfClass:[NSString class]]) return msg;
        }
        return @"no streamingData";
    } @catch (NSException *e) {
        return @"unparseable body";
    }
}

+ (void)probeFormats:(NSArray<UYTStreamFormat *> *)formats
           forClient:(int)idx
             videoID:(NSString *)videoID
          completion:(void (^)(NSArray<UYTStreamFormat *> *formats, NSError *error))completion {
    if (!completion) return;
    NSString *clientName = [self clientNameForIndex:idx];
    // Probe an adaptive stream first: itag 18 (muxed) can occasionally bypass
    // GVS PO token enforcement even when adaptive itags (140/137) return 403.
    UYTStreamFormat *probe = [self bestAudioFormat:formats]
                          ?: [self bestVideoFormat:formats]
                          ?: [self bestMuxedFormat:formats];
    if (!probe.url.length) {
        completion(formats, nil);
        return;
    }
    UYTProbeMediaURL(probe.url, ^(NSInteger statusCode, NSError *probeErr) {
        if (statusCode >= 400 && statusCode < 500) {
            UYTPenalizeClient(idx, 2);
            UYTDebugErr(@"probe %@ (client %d) REJECTED HTTP %ld on itag=%ld for %@",
                        clientName, idx, (long)statusCode, (long)probe.itag, videoID);
            completion(@[], [NSError errorWithDomain:@"UYTDownload" code:-1003 userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"%@ media host rejected itag %ld (HTTP %ld)",
                                            clientName, (long)probe.itag, (long)statusCode],
                @"UYTHTTPStatus": @(statusCode),
                @"UYTClientName": clientName
            }]);
            return;
        }
        if (probeErr || statusCode >= 500) {
            UYTDebugWarn(@"probe %@ (client %d) inconclusive (status=%ld err=%@) on itag=%ld for %@",
                         clientName, idx, (long)statusCode,
                         probeErr.localizedDescription ?: @"none", (long)probe.itag, videoID);
        } else {
            UYTDebugInfo(@"probe %@ (client %d) OK HTTP %ld on itag=%ld for %@ (%lu formats)",
                         clientName, idx, (long)statusCode, (long)probe.itag, videoID,
                         (unsigned long)formats.count);
        }
        completion(formats, nil);
    });
}

+ (void)tryClient:(int)idx
          onVideo:(NSString *)videoID
         progress:(void (^)(double frac, unsigned long long bytes))progress
       completion:(void (^)(NSArray<UYTStreamFormat *> *formats, NSError *error))completion {
    NSDictionary *profile = [self clientProfileForIndex:idx];
    NSString *clientName = [self clientNameForIndex:idx];
    NSMutableDictionary *body = [[self clientContextForIndex:idx] mutableCopy];
    body[@"videoId"] = videoID;
    body[@"playbackContext"] = @{@"contentPlaybackContext": @{@"html5Preference": @"HTML5_PREF_WANTS"}};

    NSURL *url = [NSURL URLWithString:UYTInnertubeURL];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:[self userAgentForClientIndex:idx] forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"https://www.youtube.com" forHTTPHeaderField:@"Origin"];
    if ([profile[@"clientId"] isKindOfClass:[NSString class]] && [profile[@"clientId"] length]) {
        [req setValue:profile[@"clientId"] forHTTPHeaderField:@"X-YouTube-Client-Name"];
    }
    if ([profile[@"version"] isKindOfClass:[NSString class]] && [profile[@"version"] length]) {
        [req setValue:profile[@"version"] forHTTPHeaderField:@"X-YouTube-Client-Version"];
    }
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    if (progress) progress(0.0, 0);
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]]
                ? (NSInteger)((NSHTTPURLResponse *)resp).statusCode : 200;

            if (err || !data) {
                UYTPenalizeClient(idx, 1);
                UYTDebugErr(@"fetch %@ (client %d) network error for %@: %@", clientName, idx, videoID,
                            err.localizedDescription ?: @"empty response");
                completion(@[], err ?: [NSError errorWithDomain:@"UYTDownload" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"empty response"}]);
                return;
            }

            // 400/403 = Innertube refused the client triple: penalise hard.
            if (status == 400 || status == 401 || status == 403) {
                UYTPenalizeClient(idx, 2);
                UYTDebugErr(@"fetch %@ (client %d) REJECTED HTTP %ld for %@: %@", clientName, idx,
                            (long)status, videoID, [self hintFromResponseData:data]);
                completion(@[], [NSError errorWithDomain:@"UYTDownload" code:-1002 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Innertube rejected %@ (HTTP %ld)", clientName, (long)status],
                    @"UYTHTTPStatus": @(status),
                    @"UYTClientName": clientName
                }]);
                return;
            }

            if (status >= 500) {
                // Server-side: penalise softly, these often recover on their own.
                UYTPenalizeClient(idx, 1);
                UYTDebugErr(@"fetch %@ (client %d) server error HTTP %ld for %@", clientName, idx,
                            (long)status, videoID);
                completion(@[], [NSError errorWithDomain:@"UYTDownload" code:-1 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Innertube HTTP %ld", (long)status],
                    @"UYTHTTPStatus": @(status),
                    @"UYTClientName": clientName
                }]);
                return;
            }
            NSMutableArray *out = [NSMutableArray array];
            NSMutableArray<NSDictionary *> *ciphered = [NSMutableArray array];
            NSMutableArray<NSNumber *> *cipheredIsMuxed = [NSMutableArray array];
            id rawJson = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSDictionary *json = [rawJson isKindOfClass:[NSDictionary class]] ? rawJson : nil;
            NSDictionary *streamingData = [json[@"streamingData"] isKindOfClass:[NSDictionary class]]
                ? json[@"streamingData"] : nil;
            if (streamingData) {
                NSArray *streams = [streamingData[@"adaptiveFormats"] isKindOfClass:[NSArray class]]
                    ? streamingData[@"adaptiveFormats"] : nil;
                NSArray *muxed = [streamingData[@"formats"] isKindOfClass:[NSArray class]]
                    ? streamingData[@"formats"] : nil;
                NSArray *lists[2] = {streams ?: @[], muxed ?: @[]};
                for (int li = 0; li < 2; li++) {
                    for (id item in lists[li]) {
                        if (![item isKindOfClass:[NSDictionary class]]) continue;
                        NSDictionary *f = (NSDictionary *)item;
                        id rawURL = f[@"url"];
                        if ([rawURL isKindOfClass:[NSString class]] && [(NSString *)rawURL length]) {
                            [out addObject:UYTStreamFormatFromDict(f, (NSString *)rawURL, li == 1)];
                            continue;
                        }
                        id rawCipher = f[@"signatureCipher"] ?: f[@"cipher"];
                        if ([rawCipher isKindOfClass:[NSString class]] && [(NSString *)rawCipher length]) {
                            [ciphered addObject:f];
                            [cipheredIsMuxed addObject:@(li == 1)];
                        }
                    }
                }
            }
            if (!out.count && !ciphered.count) {
                // A 200 with no streamingData is a dead client too; rotate it.
                UYTPenalizeClient(idx, 1);
                UYTDebugErr(@"fetch %@ (client %d) no usable URLs for %@: %@", clientName, idx, videoID,
                            [self hintFromResponseData:data]);
                completion(@[], [NSError errorWithDomain:@"UYTDownload" code:-1002 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"%@ returned no playable formats", clientName],
                    @"UYTHTTPStatus": @(status),
                    @"UYTClientName": clientName
                }]);
                return;
            }
            if (!ciphered.count) {
                UYTDebugInfo(@"fetch %@ (client %d) OK: %lu formats for %@ — probing media host",
                             clientName, idx, (unsigned long)out.count, videoID);
                [self probeFormats:out forClient:idx videoID:videoID completion:completion];
                return;
            }
            UYTDebugInfo(@"[UYTPipeline] client %d (%@): %lu direct + %lu ciphered for %@", idx,
                         clientName, (unsigned long)out.count, (unsigned long)ciphered.count, videoID);
            [UYTSigDecipher playerContextForVideoID:videoID completion:^(UYTPlayerJSContext *player, NSError *sigErr) {
                if (!player) {
                    UYTDebugErr(@"[UYTPipeline] decipher unavailable for %@ (%@)", videoID,
                                sigErr.localizedDescription ?: @"no player context");
                    // NOT penalising here: decipher failure is client-independent.
                    if (out.count) {
                        [self probeFormats:out forClient:idx videoID:videoID completion:completion];
                    } else {
                        completion(@[], sigErr ?: [NSError errorWithDomain:@"UYTDownload" code:-1002 userInfo:@{
                            NSLocalizedDescriptionKey: @"signature decipher unavailable",
                            @"UYTClientName": clientName
                        }]);
                    }
                    return;
                }
                NSUInteger deciphered = 0;
                for (NSUInteger ci = 0; ci < ciphered.count; ci++) {
                    NSDictionary *f = ciphered[ci];
                    BOOL isMuxed = ci < cipheredIsMuxed.count ? [cipheredIsMuxed[ci] boolValue] : NO;
                    NSString *cipher = f[@"signatureCipher"] ?: f[@"cipher"];
                    NSString *resolved = [UYTSigDecipher resolveURLFromSignatureCipher:cipher usingPlayer:player];
                    if (!resolved.length) continue;
                    [out addObject:UYTStreamFormatFromDict(f, resolved, isMuxed)];
                    deciphered++;
                }
                UYTDebugInfo(@"[UYTPipeline] deciphered %lu/%lu ciphered for %@", (unsigned long)deciphered,
                             (unsigned long)ciphered.count, videoID);
                if (out.count) {
                    UYTDebugInfo(@"fetch client %d OK: %lu formats for %@ — probing media host",
                                 idx, (unsigned long)out.count, videoID);
                    [self probeFormats:out forClient:idx videoID:videoID completion:completion];
                } else {
                    completion(@[], [NSError errorWithDomain:@"UYTDownload" code:-1002 userInfo:@{NSLocalizedDescriptionKey: @"all formats undecipherable"}]);
                }
            }];
        }];
    [task resume];
}

// order is snapshotted per download: each client is tried at most once.
+ (void)attempt:(NSUInteger)n
          order:(NSArray<NSNumber *> *)order
        onVideo:(NSString *)videoID
       progress:(void (^)(double frac, unsigned long long bytes))progress
completionWithClient:(void (^)(NSArray<UYTStreamFormat *> *formats, int clientIdx, NSError *error))completion
      lastError:(NSError *)lastError {
    if (n >= order.count) {
        NSString *tried = [order componentsJoinedByString:@", "];
        UYTDebugErr(@"all %lu clients failed for %@ (tried indices: %@; last: %@)",
                    (unsigned long)order.count, videoID, tried,
                    lastError.localizedDescription ?: @"no formats");
        completion(@[], -1, lastError ?: [NSError errorWithDomain:@"UYTDownload" code:-1 userInfo:@{
            NSLocalizedDescriptionKey: @"no client produced formats"
        }]);
        return;
    }
    int idx = order[n].intValue;
    [self tryClient:idx onVideo:videoID progress:progress completion:^(NSArray<UYTStreamFormat *> *formats, NSError *error) {
        if (formats.count) {
            // This client works: clear its strikes so the next download starts
            // from it first and the cooldown budget is released.
            UYTRewardClient(idx);
            UYTDebugInfo(@"[UYTPipeline] %@ (client %d) served %@ with %lu formats",
                         [self clientNameForIndex:idx], idx, videoID, (unsigned long)formats.count);
            completion(formats, idx, nil);
        } else {
            [self attempt:(n + 1) order:order onVideo:videoID progress:progress
                completionWithClient:completion lastError:error ?: lastError];
        }
    }];
}

+ (void)fetchFormatsForVideoID:(NSString *)videoID
                      isShorts:(BOOL)isShorts
                      progress:(void (^)(double frac, unsigned long long bytes))progress
          completionWithClient:(void (^)(NSArray<UYTStreamFormat *> *, int, NSError *))completion {
    (void)isShorts;
    // Order is recomputed per call, so a retry lands on a different client.
    NSArray<NSNumber *> *order = UYTClientOrder();
    UYTDebugInfo(@"[UYTPipeline] resolving %@ via clients: %@", videoID,
                 [order componentsJoinedByString:@", "]);
    [self attempt:0 order:order onVideo:videoID progress:progress completionWithClient:completion lastError:nil];
}

+ (void)fetchFormatsForVideoID:(NSString *)videoID
                      isShorts:(BOOL)isShorts
                      progress:(void (^)(double frac, unsigned long long bytes))progress
                    completion:(void (^)(NSArray<UYTStreamFormat *> *, NSError *))completion {
    [self fetchFormatsForVideoID:videoID isShorts:isShorts progress:progress
            completionWithClient:^(NSArray<UYTStreamFormat *> *formats, int clientIdx, NSError *error) {
        (void)clientIdx;
        if (completion) completion(formats, error);
    }];
}

+ (void)fetchFormatsForVideoID:(NSString *)videoID
                    completion:(void (^)(NSArray<UYTStreamFormat *> *, NSError *))completion {
    [self fetchFormatsForVideoID:videoID isShorts:NO progress:nil completion:completion];
}

+ (UYTStreamFormat *)bestMuxedFormat:(NSArray<UYTStreamFormat *> *)formats {
    UYTStreamFormat *best = nil;
    for (UYTStreamFormat *f in formats)
        if (f.hasVideo && f.hasAudio && UYTFormatIsBetter(f, best)) best = f;
    return best;
}

+ (UYTStreamFormat *)bestAudioFormat:(NSArray<UYTStreamFormat *> *)formats {
    UYTStreamFormat *best = nil;
    for (UYTStreamFormat *f in formats)
        if (f.hasAudio && !f.hasVideo && UYTFormatIsBetter(f, best)) best = f;
    return best;
}

+ (UYTStreamFormat *)bestVideoFormat:(NSArray<UYTStreamFormat *> *)formats {
    UYTStreamFormat *best = nil;
    for (UYTStreamFormat *f in formats)
        if (f.hasVideo && !f.hasAudio && UYTFormatIsBetter(f, best)) best = f;
    return best;
}

// #973: preferred quality may include an FPS suffix that YouTube omits from
// qualityLabel (for example 1440p60 requested on a 1440p50-only video).
static NSString *UYTRequestedResolution(NSString *qualityLabel) {
    if (!qualityLabel.length) return nil;
    static NSRegularExpression *regex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"([0-9]{3,4})p"
                                                          options:NSRegularExpressionCaseInsensitive
                                                            error:nil];
    });
    NSTextCheckingResult *match = [regex firstMatchInString:qualityLabel
                                                    options:0
                                                      range:NSMakeRange(0, qualityLabel.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [qualityLabel substringWithRange:[match rangeAtIndex:1]];
}

+ (UYTStreamFormat *)bestVideoFormat:(NSArray<UYTStreamFormat *> *)formats
                        qualityLabel:(NSString *)qualityLabel {
    if (!qualityLabel.length) return [self bestVideoFormat:formats];
    UYTStreamFormat *exact = nil;
    UYTStreamFormat *sameResolution = nil;
    NSString *wantedResolution = UYTRequestedResolution(qualityLabel);
    for (UYTStreamFormat *f in formats) {
        if (!f.hasVideo || f.hasAudio) continue;
        NSString *ql = f.qualityLabel.length ? f.qualityLabel
            : [NSString stringWithFormat:@"%ldp", (long)f.itag];
        if ([ql isEqualToString:qualityLabel]) {
            if (UYTFormatIsBetter(f, exact)) exact = f;
        }
        NSString *candidateResolution = UYTRequestedResolution(ql);
        if (wantedResolution.length && [candidateResolution isEqualToString:wantedResolution] &&
            UYTFormatIsBetter(f, sameResolution)) {
            sameResolution = f;
        }
    }
    return exact ?: sameResolution ?: [self bestVideoFormat:formats];
}

// mp4 (avc1+mp4a) is stream-copyable; webm forces a transcode that kept
// failing with ffmpeg rc=1, so rank mp4/avc1 first and fall back to webm.
static NSInteger UYTFormatContainerRank(UYTStreamFormat *f) {
     if (f.containerRank >= 0) return f.containerRank;
     NSString *m = f.mimeType.lowercaseString ?: @"";
     NSInteger r = 3;
     if ([m hasPrefix:@"video/mp4"] || [m hasPrefix:@"audio/mp4"]) r = 0;
     else if ([m hasPrefix:@"audio/"]) r = 1;
     else if ([m hasPrefix:@"video/webm"] || [m hasPrefix:@"audio/webm"]) r = 2;
     f.containerRank = r;
     return r;
 }

 static NSInteger UYTFormatCodecRank(UYTStreamFormat *f) {
     if (f.codecRank >= 0) return f.codecRank;
     NSString *m = f.mimeType.lowercaseString ?: @"";
     NSInteger r = 2;
     if (f.hasVideo) {
         if ([m containsString:@"avc1"]) r = 0;
         else if ([m containsString:@"hev1"] || [m containsString:@"hvc1"]) r = 1;
         else if ([m containsString:@"av01"]) r = 2;
         else if ([m containsString:@"vp9"] || [m containsString:@"vp09"]) r = 3;
         else r = 4;
     } else if ([m containsString:@"mp4a"]) r = 0;
     else if ([m containsString:@"opus"]) r = 1;
     else r = 2;
     f.codecRank = r;
     return r;
 }

 static BOOL UYTFormatIsBetter(UYTStreamFormat *candidate, UYTStreamFormat *current) {
    if (!current) return YES;
    // Downloads must pick the original-language track, not an auto-dub, and
    // prefer the untouched mix over the loudness-compressed (DRC) variant.
    if (candidate.hasAudio && !candidate.hasVideo && current.hasAudio && !current.hasVideo) {
        if (candidate.isOriginalAudio != current.isOriginalAudio) return candidate.isOriginalAudio;
        if (candidate.isDRCAudio != current.isDRCAudio) return !candidate.isDRCAudio;
    }
    NSInteger cc = UYTFormatContainerRank(candidate), cu = UYTFormatContainerRank(current);
    if (cc != cu) return cc < cu;
    NSInteger kc = UYTFormatCodecRank(candidate), ku = UYTFormatCodecRank(current);
    if (kc != ku) return kc < ku;
    return candidate.bitrate > current.bitrate;
}

static NSString *UYTFormatDesc(UYTStreamFormat *f) {
    if (!f) return @"nil";
    return [NSString stringWithFormat:@"itag=%ld %@ %@ %lldkbps orig=%d drc=%d", (long)f.itag,
            f.qualityLabel.length ? f.qualityLabel : @"-", f.mimeType ?: @"-", f.bitrate / 1000,
            f.isOriginalAudio, f.isDRCAudio];
}

@end

void UYTRefreshResolvedURLsForVideo(NSString *vid) {
    if (!vid.length) return;
    UYTDebugInfo(@"refreshing resolved URLs for %@ (client rotation)", vid);
    [UYTDownloadPipeline fetchFormatsForVideoID:vid isShorts:NO progress:nil
                           completionWithClient:^(NSArray<UYTStreamFormat *> *formats, int clientIdx, NSError *error) {
        @try {
            if (!formats.count) {
                UYTDebugErr(@"refresh: still no formats for %@ (%@)", vid, error.localizedDescription ?: @"none");
                return;
            }
            UYTStreamFormat *muxed = [UYTDownloadPipeline bestMuxedFormat:formats];
            UYTStreamFormat *audio = [UYTDownloadPipeline bestAudioFormat:formats];
            UYTStreamFormat *video = [UYTDownloadPipeline bestVideoFormat:formats];
            UYTDebugInfo(@"[UYTPipeline] refresh pick for %@ (client %d): muxed=%@ audio=%@ video=%@", vid,
                         clientIdx, UYTFormatDesc(muxed), UYTFormatDesc(audio), UYTFormatDesc(video));
            if (UYTIsAudioOnly(vid)) {
                UYTStoreResolvedURLs(vid, nil, audio.url, nil);
            } else {
                UYTStoreResolvedURLs(vid, muxed.url, audio.url, video.url);
            }
            UYTResolvedEntrySet(vid, @"formats", [formats copy]);
            if (clientIdx >= 0) UYTResolvedEntrySet(vid, @"clientIndex", @(clientIdx));
            if (audio.mimeType.length) UYTResolvedEntrySet(vid, @"audioMime", audio.mimeType);
            UYTRegisterRemoteURLForVideoID(vid, video.url);
            UYTRegisterRemoteURLForVideoID(vid, audio.url);
            UYTRegisterRemoteURLForVideoID(vid, muxed.url);
            UYTDebugInfo(@"[UYTPipeline] refreshed resolved URLs for %@", vid);
        } @catch (NSException *e) {}
    }];
}

static NSMutableDictionary<NSString *, NSMutableDictionary *> *UYTResolvedStore;
static NSObject *UYTResolvedStoreLock;

static void UYTEnsureResolvedStoreLock(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UYTResolvedStore = [NSMutableDictionary dictionary];
        UYTResolvedStoreLock = [NSObject new];
    });
}

static NSDictionary *UYTResolvedEntrySnapshot(NSString *vid) {
    if (!vid.length) return nil;
    UYTEnsureResolvedStoreLock();
    @synchronized(UYTResolvedStoreLock) {
        return [UYTResolvedStore[vid] copy];
    }
}

static void UYTResolvedEntrySet(NSString *vid, NSString *key, id value) {
    if (!vid.length || !key.length) return;
    UYTEnsureResolvedStoreLock();
    @synchronized(UYTResolvedStoreLock) {
        NSMutableDictionary *entry = UYTResolvedStore[vid];
        if (!entry) {
            entry = [NSMutableDictionary dictionary];
            UYTResolvedStore[vid] = entry;
        }
        entry[key] = value ?: [NSNull null];
    }
}

static NSString *UYTStagedCanonicalPathFor(NSString *vid, NSString *ext) {
    @try {
        if (!vid.length || !ext.length) return nil;
        NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject];
        NSString *path = [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"Downloaded/%@.%@", vid, ext]];
        return [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
    } @catch (NSException *e) {
        return nil;
    }
}

static NSString *UYTFileURLString(NSString *path) {
    return path.length ? [NSURL fileURLWithPath:path].absoluteString : nil;
}

void UYTStoreResolvedURLs(NSString *vid, NSString *muxedURL, NSString *audioURL, NSString *videoURL) {
    @try {
        UYTResolvedEntrySet(vid, @"muxed", muxedURL);
        UYTResolvedEntrySet(vid, @"audio", audioURL);
        UYTResolvedEntrySet(vid, @"video", videoURL);
    } @catch (NSException *e) {}
}

void UYTRegisterRemoteURLForVideoID(NSString *vid, NSString *url) {
    @try {
        if (!vid.length || !url.length) return;
        UYTEnsureResolvedStoreLock();
        @synchronized(UYTResolvedStoreLock) {
            NSMutableDictionary *entry = UYTResolvedStore[vid];
            if (!entry) {
                entry = [NSMutableDictionary dictionary];
                UYTResolvedStore[vid] = entry;
            }
            entry[@"remote"] = url;
            NSMutableSet *urls = entry[@"urls"];
            if (![urls isKindOfClass:[NSMutableSet class]]) {
                urls = [NSMutableSet set];
                entry[@"urls"] = urls;
            }
            [urls addObject:url];
        }
    } @catch (NSException *e) {}
}

NSString *UYTResolvedVideoURL(NSString *vid) {
    @try {
        if (!vid.length) return nil;
        NSString *staged = UYTStagedCanonicalPathFor(vid, @"mp4");
        if (staged.length) return UYTFileURLString(staged);
        NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
        if (!entry) return nil;
        NSString *video = entry[@"video"];
        NSString *audio = entry[@"audio"];
        NSString *muxed = entry[@"muxed"];
        // When both adaptive video and audio are available, prefer adaptive video
        // over 360p muxed itag 18 so HD downloads keep their selected quality.
        if ([video isKindOfClass:[NSString class]] && [video length] &&
            [audio isKindOfClass:[NSString class]] && [audio length]) {
            return video;
        }
        if ([muxed isKindOfClass:[NSString class]] && [muxed length]) return muxed;
        if ([video isKindOfClass:[NSString class]] && [video length]) return video;
        return nil;
    } @catch (NSException *e) {
        return nil;
    }
}

static NSString *UYTResolvedVideoURLForQuality(NSString *vid, NSString *qualityLabel) {
    @try {
        if (!vid.length) return nil;
        NSString *staged = UYTStagedCanonicalPathFor(vid, @"mp4");
        if (staged.length) return UYTFileURLString(staged);
        if (qualityLabel.length) {
            NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
            NSArray<UYTStreamFormat *> *formats = entry[@"formats"];
            NSString *audio = entry[@"audio"];
            if ([formats isKindOfClass:[NSArray class]] && formats.count &&
                [audio isKindOfClass:[NSString class]] && audio.length) {
                UYTStreamFormat *matched = [UYTDownloadPipeline bestVideoFormat:formats qualityLabel:qualityLabel];
                if (matched.url.length) return matched.url;
            }
        }
    } @catch (NSException *e) {}
    return UYTResolvedVideoURL(vid);
}

NSString *UYTResolvedURLForVideo(NSString *vid, BOOL audio) {
    @try {
        if (!vid.length) return nil;
        if (audio) {
            NSString *stagedAudio = UYTStagedCanonicalPathFor(vid, @"m4a");
            if (stagedAudio.length) return UYTFileURLString(stagedAudio);
            NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
            if (entry) {
                NSString *audioURL = entry[@"audio"];
                if ([audioURL isKindOfClass:[NSString class]] && [audioURL length]) return audioURL;
            }
            if (UYTIsAudioOnly(vid)) return nil;
        }
        NSString *videoURL = UYTResolvedVideoURL(vid);
        if (videoURL.length) return videoURL;
        return nil;
    } @catch (NSException *e) {
        return nil;
    }
}

void UYTMarkAudioOnly(NSString *vid, BOOL audioOnly) {
    @try {
        UYTResolvedEntrySet(vid, @"audioOnly", @(audioOnly));
    } @catch (NSException *e) {}
}

BOOL UYTIsAudioOnly(NSString *vid) {
    @try {
        if (!vid.length) return NO;
        NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
        if (!entry) return NO;
        NSNumber *flag = entry[@"audioOnly"];
        if ([flag isKindOfClass:[NSNumber class]]) return flag.boolValue;
        NSString *audio = entry[@"audio"];
        NSString *video = entry[@"video"];
        NSString *muxed = entry[@"muxed"];
        BOOL onlyAudioInfo = ([audio isKindOfClass:[NSString class]] && [audio length])
                          && !([video isKindOfClass:[NSString class]] && [video length])
                          && !([muxed isKindOfClass:[NSString class]] && [muxed length]);
        return onlyAudioInfo;
    } @catch (NSException *e) {
        return NO;
    }
}

// Did the refresh pick an MP4-class audio stream (itag 140 mp4a, or an already
// staged .m4a)? If so the audio leg should be named .m4a, not uYou's default
// .webm - AVFoundation chokes on the fake .webm extension later.
static BOOL UYTResolvedAudioIsMP4(NSString *vid) {
    @try {
        if (!vid.length) return NO;
        if (UYTStagedCanonicalPathFor(vid, @"m4a").length) return YES;
        NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
        if (!entry) return NO;
        id mime = entry[@"audioMime"];
        if ([mime isKindOfClass:[NSString class]]) {
            NSString *m = [mime lowercaseString];
            if ([m hasPrefix:@"audio/mp4"]) return YES;
            if ([m containsString:@"mp4a"]) return YES;
            return NO;
        }
        id audio = entry[@"audio"];
        if ([audio isKindOfClass:[NSString class]] && [audio hasPrefix:@"file://"]) return YES;
        return NO;
    } @catch (NSException *e) {
        return NO;
    }
}

// Audio-only requests must never be swapped onto a muxed/video stream, or the
// audio file silently becomes the whole video and conversion fails downstream.
NSString *UYTAudioOnlyURL(NSString *vid) {
    @try {
        if (!vid.length) return nil;
        NSString *stagedAudio = UYTStagedCanonicalPathFor(vid, @"m4a");
        if (stagedAudio.length) return UYTFileURLString(stagedAudio);
        NSDictionary *entry = UYTResolvedEntrySnapshot(vid);
        if (!entry) return nil;
        id audio = entry[@"audio"];
        if ([audio isKindOfClass:[NSString class]] && [audio length]) return audio;
        return nil;
    } @catch (NSException *e) {
        return nil;
    }
}

static NSString *UYTGetResolvedURL(NSString *vid) {
    if (UYTIsAudioOnly(vid)) {
        NSString *audioOnlyURL = UYTAudioOnlyURL(vid);
        if (audioOnlyURL.length) return audioOnlyURL;
        UYTDebugWarn(@"[UYTPipeline] audio-only %@ has no audio URL - refusing muxed/video", vid);
        return nil;
    }
    return UYTResolvedVideoURL(vid);
}

static void UYTSafeSetValue(id obj, NSString *key, id value) {
    if (!obj || !key.length) return;
    @try { [obj setValue:value forKey:key]; } @catch (NSException *e) {}
}

void UYTDriveDownloadItemProgressForVideoID(NSString *vid, double fractionComplete, unsigned long long bytesDownloaded) {
    @try {
        if (!vid.length) return;
        NSNumber *frac = @(fractionComplete);
        NSNumber *bytes = @((unsigned long long)bytesDownloaded);
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                id manager = [%c(DownloadsManager) sharedInstance];
                if (!manager) return;
                id queue = nil;
                for (NSString *key in @[@"activeDownloadItems", @"allDownloadItems", @"downloads", @"downloadList", @"downloadingItems"]) {
                    @try { queue = [manager valueForKey:key]; if (queue) break; } @catch (NSException *e) {}
                }
                if (![queue isKindOfClass:[NSArray class]]) return;
                for (id item in (NSArray *)queue) {
                    NSString *iv = nil;
                    @try { iv = [item respondsToSelector:@selector(videoID)] ? [item videoID] : [item valueForKey:@"videoID"]; } @catch (NSException *e) {}
                    if (![iv isKindOfClass:[NSString class]] || ![iv isEqualToString:vid]) continue;
                    static NSArray *UYTProgressKeys = nil;
                    static dispatch_once_t once;
                    dispatch_once(&once, ^{
                        UYTProgressKeys = @[@"progress", @"progressValue", @"downloadProgress"];
                    });
                    for (NSString *k in UYTProgressKeys) UYTSafeSetValue(item, k, frac);
                    static NSArray *UYTBytesKeys = nil;
                    static dispatch_once_t once2;
                    dispatch_once(&once2, ^{
                        UYTBytesKeys = @[@"bytesDownloaded", @"downloadedBytes"];
                    });
                    for (NSString *k in UYTBytesKeys) UYTSafeSetValue(item, k, bytes);
                    break;
                }
            } @catch (NSException *e) {}
        });
    } @catch (NSException *e) {}
}

void UYTWriteFinalDownloadProgress(id item, NSString *filePath) {
    @try {
        if (!item) return;
        NSNumber *size = @(UYTSizeOfFile(filePath));
        static NSArray *UYTProgressKeys = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            UYTProgressKeys = @[@"progress", @"progressValue", @"downloadProgress"];
        });
        for (NSString *k in UYTProgressKeys) UYTSafeSetValue(item, k, @1.0);
        static NSArray *UYTBytesKeys = nil;
        static dispatch_once_t once2;
        dispatch_once(&once2, ^{
            UYTBytesKeys = @[@"bytesDownloaded", @"downloadedBytes", @"size"];
        });
        for (NSString *k in UYTBytesKeys) UYTSafeSetValue(item, k, size);
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                id manager = [%c(DownloadsManager) sharedInstance];
                if (!manager) return;
                UYTSafeSetValue(manager, @"bytesDownloaded", size);
                UYTSafeSetValue(manager, @"totalBytesDownloaded", size);
            } @catch (NSException *e) {}
        });
    } @catch (NSException *e) {}
}

@interface AFURLSessionManagerTaskDelegate : NSObject
@end

static NSString *UYTURLItag(NSURL *url) {
    if (!url) return nil;
    @try {
        NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        for (NSURLQueryItem *q in comps.queryItems ?: @[]) {
            if ([q.name isEqualToString:@"itag"]) return q.value;
        }
    } @catch (NSException *e) {}
    return nil;
}

// Map a failing media URL back to its video so a googlevideo 403/zero-byte
// response can invalidate the cached URL and trigger exactly one re-resolve.
static NSString *UYTVideoIDForMediaURL(NSURL *url) {
    NSString *abs = url.absoluteString;
    if (!abs.length) return nil;
    UYTEnsureResolvedStoreLock();
    @synchronized(UYTResolvedStoreLock) {
        for (NSString *vid in UYTResolvedStore) {
            NSDictionary *entry = UYTResolvedStore[vid];
            NSSet *urls = entry[@"urls"];
            if ([urls isKindOfClass:[NSSet class]] && [urls containsObject:abs]) return vid;
            for (NSString *key in @[@"remote", @"muxed", @"audio", @"video"]) {
                id value = entry[key];
                if ([value isKindOfClass:[NSString class]] && [value isEqualToString:abs]) return vid;
            }
            NSArray *formats = entry[@"formats"];
            if ([formats isKindOfClass:[NSArray class]]) {
                for (UYTStreamFormat *f in formats) {
                    if ([f isKindOfClass:[UYTStreamFormat class]] && [f.url isEqualToString:abs]) return vid;
                }
            }
        }
    }
    return nil;
}

static void UYTClearResolvedURLsForVideo(NSString *vid) {
    if (!vid.length) return;
    UYTEnsureResolvedStoreLock();
    @synchronized(UYTResolvedStoreLock) {
        NSMutableDictionary *entry = UYTResolvedStore[vid];
        for (NSString *key in @[@"remote", @"urls", @"muxed", @"audio", @"video", @"audioMime", @"formats", @"clientIndex"]) {
            [entry removeObjectForKey:key];
        }
    }
}

// Where uYou's own bytes land (or fail): AF reports every task outcome here.
// Without this the tweak could not tell "task failed" from "task still going".
%hook AFURLSessionManagerTaskDelegate

// Prevent AFNetworking from moving a 0-byte HTTP 403 error response onto
// tmpAudioPath / tmpVideoPath before didCompleteWithError: runs (#1024).
- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    @try {
        NSURL *url = downloadTask.originalRequest.URL ?: downloadTask.currentRequest.URL;
        NSInteger status = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]
            ? (NSInteger)((NSHTTPURLResponse *)downloadTask.response).statusCode : 0;
        BOOL isGoogleVideo = [url.host containsString:@"googlevideo.com"];
        unsigned long long fileSize = location.isFileURL ? UYTSizeOfFile(location.path) : 0;
        if (status >= 400 || (isGoogleVideo && location.isFileURL && fileSize == 0)) {
            UYTDebugErr(@"[UYTPipeline] dropping bad download file itag=%@ status=%ld size=%llu",
                        UYTURLItag(url), (long)status, fileSize);
            return;
        }
    } @catch (NSException *e) {}
    %orig;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    @try {
        NSURL *url = task.originalRequest.URL ?: task.currentRequest.URL;
        if ([url.host containsString:@"googlevideo.com"]) {
            NSInteger status = 0;
            if ([task.response isKindOfClass:[NSHTTPURLResponse class]]) {
                status = [(NSHTTPURLResponse *)task.response statusCode];
            }
            long long got = task.countOfBytesReceived;
            long long expected = task.countOfBytesExpectedToReceive;
            BOOL userCancelled = error && [error.domain isEqualToString:NSURLErrorDomain] &&
                                 error.code == NSURLErrorCancelled;
            BOOL emptyDownload = [task isKindOfClass:[NSURLSessionDownloadTask class]] && got == 0;
            if (!userCancelled && (error || status >= 400 || emptyDownload)) {
                UYTDebugErr(@"[UYTPipeline] task FAILED itag=%@ status=%ld err=%ld %@ (got %lld/%lld)",
                            UYTURLItag(url), (long)status,
                            (long)(error ? error.code : 0),
                            error.localizedDescription ?: @"no NSError", got, expected);
                // #1024: a media-host 403/0-byte response invalidates the
                // resolved URL. Drop it and re-resolve once per cooldown window
                // instead of letting uYou report a false "Completed".
                NSString *vid = UYTVideoIDForMediaURL(url);
                if (vid.length) {
                    static NSMutableDictionary<NSString *, NSDate *> *lastFailure;
                    static dispatch_once_t onceToken;
                    dispatch_once(&onceToken, ^{ lastFailure = [NSMutableDictionary dictionary]; });
                    BOOL shouldRefresh = NO;
                    @synchronized (lastFailure) {
                        NSDate *last = lastFailure[vid];
                        if (!last || -last.timeIntervalSinceNow > 30.0) {
                            lastFailure[vid] = [NSDate date];
                            shouldRefresh = YES;
                        }
                    }
                    if (shouldRefresh) {
                        if (status >= 400 || emptyDownload) {
                            NSDictionary *snap = UYTResolvedEntrySnapshot(vid);
                            NSNumber *clientIdx = snap[@"clientIndex"];
                            if ([clientIdx isKindOfClass:[NSNumber class]]) {
                                UYTPenalizeClient(clientIdx.intValue, 2);
                                UYTDebugWarn(@"[UYTPipeline] penalized client %d after media-host HTTP %ld (got %lld bytes)",
                                             clientIdx.intValue, (long)status, got);
                            }
                        }
                        UYTClearResolvedURLsForVideo(vid);
                        UYTDebugInfo(@"[UYTPipeline] re-resolving %@ after media-host failure", vid);
                        UYTRefreshResolvedURLsForVideo(vid);
                    }
                }
            } else if (!userCancelled) {
                UYTDebugInfo(@"[UYTPipeline] task done itag=%@ status=%ld (got %lld/%lld)",
                             UYTURLItag(url), (long)status, got, expected);
            }
        }
    } @catch (NSException *e) {}
    %orig;
}
%end

%hook DownloadsManager
- (void)startDownloadWithDownloadItem:(id)item {
    @try {
        id ui = [item valueForKey:@"uYouItem"];
        UYTDebugInfo(@"[UYTPipeline] startDownload file=%@ cached=%@ uYou.tmpAudio=%@ uYou.tmpVideo=%@",
                     [item valueForKey:@"filePath"], [item valueForKey:@"cachedPath"],
                     ui ? [ui valueForKey:@"tmpAudioPath"] : nil,
                     ui ? [ui valueForKey:@"tmpVideoPath"] : nil);
    } @catch (NSException *e) {}
    %orig;
}
%end

%hook DownloadItem

// uYou makes TWO DownloadItems per video download (…_Audio and …_Video) sharing
// the same videoID, so the resolved-store audio-only flag can't tell them apart.
// Record which leg this item is so setRemoteURL: routes the audio leg to the
// AUDIO stream and the video leg to the muxed/video stream (otherwise the audio
// file gets the whole video and -map 0:a:0 matches no streams).
static void *UYTDownloadItemAudioLegKey = &UYTDownloadItemAudioLegKey;

- (id)initWithVideoID:(id)videoID
             uYouItem:(id)uYouItem
           downloadID:(id)downloadID
                  url:(id)url
             filePath:(id)filePath
           cachedPath:(id)cachedPath
                 type:(int)type {

    BOOL audioLeg = NO;
    @try {
        NSString *base = [downloadID respondsToSelector:@selector(hasSuffix:)]
                       ? (NSString *)downloadID : [downloadID description] ?: @"";
        NSString *path = [filePath respondsToSelector:@selector(hasSuffix:)]
                       ? (NSString *)filePath : [filePath description] ?: @"";
        // uYou names its two legs …_Audio / …_Video. Check the suffix first so a
        // title or path fragment containing "Video" cannot misattribute the leg.
        if ([base hasSuffix:@"_Audio"]) {
            audioLeg = YES;
        } else if ([base hasSuffix:@"_Video"]) {
            audioLeg = NO;
        } else if ([base rangeOfString:@"Audio"].location != NSNotFound) {
            audioLeg = YES;
        } else if ([base rangeOfString:@"Video"].location != NSNotFound) {
            audioLeg = NO;
        } else if ([path hasSuffix:@"_Audio"] || [path rangeOfString:@"_Audio"].location != NSNotFound) {
            audioLeg = YES;
        } else if ([path hasSuffix:@"_Video"] || [path rangeOfString:@"_Video"].location != NSNotFound) {
            audioLeg = NO;
        }

        // uYouItem derives its own tmpAudioPath/cachedAudioPath (…_Audio.webm)
        // from audioFormat, while isDownloadFinished gates on those names.
        // Renaming only the DownloadItem paths desyncs the two and uYou never
        // finalizes the leg (observed: both rename variants stall forever).
        // Keep uYou's names; AVFoundation is handled downstream by the
        // content-sniffed mp4→m4a copy in addMetadata/merge.
        BOOL audioMP4 = UYTResolvedAudioIsMP4([videoID description]);

        objc_setAssociatedObject(self, UYTDownloadItemAudioLegKey, @(audioLeg),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UYTDebugInfo(@"[UYTPipeline] DownloadItem init vid=%@ downloadID=%@ file=%@ cached=%@ title=%@ leg=%@ audioMP4=%d",
                     videoID, downloadID, filePath, cachedPath, [uYouItem valueForKey:@"title"],
                     audioLeg ? @"AUDIO" : @"VIDEO", audioMP4);
    } @catch (NSException *e) {
        UYTDebugInfo(@"[UYTPipeline] DownloadItem init vid=%@ (detail lookup failed: %@)", videoID, e.reason ?: e);
    }

    return %orig(videoID, uYouItem, downloadID, url, filePath, cachedPath, type);
}

- (void)setRemoteURL:(NSURL *)url {
    NSString *vid = self.videoID ?: @"";
    if (!vid.length) {
        %orig;
        return;
    }

    // The audio leg and audio-only requests take the audio stream; only the
    // video leg/muxed requests may take the muxed/video stream.
    NSNumber *leg = objc_getAssociatedObject(self, UYTDownloadItemAudioLegKey);
    BOOL isAudioLeg = [leg isKindOfClass:[NSNumber class]] && leg.boolValue;
    BOOL audioOnly = UYTIsAudioOnly(vid);
    if (url.absoluteString.length) UYTRegisterRemoteURLForVideoID(vid, url.absoluteString);

    NSString *qualityLabel = nil;
    if (!isAudioLeg && !audioOnly) {
        @try {
            id ui = [self valueForKey:@"uYouItem"];
            if ([ui respondsToSelector:@selector(qualityLabel)]) {
                id ql = [ui valueForKey:@"qualityLabel"];
                if ([ql isKindOfClass:[NSString class]]) qualityLabel = ql;
            }
        } @catch (NSException *e) {}
    }

    NSString *working = (isAudioLeg || audioOnly)
        ? UYTAudioOnlyURL(vid)
        : (qualityLabel.length ? UYTResolvedVideoURLForQuality(vid, qualityLabel) : UYTGetResolvedURL(vid));
    if (working.length) {
        NSURL *fixed = [NSURL URLWithString:working];
        if (fixed) {
            UYTRegisterRemoteURLForVideoID(vid, working);
            if (isAudioLeg || audioOnly) {
                UYTDebugInfo(@"[UYTPipeline] audio leg %@ -> audio stream itag=%@ host=%@",
                             vid, UYTURLItag(fixed), fixed.host);
            } else {
                UYTDebugInfo(@"[UYTPipeline] swapped broken task URL -> innertube itag=%@ host=%@ for %@",
                             UYTURLItag(fixed), fixed.host, vid);
            }
            %orig(fixed);
            return;
        }
    }

    if (isAudioLeg || audioOnly) {
        // The resolved store can be empty for a moment while the refresh task is
        // still running. Refusing here produced a 0-byte audio leg (#1030), so
        // trust uYou's URL as the last resort instead. If it is muxed, the ffmpeg
        // conversion extracts its audio track with -map 0:a:0.
        UYTDebugWarn(@"[UYTPipeline] %@ %@ has no resolved audio URL - using uYou's URL %@",
                     isAudioLeg ? @"audio leg" : @"audio-only request", vid,
                     url.path.length ? url.path : @"(nil)");
        %orig;
        return;
    }

    %orig;
}

- (void)createDownloadTask {
    @try {
        NSURL *remote = nil;
        @try { remote = [self valueForKey:@"remoteURL"]; } @catch (NSException *e) {}
        UYTDebugInfo(@"[UYTPipeline] createDownloadTask vid=%@ itag=%@ host=%@ file=%@ cached=%@",
                     self.videoID ?: @"(nil)", UYTURLItag(remote),
                     remote ? remote.host : @"(nil)",
                     [self valueForKey:@"filePath"], [self valueForKey:@"cachedPath"]);
    } @catch (NSException *e) {}

    %orig;

    @try {
        id task = nil;
        @try { task = [self valueForKey:@"downloadTask"]; } @catch (NSException *e) {}
        UYTDebugInfo(@"[UYTPipeline] createDownloadTask %@ status=%@ error=%@",
                     task ? @"started" : @"NO TASK",
                     [self valueForKey:@"status"], [self valueForKey:@"error"]);
    } @catch (NSException *e) {}
}

static void *UYTProgressLogKey = &UYTProgressLogKey;

- (void)updateProgress {
    %orig;
    @try {
        id prog = [self valueForKey:@"progress"];
        double pv = [prog respondsToSelector:@selector(doubleValue)] ? [prog doubleValue] : -1.0;
        BOOL edge = pv < 0.001 || pv > 0.999;
        NSTimeInterval now = CFAbsoluteTimeGetCurrent();
        NSNumber *last = objc_getAssociatedObject(self, UYTProgressLogKey);
        if (last && !edge && (now - last.doubleValue) < 2.0) return;
        objc_setAssociatedObject(self, UYTProgressLogKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UYTDebugInfo(@"[UYTPipeline] progress vid=%@ p=%.2f total=%@ dl=%@ status=%@ error=%@",
                     self.videoID ?: @"(nil)", pv,
                     [self valueForKey:@"totalSize"], [self valueForKey:@"downloadedSize"],
                     [self valueForKey:@"status"], [self valueForKey:@"error"]);
    } @catch (NSException *e) {}
}
%end

%ctor {
    %init;
}

