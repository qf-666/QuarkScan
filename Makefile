DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Share the SDK and deployment targets with the PreferenceBundle.
include AxsQuarkScanBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AxsQuarkScan
AxsQuarkScan_FILES = $(wildcard Hooks/*.xm Sources/*.m)
AxsQuarkScan_CFLAGS = -fobjc-arc -I./Headers -I./Sources -Wno-unused-function
AxsQuarkScan_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsQuarkScan_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AxsQuarkScanPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
