# a fake /sys/bus/scsi/devices tree: scsi_dev NAME VENDOR TYPE MODEL REV
scsi_dev() {
    mkdir -p "tree/bus/scsi/devices/$1"
    printf '%s' "$2" > "tree/bus/scsi/devices/$1/vendor"
    printf '%s' "$3" > "tree/bus/scsi/devices/$1/type"
    printf '%s' "$4" > "tree/bus/scsi/devices/$1/model"
    printf '%s' "$5" > "tree/bus/scsi/devices/$1/rev"
}
# mount the tree at /sys in a private mount namespace and run lsscsi
run_lsscsi() {
    unshare -rm sh -c 'mount -t tmpfs t /sys && cp -r tree/* /sys/ && "$BB_LINKS/lsscsi"; echo "rc=$?"'
}

## lsscsi lists one disk
scsi_dev 0:0:0:0 'ATA     ' '0' 'ST1000DM003     ' 'CC29'
run_lsscsi
## lsscsi device types, including the table's early end
scsi_dev 0:0:0:0 V 0 M R
scsi_dev 0:0:0:1 V 1 M R
scsi_dev 0:0:0:2 V 2 M R
scsi_dev 0:0:0:3 V 3 M R
scsi_dev 0:0:0:4 V 4 M R
scsi_dev 0:0:0:5 V 5 M R
scsi_dev 0:0:0:6 V 6 M R
scsi_dev 0:0:0:12 V 12 M R
scsi_dev 0:0:0:31 V 31 M R
scsi_dev 0:0:0:32 V 32 M R
run_lsscsi
## lsscsi trims vendor, model and rev
scsi_dev 0:0:0:0 '  ATA  ' ' 0 ' $'model\n' $'\t rev \t'
run_lsscsi
## lsscsi: missing attribute files
mkdir -p tree/bus/scsi/devices/1:0:0:0
run_lsscsi
## lsscsi: a non-numeric type
scsi_dev 2:0:0:0 V abc M R
run_lsscsi
## lsscsi: type with leading zeros
scsi_dev 2:0:0:0 V 007 M R
run_lsscsi
## lsscsi: type with a leading plus
scsi_dev 2:0:0:0 V +2 M R
run_lsscsi
## lsscsi: a negative type
scsi_dev 2:0:0:0 V -1 M R
run_lsscsi
## lsscsi: type with a trailing character
scsi_dev 2:0:0:0 V 2x M R
run_lsscsi
## lsscsi: an empty type file
scsi_dev 2:0:0:0 V '' M R
run_lsscsi
## lsscsi: a long vendor exhausts the shared buffer
scsi_dev 2:0:0:0 "$(printf 'V%.0s' $(seq 1 250))" 0 M R
run_lsscsi
## lsscsi: a very long type is cut at the buffer end
scsi_dev 2:0:0:0 V "$(printf '1%.0s' $(seq 1 300))" M R
run_lsscsi
## lsscsi: names without a colon or not starting with a digit are skipped
scsi_dev 2:0:0:0 V 0 M R
mkdir -p tree/bus/scsi/devices/nocolon tree/bus/scsi/devices/x:0:0:0
run_lsscsi
## lsscsi: a regular file in place of a device directory is skipped
scsi_dev 2:0:0:0 V 0 M R
: > tree/bus/scsi/devices/9:0:0:0
run_lsscsi
## lsscsi: a vendor that is a directory reads as empty
scsi_dev 2:0:0:0 V 0 M R
rm tree/bus/scsi/devices/2:0:0:0/vendor
mkdir tree/bus/scsi/devices/2:0:0:0/vendor
run_lsscsi
## lsscsi: no devices at all
mkdir -p tree/bus/scsi/devices
run_lsscsi
## lsscsi: no /sys/bus/scsi/devices
unshare -rm sh -c 'mount -t tmpfs t /sys && "$BB_LINKS/lsscsi"; echo "rc=$?"'
## lsscsi ignores operands
scsi_dev 2:0:0:0 V 0 M R
unshare -rm sh -c 'mount -t tmpfs t /sys && cp -r tree/* /sys/ && "$BB_LINKS/lsscsi" ignored; echo "rc=$?"'
## lsscsi --help
bb lsscsi --help; echo "rc=$?"
