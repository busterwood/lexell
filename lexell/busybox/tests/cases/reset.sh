## reset with stdout a pipe prints nothing
bb reset
echo "rc=$?"

## reset with stdout a file prints nothing
bb reset > out
od -An -c out
echo "rc=$?"

## reset ignores operands
bb reset foo
echo "rc=$?"

## reset ignores --help
bb reset --help
echo "rc=$?"
