#import "uYouPlus.h"
#import <YouTubeHeader/GOODialogView.h>

NSString *uYouAccessGroupID();
BOOL uYouIsSideStore();

@interface PlayerManager : NSObject
+ (id)sharedInstance;
- (float)progress;
- (void)setSource:(id)source;
- (void)pause;
- (void)play;
- (BOOL)isPlaying;
- (BOOL)isPaused;
@property (nonatomic, strong) NSString *playerID;
@property (nonatomic, strong) id currentVideo;
@end

@interface DownloadsManager : NSObject
+ (id)sharedInstance;
- (void)getLinksLocallyPlayerItem:(id)item videoID:(id)videoID sourceView:(id)sourceView isShorts:(BOOL)isShorts;
- (void)startDownloadWithRequestItem:(id)requestItem info:(id)info;
- (void)downloadingHUDWithMeessage:(id)message inView:(id)view;
- (void)addMetadataToAudioForDownloadItem:(id)item;
- (void)mergeAudioWithMP4VideoForDownloadItem:(id)item;
- (void)mergeAudioWithVideoForDownloadItem:(id)item;
- (int)convertVideo:(id)video toAudio:(id)audio;
- (void)convertAsyncMkvToMp4:(id)path forUYouItem:(id)item;
- (void)setupURLSessionConfiguration;
- (void)createDownloadTask;
- (void)reloadDownloadedVC;
- (NSMutableArray *)downloadItemsArray;
- (void)setDownloadingItems:(id)items;
- (void)exportVideoToCameraRollWithPath:(id)path removeFile:(BOOL)remove;
- (void)dismissHUD;
- (void)errorHUDWithMeessage:(id)message inView:(id)view delay:(double)delay;
- (id)topViewController;
- (id)session;
@property (nonatomic, strong) NSMutableDictionary *ffmpegExecutions;
@property (nonatomic, strong) id sessionManager;
@end

@interface DownloadItem : NSObject
- (id)initWithVideoID:(id)videoID uYouItem:(id)uYouItem downloadID:(id)downloadID url:(id)url filePath:(id)filePath cachedPath:(id)cachedPath type:(int)type;
- (void)createDownloadTask;
- (void)resumeDownloadTask;
- (void)cancelDownloadTask;
- (void)updateProgress;
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSString *filePath;
@property (nonatomic, strong) NSString *cachedPath;
@property (nonatomic, strong) NSURL *remoteURL;
@property (nonatomic, strong) id uYouItem;
@property (nonatomic, strong) id downloadIdentifier;
- (BOOL)isDownloadFinished;
@end

@interface uYouItem : NSObject
- (BOOL)isMP4;
- (BOOL)isDownloadFinished;
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSString *title;
@property (nonatomic, strong) NSString *channel;
@property (nonatomic, strong) NSString *qualityLabel;
@property (nonatomic, strong) NSString *typeAndQuality;
- (NSString *)filePath;
- (NSString *)cachedAudioPath;
- (NSString *)cachedVideoPath;
- (NSString *)tmpAudioPath;
- (NSString *)tmpVideoPath;
@end

@interface RequestItem : NSObject
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSString *playerID;
@property (nonatomic, strong) NSString *downloadQuality;
@property (nonatomic, strong) id sourceView;
@property (nonatomic, strong) id videoInfo;
@property (nonatomic, strong) NSString *title;
@property (nonatomic, strong) NSString *channel;
@property (nonatomic, strong) NSString *channelURL;
@property (nonatomic, strong) NSString *audioFormat;
@property (nonatomic, strong) NSString *audioURL;
@property (nonatomic, assign) int type;
@end

// Shared uYou glyph loader (same asset used by the Pivot Bar tab). The Shorts
// button needs the identical image, so keep one loader instead of two copies.
UIImage *UYUUYouGlyphIcon(CGSize size, UIColor *color, BOOL filled);

@interface YTPlayerViewController (uYouPatches)
- (void)setPlaybackRate:(float)rate;
@end

@interface HAMPlayerInternal (uYouPatches)
- (float)rate;
@end

@interface YTFullScreenEngagementOverlayView : UIView
@end

@interface DownloadsPagerVC : UIViewController
- (NSArray<UIViewController *> *)viewControllers;
- (void)updatePageStyles;
@end
@interface DownloadingVC : UIViewController
- (void)updatePageStyles;
- (UITableView *)tableView;
@end
@interface DownloadingCell : UITableViewCell
- (void)updatePageStyles;
@end
@interface DownloadedVC : UIViewController
- (void)updatePageStyles;
- (UITableView *)tableView;
@end
@interface DownloadedCell : UITableViewCell
- (void)updatePageStyles;
@end
@interface UILabel (uYouEnhanced)
+ (id)_defaultColor;
@end

