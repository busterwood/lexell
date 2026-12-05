# fatattr cases. The FAT ioctls exist only on a mounted FAT file system, and mounting needs privileges
# (a user namespace cannot mount vfat from an image), so only the argument handling and the error
# paths are compared: the ioctl always fails here (ENOTTY).
## fatattr without arguments prints usage
bb fatattr 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
## fatattr with only modifiers prints usage
bb fatattr +r 2>&1 | head -4; echo rc=${PIPESTATUS[0]}; bb fatattr -r +a 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
## fatattr -h and --help
bb fatattr --help 2>&1 | head -6; echo rc=${PIPESTATUS[0]}
bb fatattr -h f 2>&1; echo rc=$?
## fatattr lists a file: the ioctl is not supported
touch f; bb fatattr f; echo rc=$?
## fatattr +/- on a file
touch f; bb fatattr +r f; echo rc=$?; bb fatattr -r f; echo rc=$?; bb fatattr +rhsvda f; echo rc=$?; bb fatattr -r+a f; echo rc=$?
## fatattr on a directory
mkdir d; bb fatattr d; echo rc=$?; bb fatattr +h d; echo rc=$?
## fatattr on a missing file
bb fatattr nofile; echo rc=$?; bb fatattr +r nofile; echo rc=$?
## fatattr with an invalid attribute letter
touch f; bb fatattr +z f; echo rc=$?; bb fatattr -z f; echo rc=$?; bb fatattr +rz f; echo rc=$?; bb fatattr +R f; echo rc=$?; bb fatattr -- f; echo rc=$?
## fatattr accepts the NTFS bits 6 and 7 and the space
touch f; bb fatattr +6 f; echo rc=$?; bb fatattr -7 f; echo rc=$?; bb fatattr '+ ' f; echo rc=$?; bb fatattr -67 f; echo rc=$?
## fatattr with a lone - or +
touch f; bb fatattr - f; echo rc=$?; bb fatattr + f; echo rc=$?; bb fatattr - + f; echo rc=$?
## fatattr stops at the first failing file
touch a b; bb fatattr +r nofile a b; echo rc=$?; bb fatattr +r a nofile b; echo rc=$?
## fatattr on several files
touch a b; bb fatattr a b; echo rc=$?
## fatattr on a device and a fifo
mkfifo p; bb fatattr /dev/null; echo rc=$?; timeout 2 bb fatattr -a p </dev/null; echo rc=$?
## fatattr on an unreadable file
touch f; chmod 000 f; bb fatattr f; echo rc=$?; chmod 600 f
## fatattr with an empty argument
touch f; bb fatattr '' f 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb fatattr +r '' ; echo rc=$?
