# mkfs.vfat / mkdosfs cases: the volume ID (time ^ pid) in the boot sector and its FAT32 backup is zeroed by the
# python3 helper `fmask`, and in the -v output by sed. `mv` is a local helper (stdout, then stderr, rc first).
## mkfs.vfat -v on a 2K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 2048 img
mv -v img; fmask img
## mkfs.vfat -v on a 4K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 4096 img
mv -v img; fmask img
## mkfs.vfat -v on a 16K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 16384 img
mv -v img; fmask img
## mkfs.vfat -v on a 64K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 65536 img
mv -v img; fmask img
## mkfs.vfat -v on a 360K floppy image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 368640 img
mv -v img; fmask img
## mkfs.vfat -v on a 361K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 369664 img
mv -v img; fmask img
## mkfs.vfat -v on a 720K floppy image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 737280 img
mv -v img; fmask img
## mkfs.vfat -v on a 721K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 738304 img
mv -v img; fmask img
## mkfs.vfat -v on a 1200K floppy image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1228800 img
mv -v img; fmask img
## mkfs.vfat -v on a 1201K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1229824 img
mv -v img; fmask img
## mkfs.vfat -v on a 1440K floppy image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1474560 img
mv -v img; fmask img
## mkfs.vfat -v on a 2880K floppy image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 2949120 img
mv -v img; fmask img
## mkfs.vfat -v on a 1500K image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1536000 img
mv -v img; fmask img
## mkfs.vfat -v on a 3M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 3145728 img
mv -v img; fmask img
## mkfs.vfat -v on a 8M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v img; fmask img
## mkfs.vfat -v on a 20M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 20971520 img
mv -v img; fmask img
## mkfs.vfat -v on a 33M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 34603008 img
mv -v img; fmask img
## mkfs.vfat -v on a 100M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 104857600 img
mv -v img; fmask img
## mkfs.vfat -v on a 270M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 283115520 img
mv -v img; fmask img
## mkfs.vfat -v on a 600M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 629145600 img
mv -v img; fmask img
## mkdosfs -F 32 on a 40M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 img; fmask img
bb mkdosfs -F 32 -n X img2 2>/dev/null; truncate -s 40M img2; bb mkdosfs -F32 img2 2>/dev/null; echo $?; fmask img2
## mkdosfs -F 32 on a 300M image [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 314572800 img
mv -v -F 32 img; fmask img
bb mkdosfs -F 32 -n X img2 2>/dev/null; truncate -s 40M img2; bb mkdosfs -F32 img2 2>/dev/null; echo $?; fmask img2
## mkfs.vfat -v -F 12 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 12 img; fmask img
## mkfs.vfat -v -F 12 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 12 img; fmask img
## mkfs.vfat -v -F 12 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 12 img; fmask img
## mkfs.vfat -v -F 16 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 16 img; fmask img
## mkfs.vfat -v -F 16 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 16 img; fmask img
## mkfs.vfat -v -F 16 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 16 img; fmask img
## mkfs.vfat -v -F 32 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 img; fmask img
## mkfs.vfat -v -F 32 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 img; fmask img
## mkfs.vfat -v -F 32 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 img; fmask img
## mkfs.vfat -v -F 8 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 8 img; fmask img
## mkfs.vfat -v -F 8 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 8 img; fmask img
## mkfs.vfat -v -F 8 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 8 img; fmask img
## mkfs.vfat -v -F x on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F x img; fmask img
## mkfs.vfat -v -F x on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F x img; fmask img
## mkfs.vfat -v -F x on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F x img; fmask img
## mkfs.vfat -v -F "" on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F "" img; fmask img
## mkfs.vfat -v -F "" on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F "" img; fmask img
## mkfs.vfat -v -F "" on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F "" img; fmask img
## mkfs.vfat -v -s 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 1 img; fmask img
## mkfs.vfat -v -s 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 1 img; fmask img
## mkfs.vfat -v -s 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 1 img; fmask img
## mkfs.vfat -v -s 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 2 img; fmask img
## mkfs.vfat -v -s 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 2 img; fmask img
## mkfs.vfat -v -s 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 2 img; fmask img
## mkfs.vfat -v -s 4 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 4 img; fmask img
## mkfs.vfat -v -s 4 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 4 img; fmask img
## mkfs.vfat -v -s 4 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 4 img; fmask img
## mkfs.vfat -v -s 64 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 64 img; fmask img
## mkfs.vfat -v -s 64 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 64 img; fmask img
## mkfs.vfat -v -s 64 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 64 img; fmask img
## mkfs.vfat -v -s 128 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 128 img; fmask img
## mkfs.vfat -v -s 128 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 128 img; fmask img
## mkfs.vfat -v -s 128 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 128 img; fmask img
## mkfs.vfat -v -s 3 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 3 img; fmask img
## mkfs.vfat -v -s 3 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 3 img; fmask img
## mkfs.vfat -v -s 3 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 3 img; fmask img
## mkfs.vfat -v -s 256 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 256 img; fmask img
## mkfs.vfat -v -s 256 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 256 img; fmask img
## mkfs.vfat -v -s 256 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 256 img; fmask img
## mkfs.vfat -v -s 0x4 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 0x4 img; fmask img
## mkfs.vfat -v -s 0x4 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 0x4 img; fmask img
## mkfs.vfat -v -s 0x4 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 0x4 img; fmask img
## mkfs.vfat -v -s 0 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -s 0 img; fmask img
## mkfs.vfat -v -s 0 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -s 0 img; fmask img
## mkfs.vfat -v -s 0 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -s 0 img; fmask img
## mkfs.vfat -v -S 512 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 512 img; fmask img
## mkfs.vfat -v -S 512 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 512 img; fmask img
## mkfs.vfat -v -S 512 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 512 img; fmask img
## mkfs.vfat -v -S 1024 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 1024 img; fmask img
## mkfs.vfat -v -S 1024 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 1024 img; fmask img
## mkfs.vfat -v -S 1024 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 1024 img; fmask img
## mkfs.vfat -v -S 2048 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 2048 img; fmask img
## mkfs.vfat -v -S 2048 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 2048 img; fmask img
## mkfs.vfat -v -S 2048 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 2048 img; fmask img
## mkfs.vfat -v -S 4096 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 4096 img; fmask img
## mkfs.vfat -v -S 4096 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 4096 img; fmask img
## mkfs.vfat -v -S 4096 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 4096 img; fmask img
## mkfs.vfat -v -S 256 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 256 img; fmask img
## mkfs.vfat -v -S 256 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 256 img; fmask img
## mkfs.vfat -v -S 256 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 256 img; fmask img
## mkfs.vfat -v -S 0x8000 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 0x8000 img; fmask img
## mkfs.vfat -v -S 0x8000 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 0x8000 img; fmask img
## mkfs.vfat -v -S 0x8000 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 0x8000 img; fmask img
## mkfs.vfat -v -S 0x10000 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 0x10000 img; fmask img
## mkfs.vfat -v -S 0x10000 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 0x10000 img; fmask img
## mkfs.vfat -v -S 0x10000 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 0x10000 img; fmask img
## mkfs.vfat -v -S 100 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -S 100 img; fmask img
## mkfs.vfat -v -S 100 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -S 100 img; fmask img
## mkfs.vfat -v -S 100 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -S 100 img; fmask img
## mkfs.vfat -v -R 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 1 img; fmask img
## mkfs.vfat -v -R 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 1 img; fmask img
## mkfs.vfat -v -R 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 1 img; fmask img
## mkfs.vfat -v -R 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 2 img; fmask img
## mkfs.vfat -v -R 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 2 img; fmask img
## mkfs.vfat -v -R 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 2 img; fmask img
## mkfs.vfat -v -R 3 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 3 img; fmask img
## mkfs.vfat -v -R 3 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 3 img; fmask img
## mkfs.vfat -v -R 3 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 3 img; fmask img
## mkfs.vfat -v -R 0 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 0 img; fmask img
## mkfs.vfat -v -R 0 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 0 img; fmask img
## mkfs.vfat -v -R 0 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 0 img; fmask img
## mkfs.vfat -v -R 70000 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 70000 img; fmask img
## mkfs.vfat -v -R 70000 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 70000 img; fmask img
## mkfs.vfat -v -R 70000 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 70000 img; fmask img
## mkfs.vfat -v -R 65535 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -R 65535 img; fmask img
## mkfs.vfat -v -R 65535 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -R 65535 img; fmask img
## mkfs.vfat -v -R 65535 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -R 65535 img; fmask img
## mkfs.vfat -v -b 0 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 0 img; fmask img
## mkfs.vfat -v -b 0 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 0 img; fmask img
## mkfs.vfat -v -b 0 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 0 img; fmask img
## mkfs.vfat -v -b 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 1 img; fmask img
## mkfs.vfat -v -b 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 1 img; fmask img
## mkfs.vfat -v -b 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 1 img; fmask img
## mkfs.vfat -v -b 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 2 img; fmask img
## mkfs.vfat -v -b 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 2 img; fmask img
## mkfs.vfat -v -b 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 2 img; fmask img
## mkfs.vfat -v -b 30 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 30 img; fmask img
## mkfs.vfat -v -b 30 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 30 img; fmask img
## mkfs.vfat -v -b 30 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 30 img; fmask img
## mkfs.vfat -v -b 31 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 31 img; fmask img
## mkfs.vfat -v -b 31 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 31 img; fmask img
## mkfs.vfat -v -b 31 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 31 img; fmask img
## mkfs.vfat -v -b 32 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -b 32 img; fmask img
## mkfs.vfat -v -b 32 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -b 32 img; fmask img
## mkfs.vfat -v -b 32 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -b 32 img; fmask img
## mkfs.vfat -v -n hello on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n hello img; fmask img
## mkfs.vfat -v -n hello on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n hello img; fmask img
## mkfs.vfat -v -n hello on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n hello img; fmask img
## mkfs.vfat -v -n "NO NAME" on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n "NO NAME" img; fmask img
## mkfs.vfat -v -n "NO NAME" on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n "NO NAME" img; fmask img
## mkfs.vfat -v -n "NO NAME" on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n "NO NAME" img; fmask img
## mkfs.vfat -v -n "NO NAME    " on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n "NO NAME    " img; fmask img
## mkfs.vfat -v -n "NO NAME    " on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n "NO NAME    " img; fmask img
## mkfs.vfat -v -n "NO NAME    " on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n "NO NAME    " img; fmask img
## mkfs.vfat -v -n "a very long label name" on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n "a very long label name" img; fmask img
## mkfs.vfat -v -n "a very long label name" on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n "a very long label name" img; fmask img
## mkfs.vfat -v -n "a very long label name" on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n "a very long label name" img; fmask img
## mkfs.vfat -v -n "" on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n "" img; fmask img
## mkfs.vfat -v -n "" on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n "" img; fmask img
## mkfs.vfat -v -n "" on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n "" img; fmask img
## mkfs.vfat -v -n "ünï" on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -n "ünï" img; fmask img
## mkfs.vfat -v -n "ünï" on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -n "ünï" img; fmask img
## mkfs.vfat -v -n "ünï" on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -n "ünï" img; fmask img
## mkfs.vfat -v -a on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -a img; fmask img
## mkfs.vfat -v -a on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -a img; fmask img
## mkfs.vfat -v -a on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -a img; fmask img
## mkfs.vfat -v -c on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -c img; fmask img
## mkfs.vfat -v -c on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -c img; fmask img
## mkfs.vfat -v -c on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -c img; fmask img
## mkfs.vfat -v -I on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -I img; fmask img
## mkfs.vfat -v -I on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -I img; fmask img
## mkfs.vfat -v -I on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -I img; fmask img
## mkfs.vfat -v -f 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -f 1 img; fmask img
## mkfs.vfat -v -f 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -f 1 img; fmask img
## mkfs.vfat -v -f 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -f 1 img; fmask img
## mkfs.vfat -v -h 5 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -h 5 img; fmask img
## mkfs.vfat -v -h 5 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -h 5 img; fmask img
## mkfs.vfat -v -h 5 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -h 5 img; fmask img
## mkfs.vfat -v -i 1234 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -i 1234 img; fmask img
## mkfs.vfat -v -i 1234 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -i 1234 img; fmask img
## mkfs.vfat -v -i 1234 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -i 1234 img; fmask img
## mkfs.vfat -v -l /dev/null on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -l /dev/null img; fmask img
## mkfs.vfat -v -l /dev/null on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -l /dev/null img; fmask img
## mkfs.vfat -v -l /dev/null on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -l /dev/null img; fmask img
## mkfs.vfat -v -m /dev/null on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -m /dev/null img; fmask img
## mkfs.vfat -v -m /dev/null on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -m /dev/null img; fmask img
## mkfs.vfat -v -m /dev/null on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -m /dev/null img; fmask img
## mkfs.vfat -v -r 100 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -r 100 img; fmask img
## mkfs.vfat -v -r 100 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -r 100 img; fmask img
## mkfs.vfat -v -r 100 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -r 100 img; fmask img
## mkfs.vfat -v -F 12 -s 8 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 12 -s 8 img; fmask img
## mkfs.vfat -v -F 12 -s 8 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 12 -s 8 img; fmask img
## mkfs.vfat -v -F 12 -s 8 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 12 -s 8 img; fmask img
## mkfs.vfat -v -F 16 -s 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 16 -s 1 img; fmask img
## mkfs.vfat -v -F 16 -s 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 16 -s 1 img; fmask img
## mkfs.vfat -v -F 16 -s 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 16 -s 1 img; fmask img
## mkfs.vfat -v -F 16 -s 128 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 16 -s 128 img; fmask img
## mkfs.vfat -v -F 16 -s 128 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 16 -s 128 img; fmask img
## mkfs.vfat -v -F 16 -s 128 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 16 -s 128 img; fmask img
## mkfs.vfat -v -F 32 -s 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -s 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -s 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -R 4 -b 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 -R 4 -b 2 img; fmask img
## mkfs.vfat -v -F 32 -R 4 -b 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 -R 4 -b 2 img; fmask img
## mkfs.vfat -v -F 32 -R 4 -b 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 -R 4 -b 2 img; fmask img
## mkfs.vfat -v -F 32 -R 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 -R 2 img; fmask img
## mkfs.vfat -v -F 32 -R 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 -R 2 img; fmask img
## mkfs.vfat -v -F 32 -R 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 -R 2 img; fmask img
## mkfs.vfat -v -F 16 -R 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 16 -R 2 img; fmask img
## mkfs.vfat -v -F 16 -R 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 16 -R 2 img; fmask img
## mkfs.vfat -v -F 16 -R 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 16 -R 2 img; fmask img
## mkfs.vfat -v -F 12 -R 5 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 12 -R 5 img; fmask img
## mkfs.vfat -v -F 12 -R 5 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 12 -R 5 img; fmask img
## mkfs.vfat -v -F 12 -R 5 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 12 -R 5 img; fmask img
## mkfs.vfat -v -F 32 -b 0 -R 3 -s 1 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 -b 0 -R 3 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -b 0 -R 3 -s 1 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 -b 0 -R 3 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -b 0 -R 3 -s 1 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 -b 0 -R 3 -s 1 img; fmask img
## mkfs.vfat -v -F 32 -n LBL -S 4096 -s 2 on a 1M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1048576 img
mv -v -F 32 -n LBL -S 4096 -s 2 img; fmask img
## mkfs.vfat -v -F 32 -n LBL -S 4096 -s 2 on a 8M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8388608 img
mv -v -F 32 -n LBL -S 4096 -s 2 img; fmask img
## mkfs.vfat -v -F 32 -n LBL -S 4096 -s 2 on a 40M image
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 41943040 img
mv -v -F 32 -n LBL -S 4096 -s 2 img; fmask img
## mkfs.vfat size operand extends an empty file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
: > img
mv img 2048; fmask img
mv -v img 4096; fmask img; ls -l img | cut -d" " -f5
## mkfs.vfat size operand on a larger file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 10M img
mv -v img 3000; fmask img
## mkfs.vfat size operand too small
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 10M img
mv img 1; echo; mv img 2; mv img 3
## mkfs.vfat size operand garbage
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 10M img
mv img abc; mv img 12x; mv img -5
## mkfs.vfat -C creates a new file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv -C new 4096; fmask new; ls -l new | cut -d" " -f5
mv -C new 4096; echo again
mv -vC big 40000; fmask big; ls -l big | cut -d" " -f5
## mkfs.vfat -C without a size
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv -C new; ls new
## mkfs.vfat -C with a label
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv -C -n LBL -F 12 new 2000; fmask new
## mkfs.vfat on a missing file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv nonexistent
mv nonexistent 1000
## mkfs.vfat without operands
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv
mv -v
## mkfs.vfat on a directory
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mkdir d
mv d
mv d 1000
## mkfs.vfat on /dev/null needs a size
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv /dev/null
mv /dev/null 1000
## mkfs.vfat on an empty file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
: > img
mv img
mv -v img 0
## mkfs.vfat on a tiny file
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 1k img
mv img
truncate -s 2k img
mv img
truncate -s 4k img
mv img; fmask img
## mkfs.vfat twice gives the same layout
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8M img
mv img; fmask img; cp img first
mv img; fmask img; cmp img first && echo same
rm first
## mkfs.vfat over old data clears the FATs
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 8M img
yes x | head -c 200000 | dd of=img conv=notrunc 2>/dev/null
mv img; fmask img
## mkfs.vfat -C over big sizes keeps the file sparse [timeout=30]
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
mv -C -F 32 sp 600000; fmask sp; du -k sp | cut -f1 | { read k; [ "$k" -lt 3000 ] && echo sparse; }
## mkfs.vfat usage
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
bb mkfs.vfat --help 2>&1 | head -20
## mkdosfs is the same program
MASKPY=$(echo H4sIAAAAAAAC/32Qy26DMBBF9/mK6cqmqZCxg1JRqNRNv6A7wgLIOEKh2LJJSqV+fIdHE1a1JcuPM3PvdfNpjevBf/uNNg4sNN14CEt3uuZRUiQboKEhA2Ox4/YJmNtWLJivQ4945iJ4AU+EDh2WRx4JuZvfGw0tFfkAUogjCSTg8zgSCR0KeMigYochjg9DWbIEatP1TXfBubWS1NHnYohlQsu+gGzk398+lGQTUlm/IKIq4Af4tK0LSFN4ng049OiuePzj8M7pNWf0mFAMOzV6HrWx9UgXcr8OShhF1eGXa3rkZF7Mk93iUun8Y5PBsj5f7KKt5E1bqbX2UrnArxDdG6ykl+fHKfV2svqfFR3WrfHIg80vHOdmSuEBAAA= | base64 -d | gunzip)
fmask() { python3 -c "$MASKPY" "$@"; }
mv() { bb mkfs.vfat "$@" 2>err >out; echo "rc=$?"; cat out; sed 's/volumeID:[0-9a-f]*/volumeID:X/' err; rm -f err out; }
truncate -s 4M img
bb mkdosfs -v -n X img 2>&1 | sed "s/volumeID:[0-9a-f]*/volumeID:X/"; fmask img
