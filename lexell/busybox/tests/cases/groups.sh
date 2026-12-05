## groups
bb groups | awk '{print ($0 == "'"$(id -Gn)"'")}'
## groups output format
bb groups | awk '{print NF > 0}'
## groups root
bb groups root
## groups nobody
bb groups nobody
## groups missing user
bb groups nosuchuser-xyz; echo "rc=$?"
## groups two users
bb groups root nobody
## groups option
bb groups -x; echo "rc=$?"
## groups -- root
bb groups -- root
## groups -n
bb groups -n; echo "rc=$?"
## groups as root [root]
bb groups
## groups unknown gid [root]
bb groups; echo "rc=$?"
## groups write error
bb groups > /dev/full; echo "rc=$?"
## groups empty name
bb groups ''; echo "rc=$?"
## groups numeric name
bb groups 0; echo "rc=$?"
