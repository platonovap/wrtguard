#!/usr/bin/env python3
"""Structural, packaging, security, and logic checks for WrtGuard."""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def fail(msg):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def check_line_endings_and_json():
    lf_exts = {".sh", ".uc", ".js", ".css", ".json", ".yml", ".yaml", ".po", ".pot"}
    json_count = 0
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in {".git", ".agents", ".claude", "build", "dist", "__pycache__"}]
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, ROOT).replace("\\", "/")
            ext = os.path.splitext(fn)[1]
            if ext in lf_exts or fn in {"Makefile", "install.sh", "wrtguard", "99-wrtguard", "wrtguardctl", "wrtguard-api"}:
                with open(full, "rb") as f:
                    raw = f.read()
                if b"\r\n" in raw:
                    fail(f"CRLF detected in {rel} (must be LF for OpenWrt/POSIX)")
                try:
                    raw.decode("utf-8")
                except UnicodeDecodeError as exc:
                    fail(f"Non-UTF8 content in {rel}: {exc}")
            if ext == ".json":
                with open(full, "r", encoding="utf-8") as f:
                    json.load(f)
                json_count += 1
    print(f"OK: LF line endings verified; {json_count} JSON files valid")


def check_makefile_coverage():
    with open(os.path.join(ROOT, "wrtguard", "Makefile"), "r", encoding="utf-8") as f:
        mk = f.read()

    files_root = os.path.join(ROOT, "wrtguard", "files")
    for dirpath, _, filenames in os.walk(files_root):
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            rel_in_files = os.path.relpath(full, files_root).replace("\\", "/")
            if f"./files/{rel_in_files}" not in mk:
                fail(f"File wrtguard/files/{rel_in_files} is missing from wrtguard/Makefile install section")
    print("OK: All wrtguard/files/* entries are packaged in wrtguard/Makefile")


def check_extra_dependency_versions():
    makefiles = [
        os.path.join(ROOT, "wrtguard", "Makefile"),
        os.path.join(ROOT, "luci-app-wrtguard", "Makefile"),
    ]
    constraint = re.compile(r"[^,\s()]+\s+\((?:>=|<=|=|>|<)\s*[^()\s]+\)")

    for path in makefiles:
        with open(path, "r", encoding="utf-8") as f:
            lines = f.readlines()
        apk_dependencies = False
        for line in lines:
            if re.match(r"\s*ifeq\s*\(\$\(CONFIG_USE_APK\)", line):
                apk_dependencies = False
            elif re.match(r"\s*else\s*$", line):
                apk_dependencies = True
            elif re.match(r"\s*endif\s*$", line):
                apk_dependencies = False

            match = re.match(r"\s*(?:(?:LUCI_)?EXTRA_DEPENDS|WRTGUARD_EXTRA_DEPENDS)\s*:?=\s*(.*)", line)
            if not match:
                continue
            if match.group(1).strip().startswith("$("):
                continue
            dependencies = [dep.strip() for dep in match.group(1).split(",")]
            if not dependencies or any(not constraint.fullmatch(dep) for dep in dependencies):
                fail(f"Every EXTRA_DEPENDS entry in {os.path.relpath(path, ROOT)} must have a version constraint")
            if apk_dependencies and any(re.search(r"\((?:>=|<=|=|>|<)\s", dep) for dep in dependencies):
                fail(f"APK EXTRA_DEPENDS in {os.path.relpath(path, ROOT)} must not separate the operator and version")
            if apk_dependencies and any(
                not re.fullmatch(r"[^,\s()]+\s+\((?:>=|<=|=|>|<)\d+(?:\.\d+)*(?:-r\d+)?\)", dep)
                for dep in dependencies
            ):
                fail(f"APK EXTRA_DEPENDS in {os.path.relpath(path, ROOT)} must use valid numeric versions")

    print("OK: All EXTRA_DEPENDS entries have version constraints")


def check_security_and_forkop_invariants():
    # Ensure no global nft flush ruleset anywhere in wrtguard/
    for dirpath, _, filenames in os.walk(os.path.join(ROOT, "wrtguard")):
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            with open(full, "r", encoding="utf-8") as f:
                txt = f.read()
            if "flush ruleset" in txt:
                fail(f"Forbidden 'nft flush ruleset' found in {full}")

    # Verify priorities in nft.uc are higher (smaller numbers) than forkop (-150/-100)
    with open(os.path.join(ROOT, "wrtguard", "files", "usr", "share", "ucode", "wrtguard", "nft.uc"), "r", encoding="utf-8") as f:
        nft_uc = f.read()
    assert "priority -180" in nft_uc, "prerouting_guard must have priority -180 (< -150)"
    assert "priority -120" in nft_uc, "dns_nat must have priority -120 (< -100)"
    assert "priority -10" in nft_uc, "forward_guard must have priority -10 (< 0)"
    assert "nft -c -f" in nft_uc, "nftables syntax pre-check (nft -c -f) is required"

    # Verify workflows do not use snapshot or unsafe interpolation
    for wf in ["ci.yml", "release.yml"]:
        wf_path = os.path.join(ROOT, ".github", "workflows", wf)
        with open(wf_path, "r", encoding="utf-8") as f:
            yml = f.read()
        if "snapshot" in yml.lower():
            fail(f"Forbidden 'snapshot' reference in {wf}")
        if "permissions:" not in yml:
            fail(f"Missing permissions block in {wf}")
        # Check for dangerous github.event interpolation in run blocks
        if re.search(r"run:.*\$\{\{\s*github\.event\.", yml):
            fail(f"Unsafe github.event interpolation in run: in {wf}")

    print("OK: forkop priority invariants, atomic nft -c -f, and CI hardening verified")


def check_manual_release_dispatch():
    workflow_path = os.path.join(ROOT, ".github", "workflows", "release.yml")
    with open(workflow_path, "r", encoding="utf-8") as f:
        workflow = f.read()

    required_input = re.search(
        r"workflow_dispatch:\s+inputs:\s+release_tag:\s+[\s\S]*?required:\s+true",
        workflow,
    )
    if not required_input:
        fail("Manual release workflow must require a release_tag input")
    if "github.event_name == 'workflow_dispatch'" not in workflow:
        fail("Manual workflow_dispatch must be able to publish a release")
    if "TAG_NAME: ${{ inputs.release_tag || github.ref_name }}" not in workflow:
        fail("Manual release must use the requested tag")
    if '--target "$TARGET_SHA"' not in workflow:
        fail("Manual release tag must point to the workflow commit")

    print("OK: Manual release dispatch publishes the requested tag")


def check_docs_and_installer_flags():
    with open(os.path.join(ROOT, "install.sh"), "r", encoding="utf-8") as f:
        inst = f.read()
    for flag in ["--uninstall", "--purge", "--no-deps", "--proxy", "--mirror", "--version", "--offline", "--lang"]:
        if flag not in inst:
            fail(f"install.sh missing required flag {flag}")

    for doc in ["README.md", "README_RU.md", "docs/INSTALL.md", "docs/INSTALL_RU.md", "docs/API.md", "docs/API_RU.md"]:
        p = os.path.join(ROOT, doc)
        if not os.path.isfile(p) or os.path.getsize(p) < 200:
            fail(f"Missing or incomplete doc file: {doc}")

    print("OK: install.sh flags and RU/EN documentation verified")


if __name__ == "__main__":
    check_line_endings_and_json()
    check_makefile_coverage()
    check_extra_dependency_versions()
    check_security_and_forkop_invariants()
    check_manual_release_dispatch()
    check_docs_and_installer_flags()
    print("ALL PYTHON CHECKS PASSED")
