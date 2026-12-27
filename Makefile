.PHONY: all setup uboot linux images launcher
all: images
setup: ; scripts/setup.sh
uboot: ; scripts/build-uboot.sh
linux: ; scripts/build-linux.sh
images: uboot linux ; scripts/build-images.sh
launcher: ; scripts/build-launcher.sh
