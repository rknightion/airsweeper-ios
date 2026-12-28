set shell := ["bash", "-euo", "pipefail", "-c"]

# List the recipes
default:
    @just --list

# Check the Swift toolchain
setup:
    swift --version
    swift package describe

# Format the package, app and viewer checks
[group('dev')]
fmt:
    swift format format --in-place --recursive Package.swift Sources Tests App Integration/Package.swift Integration/Tests
    just --fmt

# Check Swift and recipe formatting
[group('check')]
fmt-check:
    swift format lint --strict --recursive Package.swift Sources Tests App Integration/Package.swift Integration/Tests
    just --fmt --check

# Compile the library and parse the iOS source without linking the Apple frameworks
[group('check')]
lint:
    swift build -Xswiftc -warnings-as-errors
    swiftc -frontend -parse App/*.swift

# Run the package tests with invented replies
[group('check')]
test:
    swift test -Xswiftc -warnings-as-errors

# Run the checks that need only Swift and just
[group('check')]
check: fmt-check lint test

# Test against a disposable viewer from a source checkout with Docker, uv and FFmpeg
[group('check')]
test-viewer source:
    runner="$PWD/Integration/viewer.py"; cd "{{ source }}"; uv run --locked --extra search python "$runner"

# Build the iPhone app for the simulator, without signing. Needs a Mac with Xcode
[group('check')]
build-app:
    xcodebuild build -project App/Airsweeper.xcodeproj -scheme Airsweeper -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath .build/app CODE_SIGNING_ALLOWED=NO
