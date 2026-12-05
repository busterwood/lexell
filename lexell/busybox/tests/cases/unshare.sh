## unshare -r maps root
bb unshare -r id -u
## unshare -rm
bb unshare -rm sh -c 'id -u'
## unshare -U needs no privileges
bb unshare -U id -u
## unshare -Ur map-root-user
bb unshare -Ur id -g
## unshare --map-root-user long
bb unshare --map-root-user id -u
## unshare -u uts namespace hostname
bb unshare -ru sh -c 'hostname newname; hostname'
## unshare -i ipc
bb unshare -ri echo ipc
## unshare -n network
bb unshare -rn sh -c 'ls /sys/class/net | wc -l'
## unshare -p -f pid namespace
bb unshare -rpf --mount-proc sh -c 'echo $$'
## unshare --fork --pid
bb unshare -r --pid --fork --mount-proc sh -c 'echo $$; echo $PPID'
## unshare -f exit status
bb unshare -rf sh -c 'exit 7'; echo "rc=$?"
## unshare -f signal
bb unshare -rf sh -c 'kill -TERM $$'; echo "rc=$?"
## unshare -m mount propagation private
bb unshare -rm --propagation private echo ok
## unshare -m propagation shared
bb unshare -rm --propagation shared echo ok
## unshare -m propagation slave
bb unshare -rm --propagation slave echo ok
## unshare -m propagation unchanged
bb unshare -rm --propagation unchanged echo ok
## unshare propagation ignored without mount
bb unshare -r --propagation bogus echo ok
## unshare propagation unrecognized
bb unshare -rm --propagation bogus echo ok; echo "rc=$?"
## unshare setgroups deny
bb unshare -U --setgroups deny sh -c 'cat /proc/self/setgroups'
## unshare setgroups allow with -r
bb unshare -r --setgroups=allow echo; echo "rc=$?"
## unshare setgroups bogus
bb unshare -U --setgroups=bogus echo; echo "rc=$?"
## unshare map-root writes setgroups deny
bb unshare -r cat /proc/self/setgroups
## unshare uid_map
bb unshare -r cat /proc/self/uid_map | tr -s ' '
## unshare gid_map
bb unshare -r cat /proc/self/gid_map | tr -s ' '
## unshare mount-proc custom target
mkdir p; bb unshare -rpf --mount-proc=p ls p/self >/dev/null; echo "rc=$?"
## unshare mount-proc bad target
bb unshare -rpf --mount-proc=/nonexistent echo; echo "rc=$?"
## unshare without privileges fails
bb unshare -m echo; echo "rc=$?"
## unshare no namespace default shell
echo 'echo in-shell' | bb unshare -r
## unshare program not found
bb unshare -r /nonexistent/prog; echo "rc=$?"
## unshare bad option
bb unshare -z; echo "rc=$?"
## unshare --help
bb unshare --help; echo "rc=$?"
## unshare options after program are the program's
bb unshare -r echo -m -u
## unshare persistent namespace file
touch ns_uts; bb unshare -ru=ns_uts hostname x >/dev/null 2>&1; echo "rc=$?"
## unshare -r with -U together
bb unshare -rU id -u
## unshare long namespace options
bb unshare -r --uts --ipc --net --mount echo long
## unshare --user long option
bb unshare --user -r id -u
## unshare [root] mounts
bb unshare -m echo mounted [root]
## unshare -f dies of the signal that killed its child
{ bb unshare -rf sh -c 'kill -USR1 $$'; } 2>/dev/null; echo "rc=$?"
{ bb unshare -rf sh -c 'kill -HUP $$'; } 2>/dev/null; echo "rc=$?"
{ bb unshare -rpf sh -c 'kill -KILL $$'; } 2>/dev/null; echo "rc=$?"
## unshare -f waits for its child and leaves nothing behind
bb unshare -rf sh -c 'echo $$ > pid; sleep 0.3; exit 4'; echo "rc=$?"
[ -e /proc/$(cat pid) ] && echo "child left" || echo "child gone"; rm pid
