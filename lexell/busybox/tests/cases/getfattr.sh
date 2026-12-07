## setfattr then getfattr -d
touch f
bb setfattr -n user.a -v b f
bb getfattr -d f

## setfattr empty value
touch f
bb setfattr -n user.empty f
bb getfattr -d f

## setfattr overwrites a value
touch f
bb setfattr -n user.a -v one f
bb setfattr -n user.a -v two f
bb getfattr -n user.a f

## setfattr several attributes
touch f
bb setfattr -n user.one -v 1 f
bb setfattr -n user.two -v 2 f
bb setfattr -n user.three -v 3 f
bb getfattr -d f

## setfattr -x removes an attribute
touch f
bb setfattr -n user.a -v b f
bb setfattr -x user.a f
echo "rc=$?"
bb getfattr -d f

## setfattr -x missing attribute
touch f
bb setfattr -x user.nope f
echo "rc=$?"

## setfattr several files, one missing
touch a b
bb setfattr -n user.k -v v a nope b
echo "rc=$?"
bb getfattr -d a b

## setfattr value with quotes and spaces
touch f
bb setfattr -n user.q -v 'a "b" c' f
bb getfattr -n user.q f

## setfattr value with a newline
touch f
bb setfattr -n user.nl -v 'a
b' f
bb getfattr -n user.nl f

## setfattr long value (list grows the buffer)
touch f
bb setfattr -n user.long -v "$(head -c 3000 /dev/zero | tr '\0' 'x')" f
bb getfattr -n user.long f | wc -c

## setfattr many attributes (dump grows the list buffer)
touch f
for i in $(seq 1 40); do bb setfattr -n user.a$i -v v$i f; done
bb getfattr -d f | wc -l
bb getfattr -d f | head -2

## getfattr -n missing attribute
touch f
bb getfattr -n user.nope f
echo "rc=$?"

## getfattr on a file without attributes
touch f
bb getfattr -d f
echo "rc=$?"

## getfattr no -d/-n defaults to dump
touch f
bb setfattr -n user.a -v b f
bb getfattr f

## getfattr missing file
bb getfattr -d nope
echo "rc=$?"

## getfattr one good, one missing file
touch f
bb setfattr -n user.a -v b f
bb getfattr -d f nope
echo "rc=$?"

## getfattr a directory
mkdir d
bb setfattr -n user.dir -v yes d
bb getfattr -d d

## getfattr -n on a directory
mkdir d
bb setfattr -n user.dir -v yes d
bb getfattr -n user.dir d

## setfattr on a symlink without -h
touch target
ln -s target link
bb setfattr -n user.a -v b link
echo "rc=$?"
bb getfattr -d target

## setfattr -h on a symlink
touch target
ln -s target link
bb setfattr -h -n user.a -v b link
echo "rc=$?"
bb getfattr -h -n user.a link
echo "rc=$?"
bb getfattr -n user.a target
echo "rc=$?"

## getfattr -h on a symlink with no attributes
touch target
ln -s target link
bb getfattr -h -d link
echo "rc=$?"

## setfattr needs an operand
touch f
bb setfattr -n user.a -v b
echo "rc=$?"

## setfattr needs -n or -x
touch f
bb setfattr f
echo "rc=$?"

## setfattr -x with -v is not allowed
touch f
bb setfattr -x user.a -v v f
echo "rc=$?"

## setfattr -x with -n is not allowed
touch f
bb setfattr -x user.a -n user.b f
echo "rc=$?"

## setfattr bad option
bb setfattr -Z -n user.a f
echo "rc=$?"

## setfattr --help
bb setfattr --help
echo "rc=$?"

## getfattr needs an operand
bb getfattr -d
echo "rc=$?"

## getfattr -d with -n is not allowed
touch f
bb getfattr -d -n user.a f
echo "rc=$?"

## getfattr bad option
bb getfattr -Z f
echo "rc=$?"

## getfattr --help
bb getfattr --help
echo "rc=$?"

## getfattr binary value stops at NUL like printf %.*s
touch f
bb setfattr -n user.bin -v abc f
bb getfattr -n user.bin f
