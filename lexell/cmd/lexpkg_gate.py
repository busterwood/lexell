#!/usr/bin/env python3
"""Host-side gate for cmd/lexpkg.lxl (install/list/remove/gc + LexCAS integration).

Builds lexpkg natively with lxlc, then exercises directory bundles, 64 KiB
chunking, sha256/sha384 manifests, materialized trees, bin links, installed.json,
GC retention, removal, and error paths. Every lexpkg invocation runs with
LXL_CHECK=1 so any leaked object fails the gate (exit 5).
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
SRC = REPO_ROOT / "lexell" / "cmd" / "lexpkg.lxl"
LIB = REPO_ROOT / "lexell" / "lib"
CHUNK = 65536


def find_lxlc() -> Path:
    cands = []
    if os.environ.get("LEXELLC"):
        cands.append(Path(os.environ["LEXELLC"]))
    cands.append(REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc")
    try:
        common = subprocess.check_output(
            ["git", "-C", str(REPO_ROOT), "rev-parse", "--path-format=absolute", "--git-common-dir"],
            text=True,
        ).strip()
        cands.append(Path(common).parent / "lexell" / "compiler" / "out" / "lxlc")
    except Exception:
        pass
    for c in cands:
        if c.is_file() and os.access(c, os.X_OK):
            return c
    raise SystemExit("lexpkg_gate: lxlc not found (set LEXELLC)")


class Runner:
    def __init__(self, exe: Path, root: Path, tmp: Path):
        self.exe = exe
        self.root = root
        self.tmp = tmp
        self.count = 0

    def run(self, *args: str, env_root: Path | None = None, expect: int = 0) -> subprocess.CompletedProcess[str]:
        self.count += 1
        env = dict(os.environ, LXL_CHECK="1")
        if env_root is not None:
            env["LEXPKG_ROOT"] = str(env_root)
        else:
            env.pop("LEXPKG_ROOT", None)
        res = subprocess.run(
            [str(self.exe), *args], env=env, text=True, capture_output=True, timeout=60
        )
        if res.returncode == 5:
            raise AssertionError(f"lexpkg leaked memory under LXL_CHECK=1: {args}\n{res.stderr}")
        if res.returncode != expect:
            raise AssertionError(
                f"lexpkg {args} exited {res.returncode}, expected {expect}\n"
                f"stdout={res.stdout}\nstderr={res.stderr}"
            )
        return res


def sha(data: bytes, alg: str) -> str:
    return (hashlib.sha384 if alg == "sha384" else hashlib.sha256)(data).hexdigest()


def make_bundle(dir_path: Path, name: str, version: str, files: dict[str, bytes],
                links: dict[str, str] | None = None, entry: str | None = None,
                alg: str = "sha256", full_manifest: bool = False) -> dict:
    dir_path.mkdir(parents=True, exist_ok=True)
    links = links or {}
    man_files = []
    for rel, data in files.items():
        p = dir_path / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        p.chmod(0o755 if rel == "bin/hello" or rel.startswith("bin/") else 0o644)
        obj = {"path": rel, "mode": 0o755 if rel.startswith("bin/") else 0o644}
        if full_manifest:
            obj["size"] = len(data)
            obj["fhash"] = sha(data, alg)
            chunks = []
            off = 0
            while off < len(data) or (len(data) == 0 and off == 0):
                chunks.append(sha(data[off:off + CHUNK], alg))
                if len(data) == 0:
                    break
                off += CHUNK
            obj["chunks"] = chunks
        man_files.append(obj)
    for rel, target in links.items():
        p = dir_path / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        if p.is_symlink() or p.exists():
            p.unlink()
        p.symlink_to(target)
        man_files.append({"path": rel, "mode": 0o777, "link": target})
    man = {"v": 1, "name": name, "version": version,
           "entry": entry or next(iter(files)), "files": man_files}
    if alg == "sha384":
        man["hash_alg"] = "sha384"
    (dir_path / "manifest.json").write_text(json.dumps(man, separators=(",", ":")))
    return man


def tree_chunks_balanced(root: Path, manifest_hash: str) -> int:
    man = json.loads((root / "manifests" / manifest_hash).read_text())
    total = 0
    for f in man["files"]:
        total += len(f.get("chunks", []))
        for ch in f.get("chunks", []):
            data = (root / "chunks" / ch[:2] / ch).read_bytes()
            assert sha(data, man.get("hash_alg", "sha256")) == ch, f"bad chunk {ch}"
    return total


def main() -> int:
    lxlc = find_lxlc()
    with tempfile.TemporaryDirectory(prefix="lexpkg-gate-") as td:
        tmp = Path(td)
        exe = tmp / "lexpkg"
        subprocess.run([str(lxlc), str(SRC), "-L", str(LIB), "-O", "-o", str(exe)],
                       check=True, timeout=180)
        root = tmp / "cas"
        r = Runner(exe, root, tmp)

        # 1. Directory bundle with a >64 KiB payload, a symlink, and default root/bin.
        big = (b"lexpkg-chunk-data-" * 5000)  # > 64 KiB, 2 chunks
        assert len(big) > CHUNK
        hello_script = b"#!/bin/sh\necho lexpkg-hello-ok\n"
        make_bundle(tmp / "hello.lpkg", "hello", "1.0.0",
                    {"bin/hello": hello_script, "share/big.dat": big},
                    links={"share/alias": "big.dat"}, entry="/bin/hello")
        out = r.run("install", str(tmp / "hello.lpkg"), env_root=root)
        assert "installed hello 1.0.0" in out.stdout, out.stdout
        tree = root / "pkgs" / "hello-1.0.0"
        assert (tree / "bin" / "hello").is_file()
        assert os.access(tree / "bin" / "hello", os.X_OK)
        assert (tree / "share" / "big.dat").read_bytes() == big
        assert (tree / "share" / "alias").is_symlink()
        assert os.readlink(tree / "share" / "alias") == "big.dat"
        link = root / "bin" / "hello"
        assert link.is_symlink(), "expected bin/<name> symlink"
        assert Path(os.readlink(link)).resolve() == (tree / "bin" / "hello").resolve()
        res = subprocess.run([str(link)], capture_output=True, text=True, check=True)
        assert res.stdout.strip() == "lexpkg-hello-ok"
        db = json.loads((root / "installed.json").read_text())
        assert len(db["packages"]) == 1
        mhash = db["packages"][0]["manifest"]
        assert len(mhash) == 64 and (root / "manifests" / mhash).is_file()
        assert (root / "files" / sha(big, "sha256")).is_file()
        assert tree_chunks_balanced(root, mhash) == 3  # hello (1) + big (2)

        # 2. list
        out = r.run("list", env_root=root)
        fields = out.stdout.strip().split("\t")
        assert fields[0] == "hello" and fields[1] == "1.0.0" and fields[2] == "/bin/hello"
        assert fields[3] == mhash

        # 3. gc retains installed manifests/chunks and restores root/bin links.
        (root / "chunks" / "ff").mkdir(parents=True, exist_ok=True)
        stray_chunk = root / "chunks" / "ff" / ("f" * 64)
        stray_chunk.write_bytes(b"stray")
        (root / "manifests" / ("e" * 64)).write_text("stray")
        out = r.run("gc", env_root=root)
        assert "removed" in out.stdout, out.stdout
        assert not stray_chunk.exists()
        assert not (root / "manifests" / ("e" * 64)).exists()
        assert link.is_symlink() and Path(os.readlink(link)).exists()
        assert (root / "manifests" / mhash).is_file()
        assert subprocess.run([str(link)], capture_output=True, text=True, check=True).stdout.strip() == "lexpkg-hello-ok"

        # 4. Second bundle: full lexpack-style sha384 manifest, custom --bindir.
        tool_src = b"#!/bin/sh\necho lexpkg-tool-ok\n"
        make_bundle(tmp / "tool.lpkg", "tool", "2.5.1",
                    {"bin/tool": tool_src}, entry="bin/tool",
                    alg="sha384", full_manifest=True)
        custom_bin = tmp / "custom-bin"
        out = r.run("--root", str(root), "--bindir", str(custom_bin),
                    "install", str(tmp / "tool.lpkg"))
        assert "installed tool 2.5.1" in out.stdout
        tlink = custom_bin / "tool"
        assert tlink.is_symlink() and Path(os.readlink(tlink)).exists()
        assert subprocess.run([str(tlink)], capture_output=True, text=True, check=True).stdout.strip() == "lexpkg-tool-ok"
        db = json.loads((root / "installed.json").read_text())
        tm = [p for p in db["packages"] if p["name"] == "tool"][0]["manifest"]
        assert len(tm) == 96
        assert tree_chunks_balanced(root, tm) == 1
        assert "tool\t2.5.1" in r.run("--root", str(root), "list").stdout

        # 5. Reinstall same name/version with new content updates tree and manifest.
        tool_v2 = b"#!/bin/sh\necho lexpkg-tool-v2\n"
        make_bundle(tmp / "tool.lpkg", "tool", "2.5.1", {"bin/tool": tool_v2},
                    entry="bin/tool")
        r.run("install", str(tmp / "tool.lpkg"), env_root=root)
        tlink = root / "bin" / "tool"  # moved to the default bindir; old link removed
        assert not custom_bin.joinpath("tool").is_symlink()
        out = subprocess.run([str(tlink)], capture_output=True, text=True, check=True).stdout
        assert out.strip() == "lexpkg-tool-v2"
        assert (root / "pkgs" / "tool-2.5.1" / "bin" / "tool").read_bytes() == tool_v2

        # 6. remove hello + gc reclaims its unique chunks/manifest, keeps tool.
        out = r.run("remove", "hello", env_root=root)
        assert "removed hello" in out.stdout
        assert not link.exists() and not link.is_symlink()
        assert not (root / "pkgs" / "hello-1.0.0").exists()
        out = r.run("gc", env_root=root)
        assert "removed" in out.stdout
        assert not (root / "manifests" / mhash).exists()
        assert not (root / "files" / sha(big, "sha256")).exists()
        assert subprocess.run([str(tlink)], capture_output=True, text=True, check=True).stdout.strip() == "lexpkg-tool-v2"
        assert "hello" not in r.run("list", env_root=root).stdout

        # 7. remove tool + gc empties the CAS metadata/chunk store.
        r.run("--root", str(root), "remove", "tool")
        assert not tlink.exists() and not tlink.is_symlink()
        r.run("--root", str(root), "gc")
        assert not any(p.is_file() for p in (root / "chunks").rglob("*"))
        assert not any(p.is_file() for p in (root / "manifests").iterdir())
        assert not any(p.is_file() for p in (root / "files").iterdir())
        assert r.run("list", env_root=root).stdout == ""

        # 8. clear errors for bad input.
        res = r.run("install", str(tmp / "missing.lpkg"), env_root=root, expect=1)
        assert "bundle not found" in res.stderr
        res = r.run("remove", "ghost", env_root=root, expect=1)
        assert "not installed" in res.stderr
        res = r.run("install", str(tmp / "hello.lpkg"), env_root=root, expect=0)
        assert "installed hello" in res.stdout

        # 9. Hybrid post-quantum package signing (hybrid-pqc + cnsa2-strict).
        sig_root = tmp / "signed-cas"
        for profile in ("hybrid-pqc", "cnsa2-strict"):
            kp = tmp / f"pkg-{profile}"
            out = r.run("keygen", "--crypto-profile", profile, "--out", str(kp))
            key_file = tmp / f"pkg-{profile}.key"
            pub_file = tmp / f"pkg-{profile}.pub"
            assert key_file.is_file() and pub_file.is_file(), out.stdout
            assert stat.S_IMODE(key_file.stat().st_mode) == 0o600, (
                f"expected 0600 on {key_file}, got {oct(stat.S_IMODE(key_file.stat().st_mode))}"
            )
            bundle = tmp / f"signed-{profile}.lpkg"
            payload = (b"#!/bin/sh\necho signed-" + profile.encode() + b"\n")
            big_payload = (f"chunk-{profile}-".encode() * 5000)
            make_bundle(bundle, f"sigpkg-{profile}", "1.2.3",
                        {"bin/app": payload, "share/data.bin": big_payload},
                        entry="/bin/app",
                        alg="sha384" if profile == "cnsa2-strict" else "sha256")
            out = r.run("sign", "--crypto-profile", profile, "--key", str(key_file), str(bundle))
            sig_file = bundle / "manifest.sig"
            assert sig_file.is_file(), out.stdout
            out = r.run("--root", str(sig_root), "install",
                        "--crypto-profile", profile,
                        "--pubkey", str(pub_file),
                        "--require-signed", str(bundle))
            assert f"installed sigpkg-{profile} 1.2.3" in out.stdout, out.stdout
            installed_bin = sig_root / "bin" / f"sigpkg-{profile}"
            assert installed_bin.is_symlink()
            run_out = subprocess.run([str(installed_bin)], capture_output=True, text=True, check=True)
            assert run_out.stdout.strip() == f"signed-{profile}"

            # Tamper 1 byte of manifest.json -> must fail, nothing installed.
            bad_man_bundle = tmp / f"bad-man-{profile}.lpkg"
            shutil.copytree(bundle, bad_man_bundle)
            mraw = bytearray((bad_man_bundle / "manifest.json").read_bytes())
            idx = mraw.index(b"1.2.3")
            mraw[idx] = ord("9")
            (bad_man_bundle / "manifest.json").write_bytes(bytes(mraw))
            res = r.run("--root", str(tmp / f"fail-man-{profile}"), "install",
                        "--crypto-profile", profile,
                        "--pubkey", str(pub_file),
                        "--require-signed", str(bad_man_bundle), expect=1)
            assert "signature verification failed" in res.stderr, res.stderr
            assert not (tmp / f"fail-man-{profile}" / "pkgs").exists()

            # Tamper 1 byte of payload file -> must fail, nothing installed.
            bad_pay_bundle = tmp / f"bad-pay-{profile}.lpkg"
            shutil.copytree(bundle, bad_pay_bundle)
            praw = bytearray((bad_pay_bundle / "share" / "data.bin").read_bytes())
            praw[-1] ^= 0x01
            (bad_pay_bundle / "share" / "data.bin").write_bytes(bytes(praw))
            res = r.run("--root", str(tmp / f"fail-pay-{profile}"), "install",
                        "--crypto-profile", profile,
                        "--pubkey", str(pub_file),
                        "--require-signed", str(bad_pay_bundle), expect=1)
            assert "payload" in res.stderr and "mismatch" in res.stderr, res.stderr
            assert not (tmp / f"fail-pay-{profile}" / "pkgs").exists()

        # Missing manifest.sig with --require-signed fails.
        nosig_bundle = tmp / "nosig.lpkg"
        shutil.copytree(tmp / "signed-hybrid-pqc.lpkg", nosig_bundle)
        (nosig_bundle / "manifest.sig").unlink()
        res = r.run("--root", str(tmp / "fail-nosig"), "install",
                    "--pubkey", str(tmp / "pkg-hybrid-pqc.pub"),
                    "--require-signed", str(nosig_bundle), expect=1)
        assert "missing signature file" in res.stderr, res.stderr
        assert not (tmp / "fail-nosig" / "pkgs").exists()

        # --require-signed without --pubkey fails.
        res = r.run("--root", str(tmp / "fail-nopub"), "install",
                    "--require-signed", str(tmp / "signed-hybrid-pqc.lpkg"), expect=1)
        assert "--pubkey" in res.stderr, res.stderr

        # Wrong public key fails.
        r.run("keygen", "--crypto-profile", "hybrid-pqc", "--out", str(tmp / "wrong-key"))
        res = r.run("--root", str(tmp / "fail-wrongkey"), "install",
                    "--pubkey", str(tmp / "wrong-key.pub"),
                    "--require-signed", str(tmp / "signed-hybrid-pqc.lpkg"), expect=1)
        assert "signature verification failed" in res.stderr, res.stderr
        assert not (tmp / "fail-wrongkey" / "pkgs").exists()

        # Legacy 0x01 Ed25519-only signature is unconditionally rejected.
        legacy_bundle = tmp / "legacy-ed25519.lpkg"
        shutil.copytree(tmp / "signed-hybrid-pqc.lpkg", legacy_bundle)
        (legacy_bundle / "manifest.sig").write_text(("01" + "aa" * 64) + "\n")
        res = r.run("--root", str(tmp / "fail-legacy"), "install",
                    "--pubkey", str(tmp / "pkg-hybrid-pqc.pub"),
                    "--require-signed", str(legacy_bundle), expect=1)
        assert "signature verification failed" in res.stderr, res.stderr

        # Cross-profile downgrade: hybrid-pqc sig rejected under cnsa2-strict.
        res = r.run("--root", str(tmp / "fail-downgrade"), "install",
                    "--crypto-profile", "cnsa2-strict",
                    "--pubkey", str(tmp / "pkg-hybrid-pqc.pub"),
                    "--require-signed", str(tmp / "signed-hybrid-pqc.lpkg"), expect=1)
        assert "signature verification failed" in res.stderr, res.stderr

        print(f"PASS lexpkg_gate ({r.count} invocations, native static/dynamic build, PQC signing + tamper rejection, LXL_CHECK=1 clean)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
