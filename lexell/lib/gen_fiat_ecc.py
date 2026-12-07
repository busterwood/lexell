#!/usr/bin/env python3
"""Generate lexell/lib/crypto_fiat.lxl from Go's fiat-crypto 64-bit sources."""
import re
from pathlib import Path

GO_SRC = Path("/usr/lib/go/src")
OUT = Path(__file__).resolve().parent / "crypto_fiat.lxl"

CURVES = [
    ("p256", "P256Limbs", 4, 32, GO_SRC / "crypto/internal/fips140/nistec/fiat/p256_fiat64.go"),
    ("p384", "P384Limbs", 6, 48, GO_SRC / "crypto/internal/fips140/nistec/fiat/p384_fiat64.go"),
    ("p521", "P521Limbs", 9, 66, GO_SRC / "crypto/internal/fips140/nistec/fiat/p521_fiat64.go"),
    ("fiatScalar", "EdScalarLimbs", 4, 32, GO_SRC / "crypto/internal/fips140/edwards25519/scalar_fiat.go"),
]

BIG_CONSTS = {}

def const_name(hex_lit: str) -> str:
    val = int(hex_lit, 16)
    if val <= 0x7fffffffffffffff:
        return f"u64({hex_lit})"
    key = f"U64_{val:016x}"
    BIG_CONSTS[key] = f"0x{val:016x}"
    return key

def trans_expr(expr: str, prefix: str, byte_vars: set[str], int1_vars: set[str], arg_types: dict[str, str]) -> str:
    expr = expr.strip()
    # Strip outer redundant parens? keep them for safety
    # Replace casts (handle uint8(x) & 0xff and uint8(x) truncation safely)
    expr = re.sub(r"\(uint8\((\w+)\)\s*&\s*(0x[0-9a-fA-F]+)\)", r"byte(\1 & u64(\2))", expr)
    expr = re.sub(r"\buint8\((.+)\)", r"byte((\1) & u64(0xff))", expr)
    expr = re.sub(rf"\b{prefix}(?:Uint1|Int1)\(", "u64(", expr)
    expr = re.sub(r"\buint64\(", "u64(", expr)
    # Replace argN[i]
    def repl_arg_idx(m):
        name, idx = m.group(1), int(m.group(2))
        ty = arg_types.get(name, "")
        if ty == "limbs":
            return f"{name}.l{idx}"
        return f"{name}[{idx}]"
    expr = re.sub(r"\b(arg\d+)\[(\d+)\]", repl_arg_idx, expr)
    # Bare uint8 variables used in u64 arithmetic or shifts: wait - in Go, uint8(x) or byte variable
    # Replace hex literals
    expr = re.sub(r"0x[0-9a-fA-F]+", lambda m: const_name(m.group(0)), expr)
    # Unary bitwise NOT ^x -> ~x (when ^ is preceded by ( or start or whitespace/operator)
    expr = re.sub(r"(^|[\s(\[&|^+\-*/=<>])\^([a-zA-Z0-9_(])", r"\1~\2", expr)
    # Wrapping operators +, -, *
    expr = re.sub(r"(?<![+\-*<>&|^!])([+\-*])(?!=)", lambda m: m.group(1) + "%", expr)
    # Check if expr is bare byte variable when assigned or used; wait: in Go uint8(0x1) & 1 -> byte
    # In Lexell, byte << int or byte + byte or byte & byte works if both are byte,
    # EXCEPT in FromBytes: arg1[31] (byte) -> (u64(arg1[31]) << 56), and x32 := arg1[0] (byte), then x31 + u64(x32) (u64 +% u64).
    # In ToBytes: uint8(x5 & 0xff) -> byte(x5 & u64(0xff))
    return expr

def convert_file(prefix: str, struct_name: str, nlimbs: int, nbytes: int, path: Path) -> str:
    txt = path.read_text()
    out_lines = [f"// ---- {struct_name} ({path.name}) ----", ""]
    # Emit struct
    fields = "; ".join(f"pub l{i}: u64" for i in range(nlimbs))
    out_lines.append(f"pub type {struct_name} = value record {{ {fields} }}")
    out_lines.append("")

    funcs = re.finditer(r"^func (\w+)\(([^)]*)\)\s*\{(.*?)^\}", txt, re.M | re.S)
    for fm in funcs:
        fname, params_raw, body = fm.group(1), fm.group(2), fm.group(3)
        if fname.endswith("CmovznzU64"):
            continue
        params = [p.strip() for p in params_raw.split(",") if p.strip()]
        # First param is always out1
        out_param = params[0]
        in_params = params[1:]
        arg_types = {}
        lxl_params = []
        for p in in_params:
            pname, ptype = p.split(None, 1)
            if "Uint1" in ptype:
                arg_types[pname] = "u64"
                lxl_params.append(f"{pname}: u64")
            elif ptype == "uint64":
                arg_types[pname] = "u64"
                lxl_params.append(f"{pname}: u64")
            elif f"[{nbytes}]uint8" in ptype:
                arg_types[pname] = "bytes"
                lxl_params.append(f"{pname}: &[byte]")
            else:
                arg_types[pname] = "limbs"
                lxl_params.append(f"{pname}: {struct_name}")

        if "ToBytes" in fname:
            ret_type = "[]byte"
        elif "Nonzero" in fname:
            ret_type = "u64"
        else:
            ret_type = struct_name

        out_lines.append(f"pub fn {fname}({', '.join(lxl_params)}): {ret_type} {{")
        if "FromBytes" in fname:
            out_lines.append(f'    if len(arg1) < {nbytes} {{ panic("fiat: input shorter than {nbytes} bytes") }}')
        byte_vars: set[str] = set()
        int1_vars: set[str] = set()
        out_slots: dict[int, str] = {}
        tmp_id = 0

        for raw in body.splitlines():
            s = raw.strip()
            if not s or s.startswith("//"):
                continue
            if s.startswith("var "):
                # Track uint8 vars if any
                m_var = re.match(r"var\s+(\w+)\s+(\w+)", s)
                if m_var and m_var.group(2) == "uint8":
                    byte_vars.add(m_var.group(1))
                continue

            # bits.Mul64
            m = re.match(r"^(\w+),\s*(\w+)\s*=\s*bits\.Mul64\((.+)\)$", s)
            if m:
                hi, lo, args_s = m.group(1), m.group(2), m.group(3)
                # split top-level comma
                a, b = split_args(args_s)
                ta = trans_expr(a, prefix, byte_vars, int1_vars, arg_types)
                tb = trans_expr(b, prefix, byte_vars, int1_vars, arg_types)
                tvar = f"_t{tmp_id}"; tmp_id += 1
                out_lines.append(f"    let {tvar} = u128({ta}) *% u128({tb})")
                if lo != "_":
                    out_lines.append(f"    let {lo} = u64({tvar} & U128_LO64)")
                if hi != "_":
                    out_lines.append(f"    let {hi} = u64({tvar} >> 64)")
                continue

            # bits.Add64
            m = re.match(r"^(\w+),\s*(\w+)\s*=\s*bits\.Add64\((.+)\)$", s)
            if m:
                sumv, carryv, args_s = m.group(1), m.group(2), m.group(3)
                a, b, c = split_args(args_s)
                ta = trans_expr(a, prefix, byte_vars, int1_vars, arg_types)
                tb = trans_expr(b, prefix, byte_vars, int1_vars, arg_types)
                tc = trans_expr(c, prefix, byte_vars, int1_vars, arg_types)
                tvar = f"_t{tmp_id}"; tmp_id += 1
                out_lines.append(f"    let {tvar} = u128({ta}) +% u128({tb}) +% u128({tc})")
                if sumv != "_":
                    out_lines.append(f"    let {sumv} = u64({tvar} & U128_LO64)")
                if carryv != "_":
                    out_lines.append(f"    let {carryv} = u64({tvar} >> 64)")
                continue

            # bits.Sub64
            m = re.match(r"^(\w+),\s*(\w+)\s*=\s*bits\.Sub64\((.+)\)$", s)
            if m:
                diffv, borrowv, args_s = m.group(1), m.group(2), m.group(3)
                a, b, c = split_args(args_s)
                ta = trans_expr(a, prefix, byte_vars, int1_vars, arg_types)
                tb = trans_expr(b, prefix, byte_vars, int1_vars, arg_types)
                tc = trans_expr(c, prefix, byte_vars, int1_vars, arg_types)
                tvar = f"_t{tmp_id}"; tmp_id += 1
                out_lines.append(f"    let {tvar} = u128({ta}) -% u128({tb}) -% u128({tc})")
                if diffv != "_":
                    out_lines.append(f"    let {diffv} = u64({tvar} & U128_LO64)")
                if borrowv != "_":
                    out_lines.append(f"    let {borrowv} = u64(({tvar} >> 64) & u128(1))")
                continue

            # CmovznzU64
            m = re.match(rf"^{prefix}CmovznzU64\(&(\w+),\s*(.+)\)$", s)
            if m:
                dst, args_s = m.group(1), m.group(2)
                c, a, b = split_args(args_s)
                tc = trans_expr(c, prefix, byte_vars, int1_vars, arg_types)
                ta = trans_expr(a, prefix, byte_vars, int1_vars, arg_types)
                tb = trans_expr(b, prefix, byte_vars, int1_vars, arg_types)
                out_lines.append(f"    let {dst} = cmovznzU64({tc}, {ta}, {tb})")
                continue

            # *out1 = xN (Nonzero)
            m = re.match(r"^\*out1\s*=\s*(.+)$", s)
            if m:
                rhs = trans_expr(m.group(1), prefix, byte_vars, int1_vars, arg_types)
                out_lines.append(f"    return {rhs}")
                continue

            # out1[i] = ...
            m = re.match(r"^out1\[(\d+)\]\s*=\s*(.+)$", s)
            if m:
                idx = int(m.group(1))
                rhs = trans_expr(m.group(2), prefix, byte_vars, int1_vars, arg_types)
                out_slots[idx] = rhs
                continue

            # xN := expr
            m = re.match(r"^(\w+)\s*:=\s*(.+)$", s)
            if m:
                lhs, rhs = m.group(1), m.group(2)
                trhs = trans_expr(rhs, prefix, byte_vars, int1_vars, arg_types)
                # Detect if rhs is a byte expression (arg1[i] where arg1 is bytes, or byte(...) )
                if re.match(r"^arg\d+\[\d+\]$", rhs.strip()) and arg_types.get(rhs.strip().split("[")[0]) == "bytes":
                    byte_vars.add(lhs)
                elif rhs.strip().startswith("uint8("):
                    byte_vars.add(lhs)
                out_lines.append(f"    let {lhs} = {trhs}")
                continue

            raise ValueError(f"Unhandled statement in {fname}: {s}")

        if "ToBytes" in fname:
            out_lines.append(f"    var out = array({nbytes}, byte(0))")
            for idx in range(nbytes):
                v = out_slots[idx]
                if v in byte_vars:
                    out_lines.append(f"    out[{idx}] = {v}")
                else:
                    out_lines.append(f"    out[{idx}] = byte({v})")
            out_lines.append("    return out")
        elif "Nonzero" not in fname:
            fields_init = ", ".join(f"l{i}: {out_slots[i]}" for i in range(nlimbs))
            out_lines.append(f"    return {struct_name}{{{fields_init}}}")
        out_lines.append("}")
        out_lines.append("")

    return "\n".join(out_lines)

def split_args(s: str) -> list[str]:
    args = []
    depth = 0
    cur = []
    for ch in s:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == "," and depth == 0:
            args.append("".join(cur).strip())
            cur = []
            continue
        cur.append(ch)
    if cur:
        args.append("".join(cur).strip())
    return args

def main():
    sections = []
    for prefix, struct_name, nlimbs, nbytes, path in CURVES:
        sections.append(convert_file(prefix, struct_name, nlimbs, nbytes, path))

    header = [
        "// GENERATED FILE — DO NOT EDIT BY HAND.",
        "// Generated by lexell/lib/gen_fiat_ecc.py from Go stdlib's fiat-crypto",
        "// 64-bit Montgomery field arithmetic (P-256, P-384, P-521, Ed25519 scalar).",
        "",
        "const U128_LO64: u128 = 0xffffffffffffffff",
        "const U64_ALL1: u64 = 0xffffffffffffffff",
    ]
    for k in sorted(BIG_CONSTS):
        if k != "U64_ffffffffffffffff":
            header.append(f"const {k}: u64 = {BIG_CONSTS[k]}")
        else:
            header.append(f"const {k}: u64 = U64_ALL1")
    header += [
        "",
        "fn cmovznzU64(cond: u64, ifZero: u64, ifNonZero: u64): u64 {",
        "    let bit = (cond | (u64(0) -% cond)) >> 63",
        "    let mask = u64(0) -% bit",
        "    return (mask & ifNonZero) | ((~mask) & ifZero)",
        "}",
        "",
    ]
    OUT.write_text("\n".join(header + sections))
    print(f"Wrote {OUT} ({len(OUT.read_text().splitlines())} lines)")

if __name__ == "__main__":
    main()
