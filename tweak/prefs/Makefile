TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AntiglassPrefs

AntiglassPrefs_FILES = AntiglassRootListController.m
AntiglassPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AntiglassPrefs_CFLAGS = -fobjc-arc -O2 -Wall -Wextra -I..
AntiglassPrefs_LDFLAGS = -F$(CURDIR)/stub -framework Preferences
AntiglassPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk

after-stage::
	mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences
	cp entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/AntiglassPrefs.plist
