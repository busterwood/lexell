## which no arguments
bb which; echo "rc=$?"
## which -a no arguments
bb which -a; echo "rc=$?"
## which sh
bb which sh | awk -F/ '{print $NF}'
## which found status
bb which sh > /dev/null; echo "rc=$?"
## which missing
bb which nosuchcmd-xyz; echo "rc=$?"
## which found and missing
bb which sh nosuchcmd-xyz sh | awk -F/ '{print $NF}'; echo "rc=${PIPESTATUS[0]}"
## which missing and found
bb which nosuchcmd-xyz sh >/dev/null; echo "rc=$?"
## which with slash
bb which /bin/sh; echo "rc=$?"
## which with relative path
mkdir d; printf '#!/bin/sh\n' > d/x; chmod +x d/x; bb which d/x; echo "rc=$?"
## which with slash not executable
mkdir d; : > d/x; bb which d/x; echo "rc=$?"
## which with slash missing
bb which ./nosuch; echo "rc=$?"
## which directory with slash
mkdir d; bb which ./d; echo "rc=$?"
## which directory name in PATH
mkdir bin; mkdir bin/d; PATH=$PWD/bin bb which d; echo "rc=$?"
## which custom PATH
mkdir bin; printf '#!/bin/sh\n' > bin/tool; chmod +x bin/tool; PATH=$PWD/bin bb which tool | sed "s#$PWD#PWD#"
## which PATH order
mkdir b1 b2; for d in b1 b2; do printf '#!/bin/sh\n' > $d/tool; chmod +x $d/tool; done; PATH=$PWD/b1:$PWD/b2 bb which tool | sed "s#$PWD#PWD#"
## which -a PATH order
mkdir b1 b2; for d in b1 b2; do printf '#!/bin/sh\n' > $d/tool; chmod +x $d/tool; done; PATH=$PWD/b1:$PWD/b2 bb which -a tool | sed "s#$PWD#PWD#"
## which -a several names
mkdir b1 b2; for d in b1 b2; do printf '#!/bin/sh\n' > $d/t1; printf '#!/bin/sh\n' > $d/t2; chmod +x $d/t1 $d/t2; done; PATH=$PWD/b1:$PWD/b2 bb which -a t1 t2 | sed "s#$PWD#PWD#"
## which -a only in second
mkdir b1 b2; printf '#!/bin/sh\n' > b2/tool; chmod +x b2/tool; PATH=$PWD/b1:$PWD/b2 bb which -a tool | sed "s#$PWD#PWD#"
## which non-executable skipped
mkdir b1 b2; : > b1/tool; printf '#!/bin/sh\n' > b2/tool; chmod +x b2/tool; PATH=$PWD/b1:$PWD/b2 bb which tool | sed "s#$PWD#PWD#"
## which empty PATH component is current dir
printf '#!/bin/sh\n' > tool; chmod +x tool; PATH=/nonexistent: bb which tool
## which leading empty PATH component
printf '#!/bin/sh\n' > tool; chmod +x tool; PATH=:/nonexistent bb which tool
## which double colon PATH component
printf '#!/bin/sh\n' > tool; chmod +x tool; PATH=/nonexistent::/nonexistent2 bb which tool
## which -a with double colons
printf '#!/bin/sh\n' > tool; chmod +x tool; PATH=::: bb which -a tool
## which empty PATH
printf '#!/bin/sh\n' > tool; chmod +x tool; PATH= bb which tool; echo "rc=$?"
## which empty PATH not found
PATH= bb which nosuchcmd-xyz; echo "rc=$?"
## which PATH unset
printf '#!/bin/sh\n' > tool; chmod +x tool; (unset PATH; bb which tool; echo "rc=$?")
## which PATH unset default path
unset PATH; bb which sh | awk -F/ '{print $NF}'; echo "rc=$?"
## which PATH unset finds ls
unset PATH; bb which ls | awk -F/ '{print $NF}'
## which PATH with trailing slash
mkdir bin; printf '#!/bin/sh\n' > bin/tool; chmod +x bin/tool; PATH=$PWD/bin/ bb which tool | sed "s#$PWD#PWD#"
## which PATH relative component
mkdir bin; printf '#!/bin/sh\n' > bin/tool; chmod +x bin/tool; PATH=bin bb which tool
## which symlink to executable
mkdir bin; printf '#!/bin/sh\n' > bin/real; chmod +x bin/real; ln -s real bin/link; PATH=$PWD/bin bb which link | sed "s#$PWD#PWD#"
## which dangling symlink
mkdir bin; ln -s nowhere bin/link; PATH=$PWD/bin bb which link; echo "rc=$?"
## which executable file named with spaces
mkdir bin; printf '#!/bin/sh\n' > 'bin/a b'; chmod +x 'bin/a b'; PATH=$PWD/bin bb which 'a b' | sed "s#$PWD#PWD#"
## which -a -a
bb which -a -a sh > /dev/null; echo "rc=$?"
## which bad option
bb which -z sh; echo "rc=$?"
## which -- name
mkdir bin; printf '#!/bin/sh\n' > ./bin/-x; chmod +x ./bin/-x; PATH=$PWD/bin bb which -- -x | sed "s#$PWD#PWD#"
## which empty name
bb which ''; echo "rc=$?"
## which empty name in PATH
PATH=/bin bb which ''; echo "rc=$?"
## which dot
mkdir bin; PATH=$PWD/bin bb which .; echo "rc=$?"
## which write error
bb which sh > /dev/full; echo "rc=$?"
## which no permission directory in PATH
mkdir b1; printf '#!/bin/sh\n' > b1/tool; chmod +x b1/tool; chmod 000 b1; PATH=$PWD/b1:/bin bb which tool | sed "s#$PWD#PWD#"; chmod 755 b1
## which not executable by mode but root [root]
mkdir bin; printf '#!/bin/sh\n' > bin/tool; chmod 644 bin/tool; PATH=$PWD/bin bb which tool; echo "rc=$?"
## which owner-only executable
mkdir bin; printf '#!/bin/sh\n' > bin/tool; chmod 700 bin/tool; PATH=$PWD/bin bb which tool | sed "s#$PWD#PWD#"
