## hush prompt, a command and exit
run PS1='$ ' bb hush
sleep 0.3
snap
type echo hello
keys Enter
snap
type exit 3
keys Enter
wait
## hush default prompt shows the directory
$ mkdir sub
run bb hush
sleep 0.3
snap
type cd sub
keys Enter
snap
type exit
keys Enter
wait
## hush PS1 escapes and PS2 continuation
run PS1='\u:\W\$ ' PS2='more> ' bb hush
sleep 0.3
snap
type if true; then
keys Enter
snap
type echo in
keys Enter
type fi
keys Enter
snap
type exit
keys Enter
wait
## hush PS1 is expanded at every prompt
run PS1='$((n=n+1)) $ ' bb hush
sleep 0.3
type :
keys Enter
type :
keys Enter
snap
type exit
keys Enter
wait
## hush line editing: cursor keys, Home, End, Delete, Backspace
run PS1='$ ' bb hush
sleep 0.3
type echo abcdef
keys Left Left Left
snap
keys BSpace
snap
keys DC
snap
type XY
snap
keys Home
type Z
snap
keys End
snap
keys Enter
snap
type exit
keys Enter
wait
## hush line editing: C-a C-e C-k C-u C-w C-b C-f
run PS1='$ ' bb hush
sleep 0.3
type echo one two three
keys C-a
snap
keys C-f C-f C-b
snap
keys C-e
keys C-w
snap
keys C-a C-k
snap
type echo again
keys C-a
keys C-e
type x
keys C-u
snap
keys Enter
type exit
keys Enter
wait
## hush line editing: word motion with Alt and Ctrl arrows
run PS1='$ ' bb hush
sleep 0.3
type echo one two three
keys M-b
snap
keys M-b
snap
keys C-Left
snap
keys C-Right
snap
keys M-f
snap
keys M-d
snap
keys M-BSpace
snap
keys C-c
type exit
keys Enter
wait
## hush history with Up, Down, C-p, C-n
run PS1='$ ' bb hush
sleep 0.3
type echo first
keys Enter
type echo second
keys Enter
type echo third
keys Enter
keys Up
snap
keys Up
snap
keys Up
snap
keys Up
snap
keys Down
snap
keys C-n C-n
snap
keys C-p
keys Enter
snap
type exit
keys Enter
wait
## hush history keeps the line being edited
run PS1='$ ' bb hush
sleep 0.3
type echo old
keys Enter
type new text
keys Up
snap
keys Down
snap
keys C-c
type exit
keys Enter
wait
## hush history builtin lists the lines
run PS1='$ ' bb hush
sleep 0.3
type echo aa
keys Enter
type echo bb
keys Enter
type echo aa
keys Enter
type echo aa
keys Enter
type history
keys Enter
snap
type exit
keys Enter
wait
## hush history file is written and read back
$ printf 'echo from file one\necho from file two\n' > .ash_history
run PS1='$ ' bb hush
sleep 0.3
keys Up
snap
keys Up
snap
keys C-c
type echo added
keys Enter
type exit
keys Enter
wait
## hush HISTFILE and HISTSIZE
$ printf 'echo a1\necho a2\necho a3\n' > hist
run PS1='$ ' HISTFILE=hist HISTSIZE=2 bb hush
sleep 0.3
type history
keys Enter
snap
type exit
keys Enter
wait
## hush reverse history search
run PS1='$ ' bb hush
sleep 0.3
type echo alpha
keys Enter
type echo beta
keys Enter
type echo gamma
keys Enter
keys C-r
snap
type al
snap
keys C-r
snap
keys BSpace
snap
keys Enter
snap
type exit
keys Enter
wait
## hush reverse search finds nothing
run PS1='$ ' bb hush
sleep 0.3
type echo alpha
keys Enter
keys C-r
type zzz
snap
keys C-c
snap
type exit
keys Enter
wait
## hush tab completes a file name
$ touch alpha.txt beta.txt
run PS1='$ ' bb hush
sleep 0.3
type cat alp
keys Tab
snap
keys Enter
type exit
keys Enter
wait
## hush tab completes the common prefix and lists matches
$ touch file_one file_two other
run PS1='$ ' bb hush
sleep 0.3
type ls fi
keys Tab
snap
keys Tab
snap
type o
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush tab completes directories with a slash and names with spaces
$ mkdir adir; touch 'a file' 'a-other'
run PS1='$ ' bb hush
sleep 0.3
type ls adi
keys Tab
snap
keys C-u
type ls a\ f
keys Tab
snap
keys C-u
type ls a
keys Tab
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush tab completes commands from builtins, functions, aliases and PATH
$ mkdir bin; printf '#!/bin/sh\n' > bin/zzcmd; chmod +x bin/zzcmd
run PS1='$ ' PATH="$PWD/bin" bb hush
sleep 0.3
type zzfunc() { :; }
keys Enter
type alias zzali=true
keys Enter
type zz
keys Tab
keys Tab
snap
keys C-c
type exp
keys Tab
snap
keys C-c
type ret
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush tab completes after cd only with directories
$ mkdir d1 d2; touch f1
run PS1='$ ' bb hush
sleep 0.3
type cd 
keys Tab
keys Tab
snap
keys C-c
type echo ~/
keys Tab
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush tab completes user names after a tilde
run PS1='$ ' bb hush
sleep 0.3
type ls ~roo
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush tab completion in a quoted word and after a pipe
$ touch quote_me
run PS1='$ ' bb hush
sleep 0.3
type echo x | cat quo
keys Tab
snap
keys C-c
type echo "quo
keys Tab
snap
keys C-c
type exit
keys Enter
wait
## hush Ctrl-C at the prompt
run PS1='$ ' bb hush
sleep 0.3
type echo not run
keys C-c
snap
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush Ctrl-C on an empty line sets the status
run PS1='$ ' bb hush
sleep 0.3
keys C-c
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush Ctrl-C in a running command
run PS1='$ ' bb hush
sleep 0.3
type sleep 30
keys Enter
sleep 0.5
keys C-c
sleep 0.5
snap
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush Ctrl-C in a running loop and a pipeline
run PS1='$ ' bb hush
sleep 0.3
type while true; do sleep 1; done
keys Enter
sleep 0.5
keys C-c
sleep 0.5
snap
type sleep 30 | cat
keys Enter
sleep 0.5
keys C-c
sleep 0.5
snap
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush trap on INT runs at the prompt and in a command
run PS1='$ ' bb hush
sleep 0.3
type trap 'echo got INT' INT
keys Enter
keys C-c
snap
type sleep 30
keys Enter
sleep 0.5
keys C-c
sleep 0.5
snap
type exit
keys Enter
wait
## hush a signal at the prompt redraws it
run PS1='$ ' bb hush
sleep 0.3
type trap 'echo got USR1' USR1
keys Enter
type { (sleep 0.3; kill -USR1 $$) & }
keys Enter
sleep 0.8
snap
type exit
keys Enter
wait
## hush Ctrl-D at the prompt exits
run PS1='$ ' bb hush
sleep 0.3
type echo bye
keys Enter
keys C-d
wait
## hush Ctrl-D deletes a character when the line is not empty
run PS1='$ ' bb hush
sleep 0.3
type echo abc
keys Home Right Right Right Right Right C-d
snap
keys Enter
type exit
keys Enter
wait
## hush Ctrl-Z, jobs, bg and fg
run PS1='$ ' bb hush
sleep 0.3
type sleep 30
keys Enter
sleep 0.4
keys C-z
sleep 0.2
keys C-l
sleep 0.4
snap
type jobs
keys Enter
snap
type bg
keys Enter
snap
type jobs
keys Enter
snap
type fg
keys Enter
sleep 0.4
keys C-c
sleep 0.4
snap
type exit
keys Enter
wait
## hush background job messages
run PS1='$ ' bb hush
sleep 0.3
type sleep 0.3 &
keys Enter
sleep 0.2
keys C-l
snap
sleep 0.8
keys Enter
snap
type false &
keys Enter
sleep 0.2
keys C-l
sleep 0.5
keys Enter
snap
type sleep 30 &
keys Enter
sleep 0.2
keys C-l
type kill $!
keys Enter
sleep 0.4
keys Enter
snap
type exit
keys Enter
wait
## hush exit with stopped jobs warns once
run PS1='$ ' bb hush
sleep 0.3
type sleep 30
keys Enter
sleep 0.4
keys C-z
sleep 0.2
keys C-l
sleep 0.4
type exit
keys Enter
snap
type exit
keys Enter
wait
## hush Ctrl-D with stopped jobs warns once
run PS1='$ ' bb hush
sleep 0.3
type sleep 30
keys Enter
sleep 0.4
keys C-z
sleep 0.2
keys C-l
sleep 0.4
keys C-d
snap
keys C-d
wait
## hush syntax error and not found messages at the prompt
run PS1='$ ' bb hush
sleep 0.3
type echo (
keys Enter
snap
type nosuchcmd
keys Enter
snap
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush prints the prompt and the here document prompt
run PS1='$ ' PS2='> ' bb hush
sleep 0.3
type cat <<EOF
keys Enter
type line one
keys Enter
snap
type EOF
keys Enter
snap
type exit
keys Enter
wait
## hush multi-line editing wraps past the right margin
run PS1='$ ' bb hush
sleep 0.3
type echo 0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789
snap
keys Home
snap
keys C-e C-a C-k
snap
keys C-c
type exit
keys Enter
wait
## hush clear screen with C-l
run PS1='$ ' bb hush
sleep 0.3
type echo before
keys Enter
type typed
keys C-l
snap
keys C-c
type exit
keys Enter
wait
## hush set -o and the interactive options
run PS1='$ ' bb hush
sleep 0.3
type echo $-
keys Enter
type set -o | head -4
keys Enter
snap
type exit
keys Enter
wait
## hush login shell reads the profile
$ printf 'echo profile ran\n' > .profile
run PS1='$ ' bb hush -l
sleep 0.3
snap
type exit
keys Enter
wait
## hush read builtin prompts and reads from the terminal
run PS1='$ ' bb hush
sleep 0.3
type read -p 'name? ' v; echo "got $v"
keys Enter
sleep 0.2
type zed
keys Enter
snap
type exit
keys Enter
wait
## hush read -t times out and read -s hides input
run PS1='$ ' bb hush
sleep 0.3
type read -t 1 v; echo "rc=$?"
keys Enter
sleep 1.5
snap
type read -s pw; echo "[$pw]"
keys Enter
type secret
keys Enter
snap
type exit
keys Enter
wait
## hush recovers from a syntax error and keeps its variables
run PS1='$ ' bb hush
sleep 0.3
type x=kept; echo ok
keys Enter
type if then fi; echo skipped
keys Enter
type echo $x again
keys Enter
snap
type exit
keys Enter
wait
## hush compound commands are continued with PS2
run PS1='$ ' PS2='.. ' bb hush
sleep 0.3
type for i in 1 2; do
keys Enter
type echo $i
keys Enter
type done
keys Enter
snap
type f() { echo in f; }
keys Enter
type f
keys Enter
snap
type exit 4
keys Enter
wait
## hush interactive exit status and the exit builtin
run PS1='$ ' bb hush
sleep 0.3
type false
keys Enter
type echo $?
keys Enter
snap
type exit
keys Enter
wait
## hush -c with an interactive terminal is not interactive
run bb hush -c 'echo $-; [ -t 0 ] && echo tty'
wait
## hush window resize redraws the edited line
run PS1='$ ' bb hush
sleep 0.3
type echo abcdefghijklmnopqrstuvwxyz
resize 50x20
sleep 0.4
snap
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait
## hush Ctrl-C interrupts the read builtin
run PS1='$ ' bb hush
sleep 0.3
type trap 'echo got INT' INT
keys Enter
type read x
keys Enter
sleep 0.4
keys C-c
sleep 0.4
snap
type echo rc=$?
keys Enter
snap
type exit
keys Enter
wait
