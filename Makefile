APP_NAME := PDFLight
BUNDLE_ID := com.francesco.PDFLight
BUILD_DIR := build
ASSETS_DIR := Assets
ICONSET_DIR := $(ASSETS_DIR)/AppIcon.iconset
ICON_FILE := $(ASSETS_DIR)/AppIcon.icns
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR := $(APP_BUNDLE)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
INSTALL_DIR := $(HOME)/Applications
INSTALLED_APP := $(INSTALL_DIR)/$(APP_NAME).app
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: build install default run icon clean

build: $(ICON_FILE)
	mkdir -p "$(MACOS_DIR)" "$(RESOURCES_DIR)"
	cp Info.plist "$(CONTENTS_DIR)/Info.plist"
	cp "$(ICON_FILE)" "$(RESOURCES_DIR)/AppIcon.icns"
	plutil -lint "$(CONTENTS_DIR)/Info.plist"
	swiftc -O -whole-module-optimization -framework AppKit -framework PDFKit Sources/PDFLight/main.swift -o "$(MACOS_DIR)/$(APP_NAME)"
	chmod +x "$(MACOS_DIR)/$(APP_NAME)"
	touch "$(APP_BUNDLE)"
	codesign --force --sign - "$(APP_BUNDLE)"

icon: $(ICON_FILE)

$(ICON_FILE): Tools/GenerateIcon.swift
	mkdir -p "$(ASSETS_DIR)"
	swift Tools/GenerateIcon.swift "$(ICONSET_DIR)"
	iconutil -c icns "$(ICONSET_DIR)" -o "$(ICON_FILE)"

install: build
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALLED_APP)"
	cp -R "$(APP_BUNDLE)" "$(INSTALLED_APP)"
	"$(LSREGISTER)" -f "$(INSTALLED_APP)"

default: install
	swiftc -O -framework CoreServices Tools/SetDefaultPDF.swift -o "$(BUILD_DIR)/set-default-pdf"
	"$(BUILD_DIR)/set-default-pdf" "$(BUNDLE_ID)"

run: build
	open "$(APP_BUNDLE)"

clean:
	rm -rf "$(BUILD_DIR)"
