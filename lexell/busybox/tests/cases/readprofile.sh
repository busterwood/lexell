# readprofile cases. /proc/profile is hardcoded for -M/-r, so those only reach
# their "can't open /proc/profile" path here; the print modes take -p and -m
# with synthetic little-endian profiles and System.map files. The C reads the
# file as an array of unsigned ints: word 0 is the sampling step, the rest are
# per-address counts.
mkprof() {
  printf '%b' '\x10\x00\x00\x00\x05\x00\x00\x00\x03\x00\x00\x00\x00\x00\x00\x00\x07\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x2a\x00\x00\x00' > prof
}
mkmap() {
  cat > map <<'EOF'
0000000000000000 A VDSO32_PRELINK
0000000000001000 T _stext
0000000000001010 t func_a
0000000000001030 t func_b
0000000000001038 T _etext
EOF
}
## readprofile's default summary line
mkprof; mkmap
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile -a prints symbols with no samples too
mkprof; mkmap
bb readprofile -a -p prof -m map; echo "rc=$?"
## readprofile -v prints verbose symbol lines
mkprof; mkmap
bb readprofile -v -p prof -m map; echo "rc=$?"
## readprofile -b prints histogram bins
mkprof; mkmap
bb readprofile -b -p prof -m map; echo "rc=$?"
## readprofile -b -a prints zero bins too
mkprof; mkmap
bb readprofile -b -a -p prof -m map; echo "rc=$?"
## readprofile -b -v prints every function total
mkprof; mkmap
bb readprofile -b -v -p prof -m map; echo "rc=$?"
## readprofile -s prints counters inside functions
mkprof; mkmap
bb readprofile -s -p prof -m map; echo "rc=$?"
## readprofile -s -v
mkprof; mkmap
bb readprofile -s -v -p prof -m map; echo "rc=$?"
## readprofile -i prints only the sampling step
mkprof; mkmap
bb readprofile -i -p prof -m map; echo "rc=$?"
## readprofile -i -n reads the step without byte swapping
printf '%b' '\x00\x00\x00\x10\x11\x22\x33\x44' > prof
bb readprofile -i -n -p prof -m map; echo "rc=$?"
## readprofile assumes reversed byte order when high halves dominate
printf '%b' '\x00\x00\x00\x10\x11\x22\x33\x44\x55\x66\x77\x88\x00\x00\x00\x00\x99\xaa\xbb\xcc\x00\x00\x00\x00\x00\x00\x00\x00\xde\xad\xbe\xef' > prof
mkmap
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile -n keeps native byte order
printf '%b' '\x00\x00\x00\x10\x11\x22\x33\x44\x55\x66\x77\x88\x00\x00\x00\x00\x99\xaa\xbb\xcc\x00\x00\x00\x00\x00\x00\x00\x00\xde\xad\xbe\xef' > prof
mkmap
bb readprofile -n -p prof -m map; echo "rc=$?"
## readprofile with kernel-style high addresses
printf '%b' '\x10\x00\x00\x00\x01\x00\x00\x00\x02\x00\x00\x00\x03\x00\x00\x00\x04\x00\x00\x00\x05\x00\x00\x00' > prof
cat > map <<'EOF'
ffffffff81000000 T _stext
ffffffff81000020 t func_a
ffffffff81000040 t func_b
EOF
bb readprofile -p prof -m map; echo "rc=$?"
bb readprofile -v -s -p prof -m map; echo "rc=$?"
## readprofile skips leading absolute symbols before the first text symbol
mkprof
cat > map <<'EOF'
0000000000001000 A leading
0000000000001000 T _stext
0000000000001010 t func_a
0000000000001018 t func_b
EOF
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile stops at the first non-text symbol
mkprof
cat > map <<'EOF'
0000000000001000 T _stext
0000000000001010 t func_a
0000000000001030 D data
0000000000001040 t func_b
EOF
bb readprofile -a -p prof -m map; echo "rc=$?"
## readprofile with a profile address out of range
printf '%b' '\x10\x00\x00\x00\x05\x00\x00\x00\x03\x00\x00\x00' > prof
cat > map <<'EOF'
0000000000001000 T _stext
0000000000001010 t func_a
0000000000001030 t func_b
0000000000001040 t func_c
EOF
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile with only the sampling step (0/0 prints -nan)
printf '%b' '\x10\x00\x00\x00' > prof
printf '00001000 T _stext\n' > map
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile with a map that has no _stext
mkprof
printf '00001010 t func\n' > map
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile with _stext at address 0
mkprof
printf '00000000 T _stext\n00000010 t func\n' > map
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile with a wrong map line
mkprof
printf '00001000 T _stext\n00001010 t func\nnot a map line\n' > map
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile splits a map line longer than fgets' buffer
mkprof
{ printf '00001000 T _stext\n'; printf '00001010 t func'; printf '%0120d' 0; printf '\n'; } > map
bb readprofile -p prof -m map; echo "rc=$?"
## readprofile with a missing map file
mkprof
bb readprofile -p prof -m nosuch; echo "rc=$?"
## readprofile with a missing profile file
mkmap
bb readprofile -p nosuch -m map; echo "rc=$?"
## readprofile with a directory as the profile
mkdir d; mkmap
bb readprofile -p d -m map; echo "rc=$?"
## readprofile with no -p reads /proc/profile
mkmap
bb readprofile -m map; echo "rc=$?"
## readprofile -M tries to write the hardcoded /proc/profile
bb readprofile -M 5; echo "rc=$?"
## readprofile -r tries to reset the hardcoded /proc/profile
bb readprofile -r; echo "rc=$?"
## readprofile -M with a non-numeric argument
bb readprofile -M abc -p prof -m map; echo "rc=$?"
## readprofile with an unknown option
bb readprofile -x; echo "rc=$?"
## readprofile --help
bb readprofile --help
