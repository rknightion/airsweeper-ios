# TestFlight rehearsal

Run `just distribution-dry-run` or `just check`. The rehearsal reads the tracked
version settings and checks the app's Info.plist references. It prints archive and
export arguments with invented identifiers and checks that the export options can
be represented as a plist. It does not run Xcode, resolve local settings, read
standard input, create signing files or contact Apple. There is no live mode.

Set the marketing version and positive build number in `App/Version.xcconfig`.
Increase the build number before each new upload. The planned export disables
Xcode's automatic version and build number changes.

The optional `App/Signing.local.xcconfig` is ignored by Git. Its only settings
should be the team and app identifier, for example:

```xcconfig
DEVELOPMENT_TEAM = EXAMPLE123
PRODUCT_BUNDLE_IDENTIFIER = org.example.airsweeper
```

**Project wiring pending:** use `Version.xcconfig` as the Airsweeper app target's
base configuration in Debug and Release. Remove the inline `MARKETING_VERSION`
and `CURRENT_PROJECT_VERSION` overrides. Move the existing default
`PRODUCT_BUNDLE_IDENTIFIER` into that configuration before the optional include,
removing the inline overrides so the local file can take precedence. Leave the
test targets alone. Until then the Xcode project still uses its own defaults.

## Operator hand-off

Only the coordinator handles a real build. A future operator recipe must accept
signing material only from standard input, never from arguments, logs, environment
variables or configuration files. Use a disposable Mac account with a private
temporary directory and temporary keychain. Register cleanup before importing
anything. Delete the profile, keys, keychain, archive and export directory on
success, error and interruption. Destroy the disposable environment even if the
process is killed. Verify cleanup and the archived app's version and identifier
before relying on the workflow. This rehearsal does not prove signing or upload.
