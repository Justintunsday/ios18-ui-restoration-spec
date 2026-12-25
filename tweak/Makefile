TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = IOS18ClassicUI IOS18ClassicIcons

IOS18ClassicUI_FILES = Tweak.x
IOS18ClassicUI_CFLAGS = -fobjc-arc -Wall -Wextra
IOS18ClassicUI_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

IOS18ClassicIcons_FILES = IconServicesTweak.x
IOS18ClassicIcons_CFLAGS = -fobjc-arc -Wall -Wextra
IOS18ClassicIcons_FRAMEWORKS = Foundation CoreGraphics ImageIO

include $(THEOS_MAKE_PATH)/tweak.mk
