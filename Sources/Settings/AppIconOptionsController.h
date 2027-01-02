#import <UIKit/UIKit.h>

@interface AppIconOptionsController : UIViewController <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>

@property (strong, nonatomic) UIButton *backButton;

// Reapplies the uYou custom theme color. uYouEnhancedThemes.xm calls this so the
// theme layer can recolor this screen when the custom theme is active.
- (void)uyt_applyThemeColors;

@end

@interface UIImage (CustomImages)

+ (UIImage *)customBackButtonImage;

@end

