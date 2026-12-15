# Shortcuts for working on the Mac app from Terminal.
.PHONY: project shared open build test shared-test live-test run install

project:            ## Create FlowMac.xcodeproj from project.yml
	xcodegen generate

shared:             ## Build the shared Kotlin core (Android's YouTube code) as FlowShared.xcframework
	cd .. && ./gradlew -p mac/SharedCore assembleFlowSharedDebugXCFramework --console=plain

shared-test:        ## Run the shared core's tests on the JVM
	cd .. && ./gradlew -p mac/SharedCore jvmTest --console=plain

open: project shared       ## Create the project and open it in Xcode
	open FlowMac.xcodeproj

build: project shared ## Build the app without opening Xcode
	xcodebuild -project FlowMac.xcodeproj -scheme FlowMac -configuration Debug -derivedDataPath build build

test:               ## Run the FlowCore unit tests
	cd FlowCore && swift test

live-test:          ## Also run the tests that talk to YouTube
	cd FlowCore && FLOW_LIVE_TESTS=1 swift test

run: build          ## Build and launch the app
	open build/Build/Products/Debug/Flow.app

INSTALL_APP := $(HOME)/Applications/Flow Mac.app

install: build      ## Build, then copy the app to ~/Applications as "Flow Mac" so Raycast and Spotlight find it
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(INSTALL_APP)"
	ditto build/Build/Products/Debug/Flow.app "$(INSTALL_APP)"
	mdimport "$(INSTALL_APP)" || true
	@echo "Installed $(INSTALL_APP)"
