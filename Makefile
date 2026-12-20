BUILD := .build/universal
APP := $(BUILD)/Emulsion.app
BINARY := $(APP)/Contents/MacOS/Emulsion
SOURCES := $(wildcard Sources/Emulsion/*.swift)
SLICES := $(BUILD)/Emulsion-arm64 $(BUILD)/Emulsion-x86_64
SDK := $(shell xcrun --sdk macosx --show-sdk-path)
SCANNER_DIR ?=
DMGBUILD ?= dmgbuild
NOTICES := Scanner.txt SANE-GPL-2.0.txt libusb-LGPL-2.1.txt

# A source-only build can still use a native Homebrew scanimage.
define install_scanner
	@mkdir -p "$(1)/Contents/Resources/Licenses"
	@{ plutil -extract NSHumanReadableCopyright raw Info.plist && printf '\n' && cat LICENSE; } > "$(1)/Contents/Resources/Licenses/Emulsion-MIT.txt"
	@cp config/Emulsion.icns "$(1)/Contents/Resources/"
	@if test -n "$(SCANNER_DIR)"; then \
		set -e; \
		plutil -insert EmulsionBundledScanner -bool true "$(1)/Contents/Info.plist"; \
		mkdir -p "$(1)/Contents/Helpers"; \
		if test "$(words $(2))" = 1; then \
			cp "$(SCANNER_DIR)/scanimage-$(2)" "$(1)/Contents/Helpers/scanimage"; \
		else \
			xcrun lipo -create $(foreach arch,$(2),"$(SCANNER_DIR)/scanimage-$(arch)") -output "$(1)/Contents/Helpers/scanimage"; \
		fi; \
		for arch in $(2); do xcrun lipo "$(1)/Contents/Helpers/scanimage" -verify_arch "$$arch"; done; \
		cp $(foreach file,$(NOTICES),"$(SCANNER_DIR)/Licenses/$(file)") "$(1)/Contents/Resources/Licenses/"; \
		codesign --force --sign - "$(1)/Contents/Helpers/scanimage"; \
	else \
		rm -f "$(1)/Contents/Helpers/scanimage" $(foreach file,$(NOTICES),"$(1)/Contents/Resources/Licenses/$(file)"); \
	fi
endef

.PHONY: universal arm64 intel lint test dmg
.DELETE_ON_ERROR:
.DEFAULT_GOAL := universal

lint:
	xcrun swift-format lint --strict --recursive Sources Tests
	swiftlint lint --strict --no-cache --config config/swiftlint.yml Sources Tests

test:
	swift test -c release --enable-code-coverage

dmg:
	bash config/package-dmg.sh "$(DMGBUILD)" "$(SCANNER_DIR)" "$(MAKE)"

arm64: $(BUILD)/Emulsion-arm64
intel: $(BUILD)/Emulsion-x86_64
arm64 intel: Info.plist
	@echo "Building $@"
	test "$$(plutil -extract LSRequiresNativeExecution raw Info.plist)" = "true"
	mkdir -p .build/$@/Emulsion.app/Contents/MacOS
	cp Info.plist .build/$@/Emulsion.app/Contents/Info.plist
	cp $(BUILD)/Emulsion-$(if $(filter intel,$@),x86_64,arm64) .build/$@/Emulsion.app/Contents/MacOS/Emulsion
	xcrun lipo .build/$@/Emulsion.app/Contents/MacOS/Emulsion -verify_arch $(if $(filter intel,$@),x86_64,arm64)
	$(call install_scanner,.build/$@/Emulsion.app,$(if $(filter intel,$@),x86_64,arm64))
	codesign --force --sign - .build/$@/Emulsion.app
	codesign --verify --strict --deep .build/$@/Emulsion.app

universal: $(SLICES) Info.plist
	plutil -lint Info.plist
	test "$$(plutil -extract LSRequiresNativeExecution raw Info.plist)" = "true"
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/Info.plist
	xcrun lipo -create $(SLICES) -output $(BINARY)
	xcrun lipo $(BINARY) -verify_arch arm64
	xcrun lipo $(BINARY) -verify_arch x86_64
	$(call install_scanner,$(APP),arm64 x86_64)
	codesign --force --sign - $(APP)
	codesign --verify --strict --deep --all-architectures $(APP)

$(BUILD)/Emulsion-%: $(SOURCES) Sources/Emulsion Makefile
	mkdir -p $(BUILD)
	xcrun swiftc -swift-version 6 -parse-as-library -O -whole-module-optimization \
		-module-name Emulsion -target $*-apple-macosx14.0 -sdk "$(SDK)" \
		-module-cache-path $(BUILD)/ModuleCache-$* $(SOURCES) -o $@
