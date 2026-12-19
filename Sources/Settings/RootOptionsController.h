#import "UIKit/UIKit.h"

@interface RootOptionsController : UIViewController <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) UITableView* tableView;

// Reapplies the uYou theme colors. uYouEnhancedThemes.xm calls this so the Essential
// Menu matches the App Icon picker and the rest of the app.
- (void)uyt_applyThemeColors;
@end

