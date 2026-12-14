# Shortcuts for working on the Mac app from Terminal.
.PHONY: project open build test live-test run

project:            ## Create FlowMac.xcodeproj from project.yml
	xcodegen generate

open: project       ## Create the project and open it in Xcode
	open FlowMac.xcodeproj

build: project      ## Build the app without opening Xcode
	xcodebuild -project FlowMac.xcodeproj -scheme FlowMac -configuration Debug -derivedDataPath build build

test:               ## Run the FlowCore unit tests
	cd FlowCore && swift test

live-test:          ## Also run the tests that talk to YouTube
	cd FlowCore && FLOW_LIVE_TESTS=1 swift test

run: build          ## Build and launch the app
	open build/Build/Products/Debug/Flow.app
