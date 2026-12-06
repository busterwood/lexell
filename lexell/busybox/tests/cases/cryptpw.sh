## cryptpw des salt from operand
bb cryptpw -m des QWErty 123456789012345678901234567890

## cryptpw des short salt
bb cryptpw -m des QWErty 55

## cryptpw sha256
bb cryptpw -m sha256 QWErty 1234567890123456

## cryptpw sha256 overlong salt is truncated
bb cryptpw -m sha256 QWErty 123456789012345678901234567890

## cryptpw sha512
bb cryptpw -m sha512 QWErty 123456789012345678901234567890

## cryptpw sha512crypt alias
bb cryptpw -m sha512crypt QWErty 123456789012345678901234567890

## cryptpw sha256 rounds
bb cryptpw -m sha256 QWErty 'rounds=99999$123456789012345678901234567890'

## cryptpw sha256 rounds implicit in salt
bb cryptpw QWErty '$5$rounds=99999$123456789012345678901234567890'

## cryptpw -a is -m
bb cryptpw -a sha256 QWErty 1234567890123456

## cryptpw last of -m and -a wins
bb cryptpw -a sha256 -m des QWErty 1234567890123456
bb cryptpw -m des -a sha256 QWErty 1234567890123456

## cryptpw yescrypt
bb cryptpw -m yescrypt qweRTY123@-+ 'j9T$123456789012345678901234'

## cryptpw yescrypt short salt
bb cryptpw -m yescrypt qweRTY123@-+ 'j9T$123'

## cryptpw yescrypt empty salt after prefix
bb cryptpw -m yescrypt qweRTY123@-+ 'j9T$'

## cryptpw -S short salt
bb cryptpw -S ab pass

## cryptpw -S full salt
bb cryptpw -S '$6$abc$' pass

## cryptpw -S empty is not a salt
bb cryptpw -S '' pass | wc -c

## cryptpw salt as operand 2 after -S is ignored
bb cryptpw -S ab pass cd

## cryptpw password from stdin
printf 'p@ss w0rd\n' | bb cryptpw -S ab

## cryptpw password from stdin with no final newline
printf 'p@ss' | bb cryptpw -S ab

## cryptpw password from stdin, empty line
printf '\n' | bb cryptpw -S ab

## cryptpw password from stdin, EOF
bb cryptpw -S ab < /dev/null
echo "rc=$?"

## cryptpw -s reads stdin
printf 'hello\n' | bb cryptpw -S ab -s

## cryptpw -P reads the given fd
printf 'fdpass\n' > f
bb cryptpw -S ab -P 3 3< f

## cryptpw -P 0 reads stdin
printf 'zeropass\n' | bb cryptpw -S ab -P 0

## cryptpw bad option
bb cryptpw -Z pass
echo "rc=$?"

## cryptpw too many operands
bb cryptpw -S ab a b c
echo "rc=$?"

## cryptpw --help
bb cryptpw --help
echo "rc=$?"

## mkpasswd --help
bb mkpasswd --help
echo "rc=$?"

## mkpasswd is cryptpw
bb mkpasswd -m sha256 QWErty 1234567890123456

## cryptpw long options
bb cryptpw --method des --salt 55 QWErty

## cryptpw bad salt dies
bb cryptpw -S '$1' pass
echo "rc=$?"

## cryptpw bad salted sha dies
bb cryptpw -S '$9$xx$' pass
echo "rc=$?"

## cryptpw random des salt has 13 chars
bb cryptpw QWErty | wc -c

## cryptpw random md5 salt shape
bb cryptpw -m md5 QWErty | wc -c

## cryptpw random sha512 salt shape
bb cryptpw -m sha512 QWErty | wc -c

## cryptpw unknown method falls back to md5 prefix
bb cryptpw -m nosuch QWErty | wc -c

## cryptpw random salt changes between runs
for i in 1 2 3 4 5; do bb cryptpw QWErty; done | sort -u | wc -l
