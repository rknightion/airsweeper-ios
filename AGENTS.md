# Airsweeper

## Task interface

Run `just check` before committing. Use `just test-viewer` with a checkout of the viewer to test the HTTP contract. This starts a disposable database and writes to it. Only use invented data. Keep server settings, received content and local identifiers out of the tree.

The package builds on Linux. A syntax check cannot prove the app builds: `just build-app` does that on a Mac, and CI runs it for each pull request. Background playback still needs an iPhone.
