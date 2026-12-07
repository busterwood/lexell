## users default
bb users; echo "rc=$?"
## users single line
bb users | wc -l
## users rejects operands
bb users x; echo "rc=$?"
## users bad option
bb users -a; echo "rc=$?"
## users --help
bb users --help; echo "rc=$?"
## users word count matches who
test $(bb users | wc -w) -eq $(bb who | wc -l) && echo same
