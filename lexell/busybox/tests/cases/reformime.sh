mask() { sed -E 's/boundary="[0-9-]+"/boundary="B"/; s/^--[0-9]+-[0-9]+-[0-9]+/--B/; s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/'; }
names() { sed -E 's/[0-9]{6,}\.[0-9]+/N.P/g'; }
msg1() { cat <<'M'
From: a@b
Subject: test
Mime-Version: 1.0
Content-Type: multipart/mixed; boundary="XX"

--XX
Content-Type: text/plain; charset=us-ascii
Content-Disposition: inline; filename="a.txt"
Content-Transfer-Encoding: 7bit

line 1
line 2
--YY not boundary
--XX
Content-Type: application/octet-stream
Content-Disposition: inline; filename="b.bin"
Content-Transfer-Encoding: base64

aGVsbG8Kd29ybGQK
--XX
Content-Type: text/plain
Content-Disposition: inline; filename="c.txt"

third part
--XX--
trailing junk
M
}
msg2() { cat <<'M'
Content-Type: multipart/mixed; boundary="OUT"

--OUT
Content-Type: multipart/mixed; boundary="IN"

--IN
Content-Type: text/plain
Content-Disposition: inline; filename="n1.txt"

inner one
--IN--
--OUT
Content-Type: text/plain
Content-Disposition: inline; filename="n2.txt"

outer two
--OUT--
M
}
dump() { for f in "$@"; do echo "-- $(echo $f | names)"; cat -A "$f"; done; }
## reformime -x extracts the sections
msg1 | bb reformime -x out_; echo rc=$?; ls | names
dump out_*; rm -f out_[0-9]*
## reformime accepts CRLF line endings
msg1 | sed 's/$/\r/' | bb reformime -x crlf_; echo rc=$?; dump crlf_*; rm -f crlf_[0-9]*
## reformime -X pipes each section to a program
msg1 > msg; cat > prog.sh <<'EOF'
echo "[$FILENAME|$CONTENT_TYPE|$CHARSET|$ENCODING]" | sed -E 's/[0-9]{6,}\.[0-9]+/N.P/'
cat
echo '<end>'
EOF
bb reformime -X -- sh prog.sh < msg; echo rc=$?
## reformime -X returns the status of the program plus 20
printf 'Content-Type: text/plain; filename="x.txt"\n\nz\n' > one
bb reformime -X -- sh -c 'cat >/dev/null; exit 3' < one; echo rc=$?
bb reformime -X -- sh -c 'cat >/dev/null; kill -9 $$' < one; echo rc=$?
bb reformime -X -- /nonexistent/prog < one; echo rc=$?
## reformime -X with a program that cannot run loses buffered input
msg1 > msg; bb reformime -X -- /nonexistent/prog < msg; echo rc=$?
## reformime nested multipart/mixed
msg2 | bb reformime -x n_; echo rc=$?; dump n_*
## reformime other multipart types and missing boundary
printf 'Content-Type: multipart/alternative; boundary="A"\n\n--A\n\nx\n--A--\n' | bb reformime -x a_; echo rc=$?
printf 'Content-Type: multipart/mixed\n\n--A\n\nx\n' | bb reformime -x a_; echo rc=$?
## reformime unsupported encoding
printf 'Content-Type: text/plain; filename="q.txt"\nContent-Transfer-Encoding: quoted-printable\n\nx=3D\n' | bb reformime -x a_; echo rc=$?; ls
## reformime message without headers or with an empty input
printf 'Subject: only\n\nbody\n' | bb reformime -x p_; echo rc=$?; ls | names; rm -f p_*
bb reformime -x e_ < /dev/null; echo rc=$?
printf '\n\n' | bb reformime -x e_; echo rc=$?; ls e_* 2>&1 | head -2
## reformime base64 errors
printf 'Content-Type: text/plain; filename="bb.txt"\nContent-Transfer-Encoding: base64\n\naGVsbG8\n-\n' | bb reformime -x b_; echo rc=$?; cat b_bb.txt; echo
printf 'Content-Type: text/plain; filename="bt.txt"\nContent-Transfer-Encoding: base64\n\naGVsb\n' | bb reformime -x b_; echo rc=$?
## reformime prefix with a directory and an unwritable file
printf 'Content-Type: text/plain; filename="up.txt"\n\nz\n' | bb reformime -x sub/; echo rc=$?
mkdir sub; printf 'Content-Type: text/plain; filename="up2.txt"\n\nz\n' | bb reformime -x sub/; echo rc=$?; ls sub
## reformime ignores the other options
printf 'Content-Type: text/plain; filename="o.txt"\n\nz\n' | bb reformime -x oo_ -d -e -i; echo rc=$?; ls
## reformime keeps the first 31 tokens of the header
printf 'Content-Type: text/plain; a=1; b=2; c=3; d=4; e=5; f=6; g=7; h=8; i=9; j=10; k=11; l=12; m=13; n=14; o=15; p=16; q=17; r=18; s=19; t=20; filename="late.txt"; u=21\n\nz\n' | bb reformime -x many_; ls | names; rm -f many_*
## reformime usage and exclusive options
bb reformime -x a -X b </dev/null 2>&1 | mask | head -3; bb reformime --help 2>&1 | mask | head -9
