# TestFlight builds

`just distribution-dry-run` runs the same build, verification, validation and
upload sequence with fake tools in an isolated folder. It checks refusals and
cleanup, including a failed validation and an existing profile. It needs only
Python 3, reads no local settings or credentials, and runs in `just check`.
It cannot prove that Apple accepts a build.

## Coordinator only

Use a dedicated, disposable Mac account and a trusted checkout. The operator
recipes need just, system Python 3, Xcode with `altool` supporting
`--p8-file-path`, and OpenSSL 3 with `pkcs12 -legacy`. The helper checks the
standard Apple Silicon and Intel Homebrew OpenSSL 3 locations before trying
`/usr/bin/openssl`. It does not depend on Homebrew being on the SSH path.
Do not run these recipes in CI or alongside another signing session.

- `just testflight-build NUMBER` signs and exports, verifies the app and
  **contacts Apple to validate**. It does not upload or retain an IPA.
- `just testflight-upload NUMBER` builds afresh, verifies and validates, then
  uploads that same IPA. Run it from the same trusted revision and settings.
  Only use a build number that has not already been uploaded.

`NUMBER` is a positive decimal integer. It overrides the development build
number in `App/Version.xcconfig` for this invocation. That file supplies the
marketing version and default bundle ID. The export keeps both version numbers.
To override the bundle ID or check the profile team, put just these settings in
the ignored `App/Signing.local.xcconfig` (invented example):

```xcconfig
DEVELOPMENT_TEAM = EXAMPLE123
PRODUCT_BUNDLE_IDENTIFIER = org.example.test
```

Supply one JSON object directly from the approved secret source on standard
input, then close the stream. Use a non-interactive SSH session without a
pseudo-terminal. Do not put the object in a command, file, log or shell history.
All six fields are required strings. Extra or duplicate fields are rejected.

| Field | Meaning |
| --- | --- |
| `key` | App Store Connect key ID |
| `issuer` | Issuer ID |
| `p8` | PEM text including line breaks, not a base64 wrapper |
| `p12` | Base64 distribution certificate and private key |
| `pw` | Password for that certificate archive |
| `profile` | Base64 App Store provisioning profile |

The helper derives the team and UUID from the profile and requires an exact
team and bundle match. It will not replace an installed profile at the UUID
path. It passes only the certificate password to OpenSSL via a child environment.
The upload tool gets the key by file path and the two non-secret IDs as options.
Tool output is suppressed. Errors identify the field or step rather than the
input value.

The helper sets umask 077, uses one private work folder and restores the
keychain search list after signing. It removes the temporary keychain and
installed profile before checking the exported app. A hangup, interrupt or
termination requests a stop after the current command. Cleanup still runs.
A forced kill or power loss cannot run cleanup: discard the disposable account
and check the upload status before retrying an interrupted upload.
