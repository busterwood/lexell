## dd defaults stdin stdout
printf 'hello\nworld\n' | bb dd  2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd if of
seq 1 3000 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd of only
printf 'hello\n' | bb dd of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd if only
seq 1 3000 > in; bb dd if=in 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd if only counts
seq 1 3000 > in; bb dd if=in >/dev/null 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd bs
seq 1 3000 > in; bb dd if=in of=out bs=1k 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd bs count
seq 1 3000 > in; bb dd if=in of=out bs=100 count=5 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd count 0
seq 1 3000 > in; bb dd if=in of=out count=0 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd count larger than input
seq 1 3000 > in; bb dd if=in of=out bs=1k count=1000 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd skip
seq 1 3000 > in; bb dd if=in of=out bs=10 skip=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; head -c 30 out
## dd skip blocks
seq 1 3000 > in; bb dd if=in of=out bs=100 skip=2 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out | head -c 100 | md5sum
## dd skip beyond end
seq 1 3000 > in; bb dd if=in of=out bs=100 skip=999999 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd skip from pipe
printf '0123456789abcdef' | bb dd of=out bs=4 skip=2 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd skip from pipe beyond end
printf '0123456789abcdef' | bb dd of=out bs=4 skip=100 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd skip_bytes
seq 1 3000 > in; bb dd if=in of=out bs=100 iflag=skip_bytes skip=5 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; head -c 20 out
## dd skip_bytes from pipe
printf '0123456789abcdef' | bb dd of=out iflag=skip_bytes skip=5 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd seek
seq 1 3000 > in; bb dd if=in of=out bs=10 seek=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out; od -An -c out | head -2
## dd seek keeps content
printf 'AAAAAAAAAAAAAAAAAAAAAAAA' > out; printf 'xyz' > in; bb dd if=in of=out bs=4 seek=2 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd seek notrunc
printf 'AAAAAAAAAAAAAAAAAAAAAAAA' > out; printf 'xyz' > in; bb dd if=in of=out bs=4 seek=2 conv=notrunc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd seek_bytes
printf 'AAAAAAAAAAAAAAAAAAAAAAAA' > out; printf 'xyz' > in; bb dd if=in of=out bs=4 seek=2 oflag=seek_bytes 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd seek truncates to position
printf 'AAAAAAAAAAAAAAAAAAAAAAAA' > out; printf 'xyz' > in; bb dd if=in of=out bs=1 seek=4 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo; wc -c < out
## dd seek on device
printf 'xyz' > in; bb dd if=in of=/dev/null seek=5 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd seek on pipe fails
printf 'xyz' > in; bb dd if=in seek=5 | cat 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd truncates output
echo old-contents-longer > out; printf 'new' > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo; wc -c < out
## dd notrunc
echo old-contents-longer > out; printf 'new' > in; bb dd if=in of=out conv=notrunc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd append
echo old > out; printf 'new\n' > in; bb dd if=in of=out oflag=append conv=notrunc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd append alone
echo old > out; printf 'new\n' > in; bb dd if=in of=out oflag=append 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd conv sync
printf 'abc' > in; bb dd if=in of=out bs=8 conv=sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; od -An -c out
## dd conv sync multiple blocks
seq 1 3000 > in; bb dd if=in of=out bs=1000 conv=sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd conv swab
printf 'abcdefgh' > in; bb dd if=in of=out conv=swab 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd conv swab odd
printf 'qwe' > in; bb dd if=in of=out conv=swab 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd conv swab odd with small bs fails
printf 'abcdefg' > in; bb dd if=in of=out bs=3 conv=swab 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd conv swab even blocks
printf 'abcdefgh' > in; bb dd if=in of=out bs=4 conv=swab 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd conv fsync
seq 1 3000 > in; bb dd if=in of=out conv=fsync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd conv noerror on good input
seq 1 3000 > in; bb dd if=in of=out conv=noerror 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd conv noerror,sync
seq 1 3000 > in; bb dd if=in of=out bs=1000 conv=noerror,sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd conv several
printf 'abcd' > in; bb dd if=in of=out conv=swab,notrunc,sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd conv bad
seq 1 3000 > in; bb dd if=in of=out conv=bogus 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd conv bad second
seq 1 3000 > in; bb dd if=in of=out conv=sync,bogus 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd conv empty
seq 1 3000 > in; bb dd if=in of=out conv= 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd conv trailing comma
seq 1 3000 > in; bb dd if=in of=out conv=sync, 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd conv ucase unsupported
seq 1 3000 > in; bb dd if=in of=out conv=ucase 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd iflag fullblock
(printf 'abc'; sleep 0.2; printf 'defghijk') | bb dd of=out bs=8 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; od -An -c out | head -3
## dd no fullblock short reads
(printf 'abc'; sleep 0.2; printf 'defghijk') | bb dd of=out bs=8 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd iflag fullblock short reads
(printf 'abc'; sleep 0.2; printf 'defghijk') | bb dd of=out bs=8 iflag=fullblock 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd iflag bad
seq 1 3000 > in; bb dd if=in of=out iflag=bogus 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd oflag bad
seq 1 3000 > in; bb dd if=in of=out oflag=bogus 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd iflag direct
seq 1 3000 > in; bb dd if=in of=out iflag=direct bs=4096 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd oflag direct
seq 1 3000 > in; bb dd if=in of=out oflag=direct bs=4096 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd count_bytes
seq 1 3000 > in; bb dd if=in of=out iflag=count_bytes count=10 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd count_bytes less than bs
seq 1 3000 > in; bb dd if=in of=out bs=100 iflag=count_bytes count=250 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd count_bytes from pipe
printf 'abcdefghijklmnop' | bb dd of=out iflag=count_bytes count=7 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd count_bytes 0
seq 1 3000 > in; bb dd if=in of=out iflag=count_bytes count=0 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd count_bytes and skip_bytes
seq 1 3000 > in; bb dd if=in of=out iflag=count_bytes,skip_bytes count=10 skip=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd ibs obs
seq 1 3000 > in; bb dd if=in of=out ibs=7 obs=13 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd ibs larger than obs
seq 1 3000 > in; bb dd if=in of=out ibs=100 obs=13 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd ibs smaller than obs
seq 1 3000 > in; bb dd if=in of=out ibs=13 obs=100 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd obs only
seq 1 3000 > in; bb dd if=in of=out obs=1000 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd ibs only
seq 1 3000 > in; bb dd if=in of=out ibs=1000 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd bs overrides ibs obs
seq 1 3000 > in; bb dd if=in of=out ibs=7 obs=13 bs=100 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd ibs overrides bs
seq 1 3000 > in; bb dd if=in of=out bs=100 ibs=7 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd obs seek
seq 1 3000 > in; bb dd if=in of=out ibs=100 obs=7 seek=2 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd obs and count
seq 1 3000 > in; bb dd if=in of=out ibs=100 obs=7 count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd ibs obs conv sync
printf 'abc' > in; bb dd if=in of=out ibs=8 obs=5 conv=sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; od -An -c out
## dd suffix k
seq 1 3000 > in; bb dd if=in of=out bs=1k count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix K
seq 1 3000 > in; bb dd if=in of=out bs=1K count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix kB
seq 1 3000 > in; bb dd if=in of=out bs=1kB count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix KB
seq 1 3000 > in; bb dd if=in of=out bs=1KB count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix b
seq 1 3000 > in; bb dd if=in of=out bs=2b count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix w
seq 1 3000 > in; bb dd if=in of=out bs=3w count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix c
seq 1 3000 > in; bb dd if=in of=out bs=5c count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix M
head -c 3000000 /dev/zero > in; bb dd if=in of=out bs=1M count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix MB
head -c 3000000 /dev/zero > in; bb dd if=in of=out bs=1MB count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix G count
seq 1 3000 > in; bb dd if=in of=out count=1G 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix on count
seq 1 3000 > in; bb dd if=in of=out bs=1 count=2k 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix on skip
seq 1 3000 > in; bb dd if=in of=out bs=1 skip=1k count=10 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out | od -An -c | head -2
## dd suffix on seek
seq 1 3000 > in; bb dd if=in of=out bs=1 seek=1k count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd suffix bad
seq 1 3000 > in; bb dd if=in of=out bs=1x 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd suffix m lowercase unsupported
seq 1 3000 > in; bb dd if=in of=out bs=1m 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs zero
seq 1 3000 > in; bb dd if=in of=out bs=0 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs negative
seq 1 3000 > in; bb dd if=in of=out bs=-1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs non-numeric
seq 1 3000 > in; bb dd if=in of=out bs=abc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs empty
seq 1 3000 > in; bb dd if=in of=out bs= 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs huge
seq 1 3000 > in; bb dd if=in of=out bs=99999999999999999999 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs too large for memory
seq 1 3000 > in; bb dd if=in of=out bs=1000000000000000 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd count negative
seq 1 3000 > in; bb dd if=in of=out count=-1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd count non-numeric
seq 1 3000 > in; bb dd if=in of=out count=x 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd count empty
seq 1 3000 > in; bb dd if=in of=out count= 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd count huge
seq 1 3000 > in; bb dd if=in of=out count=9223372036854775808 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd skip negative
seq 1 3000 > in; bb dd if=in of=out skip=-1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd seek negative
seq 1 3000 > in; bb dd if=in of=out seek=-1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd skip non-numeric
seq 1 3000 > in; bb dd if=in of=out skip=x 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd seek non-numeric
seq 1 3000 > in; bb dd if=in of=out seek=x 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd status none
seq 1 3000 > in; bb dd if=in of=out status=none 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd status noxfer
seq 1 3000 > in; bb dd if=in of=out status=noxfer 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd status bad
seq 1 3000 > in; bb dd if=in of=out status=bogus 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd status progress unsupported
seq 1 3000 > in; bb dd if=in of=out status=progress 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd status none with error
seq 1 3000 > in; bb dd if=in of=/dev/full status=none 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd status noxfer with error
seq 1 3000 > in; bb dd if=in of=/dev/full status=noxfer 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd status twice
seq 1 3000 > in; bb dd if=in of=out status=none status=noxfer 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd unknown keyword
seq 1 3000 > in; bb dd if=in of=out foo=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd no equals
seq 1 3000 > in; bb dd if=in of=out foo 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd option style
seq 1 3000 > in; bb dd -i in 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd double dash
seq 1 3000 > in; bb dd -- if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd double dash middle
seq 1 3000 > in; bb dd if=in -- of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd double dash twice
seq 1 3000 > in; bb dd -- -- if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd single dash is unknown
seq 1 3000 > in; bb dd - if=in 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd keyword abbreviation
seq 1 3000 > in; bb dd i=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd keyword case
seq 1 3000 > in; bb dd IF=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd value with equals
printf x > 'a=b'; bb dd if=a=b of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd missing input
bb dd if=nofile of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd input is directory
mkdir d; bb dd if=d of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd input is directory noerror
mkdir d; bb dd if=d of=out conv=noerror count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd output is directory
mkdir d; seq 1 5 > in; bb dd if=in of=d 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd output in missing directory
seq 1 3000 > in; bb dd if=in of=nodir/out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd output read-only
echo old > out; chmod 444 out; seq 1 5 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; chmod 644 out
## dd input unreadable
seq 1 5 > in; chmod 000 in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls; chmod 644 in
## dd output /dev/null
seq 1 3000 > in; bb dd if=in of=/dev/null 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd output /dev/full
seq 1 3000 > in; bb dd if=in of=/dev/full 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd output /dev/full big
bb dd of=/dev/full bs=1M count=2 if=/dev/zero 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd stdout /dev/full
seq 1 3000 > in; bb dd if=in > /dev/full 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd stdout closed
seq 1 3000 > in; bb dd if=in >&- 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd stdin closed
bb dd of=out <&- 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd stdin /dev/null
bb dd of=out < /dev/null 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd if /dev/zero
bb dd if=/dev/zero of=out bs=100 count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd if /dev/urandom count
bb dd if=/dev/urandom of=out bs=10 count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out; rm -f out
## dd if /dev/null
bb dd if=/dev/null of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd records counting partial
head -c 1000 /dev/zero > in; bb dd if=in of=out bs=300 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd records counting exact
head -c 900 /dev/zero > in; bb dd if=in of=out bs=300 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd records out partial with obs
head -c 1000 /dev/zero > in; bb dd if=in of=out ibs=300 obs=400 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd records with count
head -c 1000 /dev/zero > in; bb dd if=in of=out bs=100 count=3 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd records empty input
: > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd bytes copied line
head -c 123456 /dev/zero > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd large copy
seq 1 200000 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd large copy bs 1M
seq 1 200000 > in; bb dd if=in of=out bs=1M 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd large copy bs 1
seq 1 2000 > in; bb dd if=in of=out bs=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd output mode
umask 022; seq 1 5 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls -l out | cut -c1-10
## dd output mode umask 077
umask 077; seq 1 5 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls -l out | cut -c1-10
## dd existing output mode kept
echo old > out; chmod 640 out; seq 1 5 > in; bb dd if=in of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls -l out | cut -c1-10
## dd copy binary
seq 1 100000 | head -c 70000 | tr '1' '\000' > in; bb dd if=in of=out bs=333 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cmp in out && echo same
## dd stdin to file blocks
printf '0123456789' | bb dd of=out bs=4 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd stdin partial blocks counted
printf '0123456789' | bb dd of=out bs=4 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd from slow pipe
(printf '0123'; sleep 0.2; printf '45') | bb dd of=out bs=4 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd fifo input
mkfifo p; (printf 'fifo-data' > p &); bb dd if=p of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd symlink input
echo x > t; ln -s t l; bb dd if=l of=out 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd symlink output
echo old > t; ln -s t l; echo new > in; bb dd if=in of=l 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat t; ls -l l | cut -c1
## dd same file in and out
seq 1 5 > f; bb dd if=f of=f 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < f
## dd same file in and out notrunc
seq 1 5 > f; bb dd if=f of=f conv=notrunc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < f
## dd seek beyond on regular
printf 'abc' > in; bb dd if=in of=out seek=100 bs=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd seek and notrunc beyond
printf 'abc' > in; bb dd if=in of=out seek=100 bs=1 conv=notrunc 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd skip and seek together
seq 1 3000 > in; bb dd if=in of=out bs=10 skip=2 seek=2 count=2 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd count 1 on stdin
printf 'abcdef' | bb dd of=out bs=3 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd bs with count_bytes bigger
printf 'abcdefgh' | bb dd of=out bs=100 count=5 iflag=count_bytes 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd count with bs 1
printf 'abcdefgh' | bb dd of=out bs=1 count=5 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd usage no banner argument
bb dd --help 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd keyword only
bb dd if 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd empty argument
bb dd '' 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err
## dd obs bigger than data
printf 'abc' > in; bb dd if=in of=out obs=100 ibs=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd swab with ibs obs
printf 'abcdefgh' > in; bb dd if=in of=out ibs=4 obs=3 conv=swab 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out; echo
## dd sync with swab
printf 'abc' > in; bb dd if=in of=out bs=4 conv=swab,sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; od -An -c out
## dd sync with count
seq 1 3000 > in; bb dd if=in of=out bs=7 count=2 conv=sync 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd skip then count
seq 1 3000 > in; bb dd if=in of=out bs=1 skip=10 count=5 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; cat out
## dd uppercase size suffix kD
seq 1 3000 > in; bb dd if=in of=out bs=1kD count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd size with leading plus
seq 1 3000 > in; bb dd if=in of=out bs=+5 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd size hex
seq 1 3000 > in; bb dd if=in of=out bs=0x10 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd size octal like
seq 1 3000 > in; bb dd if=in of=out bs=010 count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; wc -c < out
## dd size with space
seq 1 3000 > in; bb dd if=in of=out 'bs= 5' count=1 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs product overflow in skip
seq 1 3000 > in; bb dd if=in of=out bs=1G skip=9999999999999 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd bs product overflow in seek
seq 1 3000 > in; bb dd if=in of=out bs=1G seek=9999999999999 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd seek too large for file system
seq 1 3000 > in; bb dd if=in of=out bs=1 seek=9223372036854775807 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd skip too large
seq 1 3000 > in; bb dd if=in of=out bs=1 skip=9223372036854775807 2>err; echo "rc=$?"; sed -E 's/[0-9.]+ seconds, [0-9.]+ ?[A-Za-z]*B\/s$/T seconds, S B\/s/' err; rm -f err; ls
## dd prints the statistics on USR1 while it waits for input
{ printf abc; sleep 1; printf de; } | "$BB_LINKS/dd" bs=2 2>err > out & p=$!
sleep 0.5; kill -USR1 $p
wait $p; echo "rc=$?"
sed -E 's/copied, .*/copied, T/' err; cat out; echo; rm err
## dd prints the statistics on USR1 with status=none and status=noxfer
{ printf abc; sleep 1; } | "$BB_LINKS/dd" bs=1 status=none 2>err > out & p=$!
sleep 0.5; kill -USR1 $p
wait $p; echo "rc=$?"
sed -E 's/copied, .*/copied, T/' err; cat out; echo
{ printf abc; sleep 1; } | "$BB_LINKS/dd" bs=1 status=noxfer 2>err > out & p=$!
sleep 0.5; kill -USR1 $p
wait $p; echo "rc=$?"
sed -E 's/copied, .*/copied, T/' err; rm err
## dd prints the statistics on USR1 while a write waits
"$BB_LINKS/dd" if=/dev/zero bs=65536 count=4 2>err | { sleep 1.5; wc -c; } &
sleep 0.7; kill -USR1 $(pgrep -n -f "$BB_LINKS/dd")
wait
sed -E 's/copied, .*/copied, T/' err; rm err
## dd dies of TERM and HUP
{ printf abc; sleep 2; } | "$BB_LINKS/dd" 2>err > out & p=$!
sleep 0.3; kill -TERM $p; { wait $p; } 2>/dev/null; echo "rc=$?"; cat err out
{ printf abc; sleep 2; } | "$BB_LINKS/dd" 2>err > out & p=$!
sleep 0.3; kill -HUP $p; { wait $p; } 2>/dev/null; echo "rc=$?"; cat err out
