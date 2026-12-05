## scriptreplay basic
printf '0 3\n0 4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay default typescript name
printf '0 3\n0 4\n' > t; printf 'abcdefg' > typescript; bb scriptreplay t; echo "rc=$?"
## scriptreplay with delays
printf '0.05 3\n0.05 4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay speed factor
printf '0.2 3\n0.2 4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s 100; echo "rc=$?"
## scriptreplay slow factor zero is fast
printf '0 7\n' > t; printf 'abcdefg' > s; bb scriptreplay t s 1; echo "rc=$?"
## scriptreplay short typescript
printf '0 3\n0 10\n' > t; printf 'abcdefg' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay missing timing file
bb scriptreplay nonexistent s; echo "rc=$?"
## scriptreplay missing typescript
printf '0 3\n' > t; bb scriptreplay t nonexistent; echo "rc=$?"
## scriptreplay no arguments
bb scriptreplay; echo "rc=$?"
## scriptreplay empty timing
: > t; printf 'abc' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay stops at a malformed line
printf '0 3\nxx\n0 4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay zero counts
printf '0 0\n0 3\n' > t; printf 'abc' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay scientific notation
printf '1e-3 3\n' > t; printf 'abc' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay count on its own line
printf '0\n3\n0\n4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay extra operands ignored
printf '0 3\n' > t; printf 'abc' > s; bb scriptreplay t s 1 extra; echo "rc=$?"
## scriptreplay output to a pipe
printf '0 3\n0 4\n' > t; printf 'abcdefg' > s; bb scriptreplay t s | od -c
## scriptreplay binary typescript
printf '0 4\n' > t; printf '\001\002\000\377' > s; bb scriptreplay t s | od -An -tx1
## scriptreplay timing from stdin
printf '0 3\n' | bb scriptreplay /dev/stdin /dev/null; echo "rc=$?"
## scriptreplay typescript is a directory
printf '0 3\n' > t; mkdir d; bb scriptreplay t d; echo "rc=$?"
## scriptreplay no trailing newline in timing
printf '0 3' > t; printf 'abc' > s; bb scriptreplay t s; echo "rc=$?"
## scriptreplay timing with leading blank lines
printf '\n\n0 3\n' > t; printf 'abc' > s; bb scriptreplay t s; echo "rc=$?"
