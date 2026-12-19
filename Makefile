TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = WhatsApp
# rootless or roothide (the workflow builds both)
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

WAMODS_VERSION := $(shell grep '^Version:' control | cut -d' ' -f2)

TWEAK_NAME = WAMods
WAMods_FILES = Tweak.m
WAMods_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -DWAMODS_VERSION=\"$(WAMODS_VERSION)\"
WAMods_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += wamodsprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
