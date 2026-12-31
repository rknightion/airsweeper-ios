"""Disposable TestFlight build. Only main() can select the real tool runner."""

import base64
import fcntl
import json
import os
import plistlib
import re
import secrets
import shlex
import signal
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from pathlib import Path


class Failure(Exception):
    pass


def require(condition, field):
    if not condition:
        raise Failure(field)


UUID = r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}"
FIELDS = ("key", "issuer", "p8", "p12", "pw", "profile")


def credentials(raw):
    def unique(pairs):
        result = {}
        for name, value in pairs:
            # Don't echo arbitrary text (including control characters) from stdin.
            require(
                name in FIELDS,
                "unknown field " + (name if re.fullmatch("[a-zA-Z0-9_]{1,32}", name) else "name"),
            )
            require(name not in result, name)
            result[name] = value
        return result

    try:
        fields = json.loads(raw, object_pairs_hook=unique)
    except ValueError:
        raise Failure("JSON") from None
    require(isinstance(fields, dict), "JSON")
    for name in FIELDS:
        value = fields.get(name)
        require(isinstance(value, str) and value and "\0" not in value, name)
    require(re.fullmatch("[A-Z0-9]{10}", fields["key"]), "key")
    require(re.fullmatch(UUID, fields["issuer"]), "issuer")
    require(
        re.fullmatch(
            r"-----BEGIN PRIVATE KEY-----\r?\n[A-Za-z0-9+/=\r\n]+\r?\n-----END PRIVATE KEY-----\s*",
            fields["p8"],
        ),
        "p8",
    )
    for name in ("p12", "profile"):
        try:
            fields[name] = base64.b64decode(fields[name], validate=True)
        except ValueError:
            raise Failure(name) from None
    return fields


def settings(build, local):
    require(re.fullmatch("[1-9][0-9]*", build), "build number")
    lines = Path("App/Version.xcconfig").read_text().splitlines()
    require(len(lines) == 4 and lines[1] == '#include? "Signing.local.xcconfig"', "Version.xcconfig")
    config = {}
    for line in [lines[0], *lines[2:], *local.splitlines()]:
        if not line.strip() or line.strip().startswith("//"):
            continue
        name, sep, value = line.partition("=")
        name = name.strip()
        require(
            sep
            and name
            in (
                "PRODUCT_BUNDLE_IDENTIFIER",
                "DEVELOPMENT_TEAM",
                "MARKETING_VERSION",
                "CURRENT_PROJECT_VERSION",
            ),
            "xcconfig",
        )
        require(name not in config or name == "PRODUCT_BUNDLE_IDENTIFIER", "duplicate setting")
        config[name] = value.strip()
    require(
        re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", config["PRODUCT_BUNDLE_IDENTIFIER"]), "bundle ID"
    )
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", config["MARKETING_VERSION"]), "version")
    require(re.fullmatch("[1-9][0-9]*", config["CURRENT_PROJECT_VERSION"]), "default build number")
    config["CURRENT_PROJECT_VERSION"] = build
    return config


def identity(profile, config):
    team, uid = profile.get("TeamIdentifier"), profile.get("UUID")
    require(
        isinstance(team, list) and len(team) == 1 and re.fullmatch("[A-Z0-9]{10}", team[0]), "profile team"
    )
    team = team[0]
    require(config.get("DEVELOPMENT_TEAM", team) == team, "DEVELOPMENT_TEAM")
    require(re.fullmatch(UUID, uid or ""), "profile UUID")
    expected = team + "." + config["PRODUCT_BUNDLE_IDENTIFIER"]
    require(
        profile.get("Entitlements", {}).get("application-identifier") == expected,
        "profile application identifier",
    )
    return team, uid


def sign(run, folder, home, fields, config, team, uid, profile):
    bundle = config["PRODUCT_BUNDLE_IDENTIFIER"]
    chain = folder / "signing.keychain-db"
    secret = secrets.token_hex(32)
    cert, pem = folder / "cert.p12", folder / "cert.pem"
    cert.write_bytes(fields["p12"])
    run(
        "convert p12",
        "openssl",
        "pkcs12",
        "-legacy",
        "-nodes",
        "-in",
        cert,
        "-out",
        pem,
        "-passin",
        "env:IMPORT_PASSWORD",
        password=fields["pw"],
    )
    profiles = home / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    legacy = home / "Library/MobileDevice/Provisioning Profiles"
    profiles.mkdir(mode=0o700, parents=True, exist_ok=True)
    installed = profiles / (uid + ".mobileprovision")
    with ExitStack() as cleanup:
        # Serialize changes to this account's search list across operator runs.
        lock = os.open(profiles, os.O_RDONLY)
        cleanup.callback(os.close, lock)
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        require(not os.path.lexists(legacy / installed.name), "profile already installed")
        try:
            target = installed.open("xb")
        except FileExistsError:
            raise Failure("profile already installed") from None

        def remove_profile(inode):
            require(installed.lstat().st_ino == inode, "installed profile changed")
            installed.unlink()

        with target:
            cleanup.callback(remove_profile, os.fstat(target.fileno()).st_ino)
            target.write(profile.read_bytes())
        listing = ("security", "list-keychains", "-d", "user")
        original = shlex.split(run("read search list", *listing).decode())
        cleanup.callback(run, "restore search list", *listing, "-s", *original, cleanup=True)

        # Only generated hex and a private /tmp path enter security's command parser.
        # Never put even the disposable keychain password on the command line.
        def interactive(stage, command):
            run(stage, "security", "-i", stdin=(command + " " + str(chain) + "\n").encode())

        def delete_chain():
            if chain.exists():
                run("delete keychain", "security", "delete-keychain", chain, cleanup=True)

        cleanup.callback(delete_chain)
        interactive("create keychain", "create-keychain -p " + secret)
        require(chain.is_file(), "create keychain")
        interactive("unlock keychain", "unlock-keychain -p " + secret)
        run("set search list", *listing, "-s", chain)
        run("import certificate", "security", "import", pem, "-k", chain, "-T", "/usr/bin/codesign")
        pem.unlink()
        cert.unlink()
        interactive(
            "partition list", "set-key-partition-list -S apple-tool:,apple:,codesign: -s -k " + secret
        )
        archive = folder / "Airsweeper.xcarchive"
        run(
            "archive",
            "xcodebuild",
            "archive",
            "-project",
            "App/Airsweeper.xcodeproj",
            "-scheme",
            "Airsweeper",
            "-configuration",
            "Release",
            "-destination",
            "generic/platform=iOS",
            "-archivePath",
            archive,
            "-derivedDataPath",
            folder / "DerivedData",
            "CODE_SIGN_STYLE=Manual",
            "CODE_SIGN_IDENTITY=Apple Distribution",
            "PROVISIONING_PROFILE_SPECIFIER=" + uid,
            "DEVELOPMENT_TEAM=" + team,
            *(
                k + "=" + config[k]
                for k in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION", "PRODUCT_BUNDLE_IDENTIFIER")
            ),
        )
        options = folder / "ExportOptions.plist"
        options.write_bytes(
            plistlib.dumps(
                {
                    "method": "app-store-connect",
                    "destination": "export",
                    "manageAppVersionAndBuildNumber": False,
                    "teamID": team,
                    "signingStyle": "manual",
                    "signingCertificate": "Apple Distribution",
                    "provisioningProfiles": {bundle: uid},
                }
            )
        )
        run(
            "export",
            "xcodebuild",
            "-exportArchive",
            "-archivePath",
            archive,
            "-exportPath",
            folder / "export",
            "-exportOptionsPlist",
            options,
        )


def distribute(run, folder, home, fields, config, upload):
    profile = folder / "input.mobileprovision"
    profile.write_bytes(fields["profile"])
    decoded = plistlib.loads(run("decode profile", "security", "cms", "-D", "-i", profile))
    team, uid = identity(decoded, config)
    sign(run, folder, home, fields, config, team, uid, profile)
    packages = list((folder / "export").glob("*.ipa"))
    require(len(packages) == 1, "exported package")
    ipa = packages[0]
    run("unpack", "ditto", "-x", "-k", ipa, folder / "check")
    apps = list((folder / "check/Payload").glob("*.app"))
    require(len(apps) == 1, "exported app")
    app = apps[0]
    run("verify signature", "codesign", "--verify", "--deep", "--strict", app)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    for key, name in PLIST_KEYS.items():
        require(info.get(key) == config[name], "exported " + key)
    embedded = plistlib.loads(
        run("embedded profile", "security", "cms", "-D", "-i", app / "embedded.mobileprovision")
    )
    require(identity(embedded, config) == (team, uid), "embedded profile")
    keyfile = folder / "upload.p8"
    keyfile.write_text(fields["p8"])
    # IDs identify the account; the private key itself is supplied only by path.
    args = (
        "--type",
        "ios",
        "--file",
        ipa,
        "--apiKey",
        fields["key"],
        "--apiIssuer",
        fields["issuer"],
        "--p8-file-path",
        keyfile,
    )
    run("validate", "xcrun", "altool", "--validate-app", *args)
    if upload:
        run("upload", "xcrun", "altool", "--upload-app", *args)


PLIST_KEYS = {
    "CFBundleShortVersionString": "MARKETING_VERSION",
    "CFBundleVersion": "CURRENT_PROJECT_VERSION",
    "CFBundleIdentifier": "PRODUCT_BUNDLE_IDENTIFIER",
}


class Tools:
    interrupted = False

    def interrupt(self, *_):
        # Let the current command finish; never interrupt a cleanup callback.
        self.interrupted = True

    def __call__(self, stage, tool, *args, stdin=b"", password=None, cleanup=False):
        require(cleanup or not self.interrupted, "interrupted")
        executable = "/usr/bin/" + tool
        if tool == "openssl":
            for prefix in ("/opt/homebrew", "/usr/local"):
                candidate = Path(prefix) / "opt/openssl@3/bin/openssl"
                if candidate.is_file():
                    executable = str(candidate)
                    break
        env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "LANG") if k in os.environ}
        env.update(PATH="/usr/bin:/bin:/usr/sbin:/sbin", TMPDIR=self.temp)
        if password is not None:
            env["IMPORT_PASSWORD"] = password
        try:
            result = subprocess.run(
                [executable, *args], check=False, input=stdin, capture_output=True, env=env, timeout=1800
            )
        except (OSError, subprocess.TimeoutExpired):
            raise Failure(stage) from None
        require(result.returncode == 0, stage)
        return result.stdout


def execute(run, home, fields, config, upload, parent):
    with tempfile.TemporaryDirectory(dir=parent) as temp:
        run.temp = temp
        distribute(run, Path(temp), home, fields, config, upload)


def main():
    os.umask(0o077)
    fields = credentials(sys.stdin.buffer.read())
    require(sys.platform == "darwin" and not os.getenv("CI"), "operator Mac required")
    require(len(sys.argv) == 3 and sys.argv[1] in ("build", "upload"), "operator arguments")
    local = Path("App/Signing.local.xcconfig")
    config = settings(sys.argv[2], local.read_text() if local.exists() else "")
    run = Tools()
    for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, run.interrupt)
    execute(run, Path.home(), fields, config, sys.argv[1] == "upload", "/tmp")
    require(not run.interrupted, "interrupted")
    print("Uploaded." if sys.argv[1] == "upload" else "Validated. Nothing uploaded.")


if __name__ == "__main__":
    try:
        main()
    except Failure as error:
        sys.exit("Distribution failed: " + str(error))
    except Exception:  # noqa: BLE001 - never print a traceback containing private input or paths.
        sys.exit("Distribution failed: check inputs, toolchain and cleanup.")
