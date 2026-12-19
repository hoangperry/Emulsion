BUILD := .build/universal
APP := $(BUILD)/Emulsion.app
BINARY := $(APP)/Contents/MacOS/Emulsion
SOURCES := $(wildcard Sources/Emulsion/*.swift)
SLICES := $(BUILD)/Emulsion-arm64 $(BUILD)/Emulsion-x86_64
SDK := $(shell xcrun --sdk macosx --show-sdk-path)

.PHONY: universal arm64 intel lint test
.DELETE_ON_ERROR:
.DEFAULT_GOAL := universal

lint:
	xcrun swift-format lint --strict --recursive Sources Tests
	swiftlint lint --strict --no-cache --config config/swiftlint.yml Sources Tests

test:
	swift test -c release --enable-code-coverage

arm64: $(BUILD)/Emulsion-arm64
intel: $(BUILD)/Emulsion-x86_64
arm64 intel: Info.plist
	@echo "Building $@"
	test "$$(plutil -extract LSRequiresNativeExecution raw Info.plist)" = "true"
	mkdir -p .build/$@/Emulsion.app/Contents/MacOS
	cp Info.plist .build/$@/Emulsion.app/Contents/Info.plist
	cp $(BUILD)/Emulsion-$(if $(filter intel,$@),x86_64,arm64) .build/$@/Emulsion.app/Contents/MacOS/Emulsion
	xcrun lipo .build/$@/Emulsion.app/Contents/MacOS/Emulsion -verify_arch $(if $(filter intel,$@),x86_64,arm64)
	codesign --force --sign - .build/$@/Emulsion.app
	codesign --verify --strict .build/$@/Emulsion.app

universal: $(SLICES) Info.plist
	plutil -lint Info.plist
	test "$$(plutil -extract LSRequiresNativeExecution raw Info.plist)" = "true"
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/Info.plist
	xcrun lipo -create $(SLICES) -output $(BINARY)
	xcrun lipo $(BINARY) -verify_arch arm64
	xcrun lipo $(BINARY) -verify_arch x86_64
	codesign --force --sign - $(APP)
	codesign --verify --strict --all-architectures $(APP)

$(BUILD)/Emulsion-%: $(SOURCES) Sources/Emulsion Makefile
	mkdir -p $(BUILD)
	xcrun swiftc -swift-version 6 -parse-as-library -O -whole-module-optimization \
		-module-name Emulsion -target $*-apple-macosx14.0 -sdk "$(SDK)" \
		-module-cache-path $(BUILD)/ModuleCache-$* $(SOURCES) -o $@
