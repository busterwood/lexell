# Programs

## eza

`eza.lxl` implements the common subset of the eza 0.23.3 file lister, with
the same output byte for byte. `eza -?` lists what it does; everything else
is rejected with an error, never silently ignored.

The long view (`-l`) is the full default form: decimal sizes, `-b` binary
prefixes, `-B` bytes, user names from /etc/passwd (`-n` for numeric ids),
dates in the zone of `TZ` (else the system's) with the current-year rule,
`--time-style=long-iso` (and `default`), `-h` header rows (`-lh` is the long
view with a header), and eza's default colours. `--time-style=iso` and the other styles are rejected. The measured
rules are in [../tests/eza/E3-PROBES.md](../tests/eza/E3-PROBES.md).

It is one file. The parts (deduction, entries and sorting, colour, the three
views) share two types, `Opts` and `Entry`, and nothing in them is useful to
another program yet; a split would only add imports and `pub`. What is
general went to the library instead: `cli.parse` for the option grammar,
`paths.lastComponent`/`parentOf`, `fmt.modeString`,
`strings.natcmp`/`natcmpFold`, `errors.osError`/`debugPath`,
`os.users`/`uid`, plus the earlier `fs.readlink`, `fs.Kind`,
`io.isTerminal`, `io.terminalWidth`, `unicode_width.displayWidth`, `strings.lossy`
and the stdout write errors (see [../lib/README.md](../lib/README.md)).

The CLI move has a size cost: `cli` is compiled in whole once `parse` is
referenced, so the native binary grew from 304,296 to 353,328 bytes (+16.1%;
about 41 KB of that is `cli`, the rest the other module moves and keeping the
binary static). Runtime is unchanged: instruction counts over `-l /usr/bin`
and `-T /usr/share` are equal to or below the old binary (the tree walk is
about 8% fewer instructions), because the option parser runs once and the
name order and path helpers no longer allocate per entry. Like `zoxide`, eza
reads `/etc/passwd` and the uid directly rather than through the getpw* calls
in `os`: those would make the native binary dynamically linked.

Build it from `lexell/`:

    compiler/out/lxlc cmd/eza.lxl -o eza             # native x86-64 (default)
    compiler/out/lxlc cmd/eza.lxl --c -o eza         # through C

### Tests

The tests are a golden suite recorded from the real eza 0.23.3, which came
from obo, Lexell's predecessor: the harness [../tests/eza.py](../tests/eza.py)
with its cases, fixtures and goldens in `../tests/eza/`. It builds
`eza.lxl` with `compiler/out/lxlc` and runs every case; `eza_gate.py` runs
it with `--reference=none`:

    python3 cmd/eza_gate.py -j 8                 # native build, all cases
    python3 cmd/eza_gate.py --c -j 8             # C build
    python3 cmd/eza_gate.py --exe ./eza -k tree  # a given binary, some cases

Recording goldens needs a reference; the pinned binary is not present here, so
the goldens of this change were recorded with a cargo build of eza 0.23.3 via
`python3 tests/eza.py --record --force --reference-exe PATH`. Its `--version`
matches VERSION; its sha256 does not (the harness notes this).

Other options go to the harness (`-k PATTERN`, `-x`, `-v`); the reference
defaults to `--reference=none`, so the goldens are the oracle. A full run
takes about 2.5 minutes (`-j 8`), most of it the harness building fixtures.
72 cases are skipped: they need a live eza or a terminal and have no
golden. Our eza runs with `LXL_CHECK=1`, so a leak fails a case.

## cat, wc, sort, head, tail, grep

`cat.lxl`, `wc.lxl`, `sort.lxl`, `head.lxl` and `tail.lxl` are ports of obo's
small tools (`archive/obo/cmd/`): a deliberate subset of GNU coreutils 9.x
with its output, error messages and exit codes. The header comment of each
file lists the options, the edge cases and what is rejected (`cat -nbsET`,
`wc -lwc`, `sort -nru`, `head -n/-c`, `tail -n/-c/-f` and `--lines`/`--bytes`;
every other option, long ones included, is an error as in obo). Each is one
file. Input goes through `io.ChunkReader` in 64 KiB chunks (the reader keeps
the chunk and the unused part of it; `sort` keeps its growing-buffer reader
and `grep` its 128 KiB carry reader), file
metadata through `fs.stat` (`tail -f` tells a file by `dev` and `ino`); no
tool declares an `extern`, and the native builds are static with no libc.
`tail` reads a regular file (also as standard input) backwards from its end,
as GNU does, so `tail -n 5` of a 1 GB file takes 3 ms instead of 1.5 s; a
pipe or a terminal is streamed through a ring of the last lines or bytes.
`sort` keeps obo's radix sorts (the default order and the exact `-n` decimal
order) unchanged.

Build from `lexell/`:

    compiler/out/lxlc cmd/cat.lxl -o cat             # native x86-64 (default)
    compiler/out/lxlc cmd/cat.lxl --c -o cat         # through C

### Tests

[../tests/tools.py](../tests/tools.py) is obo's differential gate with its
cases, models and goldens (`../tests/tools/golden/`): every case runs our tool
and GNU coreutils (from `/usr/bin:/bin`) and compares stdout, stderr and the
exit status, and the `usage` and `writeerror` cases are pinned by own goldens.
`tools_gate.py` runs it:

    python3 cmd/tools_gate.py -j 8                    # native build, GNU reference
    python3 cmd/tools_gate.py --c -j 8                # C build
    python3 cmd/tools_gate.py -j 8 --reference=none   # models and goldens only
    python3 cmd/tools_gate.py --memory                # 16 MiB inputs, leak check

Our tools run with `LXL_CHECK=1`, so a leak fails a case. 523 cases pass for
each build against GNU 9.4 (520 with `--reference=none`), and 346 `grep` cases
against GNU grep 3.11 (869 in all; they have no model or golden, so
`--reference=none` skips them). `--memory` replaces
obo's peak-heap budget (which needed `OBO_STATS`) by a clean exit with no
runtime report on the large-input cases (four for the coreutils, four for `grep`).

| Tool | native (static) | through C |
|---|---:|---:|
| `cat` | 45,904 | 73,840 |
| `wc` | 50,016 | 78,096 |
| `sort` | 115,656 | 111,632 |
| `head` | 50,304 | 74,488 |
| `tail` | 71,056 | 92,768 |
| `grep` | 548,824 | 489,720 |
| `zoxide` | 335,096 | 296,384 |
| `eza` | 353,328 | 305,536 |
| `jq` | 1,163,592 (libc, libm) | 875,280 |
| `cmark` | 342,272 | 453,872 |
| `redis-cli` | 335,776 (libssl, libc) | 292,768 |
| `psql` | 1,450,032 (libssl, libc) | 1,357,328 |

(obo's static binaries were 90 to 119 KB. `grep` is large because it carries
the regex library. `jq` carries the regex and JSON libraries and jq's
builtins, and links libm for its math builtins.)

### grep

`grep.lxl` is a new tool, not an obo port: a GNU grep 3.x subset on
[../lib/regex.lxl](../lib/regex.lxl), tested against GNU grep 3.11. Patterns
are basic (the default, with GNU's `\( \) \{ \} \| \+ \?`), extended (`-E`),
fixed (`-F`) or the library's Perl syntax (`-P`, one pattern). The program
translates a pattern to the library's syntax and compiles it leftmost-longest,
so `-o` prints what GNU prints. Options: `-e -f -i -v -w -x -c -l -L -m -o -q
-s -b -H -h --label -n -Z -A -B -C -NUM -a -I --binary-files -r -R --include
--exclude --exclude-dir --group-separator --no-group-separator`, with GNU's
long names and unique prefixes. Messages, `--` separators, `file:` prefixes and
exit codes (0, 1, 2) are GNU's. A file with a NUL byte is binary: the message
`grep: x: binary file matches` goes to stderr, as in 3.11.

Input is read in 128 KiB chunks and never held whole. When no match can
hold a newline, the regex's lazy DFA runs over a chunk and reports the lines
with a match, a batch at a time; the other lines are never looked at. A
pattern with a rare required literal (`needle` in `needle[0-9]+`) looks for
that literal first. `-w` is one regex (the word with a non-word character or
a line end on each side), so no line is checked twice. A pattern that can
match a newline (`[[:space:]]`) is checked line by line from each match. A
line longer than a chunk is carried to the next one.

Not supported, each with an error or a note in the header comment of the file:
back-references (`\1`, the engine runs in linear time and has none), `--color=always`,
`-T -U -z -d -D`, `--help` text, and a locale (the input is UTF-8; a word is
ASCII letters, digits and `_`; `\<` and `\>` are both `\b`). A file is binary
because of a NUL byte only, never because of an encoding error.

Speed on 100 MB (1.8 million lines) against GNU grep 3.11, in seconds, best
of 5 (GNU, Lexell native, Lexell through C; before is the build at `1c6d06c`):

| Search | GNU | native | C | native before | C before |
|---|---:|---:|---:|---:|---:|
| `needle5007` (a literal) | 0.026 | 0.014 | 0.014 | 0.090 | 0.020 |
| `-c omega` | 0.084 | 0.061 | 0.059 | 0.151 | 0.069 |
| `-v -c omega` | 0.096 | 0.071 | 0.073 | 0.164 | 0.083 |
| `-c '[0-9]*7 alpha'` | 0.070 | 0.015 | 0.015 | 0.352 | 0.231 |
| `-c -E '(alpha\|beta) gamma'` | 0.106 | 0.062 | 0.059 | 0.144 | 0.070 |
| `-c -i NEEDLE` | 0.061 | 0.018 | 0.017 | 0.096 | 0.036 |
| `-c -w eta` | 0.204 | 0.190 | 0.180 | 1.123 | 0.618 |
| `-c -v '^0'` (every line) | 0.047 | 0.048 | 0.042 | 0.468 | 0.326 |
| `-c -E 'a.*z.*e'` | 0.210 | 0.106 | 0.091 | 0.455 | 0.343 |
| `-n omega` | 0.224 | 0.194 | 0.160 | 0.376 | 0.274 |
| `-o 'needle[0-9]*'` | 0.055 | 0.014 | 0.015 | 0.096 | 0.024 |
| `-o -w eta` | 0.386 | 0.330 | 0.298 | 1.653 | 0.902 |
| `-n -w eta` | 0.392 | 0.321 | 0.288 | 1.381 | 0.845 |

Output goes to a pipe (with `/dev/null` as its output, GNU stops at the
first match). One measured case is still behind GNU: `-c -E '^[0-9]+7[0-9]'`
(0.055 native, 0.050 C, 0.040 GNU). The data:

    python3 -c '
    import random; r = random.Random(1); n = 0; i = 0; out = []
    w = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega".split()
    while n < 10**8:
        l = "%07d " % i + " ".join(r.choice(w) for _ in range(r.randint(4, 14))) + (" needle%d" % i if i % 1000 == 7 else "")
        out.append(l); n += len(l) + 1; i += 1
    print("\n".join(out))' > big.txt

## zoxide

`zoxide.lxl` is a port of zoxide 0.9.9, the "smarter cd". Its Rust-glob
matcher is the local module `zoxide_glob.lxl` (not part of the library). It reads and writes
the real zoxide's database (`db.zo`, bincode version 3), so you can switch
between the two at any time. Frecency scores, aging, the keyword rules, the
`_ZO_*` variables, the messages and the exit codes are zoxide's.

    compiler/out/lxlc cmd/zoxide.lxl -o zoxide       # native (default)
    compiler/out/lxlc cmd/zoxide.lxl --c -o zoxide   # through C

Supported:

- `add [-s SCORE] PATH...`, `remove PATH...`.
- `query [KEYWORD...]` with `-a/--all`, `-l/--list`, `-s/--score`,
  `--exclude PATH`, `--base-dir PATH` and `-i/--interactive`. Keywords match
  in order, the last one in the last path component, ignoring case. Query
  sorts by score and saves the file, removes entries that
  `_ZO_EXCLUDE_DIRS` matches, and removes missing directories unused for
  three months, as zoxide does.
- `init SHELL [--cmd NAME] [--no-cmd] [--hook none|prompt|pwd]` for bash,
  elvish, fish, nushell, posix (and `ksh`), powershell, tcsh, xonsh and zsh.
  The output is byte for byte zoxide's. `zoxide_init.lxl` is generated from
  zoxide's askama templates by `zoxide_gen.py`; do not edit it by hand.
- `import --from autojump|z|fasd [--merge] FILE`.
- `_ZO_DATA_DIR` (else `$XDG_DATA_HOME/zoxide`, else `~/.local/share/zoxide`),
  `_ZO_ECHO`, `_ZO_EXCLUDE_DIRS` (zoxide's glob syntax), `_ZO_MAXAGE`
  (aging when the sum of the ranks passes it), `_ZO_RESOLVE_SYMLINKS`,
  `_ZO_FZF_OPTS`. The database is written to a temporary file and renamed.
- Command-line errors, `--help` and `--version` copy clap's text and exit
  status 2, for the cases tested; other errors print `zoxide: message` and the
  causes as anyhow does, with exit status 1. A corrupt database gives zoxide's
  messages.
- The current time is `time.unixSeconds()`; no library function was added.

Not supported or different:

- `edit` (it exits with an error).
- clap's "a similar argument exists" tips.
- Case folding is ASCII only (zoxide lowercases all of Unicode).
- Entries with equal scores keep their file order; zoxide's sort is unstable,
  and agrees only up to 20 entries.
- `query -i` collects every candidate before it starts fzf, which zoxide
  streams.
- The home directory comes from `$HOME`, else `/etc/passwd`.

### Tests

[../tests/zoxide.py](../tests/zoxide.py) is a differential test against the
real zoxide 0.9.9 (outside the gates). Each of its 362 cases is a list of steps
on real temporary directories. Every step runs in two worlds with separate
`_ZO_DATA_DIR`s, ours and the reference, and stdout, stderr, the exit status
and then the whole database (paths, order, ranks bit for bit, times within five
seconds) must be equal. The cases cover add and query ranking, the keyword
rules, excluding the current directory, missing directories, score output and
rounding, remove, aging, every `init` shell with every hook and `--cmd` form, the
environment variables, import, corrupt databases, command-line errors, and
cross-compatibility (a step with `slot=1` runs the reference where the
others run ours, so one database is written by both). The clock cannot be
set, so scores come from databases written with fixed ages.

    python3 tests/zoxide.py --ref /path/to/zoxide -j 8        # native build
    python3 tests/zoxide.py --c --ref /path/to/zoxide -j 8    # C build

Install the reference into a scratch directory, not `~/.cargo/bin`:
`CARGO_INSTALL_ROOT=/tmp/zoxide-ref cargo install zoxide --locked --version
0.9.9` (0.10 needs a newer rustc). Our binary runs with `LXL_CHECK=1`.
Sizes in bytes: `zoxide` is 335,096 native (static) and 296,384 through C.

## jq

`jq.lxl` is a port of jq 1.7.1, the command-line JSON processor, built on
[../lib/json.lxl](../lib/json.lxl) and [../lib/regex.lxl](../lib/regex.lxl).
It is split into five files:

| File | Contents |
|---|---|
| `jq.lxl` | the command line |
| `jq_parse.lxl` | the lexer, the parser (parser.y's grammar and precedence) and name resolution |
| `jq_eval.lxl` | the evaluator |
| `jq_lib.lxl` | value operations, formats, dates, math, regexes and jq's JSON error messages |
| `jq_builtins.lxl` | jq's `builtin.jq`, with jq's MIT notice |

    compiler/out/lxlc cmd/jq.lxl -o jq               # native (default)
    compiler/out/lxlc cmd/jq.lxl --c -o jq           # through C

### Supported

- **Options:** `-n -r -j -a -c -s -e -S -R -C -M -f`, `--tab`,
  `--indent n`, `--arg`, `--argjson`, `--slurpfile`, `--rawfile`, `--args`,
  `--jsonargs`, `--unbuffered`, `--exit-status`, `-h`, `-V` and
  `--build-configuration`. They parse as jq's `main.c` does, including
  combined short options. The help text, messages and exit codes (0, 1, 2,
  3, 4, 5, and `halt_error`'s) are jq's.
- **Control and binding:**
  - paths and assignments: `=`, `|=`, `+=` and the other arithmetic
    updates, `//=`, `del`, `paths`, `getpath`, `setpath`, `delpaths`;
  - `reduce`, `foreach`, `label`/`break`, `try`/`catch` and `?`;
  - destructuring, with `?//` alternatives;
  - `def` with closure and `$` parameters, and recursion;
  - string interpolation with formats;
  - `$__loc__`, `$ENV`, `$ARGS`, `input`, `inputs` and `input_filename`.
- **Builtins:** all 220 names that `builtins` lists, with jq's error
  texts. They include:
  - the formats `@text @json @html @uri @csv @tsv @sh @base64 @base64d`;
  - dates (`strptime`, `strftime`, `mktime`, `gmtime`, `todate` and the
    rest);
  - the math library;
  - `tostream`, `fromstream` and `truncate_stream`;
  - `test`, `match`, `capture`, `scan`, `splits` and `sub`/`gsub`, with
    named captures and every flag (`g i x n s p l`).
- **Numbers** keep their literal, as in jq 1.7: `100000000000000000001`
  and `1.000` print as written, in decNumber's canonical form.
- **Laziness:** generators are lazy, so `first(range(1; infinite))`,
  `limit(3; repeat(1))` and `label $out | ...` stop as soon as they have
  their outputs. The header of `jq_eval.lxl` explains how.
- **Input errors:** invalid JSON input gives jq's messages, positions and
  exit status.

### Not supported or different

- **Not supported:** modules (`import`, `include`, `modulemeta`, `-L`),
  `--stream`, `--stream-errors`, `--seq` and `--raw-output0`. A program
  that uses `import` or `include` gets jq's "module not found" error; the
  options say they are not supported and exit with status 2.
- **Colours:** `-C` is accepted but writes no colours.
- **Regular expressions** are RE2's syntax (lib/regex), not Oniguruma's:
  - no lookaround and no backreferences;
  - `\b` and `\w` are ASCII.

  Such patterns fail with a "Regex failure" error, where jq would match.
  Error messages for the common pattern errors use Oniguruma's wording.
- **Time zones:** `localtime`, `strflocaltime` and `%Z` read only the name
  at the start of `$TZ`, not the tz database, so local time is UTC.
- **Constant folding:** jq folds constant object keys, so `{(1+1): 3}` is a
  compile error in jq and a runtime error here.
- **Input:** standard input and files are read whole before parsing starts,
  rather than streamed.

### Tests

[../tests/jq.py](../tests/jq.py) is a differential test against the real
jq 1.7.1, outside the gates, modelled on `zoxide.py`. Every case runs both
programs with the same arguments, standard input and files (in a fresh
directory, with `TZ=UTC` and `LC_ALL=C`). It wants the same exit status,
standard output and standard error, with two normalisations: the
program's own path, and the text after "Regex failure: ". There are two
kinds of case:

- 583 programs run as `jq -nc PROGRAM`;
- 286 command-line cases, which cover the options, inputs, files, errors
  and exit codes.

`--jqtest` also fetches jq's own `tests/jq.test` and runs it through the
command line, comparing outputs as values (`--jqtest-file` takes a local
copy instead).

    python3 tests/jq.py --ref /path/to/jq -j 8                 # native build
    python3 tests/jq.py --c --ref /path/to/jq -j 8             # C build
    python3 tests/jq.py --ref /path/to/jq -j 8 --jqtest        # and jq.test

Build the reference from the release tarball into a scratch directory
(`./configure --with-oniguruma=builtin --prefix=/tmp/jq-ref && make
install`). Our binary runs with `LXL_CHECK=1`, so a leak fails a case.

Results on both builds:

- 869 of 869 cases pass.
- jq.test: 430 of 430 pass. The 17 tests that use modules are counted
  apart; 1 of them passes.
- jq's other test files (run the same way):

| File | Passed | Notes |
|---|---:|---|
| `man.test` | 222 of 224 | the reference gets the same 222 |
| `onig.test` | 38 of 40 | a lookahead and a Unicode `\b` |
| `manonig.test` | 17 of 17 | |
| `optional.test` | 3 of 3 | |
| `base64.test` | 7 of 7 | |

## redis-cli

`redis-cli.lxl` is a small Redis command-line client on
[../lib/redis.lxl](../lib/redis.lxl). It sends one command when one is
given, reads commands from standard input when it is a pipe, and shows the
prompt on a terminal:

    compiler/out/lxlc cmd/redis-cli.lxl -o redis-cli          # native (default)
    compiler/out/lxlc cmd/redis-cli.lxl --c -o redis-cli      # through C

    ./redis-cli -p 6379 ping
    ./redis-cli -p 6379 set order:42 24.49
    ./redis-cli -p 6379 --no-raw lrange queue 0 -1
    printf 'ping\nget order:42\n' | ./redis-cli -p 6379

Options: `-h HOST -p PORT -s PATH -u URL -a PASSWORD --user USER -n DB`,
`--tls --cacert FILE --cacertdir DIR --insecure --sni NAME --cert FILE
--key FILE`, `-3 --resp3`, `-r COUNT -i SECONDS -x --raw --no-raw --version --help`.
The default is RESP2, as redis-cli's; `-3` asks for RESP3.
`-x` reads the last argument from standard input; `-r` repeats a command
and `-i` waits between repeats. A command line is split like a shell
(`"..."`, `'...'`, backslash escapes). Output is raw when standard output
is not a terminal, and formatted (`1) "a"`, `(integer) 1`, `1# "f" =>
"v"`) otherwise; `--raw` and `--no-raw` force either. A server error prints
`(error) ...`, and a one-shot command exits 1 for it.

Not supported: cluster redirection (`-c`), `--pipe`, `--scan`, `--eval`,
the subscription REPL, and the rest of redis-cli's options. Every other
Redis command is still sent through the generic `command` path; the
library wraps the common ones.

`cmd/redis_gate.py` builds both backends and runs one-shot, pipe, `-x`, `-r`
and formatted cases against an in-process RESP2 server:

    python3 cmd/redis_gate.py
    python3 cmd/redis_gate.py --c

`lib/tests/run/redis_live.lxl` and `redis_live_extra.lxl` are the live
checks (set `LXL_REDIS_LIVE=1`; `LXL_REDIS` is the URL, default
`redis://127.0.0.1:6379/15`); without a server they exit 77 and the library
runner skips them.

Checked on 2026-11-08: `redis_gate.py` passes both backends and is a CI
step; the CLI was also run against a live Redis 7.0.15 over TCP and TLS,
with password and ACL-user AUTH. Not automated: the interactive prompt
(a terminal/pty) and the full option matrix. The limits listed for the
library apply to the CLI too: no cluster redirection, streamed RESP3
replies, or pipe/scan/eval modes.

## psql

`psql.lxl` is a `psql` command-line client that supports PostgreSQL, SQL Server,
and Oracle through the database-agnostic [`sqldialect.Db`](../lib/sqldialect.lxl)
and [`sqldialect.Rows`](../lib/sqldialect.lxl) interfaces:

- `cmd/psql_db.lxl` is the thin driver/dialect layer (URI/DSN building,
  target selection via `--target=postgres|sqlserver|oracle` or URI/DSN
  auto-detection, `postgres.connect` / `sqlserver.connect` / `oracle.connect`
  returning `box sqldialect.Db`, transaction control SQL, and catalog
  introspection queries for `\d`, `\dt`, `\dv`, `\di`, `\ds`, `\df`, `\dn`,
  `\du`, `\l`, including `+` details and `*`/`?` wildcards);
- `cmd/psql_format.lxl` formats any `sqldialect.Rows` result into aligned
  (ASCII, `old-ascii`, Unicode box-drawing with `unicode_width` display
  widths and multi-line wrapping), unaligned (`-A`/`\a`), CSV (`--csv`), HTML
  (`-H`/`\H`), and expanded (`-x`/`\x`, including `\x auto`) output, `\gdesc`
  column descriptions, DuckDB-style Unicode horizontal bar charts (`\gbar`,
  `\pset bar`), `|CMD` pipe sinks, and command status tags;
- `cmd/psql.lxl` implements the CLI options (`-h`, `-p`, `-U`, `-d`, `-c`,
  `-f`, `-l`, `-1`, `-X`, `-v`, `-q`, `-a`, `-e`, `-E`, `-S`, `-A`, `-H`,
  `--csv`, `-x`, `-t`, `-F`, `-R`, `-P`, `-o`, `-L`, `-W`, `-w`, `--target`),
  the SQL/metacommand scanner (`'...'`, `"..."`, `$$...$$`, `--`, `/* ... */`,
  Oracle `/` PL/SQL terminator), `:var` / `:'var'` / `:"var"` / `:{?var}`
  interpolation, status variables (`ERROR`, `SQLSTATE`, `ROW_COUNT`),
  conditionals (`\if`, `\elif`, `\else`, `\endif`), `\c`, `\conninfo`, `\pset`,
  `\timing`, `\echo`, `\qecho`, `\i`, `\ir`, `\o [FILE | |CMD]`,
  `\g [FILE | |CMD]`, `\gbar [COL] [WIDTH]`, `\gx`, `\gset`, `\gexec`, `\gdesc`,
  `\watch`, `\set`, `\unset`, `\getenv`, `\p`, `\r`, `\w`, `\cd`, `\?`, and `\!`.

    compiler/out/lxlc cmd/psql.lxl -o psql          # native (default)
    compiler/out/lxlc cmd/psql.lxl --c -o psql      # through C

`cmd/psql_gate.py` builds `lexdb` and `psql` (native or `--c`) and runs checks
under `LXL_CHECK=1` against live PostgreSQL, SQL Server (TDS), and Oracle
(TNS) endpoints, including `\c` cross-dialect switching in a single session:

    python3 cmd/psql_gate.py
    python3 cmd/psql_gate.py --c

## httpd and httpload

`httpd.lxl` is a small HTTP/1.1 server on one thread, the gate of
concurrency stages C1b, C1c and C2 (design/concurrency.md) and since stage
S1 the example program of the server library, `lib/httpserver.lxl`
(design/http-server.md; [../lib/README.md](../lib/README.md)). It is about
250 lines: four handlers, a router and a call to `http.serve`. `GET /`
says hello, `GET /stats` gives its counters, `GET /db` (when started with
a pool size, `httpd ADDR POOL`: stage C1c) runs one query through a
`postgres.Pool` of that many connections (`$LXL_PG_DSN`, default the local
socket), or with `LXL_DB=sqlserver` through a `sqlserver.Pool` (`$LXL_MSSQL_DSN`), and `GET /shutdown` stops it gracefully: the library's drain
closes the listener and the idle connections, lets the requests in flight
finish (with `Connection: close`), and `serve` returns its counters, which
the program prints. `SIGTERM` and `SIGINT` do the same.
[database-example.md](database-example.md) walks through the `/db` code and
how a request flows through the pool and the event loop.

Everything else is the library's: one task per connection, keep-alive,
pipelined requests answered in order, the strict parsing (a request two
parsers could read differently gets a 4xx and the connection is closed),
404 and 405, the head, body, idle and write timeouts, the per-route
deadline (30 s), the cancellation of a handler whose client hangs up (a
`/db` query is then cancelled on the server), and the limits on heads,
bodies and connections (`maxConns` is raised to 30,000 for the gates). The
library's defaults are in [../lib/README.md](../lib/README.md).

Before S1 httpd was a hand-written loop over `lib/http.lxl`'s head parser.
On the library it does 64,300 requests/s against 69,200 at 100 clients
(native, the median of seven alternating runs), and an idle connection
costs 15.5 KB of RSS against 13.0 ([../../PERFORMANCE.md](../../PERFORMANCE.md)).

With a third argument, `httpd ADDR POOL WORKERS` (stage C2), it serves from
WORKERS processes under `task.workers`: the listener is made first and
shared by all of them, each has its own event loop, its own counters (so
`/stats` answers for the worker that took the connection, and says which)
and its own Postgres pool, WORKERS × POOL connections in all. `/shutdown`
on any worker, or `SIGTERM` or `SIGINT` to the server, stops every worker
gracefully; each prints its counters, then the supervisor one line per
worker. A crashed worker is started again; with `http.workerPolicy()`
crashes after a worker is serving never make the supervisor give up, so
only a worker that cannot start can stop the server. A fourth argument `reuseport`
gives each worker a listener of its own instead (`SO_REUSEPORT`), for
comparison.

`httpload.lxl` is its load client: CONNS keep-alive connections, each a task
sending `GET PATH` (default `/`) one at a time for SECONDS seconds, then one
line with the requests per second and the latency percentiles. A reply
with `Connection: close` (the server's `maxRequestsPerConn`, 1,000) makes
the task connect again; that is not an error. `-p PROCS`
spreads the connections over PROCS processes (`task.workers` again), so
that one client process is not the limit; `-r` reconnects after an error.
With `--client` the tasks send through one `http.Client` per process
(`maxPerHost` its connections) instead, each request a `get` and a
`text()`: the HTTP client's gate. Reaching `dial` makes the native build
dynamically linked (glibc's resolver).

    compiler/out/lxlc cmd/httpd.lxl -o httpd && ./httpd 127.0.0.1:8080
    compiler/out/lxlc cmd/httpload.lxl -o httpload && ./httpload 127.0.0.1:8080 10 5
    ./httpd 127.0.0.1:8080 4 8                    # 8 workers, a pool of 4 each
    ./httpd --tls-cert cert.pem --tls-key key.pem --h3 127.0.0.1:8443   # HTTPS + HTTP/2 + HTTP/3
    ./httpload -p 8 127.0.0.1:8080 256 5 /db

`http_gate.py` is the gate: for the native and the C build (and Go's
net/http and Node's http as references, when installed) it opens 10,000
idle keep-alive connections, measures the server's RSS per connection, runs
httpload with 1, 10 and 100 clients while they stay open, checks that they
still answer, and shuts the server down under `LXL_CHECK=1` (exit 0, no
leak, every connection closed). The server runs on CPU 0 and httpload on
the first CPU of another core (CPU 2 here: CPUs 0 and 1 are one core's two
SMT threads), so the load does not take the server's cycles; `--client`
sends the load through `http.Client` (`httpload --client`). With `--db 4,16` it runs each Lexell server
once per pool size with the load on `/db`, and checks after the shutdown
that the pool has nobody waiting. With `--workers 1,2,4,8` it measures the
worker processes instead: requests/s and latency for each count, on `/`
and (with `--db P`) `/db`, the workers and the load pinned to different
cores with `taskset`, then a clean shutdown of every worker; and a kill
test, `SIGKILL` to one worker under load, which must lose only the
requests in flight on its connections and be started again. The numbers
are in [../../PERFORMANCE.md](../../PERFORMANCE.md).

    python3 cmd/http_gate.py                     # about 2 minutes
    python3 cmd/http_gate.py --idle 1000 --servers native,c --seconds 2
    python3 cmd/http_gate.py --servers native,c --db 4,16   # with Postgres
    python3 cmd/http_gate.py --servers native --db 4,16 --db-server sqlserver   # with SQL Server
    python3 cmd/http_gate.py --workers 1,2,4,8 --db 4 --listen both   # worker processes

## tlsbench

`tlsbench.lxl` measures `lib/tls.lxl` and https in the http client:
- `hs ADDR CA N`: N full handshakes one after another;
- `get URL CA`: one GET streamed;
- `reqs URL CA N CONNS`: N GETs over CONNS kept-alive connections;
- `serve ADDR CERT KEY`: a small https server for the other modes.

`tls_bench.py` makes a test CA and a certificate with the `openssl`
command, builds tlsbench natively and via C, and compares it with
`openssl s_time` and curl against the same local servers. The numbers are
in [../../PERFORMANCE.md](../../PERFORMANCE.md) ("TLS").

    python3 cmd/tls_bench.py                     # about 2 minutes
    python3 cmd/tls_bench.py --time 1 --mib 64 --requests 2000

## cmark

`cmark.lxl` renders CommonMark to HTML like the reference implementation's
command line tool (cmark 0.31.2), on top of [../lib/markdown.lxl](../lib/markdown.lxl).
The name is cmark's on purpose: the tests run it in place of cmark, and the
library module (`markdown`) is what other renderers use. It reads the files
(or standard input) as one document and writes HTML to standard output.

    compiler/out/lxlc cmd/cmark.lxl -o cmark
    cmark [--unsafe] [--smart] [--sourcepos] [--hardbreaks] [--nobreaks] [--validate-utf8] [file ...]

`--unsafe` lets raw HTML and every URL through (cmark's default replaces raw
HTML by `<!-- raw HTML omitted -->` and empties dangerous URLs). The XML, man,
LaTeX and CommonMark writers are not ported; `-t html` is accepted.

### Tests

[../tests/markdown.py](../tests/markdown.py), with a reference cmark built from
github.com/commonmark/cmark 0.31.2 (the spec, cmark's regression and smart
punctuation files are downloaded to a cache directory when missing):

    python3 tests/markdown.py -j 8 --ref /path/to/cmark            # native build
    python3 tests/markdown.py --c -j 8 --ref /path/to/cmark        # C build
    python3 tests/markdown.py --perf --ref /path/to/cmark          # timings

Suites: the 652 spec examples against the spec's HTML (all pass, by section),
cmark's smart punctuation (16) and regression (23) examples, the spec examples
again in safe mode, with smart punctuation, `--sourcepos`, `--hardbreaks` and
`--nobreaks` against cmark, 400 generated inputs by default (`--rand N`) and
every `*.md` file of the repository against cmark with three option sets, and
cmark's pathological inputs (plus a few more) with a time limit against cmark.
Our tool runs with `LXL_CHECK=1`, so a leak fails a case.

## lexdb

`lexdb.lxl` is a SQL database server on disk. It speaks three wire
protocols, each with its own SQL dialect and catalog views:

- PostgreSQL's (protocol 3.0), always on, so `psql`, `pgbench`, the
  PostgreSQL JDBC driver and `lib/postgres` connect to it;
- SQL Server's TDS 7.4 with T-SQL, with `--tds HOST:PORT`, for `sqlcmd`,
  ODBC Driver 18, mssql-jdbc and `lib/sqlserver`;
- Oracle's TNS with TTC, SQL and PL/SQL, with `--tns HOST:PORT` (or
  `--tcps HOST:PORT` inside TLS), for ojdbc and `lib/oracle`, service name
  `lexdb`.

The design and its state are in [../design/lexdb.md](../design/lexdb.md),
with the current layering in
[../design/lexdb-layers.md](../design/lexdb-layers.md) and the doors in
[../design/lexdb-tds.md](../design/lexdb-tds.md) and
[../design/lexdb-oracle.md](../design/lexdb-oracle.md).

    compiler/out/lxlc cmd/lexdb.lxl -O -o lexdb
    ./lexdb /tmp/lexdb-data 127.0.0.1:5433 /tmp --tds 127.0.0.1:1433 --tns 127.0.0.1:1521 &
    psql "host=/tmp port=5433 user=me dbname=lexdb"

With no address it listens on 127.0.0.1:5433. An address with a `/` is a
Unix socket: a directory gets `.s.PGSQL.PORT` in it, as PostgreSQL names
it, and any other path is the socket file itself. One server runs per data
directory. SIGTERM or SIGINT stops it after a checkpoint.

**Authentication and TLS** (design/lexdb.md 9.81). `--auth METHOD` sets it
for TCP connections and `--auth-local METHOD` for Unix sockets: `trust`
(the default for both) or `scram-sha-256`, checked against a role's
password. The same roles log in through every door.

    ./lexdb /tmp/lexdb-data 127.0.0.1:5433 /tmp --auth scram-sha-256 &
    psql "host=/tmp port=5433 user=me dbname=lexdb" -c "CREATE ROLE app LOGIN PASSWORD 'secret'"
    psql "host=127.0.0.1 port=5433 user=app dbname=lexdb"     # asks for the password

Roles, owners, `GRANT` and `REVOKE` work as in PostgreSQL. `--tls-cert FILE`
(and `--tls-key FILE`, if the key is not in the certificate's file) turns on
TLS, and `--require-tls` refuses TCP connections without it. Keep `trust`
to loopback and private socket directories.

**Read-only replicas** (design/lexdb.md 9.72, 9.73, 9.137): `--replicas N`
runs the master and N replicas, each a process of its own, under one
supervisor, which restarts any that crash. The replicas serve read-only
sessions on `--replica-addr`, by default each address with the port one
higher, and the SQL Server and Oracle doors likewise on `--replica-tds`,
`--replica-tns` and `--replica-tcps`. Each door answers as its product's
read-only secondary (PostgreSQL's 25006 for a write).

    ./lexdb /tmp/lexdb-data 127.0.0.1:5433 /tmp --replicas 4
    psql "host=127.0.0.1 port=5433 ..."     # read-write: the master
    psql "host=127.0.0.1 port=5434 ..."     # read-only: one of the replicas
    psql "host=/tmp port=5434 ..."          # the replicas' Unix socket

The replicas share the TCP port (SO_REUSEPORT) and the Unix socket. A
replica sees a commit once the master's log holds it. `lexdb --replica
DATADIR ADDR...` runs one replica by hand beside a running master.
`--tns-ro-service NAME` names the Oracle service the master redirects to a
replica (by default `lexdb_ro` and `freepdb1_ro`).

**Storage options.** `--log-dir DIR` keeps the write-ahead log apart from
the data file (a data directory is then always opened with the same log
directory). `--cache-mb N` sets the cache, by default a quarter of the
memory. `--unsafe-no-sync` is for tests only: commits do not wait for the
disk.

**Source.** The server is `lexdb.lxl` and 108 `lexdb_*.lxl` modules (plus
`lexmigrate.lxl` and `lexmigrate_*.lxl` for SQL Server migration):

| Layer | Modules |
|---|---|
| Doors | `lexdb_wire` (PostgreSQL), `lexdb_tds` and `lexdb_tsql*` (SQL Server), `lexdb_tns`, `lexdb_plsql` and `lexdb_ora*` (Oracle), `lexdb_auth` (SCRAM), `lexdb_standby` (what a replica answers) |
| Catalogs | `lexdb_catalog`, `lexdb_pg`, `lexdb_pgcat`, `lexdb_syscat`, `lexdb_oracat`, `lexdb_priv` (roles and privileges) |
| SQL | `lexdb_sql` (values, types, expressions), `lexdb_parse`, `lexdb_dialect`, `lexdb_bind` (what a query means), `lexdb_lib`, `lexdb_func` and the other function modules |
| Planning | `lexdb_plan`, `lexdb_stats` (statistics for the cost-based optimizer) |
| Execution | `lexdb_exec` (statements, sessions), `lexdb_pipe`, `lexdb_vec` (kernels over typed batches), `lexdb_agg`, `lexdb_sort`, `lexdb_window`, `lexdb_setop`, `lexdb_locks` |
| Storage | `lexdb_access`, `lexdb_rows` and `lexdb_cols` (row and column leaves), `lexdb_store` (copy-on-write B+trees, the cache, transactions, the log, checkpoints, recovery, snapshots), `lexdb_page`, `lexdb_disk` (O_DIRECT files and a simulated disk that crashes) |
| Replication | `lexdb_repl` |

The table names the main modules; each module's first comment says what it
holds.

**Tests.** From this directory's parent, `LXL_NOCACHE=1 python3
tests/lexdb.py -j N` runs the suite with `compiler/out/lxlc` (`--compiler
PATH` for another), and `python3 tests/lexdb/replica.py` tests the
replicas.

## lxa

`lxa.lxl` is a terminal coding agent; the design is
[../design/lxa.md](../design/lxa.md). `lxa` alone opens the full-screen session
in this directory, `lxa -c` continues the latest one, and `lxa run PROMPT`
drives a session without the screen (for scripts and tests).

Build it with `lexell/compiler/out/lxlc lexell/cmd/lxa.lxl -Os -o lexell/cmd/out/lxa`
(`-O` for speed, `--strip` to omit `.symtab`; `cmd/out/` is not in git); `~/.local/bin/lxa` links to that file, so a rebuild is all
an update needs.

| Module | Does |
|---|---|
| `lxa_ui` | the session screen: header, transcript, queue, prompt box, status line, dialogs; the frame loop |
| `lxa_view` | one agent's transcript as the screen shows it: summary and detailed view, the live reply |
| `lxa_agent` | the runtime: agents, subagents, the inbox, interrupt, quit and resume |
| `lxa_store` | the SQLite store with full-text search |
| `lxa_compact` | compaction (design 9) |
| `lxa_tools`, `lxa_defs` | the tools, and the agent definitions |
| `lxa_config`, `lxa_provider` | the YAML config, thinking levels, and the model providers |
| `lxa_core`, `lxa_bus`, `lxa_script` | shared types, the event bus, the scripted provider for tests |

Tests: `lib/tests/run/lxa_*.lxl` (the library runner), `cmd/lxa_gate.py`
(killing and resuming), `cmd/lxa_ui_gate.py` (the screen in tmux, with
`--png DIR` for screenshots).

## lexterm

`lexterm.lxl` is a GPU terminal in the style of Kitty, built on SDL3 +
OpenGL. It has tabs, FreeType text (with the pure-Lexil `tui_ttf` fallback),
bold/italic faces, a fallback chain and colour emoji, scrollback, selection,
clipboard/paste, SGR mouse reporting and a YAML `config.yaml`. It speaks the
Kitty keyboard and graphics protocols (direct/file images and Unicode
placeholders), OSC 99 notifications, OSC 9;4 progress and OSC 66 scaled grid
text, and notification actions/close reports over D-Bus; graphics frame
composition is the next block. The design and module contracts are in
[../design/lexterm.md](../design/lexterm.md).

Build and run it from the repository root:

    ./lexell/tools/build_lexterm.sh
    ./lexell/cmd/out/lexterm
    ./lexell/tools/lexterm_smoke.sh          # both SDL drivers

Rendering is damage-gated; `window.vsync` defaults to `false` for low input
latency. Set it to `true` if you prefer redraws capped to the display refresh.

For a per-user install (`~/.local/bin/lexterm`, desktop entry, terminfo and
an example config), run:

    ./lexell/tools/install_lexterm.sh

`PREFIX` overrides the install root and `TERMINFO` the terminfo directory.
It needs SDL3, OpenGL, libfreetype and libharfbuzz at runtime.
`tools/lexterm.example.yaml` is a commented `~/.config/lexterm/config.yaml`;
`tools/lexterm.terminfo` provides `xterm-lexterm` (select it with
`LEXTERM_TERM=xterm-lexterm`). `lexterm --version` prints the release.

Ctrl+Shift+T new tab, Ctrl+Shift+Q close tab (Ctrl+Shift+W is an alias),
Ctrl+Tab / Ctrl+Shift+Tab switch, Ctrl+Plus/Minus/0 or the keypad
plus/minus change the font size, Ctrl+Shift+Backspace resets it to the
configured size, Ctrl+Shift+A/C/V select all/copy/paste, Shift+PageUp/
PageDown/Home/End scrollback, and the wheel scrolls (Shift+wheel when an
application has mouse reporting on).
