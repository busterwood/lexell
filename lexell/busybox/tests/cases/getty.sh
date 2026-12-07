# getty's argument handling only: opening a tty needs a pty, which is covered
# by tests/tmux/getty.tmux. The errors here happen before any tty is opened.

## getty with no operands shows usage
bb getty
## getty with one operand shows usage
bb getty 9600
## getty with a bad speed
bb getty 9999 -
## getty with an unknown speed in a list
bb getty 9600,12345 -
## getty with an empty speed in a list
bb getty 9600, -
## getty with too many speeds
bb getty 9600,9600,9600,9600,9600,9600,9600,9600,9600,9600,9600 -
## getty with a bad timeout number
bb getty -t abc 9600 -
## getty with a negative timeout
bb getty -t -1 9600 -
## getty with an unknown option
bb getty -x 9600 -
## getty --help
bb getty --help
