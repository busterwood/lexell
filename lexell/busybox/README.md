# BusyBox for Lexell

A port of [BusyBox](https://busybox.net) 1.39.0.git to Lexell: one
multi-call binary whose applets behave like BusyBox's `defconfig` build,
byte for byte: options, output, messages and exit codes.

    lexell/compiler/out/lxlc busybox/busybox.lxl -O -o busybox
    ./busybox --list
    ./busybox cat -n file
    ./busybox --install -s /some/dir      # links named after each applet

**License.** This directory is a derivative of BusyBox and is licensed under
the GNU General Public License version 2 ([LICENSE](LICENSE)), not under the
Apache License of the rest of the repository. BusyBox is copyrighted by many
authors; see the reference source for its notices.

**Status.** See [STATUS.md](STATUS.md): which applets are ported and how
they are tested.

**Porting and testing.** [PORTING.md](PORTING.md) is the guide: layout,
libbb, the rules of the language that bite, and the three test harnesses:

- `tests/testsuite.sh BINARY [APPLET...]`: BusyBox's own testsuite;
- `tests/difftest.py --bin BINARY [APPLET...]`: side-by-side cases
  (`tests/cases/*.sh`) against the reference BusyBox: stdout, stderr, exit
  status and the files left behind must match;
- `tests/tmuxtest.py --bin BINARY [APPLET...]`: screen tests in tmux for
  interactive applets (`tests/tmux/*.tmux`).

The reference build lives in `~/Work/ref/busybox-dl/busybox` (`make
defconfig && make`); `tools/gen.py usage REFDIR` regenerates the usage texts
from it.
