export ARCHS = arm64 arm64e
export TARGET = iphone:clang:latest:13.0
export FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GhostMenu
GhostMenu_FILES = Tweak.xm
GhostMenu_FRAMEWORKS = UIKit QuartzCore CoreGraphics AudioToolbox
GhostMenu_CFLAGS = -fobjc-arc -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "sbreload"
