#!/usr/bin/env python3
"""Bidirectional differential verification & benchmark: pure-Lexell zstd vs C libzstd."""
import argparse
import ctypes
import ctypes.util
import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile
from contextlib import contextmanager

BENCH_LXL = Path(__file__).resolve().with_name("diff_bench.lxl")
ROOT = BENCH_LXL.parents[3]
LXLC = ROOT / "lexell/compiler/out/lxlc"
LIB_DIR = ROOT / "lexell/lib"
C_LEVELS = (-3, 1, 3, 9, 19)
LXL_LEVELS = (-3, 1, 3, 9)


def load_libzstd():
    path = ctypes.util.find_library("zstd") or "/usr/lib/x86_64-linux-gnu/libzstd.so.1"
    lib = ctypes.CDLL(path)
    lib.ZSTD_compress.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
    lib.ZSTD_compress.restype = ctypes.c_size_t
    lib.ZSTD_decompress.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t]
    lib.ZSTD_decompress.restype = ctypes.c_size_t
    lib.ZSTD_compressBound.argtypes = [ctypes.c_size_t]
    lib.ZSTD_compressBound.restype = ctypes.c_size_t
    lib.ZSTD_isError.argtypes = [ctypes.c_size_t]
    lib.ZSTD_isError.restype = ctypes.c_uint
    lib.ZSTD_getErrorName.argtypes = [ctypes.c_size_t]
    lib.ZSTD_getErrorName.restype = ctypes.c_char_p
    lib.ZDICT_getErrorName.argtypes = [ctypes.c_size_t]
    lib.ZDICT_getErrorName.restype = ctypes.c_char_p
    lib.ZDICT_trainFromBuffer.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t), ctypes.c_uint]
    lib.ZDICT_trainFromBuffer.restype = ctypes.c_size_t
    lib.ZSTD_createCDict.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
    lib.ZSTD_createCDict.restype = ctypes.c_void_p
    lib.ZSTD_createDDict.argtypes = [ctypes.c_void_p, ctypes.c_size_t]
    lib.ZSTD_createDDict.restype = ctypes.c_void_p
    lib.ZSTD_createCCtx.restype = ctypes.c_void_p
    lib.ZSTD_createDCtx.restype = ctypes.c_void_p
    lib.ZSTD_compress_usingCDict.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p]
    lib.ZSTD_compress_usingCDict.restype = ctypes.c_size_t
    lib.ZSTD_decompress_usingDDict.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p]
    lib.ZSTD_decompress_usingDDict.restype = ctypes.c_size_t
    for name in ("CCtx", "CDict", "DCtx", "DDict"):
        free = getattr(lib, f"ZSTD_free{name}")
        free.argtypes = [ctypes.c_void_p]
        free.restype = ctypes.c_size_t
    return lib

def checked(lib, rc, operation, error_name=None):
    if lib.ZSTD_isError(rc):
        describe = error_name or lib.ZSTD_getErrorName
        raise RuntimeError(f"{operation}: {describe(rc).decode()}")
    return rc


@contextmanager
def zstd_handle(lib, name, *args):
    handle = getattr(lib, f"ZSTD_create{name}")(*args)
    if not handle:
        raise RuntimeError(f"libzstd could not create {name}")
    try:
        yield handle
    finally:
        getattr(lib, f"ZSTD_free{name}")(handle)


def make_fixtures(lib, directory):
    src_code = (ROOT / "lexell/compiler/x64gen.lxl").read_bytes()

    rows = [f'{{"id":{100000+i},"table":"lineitem","status":"RETURNED","qty":{(i*7)%50 + 1},"price":"{(i*13)%999}.{i%100:02d}","comment":"regular packages above the furiously ironic ideas"}}\n'.encode() for i in range(4000)]
    json_corpus = b"".join(rows)
    rng = random.Random(12345)
    alphabet_hi = [0, 1, 2, 10, 32, 65, 66, 67, 128, 129, 200, 240, 254, 255] + [65]*20 + [0]*30 + [255]*15
    hi_bin = bytes(rng.choice(alphabet_hi) for _ in range(180000))
    incomp = bytes(rng.getrandbits(8) for _ in range(65536))
    overlap = (b"Z" * 50000) + (b"AB" * 20000) + (b"XYZ" * 15000) + (b"12345" * 10000) + (b"abcdefg" * 8000)
    mixed = src_code[:300000] + hi_bin[:100000] + overlap[:150000]

    corpora = {"x64gen_lxl": src_code, "json_rows": json_corpus, "hi_binary": hi_bin, "incomp": incomp, "overlap": overlap, "mixed_550k": mixed}
    for name, raw in corpora.items():
        (directory / f"{name}.raw").write_bytes(raw)
        bound = lib.ZSTD_compressBound(len(raw))
        cbuf = ctypes.create_string_buffer(bound)
        for lvl in C_LEVELS:
            rc = lib.ZSTD_compress(cbuf, bound, raw, len(raw), lvl)
            size = checked(lib, rc, f"C encode {name} lvl {lvl}")
            (directory / f"{name}.c_lvl{lvl}.zst").write_bytes(cbuf[:size])

    samples = [rows[i * 10] for i in range(200)]
    sample_sizes = (ctypes.c_size_t * len(samples))(*[len(s) for s in samples])
    dict_buf = ctypes.create_string_buffer(16384)
    rc = lib.ZDICT_trainFromBuffer(dict_buf, len(dict_buf), b"".join(samples), sample_sizes, len(samples))
    dict_sz = checked(lib, rc, "C dictionary training", lib.ZDICT_getErrorName)
    trained_dict = dict_buf[:dict_sz]
    (directory / "trained.dict").write_bytes(trained_dict)

    leaf = b"".join(rows[2500:2535])
    lbuf = ctypes.create_string_buffer(lib.ZSTD_compressBound(len(leaf)))
    with zstd_handle(lib, "CCtx") as cctx, zstd_handle(lib, "CDict", trained_dict, dict_sz, 3) as cdict:
        rc = lib.ZSTD_compress_usingCDict(cctx, lbuf, len(lbuf), leaf, len(leaf), cdict)
        size = checked(lib, rc, "C dictionary encode leaf4k lvl 3")
    (directory / "leaf4k.raw").write_bytes(leaf)
    (directory / "leaf4k.c_dict.zst").write_bytes(lbuf[:size])
    return corpora, leaf, trained_dict


def verify_frame(lib, path, raw, buf, decompress):
    frame = path.read_bytes()
    size = checked(lib, decompress(frame), f"LXL->C decode {path.name}")
    if buf[:size] != raw:
        raise RuntimeError(f"LXL->C mismatch on {path.name}: got {size} bytes, want {len(raw)} (content differs)")
    # Consume this output so a later executable must produce its own frame.
    path.unlink()


def verify_outputs(lib, directory, corpora, leaf, trained_dict):
    for name, raw in corpora.items():
        buf = ctypes.create_string_buffer(len(raw) + 64)
        for lvl in LXL_LEVELS:
            verify_frame(lib, directory / f"{name}.lxl_lvl{lvl}.zst", raw, buf,
                         lambda frame: lib.ZSTD_decompress(buf, len(buf), frame, len(frame)))

    buf = ctypes.create_string_buffer(len(leaf) + 64)
    with zstd_handle(lib, "DCtx") as dctx, zstd_handle(lib, "DDict", trained_dict, len(trained_dict)) as ddict:
        verify_frame(lib, directory / "leaf4k.lxl_dict.zst", leaf, buf,
                     lambda frame: lib.ZSTD_decompress_usingDDict(dctx, buf, len(buf), frame, len(frame), ddict))
    print(f"C libzstd verified all {len(corpora) * len(LXL_LEVELS)} pure-Lexell frames + dictionary frame byte-identically!", flush=True)


def run_command(command, operation, **kwargs):
    try:
        subprocess.run(command, check=True, **kwargs)
    except (OSError, subprocess.CalledProcessError) as exc:
        raise RuntimeError(f"{operation}: {exc}") from exc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, action="append", metavar="PATH",
                        help="use a prebuilt native -O diff_bench executable (repeat for A/B)")
    parser.add_argument("--repeat", type=int, default=1, metavar="N",
                        help="run each executable N times, interleaved (default: 1)")
    parser.add_argument("--verify-only", action="store_true", help="skip the timing loops")
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be at least 1")
    executables = [path.expanduser().resolve() for path in args.exe or []]
    for exe in executables:
        if not exe.is_file() or not os.access(exe, os.X_OK):
            parser.error(f"not an executable file: {exe}")

    lib = load_libzstd()
    with tempfile.TemporaryDirectory(prefix="lexell-zstd-diff-") as workspace:
        directory = Path(workspace)
        if not executables:
            exe = directory / "diff_bench"
            run_command([LXLC, BENCH_LXL, "--native", "-O", "-o", exe], "build diff_bench",
                        env=dict(os.environ, LXL_LIB=str(LIB_DIR)))
            executables = [exe]
        fixtures = make_fixtures(lib, directory)
        for trial in range(1, args.repeat + 1):
            for exe in executables:
                print(f"== {exe} (run {trial}/{args.repeat}) ==", flush=True)
                command = [exe, directory]
                if args.verify_only:
                    command.append("--verify-only")
                run_command(command, f"run {exe}")
                verify_outputs(lib, directory, *fixtures)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, AttributeError) as exc:
        print(f"run_diff: {exc}", file=sys.stderr)
        sys.exit(1)
