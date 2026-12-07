## mkpasswd prompts on a tty and hashes what is typed
run bb mkpasswd -S ab
type secret
keys Enter
wait

## cryptpw does not prompt on a tty: it reads the line as the password
run bb cryptpw -S ab
type secret
keys Enter
wait
