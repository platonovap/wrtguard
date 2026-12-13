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


@unittest.skipIf(os.name == "nt", "Release workflow requires a Linux shell")
class ReleaseInstallerTest(unittest.TestCase):
    def test_release_includes_installer_and_checksum(self):
        workflow = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        block = workflow.split("      - name: Generate sha256sums.txt\n        run: |\n", 1)[1]
        block = block.split("\n      - name:", 1)[0]
        script = "\n".join(line[10:] for line in block.splitlines())
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            installer = b"#!/bin/sh\nexit 0\n"
            (root / "install.sh").write_bytes(installer)
            assets = root / "release-assets"
            assets.mkdir()
            (assets / "wrtguard.ipk").write_bytes(b"ipk")
            (assets / "wrtguard.apk").write_bytes(b"apk")
            result = subprocess.run(
                ["bash", "-e", "-c", script], cwd=root, text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual((assets / "install.sh").read_bytes(), installer)
            result = subprocess.run(
                ["sha256sum", "-c", "sha256sums.txt"], cwd=assets, text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("install.sh: OK", result.stdout)


@unittest.skipIf(os.name == "nt", "Installer requires a POSIX shell")
class InstallerReleaseResolutionTest(unittest.TestCase):
    def test_latest_bypasses_cached_metadata_directly_and_through_mirror(self):
        installer = (ROOT / "install.sh").read_text(encoding="utf-8")
        resolver = installer.split("resolve_release_tag() {", 1)[1].split("\nverify_sha256() {", 1)[0]
        script = """
set -eu
REPO_OWNER=platonovap
REPO_NAME=wrtguard
TARGET_VERSION=latest
MIRROR_URL="$1"
TMP_DIR="$2"
fetch_to_file() {
    printf '%s\\n' "$1" > "$TMP_DIR/url"
    case "$1" in
        *"latest?wrtguard_request=${TMP_DIR##*.}") tag=v1.0.4 ;;
        *) tag=v1.0.3 ;;
    esac
    printf '{"tag_name":"%s"}\\n' "$tag" > "$2"
}
msg() { printf 'unexpected error\\n' >&2; }
resolve_release_tag() {""" + resolver + """
resolve_release_tag
"""
        with tempfile.TemporaryDirectory() as tmp:
            for mirror in ("", "https://gh-proxy.com/https://github.com"):
                urls = []
                for suffix in ("first", "second"):
                    temp_dir = Path(tmp) / ("wrtguard-install." + suffix)
                    temp_dir.mkdir(exist_ok=True)
                    result = subprocess.run(
                        ["sh", "-c", script, "--", mirror, str(temp_dir)],
                        text=True, capture_output=True,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(result.stdout, "v1.0.4")
                    urls.append((temp_dir / "url").read_text(encoding="utf-8").strip())
                prefix = "https://gh-proxy.com/" if mirror else ""
                self.assertEqual(
                    urls,
                    [prefix + "https://api.github.com/repos/platonovap/wrtguard/"
                     "releases/latest?wrtguard_request=" + suffix
                     for suffix in ("first", "second")],
                )


if __name__ == "__main__":
    unittest.main()
