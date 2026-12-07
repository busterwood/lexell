## unlzma a file removes the .lzma
printf 'hello\nworld\n' | xz --format=lzma > f.lzma; bb unlzma f.lzma; echo "rc=$?"; cat f; ls
## unlzma -c to stdout keeps the file
printf 'hello\n' | xz --format=lzma > f.lzma; bb unlzma -c f.lzma; echo "rc=$?"; ls
## unlzma -k keeps the source
printf 'hello\n' | xz --format=lzma > f.lzma; bb unlzma -k f.lzma; echo "rc=$?"; ls; cat f
## unlzma from stdin
printf 'stdin data\n' | xz --format=lzma | bb unlzma
## unlzma not lzma data
printf 'plain data here, not lzma at all\n' | bb unlzma; echo "rc=$?"
## unlzma bad properties byte
printf '\xff\x00\x00\x80\x00\xff\xff\xff\xff\xff\xff\xff\xff' | bb unlzma; echo "rc=$?"
## unlzma dict size zero
printf '\x5d\x00\x00\x00\x00\xff\xff\xff\xff\xff\xff\xff\xff' | bb unlzma; echo "rc=$?"
## unlzma dict size not round
printf '\x5d\x01\x00\x00\x01\xff\xff\xff\xff\xff\xff\xff\xff' | bb unlzma; echo "rc=$?"
## unlzma short header
printf '\x5d\x00\x00' | bb unlzma; echo "rc=$?"
## unlzma unknown suffix
printf 'x\n' | xz --format=lzma > f.bad; bb unlzma f.bad; echo "rc=$?"; ls
## unlzma missing file
bb unlzma nofile.lzma; echo "rc=$?"
## unlzma truncated
seq 1 50000 | xz --format=lzma > f.lzma; head -c 3000 f.lzma > g.lzma; bb unlzma -c g.lzma | wc -c; echo "rc=${PIPESTATUS[0]}"
## unlzma corrupt body
seq 1 5000 | xz --format=lzma > f.lzma; printf '\xff\xff\xff' | dd of=f.lzma bs=1 seek=200 conv=notrunc 2>/dev/null; bb unlzma -c f.lzma | md5sum; echo "rc=${PIPESTATUS[0]}"
## unlzma empty data
: | xz --format=lzma > f.lzma; bb unlzma -c f.lzma; echo "rc=$?"
## unlzma lc lp pb variations
for o in lc=0,lp=0,pb=0 lc=4,lp=0,pb=0 lc=0,lp=4,pb=0 lc=2,lp=2,pb=4 lc=3,lp=1,pb=2; do seq 1 20000 | xz --format=lzma --lzma1=$o | bb unlzma | md5sum; done
## unlzma presets
for l in 0 3 6 9; do seq 1 20000 | xz --format=lzma -$l | bb unlzma | md5sum; done
## unlzma small dictionary wraps around
seq 1 200000 | xz --format=lzma --lzma1=dict=4KiB | bb unlzma | md5sum
## unlzma incompressible data
python3 -c "import random,sys;random.seed(5);sys.stdout.buffer.write(random.randbytes(300000))" > r; xz --format=lzma -c r > r.lzma; bb unlzma -c r.lzma | cmp - r; echo "rc=$?"
## unlzma long runs
head -c 3000000 /dev/zero | xz --format=lzma | bb unlzma | md5sum
## unlzma -t
printf 'x\n' | xz --format=lzma > f.lzma; bb unlzma -t f.lzma; echo "rc=$?"; ls
## unlzma -t on corrupt
printf 'x\n' | xz --format=lzma > f.lzma; head -c 14 f.lzma > g.lzma; bb unlzma -t g.lzma; echo "rc=$?"
## unlzma -f -v -q accepted
printf 'x\n' | xz --format=lzma > f.lzma; bb unlzma -f -q -c f.lzma; echo "rc=$?"; bb unlzma -v -k f.lzma; echo "rc=$?"; ls
## unlzma --help
bb unlzma --help; echo "rc=$?"
## unlzma bad option
bb unlzma -Z; echo "rc=$?"
## lzcat file
printf 'lzcat data\n' | xz --format=lzma > f.lzma; bb lzcat f.lzma; echo "rc=$?"; ls
## lzcat stdin
printf 'lzcat stdin\n' | xz --format=lzma | bb lzcat
## lzcat multiple files
printf 'a\n' | xz --format=lzma > a.lzma; printf 'b\n' | xz --format=lzma > b.lzma; bb lzcat a.lzma b.lzma; echo "rc=$?"
## lzcat missing file
bb lzcat nofile; echo "rc=$?"
## lzma -d decompresses
printf 'lzma -d\n' | xz --format=lzma > f.lzma; bb lzma -d f.lzma; echo "rc=$?"; cat f; ls
## lzma -dc
printf 'lzma -dc\n' | xz --format=lzma > f.lzma; bb lzma -dc f.lzma; echo "rc=$?"; ls
## lzma -t
printf 'lzma -t\n' | xz --format=lzma > f.lzma; bb lzma -t f.lzma; echo "rc=$?"; ls
## lzma without -d or -t shows usage
printf 'x\n' > f; bb lzma f; echo "rc=$?"
## lzma no arguments shows usage
bb lzma; echo "rc=$?"
## lzma --help
bb lzma --help; echo "rc=$?"
