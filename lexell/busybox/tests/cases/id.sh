## id default
bb id | sed 's/([^)]*)/(N)/g; s/=[0-9]*/=#/g; s/groups=.*/groups=G/'
## id default numbers
bb id | grep -o '^uid=[0-9]*' | awk -F= '{print ($2 == "'"$(id -u)"'")}'
## id default names
bb id | sed 's/[0-9]*(\([^)]*\))/\1/g' | awk '{print $1}' | awk -F= '{print ($2 == "'"$(id -un)"'")}'
## id -u
bb id -u | awk '{print ($1 == "'"$(id -u)"'")}'
## id -un
bb id -un | awk '{print ($1 == "'"$(id -un)"'")}'
## id -ur
bb id -ur | awk '{print ($1 == "'"$(id -u)"'")}'
## id -unr
bb id -unr | awk '{print ($1 == "'"$(id -un)"'")}'
## id -g
bb id -g | awk '{print ($1 == "'"$(id -g)"'")}'
## id -gn
bb id -gn | awk '{print ($1 == "'"$(id -gn)"'")}'
## id -gr
bb id -gr | awk '{print ($1 == "'"$(id -g)"'")}'
## id -G
bb id -G | awk '{print ($0 == "'"$(id -G)"'")}'
## id -Gn
bb id -Gn | awk '{print ($0 == "'"$(id -Gn)"'")}'
## id -Gr
bb id -Gr | awk '{print ($0 == "'"$(id -G)"'")}'
## id -Gnr
bb id -Gnr | awk '{print ($0 == "'"$(id -Gn)"'")}'
## id -n alone
bb id -n; echo "rc=$?"
## id -r alone
bb id -r; echo "rc=$?"
## id -nr
bb id -nr; echo "rc=$?"
## id -ug
bb id -ug; echo "rc=$?"
## id -gu
bb id -gu; echo "rc=$?"
## id -uG
bb id -uG; echo "rc=$?"
## id -Gg
bb id -Gg; echo "rc=$?"
## id -Z
bb id -Z; echo "rc=$?"
## id bad option
bb id -x; echo "rc=$?"
## id --
bb id -- | sed 's/=.*//'
## id root
bb id root
## id root -u
bb id -u root
## id root -un
bb id -un root
## id root -g
bb id -g root
## id root -gn
bb id -gn root
## id root -G
bb id -G root
## id root -Gn
bb id -Gn root
## id root -ur
bb id -ur root
## id -r root
bb id -r root; echo "rc=$?"
## id nobody
bb id nobody
## id nobody -Gn
bb id -Gn nobody
## id missing user
bb id nosuchuser-xyz; echo "rc=$?"
## id missing user -u
bb id -u nosuchuser-xyz; echo "rc=$?"
## id two users
bb id root nobody; echo "rc=$?"
## id numeric user name
bb id 0; echo "rc=$?"
## id empty user name
bb id ''; echo "rc=$?"
## id option after user
bb id root -u; echo "rc=$?"
## id root as root [root]
bb id
## id root as root -G [root]
bb id -G
## id as root -Gn [root]
bb id -Gn
## id as root -un [root]
bb id -un; bb id -gn
## id unknown uid [root]
bb id; echo "rc=$?"
## id numeric only when unknown -u [root]
bb id -u; bb id -g
## id -n of unknown ids [root]
bb id -un; echo "rc=$?"
## id -Gn in user namespace [root]
bb id -Gn; echo "rc=$?"
## id -G in user namespace [root]
bb id -G; echo "rc=$?"
## id in user namespace after setgroups [root]
bb id; echo "rc=$?"
## id write error
bb id > /dev/full; echo "rc=$?"
## id -u closed stdout
bb id -u >&-; echo "rc=$?"
