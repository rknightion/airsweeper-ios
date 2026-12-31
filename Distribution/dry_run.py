"""Exercise the operator workflow with invented files. No tool process is launched."""

import base64
import json
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import operator_build as build

TEAM = "EXAMPLE123"
BUNDLE = "org.example.test"
UID = "00000000-0000-0000-0000-000000000001"
LOCAL = f"DEVELOPMENT_TEAM = {TEAM}\nPRODUCT_BUNDLE_IDENTIFIER = {BUNDLE}"
INPUT = {
    "key": "EXAMPLE000",
    "issuer": UID,
    "p8": "-----BEGIN PRIVATE KEY-----\nnotakey\n-----END PRIVATE KEY-----",
    "pw": "inert password",
    "p12": base64.b64encode(b"inert certificate").decode(),
    "profile": base64.b64encode(b"inert profile").decode(),
}


class FakeTools:
    def __init__(self, test, fail):
        self.test = test
        self.fail = fail
        self.steps = []
        self.original = ["/invented directory/first", "/second"]
        self.search = self.original.copy()
        self.identifier = TEAM + "." + BUNDLE
        self.number = "73"

    def __call__(self, stage, *command, stdin=b"", password=None, cleanup=False):
        self.steps.append(stage)
        args = list(map(str, command))
        for field in ("pw", "p8", "p12", "profile"):
            self.test.assertNotIn(INPUT[field], " ".join(args))
        self.test.assertEqual(password, INPUT["pw"] if stage == "convert p12" else None)
        if stage == self.fail:
            raise build.Failure(stage)
        if stage == "convert p12":
            self.test.assertIn("-legacy", args)
            self.test.assertIn("-nodes", args)
            Path(args[args.index("-out") + 1]).touch()
        if stage in ("decode profile", "embedded profile"):
            return plistlib.dumps(
                {
                    "TeamIdentifier": [TEAM],
                    "UUID": UID,
                    "Entitlements": {"application-identifier": self.identifier},
                }
            )
        if stage == "read search list":
            return ('"' + '"\n"'.join(self.search) + '"').encode()
        if stage in ("set search list", "restore search list"):
            self.search = args[args.index("-s") + 1 :]
        elif stage == "create keychain":
            self.chain = Path(stdin.decode().strip().split(" ", 3)[-1])
            self.chain.touch()
        elif stage == "delete keychain":
            self.chain.unlink()
        elif stage == "archive":
            self.test.assertEqual(self.search[0], str(self.chain))
            for option in (
                "CURRENT_PROJECT_VERSION=73",
                "PRODUCT_BUNDLE_IDENTIFIER=" + BUNDLE,
                "CODE_SIGN_IDENTITY=Apple Distribution",
                "PROVISIONING_PROFILE_SPECIFIER=" + UID,
            ):
                self.test.assertIn(option, args)
        elif stage == "export":
            options = plistlib.loads(Path(args[-1]).read_bytes())
            self.test.assertEqual(options["destination"], "export")
            self.test.assertEqual(options["method"], "app-store-connect")
            self.test.assertIs(options["manageAppVersionAndBuildNumber"], False)
            self.test.assertEqual(options["provisioningProfiles"], {BUNDLE: UID})
            export = Path(args[args.index("-exportPath") + 1])
            export.mkdir()
            (export / "fake.ipa").touch()
        elif stage == "unpack":
            app = Path(args[-1]) / "Payload/Fake.app"
            app.mkdir(parents=True)
            (app / "Info.plist").write_bytes(
                plistlib.dumps(
                    {
                        "CFBundleIdentifier": BUNDLE,
                        "CFBundleVersion": self.number,
                        "CFBundleShortVersionString": self.test.config["MARKETING_VERSION"],
                    }
                )
            )
        elif stage in ("validate", "upload"):
            self.test.assertEqual(args[2], "--" + stage + "-app")
            self.test.assertEqual(Path(args[-1]).read_text(), INPUT["p8"])
        return b""


class Rehearsal(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory()
        self.addCleanup(sandbox.cleanup)
        self.home = Path(sandbox.name)
        self.profile = (
            self.home / "Library/Developer/Xcode/UserData/Provisioning Profiles" / (UID + ".mobileprovision")
        )
        self.config = build.settings("73", LOCAL)
        self.inputs = build.credentials(json.dumps(INPUT))

    def plan(self, fail=None, upload=True, mismatch=False, wrong_number=False):
        fake = FakeTools(self, fail)
        if mismatch:
            fake.identifier += ".wrong"
        if wrong_number:
            fake.number = "72"
        try:
            build.execute(fake, self.home, self.inputs, self.config, upload, self.home)
        finally:
            self.assertEqual(fake.search, fake.original)
            self.assertFalse(any(path.is_file() for path in self.home.rglob("*") if path != self.profile))
            self.assertFalse(list(self.home.glob("tmp*")))
            if fail and "create keychain" in fake.steps and fail != "create keychain":
                self.assertIn("delete keychain", fake.steps)
                self.assertIn("restore search list", fake.steps)
            if (fail and fail != "upload") or mismatch or wrong_number:
                self.assertNotIn("upload", fake.steps)
        return fake.steps

    def test_build_and_upload(self):
        with open("App/Info.plist", "rb") as source:
            info = plistlib.load(source)
        for key, name in build.PLIST_KEYS.items():
            self.assertEqual(info[key], f"$({name})")
        self.assertEqual(self.plan(upload=False)[-3:], ["verify signature", "embedded profile", "validate"])
        self.assertEqual(self.plan()[-4:], ["verify signature", "embedded profile", "validate", "upload"])
        self.assertFalse(self.profile.exists())

    def test_abort_and_restore(self):
        for stage in (
            "create keychain",
            "set search list",
            "import certificate",
            "archive",
            "export",
            "delete keychain",
            "verify signature",
            "validate",
            "upload",
        ):
            with self.subTest(stage=stage), self.assertRaisesRegex(build.Failure, stage):
                self.plan(fail=stage)
            self.assertFalse(self.profile.exists())
        with self.assertRaisesRegex(build.Failure, "application identifier"):
            self.plan(mismatch=True)
        with self.assertRaisesRegex(build.Failure, "CFBundleVersion"):
            self.plan(wrong_number=True)

    def test_interruption_blocks_next_step_but_not_cleanup(self):
        run = build.Tools()
        run.temp = str(self.home)
        run.interrupt()
        with patch("subprocess.run") as stub:
            stub.return_value.returncode = 0
            with self.assertRaisesRegex(build.Failure, "interrupted"):
                run("fake stage", "inert")
            stub.assert_not_called()
            run("fake cleanup", "inert", cleanup=True)
            stub.assert_called_once()

    def test_refuse_collision(self):
        self.profile.parent.mkdir(parents=True)
        self.profile.write_text("existing")
        with self.assertRaisesRegex(build.Failure, "already installed"):
            self.plan()
        self.assertEqual(self.profile.read_text(), "existing")

    def test_fields(self):
        for field in INPUT:
            with self.subTest(field=field), self.assertRaisesRegex(build.Failure, field):
                build.credentials(json.dumps({k: v for k, v in INPUT.items() if k != field}))
        with self.assertRaisesRegex(build.Failure, "unexpected"):
            build.credentials(json.dumps(dict(INPUT, unexpected="inert")))
        with self.assertRaisesRegex(build.Failure, "build number"):
            build.settings("73; false", "")


if __name__ == "__main__":
    os.umask(0o077)
    with patch("subprocess.run", side_effect=AssertionError("no real commands in rehearsal")):
        unittest.main()
