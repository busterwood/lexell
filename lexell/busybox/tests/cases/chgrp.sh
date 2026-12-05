## chgrp by number [root]
touch f; bb chgrp 0 f; echo "rc=$?"
## chgrp by name [root]
touch f; bb chgrp root f; echo "rc=$?"
## chgrp unknown group
touch f; bb chgrp nosuchgroupzz f; echo "rc=$?"
## chgrp -v [root]
touch f; bb chgrp -v 0 f
## chgrp -c [root]
touch f; bb chgrp -c 0 f
## chgrp -R [root]
mkdir -p d/e; touch d/f d/e/g; bb chgrp -Rv 0 d | sort
## chgrp -h [root]
touch t; ln -s t l; bb chgrp -hv 0 l
## chgrp options before group
mkdir d; touch d/f; bb chgrp -R -v 0 d | sort
## chgrp missing file
bb chgrp 0 nofile; echo "rc=$?"
## chgrp -f hides errors
bb chgrp -f 0 nofile; echo "rc=$?"
## chgrp no operands
bb chgrp; echo "rc=$?"; bb chgrp 0; echo "rc=$?"
## chgrp bad option
bb chgrp -z 0 f; echo "rc=$?"
## chgrp numeric gid that does not exist [root]
touch f; bb chgrp 12345 f; echo "rc=$?"
## chgrp group with a colon is a user:group pair
touch f; bb chgrp root:root f; echo "rc=$?"
## chgrp --recursive --changes [root]
mkdir d; touch d/f; bb chgrp --recursive --changes 0 d
## chgrp empty group name
touch f; bb chgrp "" f; echo "rc=$?"
