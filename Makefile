# Bauen und Testen ohne Xcode-Oberfläche. Simulator-Builds laufen ohne Signieren.
PROJECT := Marktstand.xcodeproj
SCHEME := Marktstand
SIMULATOR_ID = $(shell xcrun simctl list devices available | grep -E '^ +iPhone' | tail -1 | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}')
DESTINATION ?= platform=iOS Simulator,id=$(SIMULATOR_ID)

WATCH_ID = $(shell xcrun simctl list devices available | grep -E '^ +Apple Watch' | tail -1 | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}')
WATCH_DESTINATION ?= platform=watchOS Simulator,id=$(WATCH_ID)

.PHONY: project build test watch-test kit-test device clean

project:
	xcodegen generate --quiet

build: project
	xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -destination '$(DESTINATION)' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

kit-test:
	cd Kit && swift test

test: project kit-test
	xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -destination '$(DESTINATION)' -derivedDataPath build CODE_SIGNING_ALLOWED=NO test

watch-test: project
	xcodebuild -quiet -project $(PROJECT) -scheme MarktstandWatch -destination '$(WATCH_DESTINATION)' -derivedDataPath build CODE_SIGNING_ALLOWED=NO test

# Signiert für ein angeschlossenes Gerät: make device DEVICE=<Name oder UDID>
device: project
	xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -destination 'generic/platform=iOS' -derivedDataPath build -allowProvisioningUpdates build
	xcrun devicectl device install app --device '$(DEVICE)' build/Build/Products/Debug-iphoneos/Marktstand.app

clean:
	rm -rf build Kit/.build $(PROJECT)
