## linux64 runs a program
bb linux64 echo hi; echo "rc=$?"
## linux32 runs a program
bb linux32 echo hi; echo "rc=$?"
## linux32 uname -m
bb linux32 uname -m
## linux64 uname -m
bb linux64 uname -m
## setarch linux32 uname
bb setarch linux32 uname -m
## setarch linux64 uname
bb setarch linux64 uname -m
## setarch linux32 -R
bb setarch linux32 -R cat /proc/self/personality
## linux64 -R personality
bb linux64 -R cat /proc/self/personality
## linux32 personality
bb linux32 cat /proc/self/personality
## setarch i386 not accepted
bb setarch i386 echo hi; echo "rc=$?"
## setarch no arguments
bb setarch; echo "rc=$?"
## setarch linux64 only
bb setarch linux64 </dev/null; echo "rc=$?"
## setarch unknown linux name
bb setarch linuxfoo echo x; echo "rc=$?"
## linux64 program not found
bb linux64 /nonexistent/prog; echo "rc=$?"
## linux64 -R with operands
bb linux64 -R echo -n a; echo
## linux64 bad option
bb linux64 -x echo; echo "rc=$?"
## linux32 with options after program
bb linux32 echo -R
## linux64 --help
bb linux64 --help; echo "rc=$?"
## setarch --help
bb setarch --help; echo "rc=$?"
