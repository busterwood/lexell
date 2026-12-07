## run-parts runs executables in order
mkdir d; printf '#!/bin/sh\necho one "$@"\n' > d/10one; printf '#!/bin/sh\necho two\n' > d/20two; chmod +x d/10one d/20two; bb run-parts d; echo "rc=$?"
## run-parts skips non executables and hidden files
mkdir d; printf '#!/bin/sh\necho run\n' > d/a; chmod +x d/a; printf '#!/bin/sh\necho no\n' > d/b; printf '#!/bin/sh\necho hid\n' > d/.c; chmod +x d/.c; bb run-parts d
## run-parts skips names with bad characters
mkdir d; for n in 'a b' 'a~' 'a,b' 'a.b' 'a_b' 'a-b'; do printf '#!/bin/sh\necho "%s"\n' "$n" > "d/$n"; chmod +x "d/$n"; done; bb run-parts d
## run-parts passes arguments
mkdir d; printf '#!/bin/sh\necho "$@"\n' > d/s; chmod +x d/s; bb run-parts -a one -a two d
## run-parts long argument option
mkdir d; printf '#!/bin/sh\necho "$@"\n' > d/s; chmod +x d/s; bb run-parts --arg=x --arg y d
## run-parts reverse
mkdir d; for n in 1 2 3; do printf '#!/bin/sh\necho %s\n' $n > d/$n; chmod +x d/$n; done; bb run-parts --reverse d
## run-parts test lists without running
mkdir d; printf '#!/bin/sh\necho ran\n' > d/a; chmod +x d/a; bb run-parts --test d
## run-parts list includes non executables
mkdir d; printf 'x' > d/a; printf 'y' > d/b; chmod +x d/b; bb run-parts --list d
## run-parts list skips hidden and bad names
mkdir d; : > d/a; : > d/.b; : > 'd/c d'; bb run-parts --list d
## run-parts list with reverse
mkdir d; : > d/a; : > d/b; : > d/c; bb run-parts --list --reverse d
## run-parts failing script reports its status
mkdir d; printf '#!/bin/sh\nexit 3\n' > d/a; printf '#!/bin/sh\necho after\n' > d/b; chmod +x d/a d/b; bb run-parts d; echo "rc=$?"
## run-parts exit on error stops
mkdir d; printf '#!/bin/sh\nexit 3\n' > d/a; printf '#!/bin/sh\necho after\n' > d/b; chmod +x d/a d/b; bb run-parts --exit-on-error d; echo "rc=$?"
## run-parts script that cannot be executed
mkdir d; printf 'not a program\n' > d/a; chmod +x d/a; bb run-parts d; echo "rc=$?"
## run-parts script killed by a signal
mkdir d; printf '#!/bin/sh\nkill -9 $$\n' > d/a; chmod +x d/a; bb run-parts d 2>&1 | sed -E 's/[0-9]+ Killed.*//'; echo "rc=$?"
## run-parts umask default
mkdir d; printf '#!/bin/sh\numask\n' > d/a; chmod +x d/a; bb run-parts d
## run-parts umask option
mkdir d; printf '#!/bin/sh\numask\n' > d/a; chmod +x d/a; bb run-parts -u 077 d; bb run-parts --umask 0 d
## run-parts umask bad
mkdir d; bb run-parts -u 9 d; echo "rc=$?"
## run-parts umask too large
mkdir d; bb run-parts -u 77777 d; echo "rc=$?"
## run-parts missing directory
bb run-parts nonexistent; echo "rc=$?"
## run-parts empty directory
mkdir d; bb run-parts d; echo "rc=$?"
## run-parts directory is a file
: > f; bb run-parts f; echo "rc=$?"
## run-parts follows symlinks
mkdir d; printf '#!/bin/sh\necho target\n' > t; chmod +x t; ln -s ../t d/10link; bb run-parts d
## run-parts skips subdirectories
mkdir -p d/sub; printf '#!/bin/sh\necho in sub\n' > d/sub/x; chmod +x d/sub/x; printf '#!/bin/sh\necho top\n' > d/y; chmod +x d/y; bb run-parts d
## run-parts directory with trailing slash
mkdir d; printf '#!/bin/sh\necho slash\n' > d/a; chmod +x d/a; bb run-parts d/
## run-parts relative path with dot
mkdir d; printf '#!/bin/sh\necho dot\n' > d/a; chmod +x d/a; bb run-parts ./d
## run-parts no arguments
bb run-parts; echo "rc=$?"
## run-parts two directories
mkdir d e; bb run-parts d e; echo "rc=$?"
## run-parts bad option
bb run-parts -z d; echo "rc=$?"
## run-parts --help
bb run-parts --help; echo "rc=$?"
## run-parts sort order is bytewise
mkdir d; for n in B a 10 9 _; do printf '#!/bin/sh\necho %s\n' $n > d/$n; chmod +x d/$n; done; bb run-parts d
## run-parts stdout and stderr of scripts
mkdir d; printf '#!/bin/sh\necho out; echo err >&2\n' > d/a; chmod +x d/a; bb run-parts d
## run-parts abbreviated long options
mkdir d; : > d/a; bb run-parts --li d; bb run-parts --rev --te d
## run-parts many arguments
mkdir d; printf '#!/bin/sh\necho $#\n' > d/a; chmod +x d/a; args=""; for i in $(seq 1 130); do args="$args -a $i"; done; bb run-parts $args d
