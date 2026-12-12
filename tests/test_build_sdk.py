#!/usr/bin/env python3
"""Regression tests for collecting SDK build artifacts."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent
BUILD_SCRIPT = ROOT / "packaging" / "build-sdk.sh"


@unittest.skipIf(os.name == "nt", "SDK build script requires a Linux shell")
class BuildSdkArtifactsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        sdk = self.root / "build" / "sdk" / "openwrt-sdk-25.12.0"
        (sdk / "scripts").mkdir(parents=True)
        (sdk / "package").mkdir()
        (sdk / "bin" / "packages" / "x86_64" / "base").mkdir(parents=True)
        (sdk / "rules.mk").touch()
        self.write_executable(sdk / "scripts" / "feeds", "#!/bin/sh\nexit 0\n")
        (self.root / "build" / "sdk" / "luci-openwrt-25.12" / ".git").mkdir(parents=True)
        self.bin = self.root / "mock-bin"
        self.bin.mkdir()
        self.write_executable(
            self.bin / "make",
            "#!/bin/sh\n"
            "case \"$1\" in\n"
            "  package/wrtguard/compile) [ \"${MISSING_CORE:-0}\" = 1 ] || "
            "touch bin/packages/x86_64/base/wrtguard-1.apk ;;\n"
            "  package/luci-app-wrtguard/compile) "
            "touch bin/packages/x86_64/base/luci-app-wrtguard-1.apk ;;\n"
            "esac\n",
        )

    @staticmethod
    def write_executable(path, content):
        path.write_text(content, encoding="utf-8")
        path.chmod(0o755)

    def run_build(self, extra_env=None):
        env = os.environ.copy()
        env["PATH"] = str(self.bin) + os.pathsep + env["PATH"]
        env.update(extra_env or {})
        return subprocess.run(
            [
                "bash", str(BUILD_SCRIPT), "--openwrt", "25.12.0",
                "--sdk-url", "unused", "--luci-branch", "openwrt-25.12",
                "--out", "output packages",
            ],
            cwd=self.root, env=env, text=True, capture_output=True,
        )

    def test_relative_output_is_resolved_before_changing_directory(self):
        result = self.run_build()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        output = self.root / "output packages"
        self.assertTrue((output / "wrtguard-1.apk").is_file())
        self.assertTrue((output / "luci-app-wrtguard-1.apk").is_file())

    def test_missing_package_fails(self):
        result = self.run_build({"MISSING_CORE": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing wrtguard or luci-app-wrtguard package", result.stderr)

    def test_copy_failure_fails_build(self):
        self.write_executable(self.bin / "cp", "#!/bin/sh\nexit 1\n")
        result = self.run_build()
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
