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
    find App -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse

# Run the package tests with invented replies
[group('check')]
test:
    swift test -Xswiftc -warnings-as-errors

# Run the checks that need only Swift, Python 3 and just
[group('check')]
check: fmt-check lint test distribution-dry-run

# Validate the TestFlight plan with invented settings, without Xcode or signing
[group('check')]
distribution-dry-run:
    python3 -I -B Distribution/dry_run.py </dev/null

# Sign, verify and validate a disposable build without uploading (operator only)
[group('distribution')]
[positional-arguments]
testflight-build number:
    @/usr/bin/python3 -I -B Distribution/operator_build.py build "$1"

# Build afresh, verify, validate and upload to TestFlight (operator only)
[group('distribution')]
[positional-arguments]
testflight-upload number:
    @/usr/bin/python3 -I -B Distribution/operator_build.py upload "$1"

# Test against a disposable viewer from a source checkout with Docker, uv and FFmpeg
[group('check')]
test-viewer source:
    runner="$PWD/Integration/viewer.py"; cd "{{ source }}"; uv run --locked --extra search python "$runner"

# Build the iPhone app for the simulator, without signing. Needs a Mac with Xcode
[group('check')]
build-app:
    xcodebuild build -project App/Airsweeper.xcodeproj -scheme Airsweeper -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath .build/app CODE_SIGNING_ALLOWED=NO

# Cross-compile and run both test bundles on an available iPhone simulator
[group('check')]
test-app shard="":
    #!/usr/bin/env bash
    set -euo pipefail
    # CI runs the suite in two halves, one per runner. Shard 1 runs these classes and shard 2
    # skips them, so a new test lands in shard 2. With no shard, everything runs.
    first=(GuideTests InvalidQueryTests ItemEditTests ResultOrderTests TabTests)
    case "{{ shard }}" in
      "") select=() ;;
      1) select=("${first[@]/#/-only-testing:AirsweeperUITests/}") ;;
      2) select=("${first[@]/#/-skip-testing:AirsweeperUITests/}") ;;
      *) echo "Unknown shard: {{ shard }}" >&2; exit 2 ;;
    esac
    device=$(xcrun simctl list devices available -j | python3 -c '
    import json, re, sys
    devices = json.load(sys.stdin)["devices"]
    # Use a regular portrait phone, not the foldable simulator with an adaptive tab layout.
    print(next(d["udid"] for runtime in sorted(devices, reverse=True) if ".iOS-" in runtime
               for d in devices[runtime] if re.fullmatch(r"iPhone [0-9]+( Pro)?", d["name"])))')
    xcrun simctl bootstatus "$device" -b
    result=$(mktemp -d)/Tabs.xcresult
    # Match SwiftPM's single simulator slice. The generic build above still checks all architectures.
    xcodebuild test -project App/Airsweeper.xcodeproj -scheme Airsweeper -configuration Debug \
      -destination "platform=iOS Simulator,id=$device" -derivedDataPath .build/app ONLY_ACTIVE_ARCH=YES \
      -parallel-testing-enabled NO -resultBundlePath "$result" ${select[@]+"${select[@]}"} \
      CODE_SIGNING_ALLOWED=NO || status=$?
    mkdir -p .build/screenshots
    output=$(mktemp -d .build/screenshots/tabs.XXXXXX)
    xcrun xcresulttool export attachments --path "$result" --output-path "$output"
    # xcresulttool may use opaque filenames. Check the bytes of this run, not the suffix.
    python3 - "$output" "${status:-0}" <<'PY'
    from pathlib import Path
    import sys
    count = 0
    for path in Path(sys.argv[1]).rglob('*'):
        if path.is_file():
            with path.open('rb') as stream:
                if stream.read(8) == b'\x89PNG\r\n\x1a\n':
                    count += 1
                    if path.suffix.lower() != '.png':
                        path.rename(path.with_name(path.name + '.png'))
    print(f'Exported {count} PNG screenshots')
    if int(sys.argv[2]):
        sys.exit(int(sys.argv[2]))
    if count < 15:
        sys.exit('Expected five tabs in each of three styles')
    PY
