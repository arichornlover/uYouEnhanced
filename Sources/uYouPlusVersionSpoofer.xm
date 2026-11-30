// Version map for the app-spoofing option.
// The newest entry should track the current YouTube release.
#import "uYouPlus.h"

typedef struct {
    int version;
    NSString *appVersion;
} VersionMapping;

static VersionMapping versionMappings[] = {
    {0, @"21.39.4"},
    {1, @"21.38.2"},
    {2, @"21.37.5"},
    {3, @"21.37.4"},
    {4, @"21.36.6"},
    {5, @"21.35.3"},
    {6, @"21.34.3"},
    {7, @"21.33.6"},
    {8, @"21.33.5"},
    {9, @"21.32.4"},
    {10, @"21.31.3"},
    {11, @"21.30.5"},
    {12, @"21.29.3"},
    {13, @"21.28.3"},
    {14, @"21.26.4"},
    {15, @"21.25.5"},
    {16, @"21.24.3"},
    {17, @"21.22.4"},
    {18, @"21.21.3"},
    {19, @"21.20.4"},
    {20, @"21.19.2"},
    {21, @"21.18.4"},
    {22, @"21.17.3"},
    {23, @"21.16.2"},
    {24, @"21.15.5"},
    {25, @"21.15.4"},
    {26, @"21.14.4"},
    {27, @"21.13.6"},
    {28, @"21.12.4"},
    {29, @"21.11.4"},
    {30, @"21.10.2"},
    {31, @"21.09.3"},
    {32, @"21.09.2"},
    {33, @"21.08.3"},
    {34, @"21.07.4"},
    {35, @"21.06.2"},
    {36, @"21.05.3"},
    {37, @"21.04.2"},
    {38, @"21.03.2"},
    {39, @"21.02.3"},
    {40, @"20.50.10"},
    {41, @"20.50.9"},
    {42, @"20.50.6"},
    {43, @"20.49.5"},
    {44, @"20.47.3"},
    {45, @"20.46.3"},
    {46, @"20.46.2"},
    {47, @"20.45.3"},
    {48, @"20.44.2"},
    {49, @"20.43.3"},
    {50, @"20.42.3"},
    {51, @"20.41.5"},
    {52, @"20.41.4"},
    {53, @"20.40.4"},
    {54, @"20.39.6"},
    {55, @"20.39.5"},
    {56, @"20.39.4"},
    {57, @"20.38.4"},
    {58, @"20.38.3"},
    {59, @"20.37.5"},
    {60, @"20.37.3"},
    {61, @"20.36.3"},
    {62, @"20.35.2"},
    {63, @"20.34.2"},
    {64, @"20.33.2"},
    {65, @"20.32.5"},
    {66, @"20.32.4"},
    {67, @"20.31.6"},
    {68, @"20.31.5"},
    {69, @"20.30.5"},
    {70, @"20.29.3"},
    {71, @"20.28.2"},
    {72, @"20.26.7"},
    {73, @"20.25.4"},
    {74, @"20.24.5"},
    {75, @"20.24.4"},
    {76, @"20.23.3"},
    {77, @"20.22.1"},
    {78, @"20.21.6"},
    {79, @"20.20.7"},
    {80, @"20.20.5"},
    {81, @"20.19.3"},
    {82, @"20.19.2"},
    {83, @"20.18.5"},
    {84, @"20.18.4"},
    {85, @"20.16.7"},
    {86, @"20.15.1"},
    {87, @"20.14.2"},
    {88, @"20.13.5"},
    {89, @"20.12.4"},
    {90, @"20.11.6"},
    {91, @"20.10.4"},
    {92, @"20.10.3"},
    {93, @"20.09.3"},
    {94, @"20.08.3"},
    {95, @"20.07.6"},
    {96, @"20.06.03"},
    {97, @"20.05.4"},
    {98, @"20.03.1"},
    {99, @"20.03.02"},
    {100, @"20.02.3"}
};

static int appVersionSpoofer() {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"versionSpoofer"];
}

static BOOL isVersionSpooferEnabled() {
    return IS_ENABLED(@"enableVersionSpoofer_enabled");
}

static NSString* getAppVersionForSpoofedVersion(int spoofedVersion) {
    for (int i = 0; i < sizeof(versionMappings) / sizeof(versionMappings[0]); i++) {
        if (versionMappings[i].version == spoofedVersion) {
            return versionMappings[i].appVersion;
        }
    }
    return nil;
}

%hook YTVersionUtils
+ (NSString *)appVersion {
    if (!isVersionSpooferEnabled()) {
        return %orig;
    }
    int spoofedVersion = appVersionSpoofer();
    NSString *appVersion = getAppVersionForSpoofedVersion(spoofedVersion);
    return appVersion ? appVersion : %orig;
}
%end

