include ../AxsQuarkScanBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AxsQuarkScanPrefs
AxsQuarkScanPrefs_FILES = $(wildcard *.m)
AxsQuarkScanPrefs_CFLAGS = -fobjc-arc -I../Sources
AxsQuarkScanPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsQuarkScanPrefs_PRIVATE_FRAMEWORKS = Preferences
AxsQuarkScanPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
