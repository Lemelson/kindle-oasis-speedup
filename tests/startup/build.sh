#!/bin/sh
# Inside the ARM compiler container: /src = repo (read-only), /o = output, /o/klibs = the firmware's glibc 2.20.
# libkppcc.so "before" (reference copy) and "after" (working tree) with the flags of scripts/build-in-container.sh, and the helpers.
# "trap" = "after" that dies at a signed overflow (long and off_t have 32 bits here).
set -e
K=/o/klibs; T=/src/tests/startup; mkdir -p /o/before /o/after /o/trap /o/test
CF="-O2 -march=armv7-a -mfpu=neon -mfloat-abi=hard -fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 -Wall -Wno-unused-parameter"
cc() { gcc -shared -fPIC -nostdlib -o /o/$1/libkppcc.so $CF $3 -marm -D_FILE_OFFSET_BITS=32 -Wno-unused-result -I/src/src/kppcc $2 \
         $K/libc.so.6 $K/libpthread.so.0 $K/libdl.so.2 -Wl,--hash-style=both -lgcc -Wl,--allow-shlib-undefined -Wl,--no-as-needed -Wl,-soname,libkppcc.so
       echo "$1: libkppcc.so $(stat -c %s /o/$1/libkppcc.so) bytes, needs $(readelf -W -V /o/$1/libkppcc.so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tr '\n' ' ')"; }
cc before $T/before/kppcc.c & cc after /src/src/kppcc/kppcc.c &
cc trap /src/src/kppcc/kppcc.c "-fsanitize=signed-integer-overflow -fsanitize-undefined-trap-on-error" &
gcc -O1 -Wall -static -o /o/test/app-static $T/app.c &
gcc -O1 -Wall -static -o /o/test/ccfiles $T/ccfiles.c &
gcc -O1 -Wall -o /o/test/cctest6 /src/src/kppcc/cctest6.c &
gcc -O1 -Wall -shared -fPIC -o /o/test/libfault.so /src/src/kppcc/fault.c -ldl &
gcc -O1 -Wall -shared -fPIC -o /o/test/libreaddir.so $T/readdir-shim.c &
C=$(dirname "$(gcc -print-file-name=crt1.o)")     # the same program for the firmware's own loader and glibc
gcc -O1 -Wall -no-pie -nostdlib -o /o/test/app-kindle $C/crt1.o $C/crti.o $T/app.c $K/libc.so.6 -lgcc $C/crtn.o -Wl,--allow-shlib-undefined &
wait
for f in before/libkppcc.so after/libkppcc.so trap/libkppcc.so test/app-static test/ccfiles test/cctest6 test/libfault.so test/libreaddir.so test/app-kindle; do [ -s /o/$f ] || { echo "not built: $f"; exit 1; }; done
