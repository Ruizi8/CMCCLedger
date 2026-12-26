TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = CMCCLedger

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = CMCCLedger
CMCCLedger_FILES = main.m $(wildcard Sources/App/*.m) $(wildcard Sources/Models/*.m) $(wildcard Sources/Services/*.m) $(wildcard Sources/Views/*.m)
CMCCLedger_FRAMEWORKS = UIKit Foundation WebKit CoreGraphics BackgroundTasks
CMCCLedger_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -ISources/App -ISources/Models -ISources/Services -ISources/Views
CMCCLedger_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache -a || /var/jb/usr/bin/uicache -a"
