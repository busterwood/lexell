## ttysize on a terminal
run bb ttysize; bb ttysize w h; bb ttysize h w
wait
snap
## ttysize on a narrow terminal [size=50x12]
run bb ttysize; bb ttysize w; bb ttysize h
wait
snap
## ttysize with stdin redirected uses stdout
run bb ttysize < /dev/null
wait
snap
## ttysize with all redirected falls back to 80x24 [size=100x30]
run bb ttysize < /dev/null > f 2>/dev/null; cat f
wait
snap
## ttysize on a wide terminal [size=132x43]
run bb ttysize w h
wait
snap
