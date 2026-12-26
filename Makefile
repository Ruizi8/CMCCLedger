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

# 把图标复制进 App bundle（stage 之后、打包之前）
internal-application-stage_::
	@mkdir -p "$(THEOS_STAGING_DIR)/Applications/CMCCLedger.app"
	@cp "$(THEOS_PROJECT_DIR)/Info.plist" "$(THEOS_STAGING_DIR)/Applications/CMCCLedger.app/Info.plist"
	@cp "$(THEOS_PROJECT_DIR)/Resources/AppIcon.png" "$(THEOS_STAGING_DIR)/Applications/CMCCLedger.app/AppIcon.png"

# 保证 postinst 有可执行权限（git 不保留 +x 时兜底）
internal-package-check::
	@chmod 0755 "$(THEOS_PROJECT_DIR)/layout/DEBIAN/postinst" 2>/dev/null || true
