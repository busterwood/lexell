## w default
bb w | sed -E 's/ ([0-9][0-9]:[0-9][0-9]|old|\?) {1,6}/ IDLE /'; echo "rc=$?"
## w header
bb w | head -1
## w rejects operands
bb w x; echo "rc=$?"
## w bad option
bb w -z; echo "rc=$?"
## w -a is not an option for w
bb w -a; echo "rc=$?"
## w -H is not an option for w
bb w -H; echo "rc=$?"
## w --help
bb w --help; echo "rc=$?"
## w line count is who plus the header
test $(bb w | wc -l) -eq $(($(bb who | wc -l) + 1)) && echo same
