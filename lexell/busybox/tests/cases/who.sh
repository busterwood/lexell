## who default
bb who | sed -E 's/ ([0-9][0-9]:[0-9][0-9]|old|\?) {1,6}/ IDLE /'; echo "rc=$?"
## who -a includes non-user entries
bb who -a | sed -E 's/ ([0-9][0-9]:[0-9][0-9]|old|\?) {1,6}/ IDLE /'
## who -H header
bb who -H | sed -E 's/ ([0-9][0-9]:[0-9][0-9]|old|\?) {1,6}/ IDLE /'
## who -aH
bb who -aH | sed -E 's/ ([0-9][0-9]:[0-9][0-9]|old|\?) {1,6}/ IDLE /'
## who header text
bb who -H | head -1
## who columns of the first line
bb who | head -1 | cut -c1-32
## who rejects operands
bb who x; echo "rc=$?"
## who bad option
bb who -z; echo "rc=$?"
## who --help
bb who --help; echo "rc=$?"
## who -q is unknown
bb who -q; echo "rc=$?"
## who line count matches users
test $(bb who | wc -l) -eq $(bb users | wc -w) && echo same
## who through a closed pipe
bb who | head -1 | wc -l
