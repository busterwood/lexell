## man formats a page found through MANPATH
mkdir -p m/man1; printf '.TH FOO 1\n.SH NAME\nfoo \\- a test\n.SH DESCRIPTION\nHello world.\n' > m/man1/foo.1; MANPATH=$PWD/m bb man foo; echo "rc=$?"
## man -w prints the path
mkdir -p m/man1; : > m/man1/foo.1; MANPATH=$PWD/m bb man -w foo | sed "s|$PWD|CASE|"
## man -w with all matches
mkdir -p m/man1 m/man3; : > m/man1/foo.1; : > m/man3/foo.3; MANPATH=$PWD/m bb man -a -w foo | sed "s|$PWD|CASE|"
## man -w without -a stops at the first
mkdir -p m/man1 m/man3; : > m/man1/foo.1; : > m/man3/foo.3; MANPATH=$PWD/m bb man -w foo | sed "s|$PWD|CASE|"
## man section argument
mkdir -p m/man1 m/man3; : > m/man1/foo.1; : > m/man3/foo.3; MANPATH=$PWD/m bb man -w 3 foo | sed "s|$PWD|CASE|"
## man name with a section extension
mkdir -p m/man1 m/man3; : > m/man1/foo.1; : > m/man3/foo.3; MANPATH=$PWD/m bb man -w foo.3 | sed "s|$PWD|CASE|"
## man unknown section is part of the name
mkdir -p m/man1; : > m/man1/foo.1; MANPATH=$PWD/m bb man -w 9 foo; echo "rc=$?"
## man page not found
mkdir -p m/man1; MANPATH=$PWD/m bb man nosuch; echo "rc=$?"
## man several pages one missing
mkdir -p m/man1; : > m/man1/foo.1; MANPATH=$PWD/m bb man -w foo nosuch; echo "rc=$?"
## man page given as a path
printf '.TH X 1\n.SH NAME\nx \\- y\n' > x.1; bb man ./x.1; echo "rc=$?"
## man path that does not exist
bb man ./nonexistent.1; echo "rc=$?"
## man pre-formatted cat page
mkdir -p m/cat1; printf 'preformatted text\n' > m/cat1/pre.1; MANPATH=$PWD/m bb man pre
## man cat page wins over the man page
mkdir -p m/cat1 m/man1; printf 'CAT\n' > m/cat1/z.1; printf '.TH Z 1\n.SH NAME\nz \\- MAN\n' > m/man1/z.1; MANPATH=$PWD/m bb man z
## man compressed page
mkdir -p m/man1; printf '.TH G 1\n.SH NAME\ng \\- gz\n' | gzip -c > m/man1/g.1.gz; MANPATH=$PWD/m bb man g
## man bzip2 page
mkdir -p m/man1; printf '.TH B 1\n.SH NAME\nb \\- bz\n' | bzip2 -c > m/man1/b.1.bz2; MANPATH=$PWD/m bb man b
## man xz page
mkdir -p m/man1; printf '.TH X 1\n.SH NAME\nx \\- xz\n' | xz -c > m/man1/x.1.xz; MANPATH=$PWD/m bb man x
## man -w for a compressed page
mkdir -p m/man1; : | gzip -c > m/man1/g.1.gz; MANPATH=$PWD/m bb man -w g | sed "s|$PWD|CASE|"
## man link page
mkdir -p m/man1 m/man3; printf '.TH T 1\n.SH NAME\nt \\- target\n' > m/man1/t.1; printf '.so man1/t.1\n' > m/man3/l.3; MANPATH=$PWD/m bb man l
## man link with a path below the directory
mkdir -p m/man1 m/man3; printf '.TH T 1\n.SH NAME\nt \\- target\n' > m/man1/t.1; printf '.so t.1\n' > m/man1/l.1; MANPATH=$PWD/m bb man l
## man link to a missing page shows the link
mkdir -p m/man3; printf '.so man1/none.1\n' > m/man3/l.3; MANPATH=$PWD/m bb man l
## man link loop
mkdir -p m/man1; printf '.so a.1\n' > m/man1/a.1; MANPATH=$PWD/m bb man a | head -3; echo "rc=$?"
## man several MANPATH directories
mkdir -p m1/man1 m2/man1; : > m1/man1/a.1; : > m2/man1/b.1; MANPATH=$PWD/m1:$PWD/m2 bb man -w a b | sed "s|$PWD|CASE|"
## man MANPATH with empty elements
mkdir -p m/man1; : > m/man1/a.1; MANPATH=::$PWD/m:: bb man -w a | sed "s|$PWD|CASE|"
## man MANPATH duplicates
mkdir -p m/man1; : > m/man1/a.1; MANPATH=$PWD/m:$PWD/m bb man -a -w a | sed "s|$PWD|CASE|"
## man PAGER is used
mkdir -p m/cat1; printf 'text\n' > m/cat1/p.1; MANPATH=$PWD/m PAGER='tr a-z A-Z' bb man p
## man MANPAGER wins over PAGER
mkdir -p m/cat1; printf 'text\n' > m/cat1/p.1; MANPATH=$PWD/m MANPAGER='sed s/t/T/g' PAGER='tr a-z A-Z' bb man p
## man no arguments
bb man; echo "rc=$?"
## man bad option
bb man -z foo; echo "rc=$?"
## man options after the name
bb man -w foo -a 2>&1 | head -2; echo "rc=$?"
## man --help
bb man --help; echo "rc=$?"
## man section only
bb man 1; echo "rc=$?"
## man unreadable page
mkdir -p m/man1; : > m/man1/u.1; chmod 000 m/man1/u.1; MANPATH=$PWD/m bb man -w u; echo "rc=$?"; chmod 644 m/man1/u.1
## man section list order
mkdir -p m/man1 m/man2 m/man8; : > m/man8/s.8; : > m/man2/s.2; MANPATH=$PWD/m bb man -a -w s | sed "s|$PWD|CASE|"
## man section 1p
mkdir -p m/man1p; : > m/man1p/q.1p; MANPATH=$PWD/m bb man -w q | sed "s|$PWD|CASE|"
