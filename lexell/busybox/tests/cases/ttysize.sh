## ttysize default without a terminal
bb ttysize </dev/null >o 2>&1; cat o; echo "rc=$?"
## ttysize width
bb ttysize w </dev/null
## ttysize height
bb ttysize h </dev/null
## ttysize both in order
bb ttysize w h </dev/null
## ttysize reversed
bb ttysize h w </dev/null
## ttysize repeated
bb ttysize w w h h </dev/null
## ttysize unknown words print nothing
bb ttysize x y </dev/null
## ttysize mix of known and unknown
bb ttysize w x h </dev/null
## ttysize first letter only
bb ttysize width height </dev/null
## ttysize empty argument
bb ttysize "" w </dev/null
## ttysize output redirected
bb ttysize w h </dev/null >out; cat out
## ttysize stdin closed
bb ttysize <&-; echo "rc=$?"
## ttysize with options as words
bb ttysize -w </dev/null; echo "rc=$?"
