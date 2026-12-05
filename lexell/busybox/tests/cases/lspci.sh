## lspci default
bb lspci | sort; echo "rc=$?"
## lspci machine format
bb lspci -m | sort
## lspci with driver
bb lspci -k | sort
## lspci machine format with driver
bb lspci -mk | sort
## lspci ignored options
bb lspci -n | sort
## lspci verbose ignored
bb lspci -v | sort
## lspci combined options
bb lspci -mknv | sort
## lspci line shape
bb lspci | sed -E 's/^[^ ]+ Class [0-9a-f]{4}: [0-9a-f]{4}:[0-9a-f]{4}$/DEV/' | sort | uniq -c | sed -E 's/[0-9]+/N/'
## lspci device count matches sysfs
test $(bb lspci | wc -l) -eq $(ls /sys/bus/pci/devices | wc -l) && echo same
## lspci -m line shape
bb lspci -m | sed -E 's/^[^ ]+ "Class [0-9a-f]{4}" "[0-9a-f]{4}" "[0-9a-f]{4}" "[0-9a-f]{4}" "[0-9a-f]{4}"$/DEV/' | sort | uniq -c | sed -E 's/[0-9]+/N/'
## lspci bad option
bb lspci -z; echo "rc=$?"
## lspci extra operands ignored
bb lspci foo | sort | head -3
## lspci --help
bb lspci --help; echo "rc=$?"
## lspci through a closed pipe
bb lspci | head -1 | wc -l
