#!/usr/bin/env bash
# The C libraries a win64 program loads at run time, cross-built with mingw and put where
# Wine's loader finds them (the prefix's system32). Not part of the build: the runtime looks
# each one up on first use and reports its absence, so a program that never needs one never
# loads it (native/rt_win.c).
#
#   lexell/tools/win64_dlls.sh [zlib|sqlite3|zstd|openssl ...]
#
# ssl (test-time openssl.exe for PKI/interop), sqlite3, z and zstd are checked by
# lexell/tests/run_win.py's `// needs:` rule; a test whose dependency is missing is skipped.
# Runtime TLS and crypto are pure Lexell and need no OpenSSL DLLs.
set -eu
src=${WIN64_DLLS_SRC:-$HOME/win64-dlls/src}
dest=${WIN64_DLLS_DEST:-$HOME/.wine/drive_c/windows/system32}
cc=x86_64-w64-mingw32-gcc
mkdir -p "$src" "$dest"
want=${*:-zlib sqlite3 zstd openssl}
cd "$src"

for lib in $want; do case $lib in
zlib)
    [ -d zlib-1.3.1 ] || { curl -sfLO https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz; tar xf zlib-1.3.1.tar.gz; }
    make -C zlib-1.3.1 -f win32/Makefile.gcc CC=$cc RC=x86_64-w64-mingw32-windres SHARED_MODE=1 PREFIX=x86_64-w64-mingw32- -j4 >/dev/null
    cp zlib-1.3.1/zlib1.dll "$dest/"
    ;;
sqlite3)
    [ -d sqlite-amalgamation-3460100 ] || { curl -sfLO https://www.sqlite.org/2024/sqlite-amalgamation-3460100.zip; unzip -qo sqlite-amalgamation-3460100.zip; }
    (cd sqlite-amalgamation-3460100 && $cc -shared -O2 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE \
        sqlite3.c -o sqlite3.dll -Wl,--out-implib,libsqlite3.dll.a -lkernel32)
    cp sqlite-amalgamation-3460100/sqlite3.dll "$dest/"
    ;;
zstd)
    [ -d zstd-1.5.6 ] || { curl -sfL -o zstd-1.5.6.tar.gz https://github.com/facebook/zstd/releases/download/v1.5.6/zstd-1.5.6.tar.gz; tar xf zstd-1.5.6.tar.gz; }
    (cd zstd-1.5.6 && $cc -shared -O2 -DZSTD_DLL_EXPORT=1 -DZSTD_MULTITHREAD=1 -DXXH_NAMESPACE=ZSTD_ \
        -Ilib -Ilib/common -Ilib/compress -Ilib/decompress -Ilib/dictBuilder \
        lib/common/*.c lib/compress/*.c lib/decompress/*.c lib/dictBuilder/*.c \
        -o zstd.dll -Wl,--out-implib,libzstd.dll.a)
    cp zstd-1.5.6/zstd.dll "$dest/"
    ;;
openssl)
    # openssl.exe (plus its runtime DLLs) for `// needs: ssl` tests that generate PKIs or run s_server
    # (Lexell's own TLS/crypto stack is pure Lexell and does not load libssl/libcrypto)
    [ -d openssl-3.3.2 ] || { curl -sfL -o openssl-3.3.2.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.3.2/openssl-3.3.2.tar.gz; tar xf openssl-3.3.2.tar.gz; }
    (cd openssl-3.3.2 && perl Configure mingw64 --cross-compile-prefix=x86_64-w64-mingw32- \
        no-tests no-docs no-asm no-apps --prefix="$src/../ssl" >/dev/null &&
     make -j4 build_libs >/dev/null &&
     perl Configure mingw64 --cross-compile-prefix=x86_64-w64-mingw32- \
        no-tests no-docs no-asm --prefix="$src/../ssl" >/dev/null &&
     make -j4 build_programs >/dev/null)
    cp openssl-3.3.2/libssl-3-x64.dll openssl-3.3.2/libcrypto-3-x64.dll openssl-3.3.2/apps/openssl.exe "$dest/"
    # the path --prefix bakes in, where req and x509 look for a config
    mkdir -p "$src/../ssl/ssl"
    [ -f "$src/../ssl/ssl/openssl.cnf" ] || printf '[ req ]\ndistinguished_name = req_dn\nprompt = no\n\n[ req_dn ]\n' > "$src/../ssl/ssl/openssl.cnf"
    ;;
esac; done
echo "installed in $dest:"
ls -la "$dest" | grep -E "zlib1|sqlite3|zstd|libssl|libcrypto|openssl.exe" || true
