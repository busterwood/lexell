## printenv one variable
A=hello bb printenv A
## printenv several variables
A=1 B=2 bb printenv A B A
## printenv missing variable
bb printenv NOPE_XYZ; echo "rc=$?"
## printenv some missing
A=1 bb printenv NOPE_XYZ A; echo "rc=$?"
## printenv empty value
A= bb printenv A | od -c
## printenv whole environment
bb env -i A=1 B=2 "$BB_LINKS/printenv"
## printenv with an empty environment
bb env -i "$BB_LINKS/printenv"; echo "rc=$?"
## printenv name with equals sign
A=1 bb printenv A=1; echo "rc=$?"
## printenv empty name
bb printenv ''; echo "rc=$?"
## printenv value with newline
A='x
y' bb printenv A | od -c
## printenv does not treat options specially
bb printenv -x; echo "rc=$?"
## printenv -- is a name
bb printenv --; echo "rc=$?"
## printenv --help
bb printenv --help; echo "rc=$?"
## printenv to /dev/full
A=1 bb printenv A > /dev/full; echo "rc=$?"
## printenv long value
A="$(printf 'y%.0s' $(seq 1 6000))" bb printenv A | wc -c
## printenv after env modified
bb env -i A=1 -u A B=2 "$BB_LINKS/printenv"
## printenv PATH is set by the harness
bb printenv PATH >/dev/null; echo "rc=$?"
