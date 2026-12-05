## fdisk prompt: print and quit
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
snap
type p
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: menu
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type m
keys Enter
sleep 0.3
snap
keys Enter
type q
keys Enter
wait

## fdisk prompt: backspace and cursor keys edit the line
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type pz
keys BSpace
snap
keys Enter
type xq
keys Left Left
type p
snap
keys Home
snap
keys End
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: Ctrl-U Ctrl-W Delete
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type hello world
keys C-w
snap
keys C-u
type pp
keys Left Delete
snap
keys Enter
sleep 0.3
type q
keys Enter
wait

## fdisk prompt: Ctrl-D at an empty prompt leaves
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
keys C-d
sleep 0.3
snap
wait

## fdisk prompt: Ctrl-D with text deletes a character
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type pq
keys Left C-d
snap
keys Enter
sleep 0.3
type q
keys Enter
wait

## fdisk prompt: Ctrl-C leaves
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type p
keys C-c
sleep 0.3
snap
wait

## fdisk prompt: create a partition with the defaults
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type n
keys Enter
sleep 0.2
type p
keys Enter
sleep 0.2
type 1
keys Enter
sleep 0.2
snap
keys Enter
sleep 0.2
type +5M
keys Enter
sleep 0.2
type p
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: answers with invalid numbers
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type n
keys Enter
type p
keys Enter
type 9
keys Enter
sleep 0.3
snap
type x
keys Enter
type 1
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: unknown commands
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type Z
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: expert mode
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type x
keys Enter
sleep 0.2
type m
keys Enter
sleep 0.3
snap
type p
keys Enter
sleep 0.2
snap
type r
keys Enter
type q
keys Enter
wait

## fdisk prompt: write the table
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type n
keys Enter
type p
keys Enter
type 1
keys Enter
keys Enter
type +1M
keys Enter
sleep 0.2
type w
keys Enter
sleep 1.8
snap
wait

## fdisk prompt: long line scrolls
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
snap
keys BSpace
snap
keys Enter
sleep 0.3
snap
type q
keys Enter
wait

## fdisk prompt: type listing and hex prompt
$ truncate -s 20M img
run bb fdisk img
sleep 0.4
type n
keys Enter
type p
keys Enter
type 1
keys Enter
keys Enter
type +1M
keys Enter
type t
keys Enter
sleep 0.2
type L
keys Enter
sleep 0.3
snap
type 82
keys Enter
sleep 0.2
type q
keys Enter
wait

## fdisk -l and -s on a tty
$ truncate -s 20M img
run bb fdisk -l img; bb fdisk -s img
sleep 0.5
snap
wait
