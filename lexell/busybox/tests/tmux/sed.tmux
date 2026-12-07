## sed edits lines typed on the terminal
run bb sed 's/a/X/'
type banana
keys Enter
type apple
keys Enter
snap
keys C-d
wait
## sed -n with p and = on typed lines
run bb sed -n '$=;p'
type one
keys Enter
type two
keys Enter
snap
keys C-d
wait
## sed N joins typed lines, last odd line is printed at EOF
run bb sed 'N;s/\n/+/'
type a
keys Enter
type b
keys Enter
type c
keys Enter
snap
keys C-d
wait
## sed q stops reading at the first matching line
run bb sed '/stop/q'
type go
keys Enter
type stop
keys Enter
wait
