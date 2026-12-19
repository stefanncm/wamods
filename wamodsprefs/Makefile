TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = WAModsPrefs
WAModsPrefs_FILES = WAMRootListController.m
WAModsPrefs_INSTALL_PATH = /Library/PreferenceBundles
WAModsPrefs_FRAMEWORKS = UIKit
WAModsPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
