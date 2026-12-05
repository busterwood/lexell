## unlink a file
touch f; bb unlink f; ls
## unlink missing
bb unlink nofile; echo "rc=$?"
## unlink directory
mkdir d; bb unlink d; echo "rc=$?"
## unlink symlink leaves target
touch t; ln -s t l; bb unlink l; ls
## unlink needs exactly one operand
bb unlink; echo "rc=$?"; bb unlink a b; echo "rc=$?"
## unlink bad option
bb unlink -x f; echo "rc=$?"
## unlink -- dash file
touch ./-f; bb unlink -- -f; ls
## unlink hard link keeps data
echo hi > a; ln a b; bb unlink a; cat b
## unlink permission denied
mkdir d; touch d/f; chmod 555 d; bb unlink d/f; echo "rc=$?"; chmod 755 d
## unlink empty name
bb unlink ""; echo "rc=$?"
