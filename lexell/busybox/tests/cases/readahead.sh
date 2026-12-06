## readahead with no arguments shows usage
bb readahead
echo "rc=$?"

## readahead one file
printf 'hello\n' > f
bb readahead f
echo "rc=$?"

## readahead several files
printf 'a\n' > a
printf 'bb\n' > b
head -c 100000 /dev/zero > big
bb readahead a b big
echo "rc=$?"

## readahead empty file
: > empty
bb readahead empty
echo "rc=$?"

## readahead missing file
bb readahead nope
echo "rc=$?"

## readahead missing then good file
printf 'x\n' > f
bb readahead nope f
echo "rc=$?"

## readahead good then missing file
printf 'x\n' > f
bb readahead f nope
echo "rc=$?"

## readahead a directory
mkdir d
bb readahead d
echo "rc=$?"

## readahead unreadable file
printf 'x\n' > f
chmod 000 f
bb readahead f
echo "rc=$?"

## readahead treats an option as a file name
printf 'x\n' > f
bb readahead -x
echo "rc=$?"

## readahead --help is a file name
bb readahead --help
echo "rc=$?"

## readahead same file twice
printf 'x\n' > f
bb readahead f f
echo "rc=$?"

## readahead from a pipe fd path
printf 'x\n' > f
bb readahead /dev/null
echo "rc=$?"
