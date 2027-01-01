ifndef SDK_VERSION
SDK_VERSION = 26.5
endif

export TARGET = iphone:clang:$(SDK_VERSION):15.0
export SDK_PATH = $(THEOS)/sdks/iPhoneOS$(SDK_VERSION).sdk/
export SYSROOT = $(SDK_PATH)
export ARCHS = arm64

TWEAK_NAME ?= uYouEnhanced
DISPLAY_NAME ?= YouTube
BUNDLE_ID ?= com.google.ios.youtube

ifndef YOUTUBE_VERSION
YOUTUBE_VERSION = 21.50.4
endif
# UYOU_BASE_VERSION is the upstream deb we download; UYOU_VERSION is the
# unofficial release label written into the package and rebranded binary.
ifndef UYOU_BASE_VERSION
UYOU_BASE_VERSION = 3.0.4
endif
ifndef UYOU_VERSION
UYOU_VERSION = 3.0.6
endif
PACKAGE_NAME = $(TWEAK_NAME)
PACKAGE_VERSION = $(YOUTUBE_VERSION)-$(UYOU_VERSION)

# The tweaks to include. Leave some out with    make package EXCLUDE="YouPiP YTIcons"
# or name all the ones you want with            make package TWEAKS="YouPiP YTUHD"
DEFAULT_TWEAKS = DontEatMyContent FLEX ReturnYouTubeDislikes YTABConfig YTHoldForSpeed YTClassicVideoQuality YTIcons YTweaks YouLoop YouPiP YouQuality YouSlider YouSpeed YouTimeStamp YouTubeLegacy
ALL_TWEAKS = $(DEFAULT_TWEAKS) Gonerino iSponsorBlock YouMute YTUHD
TWEAKS ?= $(DEFAULT_TWEAKS)

ifneq ($(filter-out $(ALL_TWEAKS),$(TWEAKS) $(EXCLUDE)),)
$(error There is no tweak called $(filter-out $(ALL_TWEAKS),$(TWEAKS) $(EXCLUDE)). Choose from: $(ALL_TWEAKS))
endif

PICKED := $(filter-out $(EXCLUDE),$(TWEAKS) $(if $(filter 1,$(SPONSORBLOCK_ENABLED)),iSponsorBlock) $(if $(filter 1,$(YTUHD_ENABLED)),YTUHD))
# Some tweaks crash without the helpers they were made with, so those come along by themselves.
NEEDS_VIDEO_OVERLAY := $(filter YouLoop YouMute YouPiP YouQuality YouSpeed YouTimeStamp YTUHD,$(PICKED))
NEEDS_COLOR_PICKER := $(filter iSponsorBlock YouSlider,$(PICKED))
INCLUDED := $(sort $(PICKED) YouGroupSettings $(if $(NEEDS_VIDEO_OVERLAY),YTVideoOverlay))

# Where their names differ from their files
FLEX_FOLDER = FLEXing/libflex
FLEX_DYLIB = libFLEX
ReturnYouTubeDislikes_FOLDER = Return-YouTube-Dislikes
ReturnYouTubeDislikes_DYLIB = YouTubeDislikesReturn
ReturnYouTubeDislikes_BUNDLE = RYD
YTABConfig_BUNDLE = YTABC
YTweaks_BUNDLE = YTWKS
tweak_folder = Tweaks/$(or $($(1)_FOLDER),$(1))
tweak_dylib = $(THEOS_OBJ_DIR)/$(or $($(1)_DYLIB),$(1)).dylib
tweak_bundle = Bundles/$(or $($(1)_BUNDLE),$(1)).bundle

# Discover source files recursively so domain folders don't need Makefile edits.
# FFmpegKitWrapper contains reference-only vendor sources and must not be compiled.
ifeq ($(COMPATIBILITY_BUILD),1)
# Compatibility variant: only the uYou download/patch surface (no uYouEnhanced UI/features).
# Includes FFmpegKitNext/MediaKit wrapper sources required for muxing/converting.
SOURCE_FILES := $(sort $(shell find Sources/Downloads Sources/MediaKit Sources/Shared -type f | grep -E '\.(xm|x|m)$$')) Sources/Core/uYouCompatibilityPatches.xm
else
SOURCE_FILES := $(sort $(shell find Sources -type f | grep -E '\.(xm|x|m)$$' | grep -v '^Sources/MediaKit/FFmpegKitWrapper/'))
endif
SOURCE_INCLUDE_DIRS := $(sort $(shell find Sources -type d))

$(TWEAK_NAME)_FILES := $(SOURCE_FILES)
$(TWEAK_NAME)_FRAMEWORKS = UIKit Foundation AVFoundation AVKit Photos Accelerate CoreMotion GameController VideoToolbox Security MediaPlayer JavaScriptCore
$(TWEAK_NAME)_LIBRARIES = bz2 c++ iconv z sqlite3
$(TWEAK_NAME)_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-but-set-variable -Wno-nullability-completeness -DTWEAK_VERSION=\"$(PACKAGE_VERSION)\"
$(TWEAK_NAME)_CFLAGS += $(foreach dir,$(SOURCE_INCLUDE_DIRS),-I$(THEOS_PROJECT_DIR)/$(dir))

ifneq ($(filter iSponsorBlock,$(INCLUDED)),)
$(TWEAK_NAME)_CFLAGS += -DSPONSORBLOCK_ENABLED=1
else
$(TWEAK_NAME)_CFLAGS += -DSPONSORBLOCK_ENABLED=0
endif

export libcolorpicker_ARCHS = arm64
export libFLEX_ARCHS = arm64
export Alderis_XCODEOPTS = LD_DYLIB_INSTALL_NAME=@rpath/Alderis.framework/Alderis
export Alderis_XCODEFLAGS = DYLIB_INSTALL_NAME_BASE=/Library/Frameworks BUILD_LIBRARY_FOR_DISTRIBUTION=YES ARCHS="$(ARCHS)"
export libcolorpicker_LDFLAGS = -F$(TARGET_PRIVATE_FRAMEWORK_PATH) -install_name @rpath/libcolorpicker.dylib
export ADDITIONAL_CFLAGS = -I$(THEOS_PROJECT_DIR)/Tweaks/RemoteLog -I$(THEOS_PROJECT_DIR)/Tweaks

ifneq ($(JAILBROKEN),1)
export DEBUGFLAG = -ggdb -Wno-unused-command-line-argument -L$(THEOS_OBJ_DIR) -F$(_THEOS_LOCAL_DATA_DIR)/$(THEOS_OBJ_DIR_NAME)/install/Library/Frameworks
MODULES = jailed
endif

$(TWEAK_NAME)_INJECT_DYLIBS = \
	Tweaks/uYou/Library/MobileSubstrate/DynamicLibraries/uYou.dylib \
	$(foreach tweak,$(INCLUDED),$(call tweak_dylib,$(tweak)))

ifneq ($(NEEDS_COLOR_PICKER),)
$(TWEAK_NAME)_EMBED_LIBRARIES = $(THEOS_OBJ_DIR)/libcolorpicker.dylib
$(TWEAK_NAME)_EMBED_FRAMEWORKS = $(_THEOS_LOCAL_DATA_DIR)/$(THEOS_OBJ_DIR_NAME)/install_Alderis.xcarchive/Products/var/jb/Library/Frameworks/Alderis.framework
endif
LEFT_OUT = $(filter-out $(INCLUDED),$(ALL_TWEAKS) YTVideoOverlay)
$(TWEAK_NAME)_EMBED_BUNDLES = $(filter-out $(foreach tweak,$(LEFT_OUT),$(call tweak_bundle,$(tweak))),$(wildcard Bundles/*.bundle))
ifneq ($(COMPATIBILITY_BUILD),1)
$(TWEAK_NAME)_EMBED_BUNDLES += Localizations/uYouEnhanced.bundle
endif
$(TWEAK_NAME)_EMBED_EXTENSIONS = $(wildcard Extensions/*.appex)

INSTALL_TARGET_PROCESSES = YouTube
REMOVE_EXTENSIONS = 1
CODESIGN_IPA = 0
FINALPACKAGE = 1

UYOU_PATH = Tweaks/uYou
UYOU_DEB = $(UYOU_PATH)/com.miro.uyou_$(UYOU_BASE_VERSION)_iphoneos-arm.deb
UYOU_DYLIB = $(UYOU_PATH)/Library/MobileSubstrate/DynamicLibraries/uYou.dylib
UYOU_BUNDLE = $(UYOU_PATH)/Library/Application\ Support/uYouBundle.bundle
# uYou still requests this resource name for its Social Media icon.
UYOU_SOCIAL_ICON = Assets/uYouMenu/twitter.png
UYOU_SOCIAL_ICONS = Assets/uYouMenu/icon.png Assets/uYouMenu/icon_clipped.png
UYOU_SOCIAL_AVATARS = Assets/uYouMenu/miro92.jpg Assets/uYouMenu/ouni.jpg

include $(THEOS)/makefiles/common.mk

ifneq ($(JAILBROKEN),1)
# With REUSE_TWEAKS=1, tweaks that have been compiled before aren't compiled again (see buildapp.yml).
compiled = $(if $(filter 1,$(REUSE_TWEAKS)),$(wildcard $(1)))
COLOR_PICKER_FILES = $($(TWEAK_NAME)_EMBED_LIBRARIES) $($(TWEAK_NAME)_EMBED_FRAMEWORKS)
SUBPROJECTS += $(if $(NEEDS_COLOR_PICKER),$(if $(filter 2,$(words $(call compiled,$(COLOR_PICKER_FILES)))),,Tweaks/Alderis))
SUBPROJECTS += $(foreach tweak,$(INCLUDED),$(if $(call compiled,$(call tweak_dylib,$(tweak))),,$(call tweak_folder,$(tweak))))
include $(THEOS_MAKE_PATH)/aggregate.mk
endif

include $(THEOS_MAKE_PATH)/tweak.mk

.PHONY: internal-clean before-all before-package
internal-clean::
	@rm -rf $(UYOU_PATH)/*

ifneq ($(JAILBROKEN),1)
before-all::
	@if [[ ! -f $(UYOU_DEB) ]]; then \
		rm -rf $(UYOU_PATH)/*; \
		$(PRINT_FORMAT_BLUE) "Downloading uYou"; \
	fi
before-all::
	@if [[ ! -f $(UYOU_DEB) ]]; then \
		curl -s -L "https://www.dropbox.com/scl/fi/01vvu5lm8nkkicrznku9v/com.miro.uyou_$(UYOU_BASE_VERSION)_iphoneos-arm.deb?rlkey=efgz7po8kqqvha8doplk1s3ky&dl=1" -o $(UYOU_DEB); \
 	fi; \
	if [[ ! -f $(UYOU_DYLIB) || ! -d $(UYOU_BUNDLE) ]]; then \
		tar -xf Tweaks/uYou/com.miro.uyou_$(UYOU_BASE_VERSION)_iphoneos-arm.deb -C Tweaks/uYou; tar -xf Tweaks/uYou/data.tar* -C Tweaks/uYou; \
		if [[ ! -f $(UYOU_DYLIB) || ! -d $(UYOU_BUNDLE) ]]; then \
			$(PRINT_FORMAT_ERROR) "Failed to extract uYou"; exit 1; \
		fi; \
	fi; \
	cp $(UYOU_SOCIAL_ICON) $(UYOU_BUNDLE)/twitter.png; \
	cp $(UYOU_SOCIAL_ICONS) $(UYOU_BUNDLE)/; \
	cp $(UYOU_SOCIAL_AVATARS) $(UYOU_BUNDLE)/; \
	perl -pi -e 's/3\.0\.4/$(UYOU_VERSION)/g' $(UYOU_DYLIB); \
	$(PRINT_FORMAT_BLUE) "uYou rebranded to $(UYOU_VERSION) (Unofficial Build)";

before-package::
	@for dylib in $($(TWEAK_NAME)_INJECT_DYLIBS); do \
		if [[ ! -f $$dylib ]]; then $(PRINT_FORMAT_ERROR) "$$dylib is missing" >&2; exit 1; fi; \
	done
	@bash tools/stage-ffmpeg.sh "$(THEOS_PROJECT_DIR)/Bundles"

else
ifneq ($(COMPATIBILITY_BUILD),1)
before-package::
	@mkdir -p $(THEOS_STAGING_DIR)/Library/Application\ Support; cp -r Localizations/uYouEnhanced.bundle $(THEOS_STAGING_DIR)/Library/Application\ Support/
endif
endif
after-stage::
	@bash tools/stage-ffmpeg.sh "$(THEOS_STAGING_DIR)"

