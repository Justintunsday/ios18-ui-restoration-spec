TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = IOS18ClassicUI
IOS18ClassicUI_FILES = Tweak.x SpringBoardHome.x CoverSheet.x ControlCenter.x ClassicApps.x SettingsPanel.m Spotlight.x
IOS18ClassicUI_CFLAGS = -fobjc-arc -O2 -fvisibility=hidden -Wall -Wextra
IOS18ClassicUI_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

LIBRARY_NAME = IOS18ClassicIcons
IOS18ClassicIcons_FILES = IconServicesTweak.m
IOS18ClassicIcons_CFLAGS = -fobjc-arc -O2 -fvisibility=hidden -Wall -Wextra
IOS18ClassicIcons_FRAMEWORKS = Foundation CoreGraphics ImageIO
IOS18ClassicIcons_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

SUBPROJECTS += prefs

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/library.mk
include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/MobileSubstrate/DynamicLibraries
	cp IOS18ClassicIcons.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/MobileSubstrate/DynamicLibraries/IOS18ClassicIcons.plist
	mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences
	cp prefs/entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/AntiglassPrefs.plist

# Keep the native panel in sync with PreferenceLoader without reading jailbreak paths at runtime.
before-all::
	xxd -i -n AGSchema prefs/Resources/Root.plist > AGSchema.inc
