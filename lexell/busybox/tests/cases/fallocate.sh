## fallocate -l size
bb fallocate -l 4096 f; echo "rc=$?"; stat -c %s f
## fallocate with suffix k
bb fallocate -l 1k f; stat -c %s f
## fallocate with suffix m
bb fallocate -l 2m f; stat -c %s f
## fallocate -o offset
bb fallocate -o 100 -l 50 f; stat -c %s f
## fallocate suffix kb
bb fallocate -l 1kB f; stat -c %s f
## fallocate suffix KiB
bb fallocate -l 1KiB f; stat -c %s f
## fallocate existing file keeps content
printf 'hello' > f; bb fallocate -l 3 f; cat f; echo; stat -c %s f
## fallocate smaller than file
printf 'hello world' > f; bb fallocate -l 3 f; stat -c %s f
## fallocate zero length
bb fallocate -l 0 f; echo "rc=$?"; stat -c %s f
## fallocate no -l
bb fallocate f; echo "rc=$?"
## fallocate no file
bb fallocate -l 10; echo "rc=$?"
## fallocate two files
bb fallocate -l 10 a b; echo "rc=$?"
## fallocate bad size
bb fallocate -l x f; echo "rc=$?"
## fallocate negative size
bb fallocate -l -5 f; echo "rc=$?"
## fallocate bad offset
bb fallocate -l 5 -o y f; echo "rc=$?"
## fallocate directory
mkdir d; bb fallocate -l 5 d; echo "rc=$?"
## fallocate cannot create
bb fallocate -l 5 /nonexistent/f; echo "rc=$?"
## fallocate huge size
bb fallocate -l 99999999999999999999 f; echo "rc=$?"
## fallocate too big for the filesystem is an error
bb fallocate -l 9000000000000 f; echo "rc=$?"
## fallocate bad option
bb fallocate -z f; echo "rc=$?"
## fallocate hex size
bb fallocate -l 0x10 f; stat -c %s f
## fallocate on a pipe
bb fallocate -l 5 /dev/stdout | cat; echo "rc=$?"
