## unzip overwrite prompt: yes
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); z.writestr(zipfile.ZipInfo('a.txt', (2001, 2, 3, 4, 5, 6)), 'new\n'); z.close()"; printf 'old\n' > a.txt
run bb unzip t.zip
sleep 0.3
snap
type y
keys Enter
wait
## unzip overwrite prompt: no
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); z.writestr(zipfile.ZipInfo('a.txt', (2001, 2, 3, 4, 5, 6)), 'new\n'); z.close()"; printf 'old\n' > a.txt
run bb unzip t.zip
sleep 0.3
type n
keys Enter
wait
## unzip overwrite prompt: invalid answer asks again
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); z.writestr(zipfile.ZipInfo('a.txt', (2001, 2, 3, 4, 5, 6)), 'new\n'); z.close()"; printf 'old\n' > a.txt
run bb unzip t.zip
sleep 0.3
type q
keys Enter
sleep 0.3
snap
type y
keys Enter
wait
## unzip overwrite prompt: rename
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); z.writestr(zipfile.ZipInfo('a.txt', (2001, 2, 3, 4, 5, 6)), 'new\n'); z.close()"; printf 'old\n' > a.txt
run bb unzip t.zip
sleep 0.3
type r
keys Enter
sleep 0.3
snap
type renamed.txt
keys Enter
wait
## unzip overwrite prompt: All and None with several files
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); [z.writestr(zipfile.ZipInfo(n, (2001, 2, 3, 4, 5, 6)), 'new\n') for n in ('a', 'b', 'c')]; z.close()"; printf 'old\n' > a; printf 'old\n' > b; printf 'old\n' > c
run bb unzip t.zip
sleep 0.3
type n
keys Enter
sleep 0.3
type A
keys Enter
wait
## unzip prompt interrupted by end of input
$ python3 -c "import zipfile; z = zipfile.ZipFile('t.zip', 'w'); z.writestr(zipfile.ZipInfo('a.txt', (2001, 2, 3, 4, 5, 6)), 'new\n'); z.close()"; printf 'old\n' > a.txt
run bb unzip t.zip
sleep 0.3
keys C-d
sleep 0.3
snap
wait
## unzip with no arguments shows usage
run bb unzip
sleep 0.3
snap
wait
