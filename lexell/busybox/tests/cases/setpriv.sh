## setpriv --dump
bb setpriv --dump
echo "rc=$?"

## setpriv -d
bb setpriv -d
echo "rc=$?"

## setpriv -d with a program is usage
bb setpriv -d /bin/true
echo "rc=$?"

## setpriv -d with --nnp is usage
bb setpriv --nnp -d
echo "rc=$?"

## setpriv -d with an inh-caps is usage
bb setpriv -d --inh-caps +chown
echo "rc=$?"

## setpriv runs a program
bb setpriv /bin/true
echo "rc=$?"

## setpriv passes the exit status through
bb setpriv sh -c 'exit 3'
echo "rc=$?"

## setpriv --nnp runs a program
bb setpriv --nnp sh -c 'exit 4'
echo "rc=$?"

## setpriv --no-new-privs is --nnp
bb setpriv --no-new-privs sh -c 'grep NoNewPrivs /proc/self/status'
echo "rc=$?"

## setpriv without --nnp: NoNewPrivs is 0
bb setpriv sh -c 'grep NoNewPrivs /proc/self/status'

## setpriv --nnp makes a setuid-style exec fail with EPERM
bb setpriv --nnp /bin/true
echo "rc=$?"

## setpriv raises an inheritable capability: not permitted
bb setpriv --inh-caps +net_raw /bin/true
echo "rc=$?"

## setpriv lowers an inheritable capability
bb setpriv --inh-caps -chown /bin/true
echo "rc=$?"

## setpriv inheritable capability by number
bb setpriv --inh-caps +cap_12 /bin/true
echo "rc=$?"

## setpriv capability name is case-insensitive
bb setpriv --inh-caps +NET_RAW /bin/true
echo "rc=$?"

## setpriv several inheritable capabilities
bb setpriv --inh-caps +chown,-net_raw /bin/true
echo "rc=$?"

## setpriv ignores empty capability pieces
bb setpriv --inh-caps ,+chown, /bin/true
echo "rc=$?"

## setpriv capability without a sign
bb setpriv --inh-caps net_raw /bin/true
echo "rc=$?"

## setpriv unknown capability name
bb setpriv --inh-caps +bogus /bin/true
echo "rc=$?"

## setpriv capability number out of range
bb setpriv --inh-caps +cap_999 /bin/true
echo "rc=$?"

## setpriv raises an ambient capability: not permitted, still runs
bb setpriv --ambient-caps +net_raw /bin/true
echo "rc=$?"

## setpriv lowers an ambient capability
bb setpriv --ambient-caps -chown /bin/true
echo "rc=$?"

## setpriv ambient caps are set after inheritable caps
bb setpriv --inh-caps -chown --ambient-caps +net_raw /bin/true
echo "rc=$?"

## setpriv no program is usage
bb setpriv
echo "rc=$?"

## setpriv missing program
bb setpriv nosuchprogram
echo "rc=$?"

## setpriv bad option
bb setpriv -Z /bin/true
echo "rc=$?"

## setpriv --help
bb setpriv --help
echo "rc=$?"

## setpriv operand starting with a dash after the program name
bb setpriv /bin/echo -n hi
echo "rc=$?"

## setpriv concatenated short options
bb setpriv -d 2>&1 | head -1
echo "rc=$?"
