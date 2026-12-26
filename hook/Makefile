TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CMCCLedgerHook
CMCCLedgerHook_FILES = Tweak.xm
CMCCLedgerHook_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
CMCCLedgerHook_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
