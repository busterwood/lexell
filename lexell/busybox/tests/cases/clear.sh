## clear writes the escape sequence
bb clear | od -An -c
echo "rc=$?"

## clear ignores operands
bb clear foo bar | od -An -c
echo "rc=$?"

## clear ignores unknown options
bb clear -x | od -An -c
echo "rc=$?"

## clear --help
bb clear --help
echo "rc=$?"

## clear to a file
bb clear > out
od -An -c out
echo "rc=$?"

## clear output closed
bb clear >&-
echo "rc=$?"
