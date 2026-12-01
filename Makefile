DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Share the SDK and deployment targets with the PreferenceBundle.
include AxsQuarkScanBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AxsQuarkScan
AxsQuarkScan_FILES = $(wildcard Hooks/*.xm Sources/*.m)
AxsQuarkScan_CFLAGS = -fobjc-arc -I./Headers -I./Sources
AxsQuarkScan_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsQuarkScan_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

# 设置面板已经做进 App 内（悬浮按钮点开），不再打包 PreferenceBundle，
# 这样整个包零外部依赖，Dopamine/Sileo 不会再卡在 mobilesubstrate/preferenceloader 上。
