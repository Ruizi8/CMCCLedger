TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = CMCCLedger

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = CMCCLedger
CMCCLedger_FILES = main.m $(wildcard Sources/App/*.m) $(wildcard Sources/Models/*.m) $(wildcard Sources/Services/*.m) $(wildcard Sources/Views/*.m)
CMCCLedger_FRAMEWORKS = UIKit Foundation WebKit CoreGraphics BackgroundTasks
CMCCLedger_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -ISources/App -ISources/Models -ISources/Services -ISources/Views
CMCCLedger_LDFLAGS = -lroothide
CMCCLedger_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/CMCCLedger.entitlements

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache -a"
