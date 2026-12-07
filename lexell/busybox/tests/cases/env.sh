## env prints the whole environment when cleared and extended
bb env -i A=1 B=2 C=3 BB_L="$BB_LINKS" "$BB_LINKS/env"
## env -i with assignments only
bb env -i A=1 B=2
## env -i with nothing
bb env -i; echo "rc=$?"
## env - is -i
bb env - A=1; bb env - ; echo "rc=$?"
## env -0 separates with NULs
bb env -i -0 A=1 B=2 | od -c
## env --null and --ignore-environment
bb env --ignore-environment --null A=1 | od -c
## env -i0 combined
bb env -i0 A=1 | od -c
## env sets then replaces in place
bb env -i A=1 B=2 A=3 C=4 "$BB_LINKS/env"
## env assignment with empty value and extra equals
bb env -i A= B=x=y C==z "$BB_LINKS/env"
## env assignment without a name
bb env -i =oops X=1 "$BB_LINKS/env" | od -c
## env -u removes a variable
X=1 Y=2 Z=3 bb env -u Y sh -c 'echo "$X-$Y-$Z"'
## env -u twice and long form
X=1 Y=2 Z=3 bb env -u X --unset Y sh -c 'echo "$X-$Y-$Z"'
## env --unset=NAME
X=1 Y=2 bb env --unset=X sh -c 'echo "$X-$Y"'
## env -u of a missing variable
bb env -i A=1 -u NOPE "$BB_LINKS/env" ; bb env -i -u NOPE A=1
## env -u NAME=value sets the variable after the unset
X=1 bb env -u X=7 sh -c 'echo "$X"'
## env -u X=7 -u X unsets again
X=1 bb env -u X=7 -u X sh -c 'echo "[$X]"'
## env -u X -u X=7 sets
bb env -i -u X -u X=7 "$BB_LINKS/env"
## env -u with an attached argument
X=1 Y=2 bb env -uX sh -c 'echo "[$X][$Y]"'
## env runs a command with arguments
bb env A=1 sh -c 'echo "$A $0 $1"' zero one
## env command exit status
bb env sh -c 'exit 7'; echo "rc=$?"
## env command not found
bb env -i /nonexistent/prog; echo "rc=$?"
## env command not found by name
bb env nonexistentprog-xyz; echo "rc=$?"
## env command is a directory
bb env /; echo "rc=$?"
## env command not executable
: > f; chmod 644 f; bb env ./f; echo "rc=$?"
## env stops option parsing at the command
bb env sh -c 'echo "$1"' sh -i
## env command named like an option after --
bb env -- sh -c 'echo ok'; echo "rc=$?"
## env bad option
bb env -x; echo "rc=$?"
## env -u missing argument
bb env -u; echo "rc=$?"
## env --help
bb env --help; echo "rc=$?"
## env PATH is looked up after the assignments
mkdir bin; printf '#!/bin/sh\necho mine\n' > bin/prog; chmod 755 bin/prog; bb env PATH="$PWD/bin:$PATH" prog
## env PATH removed
bb env -u PATH /bin/sh -c 'echo "[$PATH]"' | head -c 200
## env cleared passes only the assignments
X=1 bb env -i Y=2 /bin/sh -c 'echo "[$X][$Y]"'
## env -i keeps later assignments in order
bb env -i Z=1 A=2 M=3 | od -c | head -3
## env stdout to /dev/full
bb env -i A=1 > /dev/full; echo "rc=$?"
## env with an assignment that looks like an option
bb env -i -- -A=1; echo "rc=$?"
## env passes stdin to the command
printf 'hello\n' | bb env cat
## env of a long value
bb env -i "A=$(printf 'x%.0s' $(seq 1 5000))" | wc -c
## env exec with newline in value
bb env -i 'A=a
b' | od -c
