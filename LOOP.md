# Maintainer runs

tracker: github
landing: pr
gate: just check
ci-required: package and iPhone app
ci-budget: 35m
guarded-paths:
  - LOOP.md
  - justfile
  - Distribution/*.py
  - .github/workflows/**
  - App/Airsweeper.xcodeproj/**
  - '*.entitlements'
  - App/Info.plist
  - '*.xcprivacy'
  - App/AirsweeperApp.swift
  - App/CallPlayer.swift
  - Sources/AirsweeperKit/Viewer.swift
  - Sources/AirsweeperKit/Edits.swift
  - Sources/AirsweeperKit/Links.swift

Run `just check` locally before committing. It checks formatting, builds and tests the
Swift package, and parses the app source. Parsing does not prove the app builds.
The required hosted job must pass on the exact pull request head, including
`just build-app` for the iOS Simulator.

Changes to guarded paths need a review verdict on the exact head before auto-merge.
The guards cover the gate, signing and app permissions, viewer connection and writes,
local storage, and Lock Screen metadata.

Use invented data only in tests, fixtures and screenshots. Keep real server settings,
credentials, received content and local identifiers out of the repository.
