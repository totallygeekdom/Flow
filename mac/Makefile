# Shortcuts for working on the Mac app from Terminal.
.PHONY: project shared open build test shared-test live-test run install

project:            ## Create FlowMac.xcodeproj from project.yml
	xcodegen generate

shared:             ## Build the shared Kotlin core (Android's YouTube code) as FlowShared.xcframework
	cd .. && ./gradlew -p mac/SharedCore assembleFlowSharedReleaseXCFramework --console=plain

shared-test:        ## Run the shared core's tests on the JVM
	cd .. && ./gradlew -p mac/SharedCore jvmTest --console=plain

open: project shared       ## Create the project and open it in Xcode
	open FlowMac.xcodeproj

build: project shared ## Build the app without opening Xcode
	xcodebuild -project FlowMac.xcodeproj -scheme FlowMac -configuration Release -derivedDataPath build ONLY_ACTIVE_ARCH=YES build

test:               ## Run the FlowCore unit tests
	cd FlowCore && swift test

live-test:          ## Also run the tests that talk to YouTube
	cd FlowCore && FLOW_LIVE_TESTS=1 swift test

run: build          ## Build and launch the app
	open build/Build/Products/Release/Flow.app

install: build      ## Build, then install as "Flow Mac" in ~/Applications (signature-checked, swapped in one step)
	scripts/install.sh build/Build/Products/Release/Flow.app
