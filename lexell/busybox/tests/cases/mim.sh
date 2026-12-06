# a fake sh that shows the script mim generated (deterministic; the real sh
# would run it)
fake_sh() {
    mkdir -p bin
    cat > bin/sh <<'EOS'
#!/bin/sh
echo "ARGS:$*"
cat
EOS
    chmod +x bin/sh
    PATH="$PWD/bin:$PATH"
}

## mim without a Mimfile
bb mim; echo "rc=$?"
## mim -f with a missing file
bb mim -f nope; echo "rc=$?"
## mim -f an unreadable file
echo 'all:' > M
chmod 000 M
bb mim -f M; echo "rc=$?"
chmod 644 M
## mim -f a directory is an empty spec
mkdir d
bb mim -f d all; echo "rc=$?"
## mim -f only one argument: not an option
printf 'all:\n\techo hi\n' > Mimfile
bb mim -f; echo "rc=$?"
## mim runs the first target when there are no arguments
printf 'all:\n\techo all\nbuild:\n\techo build\n' > Mimfile
bb mim; echo "rc=$?"
## mim runs the named target
printf 'all:\n\techo all\nbuild:\n\techo build\n' > Mimfile
bb mim build; echo "rc=$?"
## mim with an unknown target
printf 'all:\n\techo all\n' > Mimfile
bb mim nope; echo "rc=$?"
## mim uses only the first argument as the target
printf 'all:\n\techo all "$#"\nbuild:\n\techo build\n' > Mimfile
bb mim all build; echo "rc=$?"
## mim passes extra arguments to the recipe
printf 'all:\n\techo all "$@"\n' > Mimfile
bb mim all one two; echo "rc=$?"

## generated script: a full spec dumped by a fake sh
fake_sh
printf 'all:\n\techo all\n\ttab\there\n   \n# comment\nbuild:\n\techo build\n' > Mimfile
bb mim all extra; echo "rc=$?"
## generated script: lines before the first target come first
fake_sh
printf 'a  \n\tb\t\n  c  d  \n\\x\nfoo\\\nbar\nend:\r\n\r\n  \t \nx:\n' > M
bb mim -f M; echo "rc=$?"
## generated script: a second target closes the first branch
fake_sh
printf 'a:\n\techo a\nb:\n\techo b\n' > Mimfile
bb mim a; echo "rc=$?"
## generated script: a target with a space before the colon
fake_sh
printf 'a b :\n\techo ab\n' > Mimfile
bb mim -f Mimfile; echo "rc=$?"
## generated script: the last line without a newline is dropped
fake_sh
printf 'a:\n\techo a\nlast: echo last' > Mimfile
bb mim -f Mimfile; echo "rc=$?"
## generated script: an empty spec
fake_sh
: > Mimfile
bb mim -f Mimfile; echo "rc=$?"
## generated script: -f is not the first argument
fake_sh
printf 'all:\n\techo all\n' > Mimfile
bb mim all -f Mimfile; echo "rc=$?"
## generated script: -x is passed to sh
fake_sh
printf 'all:\n\techo all\n' > Mimfile
bb mim -x all; echo "rc=$?"
## generated script: an empty target name
fake_sh
printf ':\n\techo x\n' > Mimfile
bb mim -f Mimfile; echo "rc=$?"

## mim exits with the status of the target
printf 'all:\n\texit 3\n' > Mimfile
bb mim; echo "rc=$?"
## mim reports a shell syntax error in the generated script
printf 'all:\n\tif\n' > Mimfile
bb mim; echo "rc=$?"
## mim: sh not found
printf 'all:\n\techo all\n' > Mimfile
PATH=/nonexistent bb mim all; echo "rc=$?"
## mim: sh exits without reading the script
mkdir -p bin
printf '#!/bin/sh\nexit 7\n' > bin/sh
chmod +x bin/sh
printf 'all:\n\techo all\n' > Mimfile
PATH="$PWD/bin:$PATH" bb mim all; echo "rc=$?"
## mim --help
bb mim --help; echo "rc=$?"
## mim: a recipe reads the rest of the generated script from stdin
printf 'all:\n\tcat\n' > Mimfile
bb mim; echo "rc=$?"
