## uname prints the system name
bb uname
## uname -s
bb uname -s
## uname -n
[ "$(bb uname -n)" = "$(uname -n)" ] && echo ok
## uname -r
[ "$(bb uname -r)" = "$(uname -r)" ] && echo ok
## uname -v
[ "$(bb uname -v)" = "$(uname -v)" ] && echo ok
## uname -m
[ "$(bb uname -m)" = "$(uname -m)" ] && echo ok
## uname -p
bb uname -p
## uname -i
bb uname -i
## uname -o
bb uname -o
## uname -a
bb uname -a | sed "s/$(uname -n)/HOST/; s/$(uname -r | sed 's/[.[\*^$]/\\&/g')/REL/; s/$(uname -m)/MACH/" | sed 's/ #.*REL/ VERSION REL/' | head -c 300; echo
## uname -a field count
bb uname -a | wc -w | grep -Eq '^[0-9]+$' && echo ok
## uname all options in order
bb uname -snrvmpio | wc -w | grep -Eq '^[0-9]+$' && echo ok; bb uname -snrvmpio | cut -d' ' -f1
## uname options in any order print in fixed order
[ "$(bb uname -ors)" = "$(bb uname -sro)" ] && echo same
## uname bundled and separate
[ "$(bb uname -s -m)" = "$(bb uname -sm)" ] && echo same
## uname repeated option
bb uname -ss
## uname long options
bb uname --kernel-name; bb uname --machine | grep -q . && echo ok; bb uname --operating-system; bb uname --processor; bb uname --hardware-platform
## uname more long options
[ "$(bb uname --nodename)" = "$(uname -n)" ] && echo ok; [ "$(bb uname --kernel-release)" = "$(uname -r)" ] && echo ok; [ "$(bb uname --release)" = "$(uname -r)" ] && echo ok; [ "$(bb uname --kernel-version)" = "$(uname -v)" ] && echo ok
## uname --all
[ "$(bb uname --all)" = "$(bb uname -a)" ] && echo same
## uname with operands
bb uname x; echo "rc=$?"
## uname bad option
bb uname -x; echo "rc=$?"
## uname --help
bb uname --help; echo "rc=$?"
## uname to /dev/full
bb uname > /dev/full; echo "rc=$?"
## uname -a stdout bytes
bb uname -a | tail -c 1 | od -c
## arch prints the machine
[ "$(bb arch)" = "$(uname -m)" ] && echo ok
## arch ignores options
[ "$(bb arch -x)" = "$(uname -m)" ] && echo ok; [ "$(bb arch a b)" = "$(uname -m)" ] && echo ok
## arch --help
bb arch --help; echo "rc=$?"
## arch to /dev/full
bb arch > /dev/full; echo "rc=$?"
