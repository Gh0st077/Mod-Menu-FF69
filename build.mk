export THEOS ?= $(HOME)/theos
export THEOS_PACKAGE_SCHEME ?= rootless

.PHONY: all clean package rootless rootful install

all:
	$(MAKE) -f Makefile package

rootless:
	$(MAKE) clean
	$(MAKE) -f Makefile package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless

rootful:
	$(MAKE) clean
	$(MAKE) -f Makefile package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootful

install: rootless
	$(MAKE) -f Makefile install THEOS_PACKAGE_SCHEME=rootless

clean:
	$(MAKE) -f Makefile clean
	rm -rf packages
