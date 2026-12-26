#!/bin/sh
# Inside a throwaway container of the firmware (its own busybox, glibc 2.20), /var/local, /tmp and /mnt in tmpfs: launch.sh with 13 libraries of the
# real sizes and a stand-in for KPPMainApp.   launch-test.sh list1|list2|tools|state|starts|chain|bench before|after
# Every case prints "ROW title | outcome"; "before" (the reference copy) only prints, "after" is also checked against the expected outcome.
T=/o/test; D=/var/local/kppfast; L=$D/lib; F=0; N1=0; DO=$1 V=${2:-after}
case $V in before) SRC=/src/tests/startup/before/launch.sh ;; *) SRC=/src/install/launch.sh ;; esac
ok() { echo "PASS $*"; N1=$((N1 + 1)); }; bad() { echo "FAIL $*"; F=$((F + 1)); }
NAMES="libkppjs.so libkppfs.so libkppx11.so libkppmalloc.so libkppimg.so libkpphot-v4.so libkppside.so libkppsearch.so libkppfolders.so libkppdb.so libkpplog.so libkppcc.so libkppgrip.so"
SIZES="9272 28700 31352 7652 6088 24480 22052 55340 13464 31444 11292 22056 11368"
rm -f /app/bin/KPPMainApp; cp $T/app-static /app/bin/KPPMainApp; mkdir -p /mnt/us /tmp/fix/lib
set -- $SIZES; for n in $NAMES; do head -c $1 /dev/urandom > /tmp/fix/lib/$n; echo $L/$n; shift; done > /tmp/fix/preload.list
for n in 1 2 3 4 5 6 7 8; do head -c 20000 /dev/urandom > /tmp/fix/lib/libother$n.so; done; ( cd /tmp/fix/lib && sha256sum *.so > SHA256SUMS )   # installed but not listed, as on the device
ALL=$(tr '\n' ':' < /tmp/fix/preload.list); ALL=${ALL%:}
reset() { rm -rf $D /tmp/kppfast.* /tmp/app.out /mnt/us/DISABLE_KPPFAST; cp -r /tmp/fix $D; cp $SRC $D/launch.sh; }
go() { /bin/sh $D/launch.sh < /dev/null > /dev/null 2>&1; }
t() { # TITLE preload|stock TEXT: TEXT = the exact LD_PRELOAD, or part of the reason in the log
  go; p=$(sed -n 's/^LD_PRELOAD //p' /tmp/app.out 2>/dev/null)
  case "$p" in '') r="NOT STARTED" ;; -) r="stock: $(sed -n 's/.*STOCK launch: //p' $D/launch.log | tail -n 1)" ;; *) r="preload: $p" ;; esac
  echo "ROW $1 | $r" | sed "s/ [0-9-]* [0-9:]* [0-9]* preloaded/ preloaded/"
  if [ $V = after ]; then
    case "$2:$r" in "preload:preload: $3") ok "$1" ;; stock:stock:*"$3"*) ok "$1" ;; *) bad "$1: wanted $2 ($3), got $r" ;; esac
    grep '^env KPPTIMING' /tmp/app.out && bad "$1: timing without being asked"; [ -e /tmp/kppfast.timing ] && bad "$1: timing file without being asked"
  fi; reset
}
sums() { sed -i "$1" $L/SHA256SUMS; }
reset

list1() {
  t "intact, 13 libraries" preload "$ALL"
  i=0; for n in $NAMES; do i=$((i + 1)); case $i in 1|7|13) o=$((i * 100)); b=$(dd if=$L/$n bs=1 skip=$o count=1 2>/dev/null | od -An -tu1); printf "\\$(printf %03o $(((b + 1) % 256)))" | dd of=$L/$n bs=1 seek=$o conv=notrunc 2>/dev/null; t "one byte changed in library $i" stock "mismatch for $L/$n" ;; esac; done
  : > $L/libkppdb.so; t "empty library" stock "mismatch for $L/libkppdb.so"
  echo >> $L/libkppgrip.so; t "one byte longer" stock "mismatch for $L/libkppgrip.so"
  rm $L/libkppcc.so; t "library missing" stock "missing library $L/libkppcc.so"
  rm $L/libkppcc.so; mkdir $L/libkppcc.so; t "directory instead of a library" stock "missing library"
  mv $L/libkppcc.so /tmp/x.so; ln -s /tmp/x.so $L/libkppcc.so; t "link to the intact library" preload "$ALL"; echo >> /tmp/x.so; ln -sf /tmp/x.so $L/libkppcc.so; t "link to an altered library" stock "mismatch for $L/libkppcc.so"
  sums '/libkppside/d'; t "hash line missing" stock "mismatch for $L/libkppside.so"
  sums '/libkppside/{p}'; t "hash line twice" stock "mismatch for $L/libkppside.so"
}
list2() {
  a=$(sed -n 's/ .*libkppfs.so//p' $L/SHA256SUMS); b=$(sed -n 's/ .*libkppx11.so//p' $L/SHA256SUMS); sums "s/$a/Q/; s/$b/$a/; s/Q/$b/"; t "two hashes exchanged" stock "mismatch for $L/libkppfs.so"
  sums '/libkppimg/y/abcdef/ABCDEF/'; t "hash in capitals" stock "mismatch for $L/libkppimg.so"
  sums 's/  libkppimg/ *libkppimg/'; t "hash line in the binary form" stock "mismatch for $L/libkppimg.so"
  sums 's/  lib/  .\/lib/'; t "hash lines with ./" preload "$ALL"
  sums 's/^\(.\{40\}\).*  libkpplog/\1  libkpplog/'; t "hash cut" stock "mismatch for $L/libkpplog.so"
  rm $L/SHA256SUMS; t "SHA256SUMS missing" stock "mismatch"
  : > $L/SHA256SUMS; t "SHA256SUMS empty" stock "mismatch for $L/libkppjs.so"
  head -c 700 /dev/urandom > $L/SHA256SUMS; t "SHA256SUMS garbage" stock "mismatch"
  rm $D/preload.list; t "list missing" stock "empty preload.list"
  : > $D/preload.list; t "list empty" stock "empty preload.list"
  printf '# x\n\n  # y\n' > $D/preload.list; t "list with comments only" stock "empty preload.list"
  { echo "# note"; echo; sed 's/^/  /; s/$/  word # text/' /tmp/fix/preload.list; } > $D/preload.list; t "comments, blanks and extra words" preload "$ALL"
  sed 's/$/\r/' /tmp/fix/preload.list > $D/preload.list; t "list with CR line ends" stock "rejected preload entry"
  echo $L/libkppfs.so >> $D/preload.list; t "a library twice" preload "$ALL:$L/libkppfs.so"
}
tools() {
  cp $L/libkppfs.so /tmp/libkppfs.so; echo /tmp/libkppfs.so >> $D/preload.list; t "library outside lib/" stock "rejected preload entry '/tmp/libkppfs.so'"
  echo lib/libkppfs.so >> $D/preload.list; t "relative path" stock "rejected preload entry"
  cp $L/libkppfs.so $D/; echo $L/../libkppfs.so >> $D/preload.list; t "path with .." stock "rejected preload entry"
  mkdir $L/sub; cp $L/libkppfs.so $L/sub/; echo $L/sub/libkppfs.so >> $D/preload.list; t "path into a subdirectory" stock "rejected preload entry"
  mkdir -p "$L/a:"; cp $L/libkppfs.so "$L/a:/"; echo "$L/a:/libkppfs.so" >> $D/preload.list; t "path with a colon" stock "rejected preload entry"
  echo "$L/libkpp*.so" >> $D/preload.list; t "pattern instead of a name" stock "libkpp*.so"
  echo "$L/libkppfs.so.old" >> $D/preload.list; t "not a .so name" stock "rejected preload entry"
  printf %s "$(cat /tmp/fix/preload.list)" > $D/preload.list; t "last line without its newline" preload "$ALL"
  head -c 470 /tmp/fix/preload.list > $D/preload.list; t "list cut in the last line" stock "rejected preload entry"
  # this busybox runs its own sha256sum and awk whatever PATH says, so a tool that goes wrong is a function in the copy under test
  fake() { { head -n 1 $SRC; echo "$1() { $2"; echo "}"; tail -n +2 $SRC; } > $D/launch.sh; }
  fake sha256sum 'return 1'; t "sha256sum fails" stock "mismatch"
  fake sha256sum 'echo ok'; t "sha256sum prints ok" stock "mismatch"
  fake awk 'return 1'; t "awk fails" stock "mismatch"
  fake awk 'sh -c "kill -9 \$\$"'; t "awk killed" stock "mismatch"
  sums 's/^[0-9a-f]*/0e1/'; fake sha256sum 'for f; do echo "0e2  $f"; done'; t "hashes equal only as numbers" stock "mismatch"
  if [ $V = after ]; then   # tools that go wrong inside one call for all files
    fake sha256sum '/usr/bin/sha256sum "$@" | head -n 5'; t "sha256sum stops after 5 files" stock "mismatch for $L/libkpphot-v4.so"
    fake sha256sum '/usr/bin/sha256sum "$@" | head -n 12'; t "sha256sum leaves out the last file" stock "mismatch for $L/libkppgrip.so"
    fake sha256sum '/usr/bin/sha256sum "$@" | sort'; t "sha256sum answers in another order" stock "mismatch"
    fake sha256sum '/usr/bin/sha256sum "$@"; echo "0  x"'; t "sha256sum prints a line too many" stock "mismatch"
    fake sha256sum '/usr/bin/sha256sum "$@"; return 1'; t "all hashes right, exit status 1" stock "check failed"
    fake awk 'echo ok; return 1'; t "awk killed right after its answer" stock "check failed"
  fi
  touch /mnt/us/DISABLE_KPPFAST; t "kill switch" stock "kill switch"
  echo test > $D/disabled; t "disabled" stock "disabled: test"
  echo 1 > /tmp/kppfast.fails; t "one failed start" preload "$ALL"
  for x in 08 007 00 99999999999999999999; do echo $x > /tmp/kppfast.fails; t "fail counter $x" stock "fail-safe: fails=2"; done
  echo 2 > /tmp/kppfast.fails; t "two failed starts" stock "fail-safe: fails=2"
  n=$(date +%s); for i in 1 2 3 4; do echo $n; done > $D/starts; t "four starts within 30 min" stock "preloaded starts within 30 min"
}
clocks() { # s TITLE preload|stock WARNING [TEXT in "disabled"]
  now=$(date +%s); read -r up _ < /proc/uptime; up=${up%.*}; read -r boot < /proc/sys/kernel/random/boot_id
  s() { go; w=$(sed -n 's/.*WARNING: //p' $D/launch.log); r=$(grep -c 'PRELOAD launch' $D/launch.log); case "$2:$r" in preload:1|stock:0) ;; *) w="$w (started: $r)"; false ;; esac && case "$w" in "$3"*) [ -n "$3" ] || [ -z "$w" ] ;; *) false ;; esac && ok "$1${w:+: $w}" || bad "$1: got '$w'"; [ -z "$4" ] || { grep -q "$4" $D/disabled && ok "   and says so in 'disabled'" || bad "$1: disabled: $(cat $D/disabled)"; }; reset; }
}
state() { # files that decide by themselves: env, starts
  # Exercise the status command with the running flags different from the
  # next launch. The process and job are fixtures in the firmware container.
  cat > "$D/kppfast-lib.sh" <<'STUB'
KF_DIR=/var/local/kppfast
KPP_CRASH_COUNTER=/tmp/crashes
firmware_ok() { return 0; }
conf_state() { echo kppfast; }
root_mount_mode() { echo ro; }
kpp_pid() { echo 101; }
kpp_age() { echo 60; }
STUB
  mkdir -p /tmp/fake-proc/101
  sed 's|/proc/|/tmp/fake-proc/|g' /src/install/check.sh > /tmp/check.sh
  echo "[launch 101] PRELOAD launch LD_PRELOAD=$L/libkppcc.so" > "$D/launch.log"
  echo "$L/libkppcc.so" > /tmp/fake-proc/101/maps
  printf 'KPPWAKE=0\000KPPROTFIX=0\000' > /tmp/fake-proc/101/environ
  printf 'KPPWAKE=1\nINVALID=1\nKPPB=x;y\nKPPROTFIX=1' > "$D/env"
  sh /tmp/check.sh > /tmp/status &&
    grep -Fxq 'env (configured for next launch): KPPWAKE=1' /tmp/status &&
    grep -q 'ignored incomplete' /tmp/status && ok 'status separates running and configured flags' || bad "status: $(cat /tmp/status)"
  printf 'KPPWAKE=1\000' > /tmp/fake-proc/101/environ
  printf 'KPPWAKE=0\n' > "$D/env"
  ! sh /tmp/check.sh > /tmp/status && grep -q 'kppwake is missing' /tmp/status &&
    ok 'status checks the helper required by the running process' || bad "helper: $(cat /tmp/status)"
  reset
  e() { go; e=$(sed -n 's/^env //p' /tmp/app.out | tr '\n' ' '); [ "$e" = "$2" ] && { [ -z "$3" ] || grep -q "$3" $D/launch.log; } && { [ -n "$3" ] || ! grep -q "ignored\|WARNING" $D/launch.log; } && ok "$1 (${e:-nothing})" || bad "$1: got '$e', wanted '$2' and a log line with '$3'"; reset; }
  printf 'KPPA=1\nKPPB=2\n' > $D/env; e "env: complete file, nothing to report" "KPPA=1 KPPB=2 "
  printf 'KPPA=1\nKPPB=x;y\nBAD=1\nKPPC=2\n' > $D/env; e "env: bad lines left out and logged" "KPPA=1 KPPC=2 " "ignored env line 'BAD=1'"
  printf 'KPPA=1\nKPPCC_CAP_MB=1' > $D/env; e "env: last line without its end is not applied, but logged" "KPPA=1 " "ignored env line 'KPPCC_CAP_MB=1': no line end"
  printf 'KPPA=1' > $D/env; e "env: one line without its end" "" "ignored env line 'KPPA=1': no line end"
  printf 'KPPA=1\n# note' > $D/env; e "env: last comment without its end" "KPPA=1 "
  printf 'KPPA=1\n\n' > $D/env; e "env: blank last line" "KPPA=1 "
  : > $D/env; e "env: empty" ""
  clocks
  go; rm -f /tmp/app.out; [ "$(awk '{ print NF }' $D/starts)" = 3 ] && ok "starts: time, uptime, boot" || bad "starts: $(cat $D/starts)"; : > $D/launch.log; s "clock unchanged, second start" preload ""
  printf '%s\n' $((now - 900)) $((now - 100)) > $D/starts; s "clock: lines of the older launch.sh" preload ""
  echo "$((now - 500)) $((up + 9000)) other-boot" > $D/starts; s "clock: a start of another boot says nothing" preload ""
  echo "$((now - 7200)) $((up - 5)) $boot" > $D/starts; s "clock set forward 2 h" preload "system clock moved by 71"
  echo "$((now + 7200)) $((up - 5)) $boot" > $D/starts; s "clock set back 2 h" preload "system clock moved by -72"
  echo "$((now + 7200)) 50 other-boot" > $D/starts; s "clock set back while off" preload "system clock set back"
  for i in 1 2 3 4; do echo "$((now + 7200)) $i other-boot"; done > $D/starts; s "clock set back, four starts ahead: they still count" stock "system clock set back" "4 preloaded starts.*system clock"
  for i in 1 2 3 4; do echo "$((now - 60 * i)) $((up - 60 * i)) $boot"; done > $D/starts; s "four starts, clock unchanged" stock "" "4 preloaded starts within 30 min\$"
  printf 'garbage x y\n-5\n\n%s' "$now" > $D/starts; s "clock: damaged starts file" preload ""
}
starts() { # damaged "starts" and other numbers
  clocks
  i=0; for x in "08 01 $boot" "$now 08 $boot" "$now 09" "08" "0 0 $boot" "00 00 $boot" "0$now $up $boot" "$now 0$up $boot" "0x10 0x10 $boot" "1e9 1e9 $boot" "$now -5 $boot" "$now $up.5 $boot" "$now 99999999999999999999 $boot" "99999999999999999999999 1 $boot" "$now $up $boot extra" "\$((1/0)) 1/0 $boot" "* * *"; do
    i=$((i + 1)); printf '%s\n' "$x" > $D/starts; go; [ -s /tmp/app.out ] && ! grep -q '^LD_PRELOAD -' /tmp/app.out && ok "starts line '$x': started" || bad "starts line '$x': $(cat /tmp/app.out 2>/dev/null | head -n 4 | tr '\n' ' ')"; reset; done
  head -c 3000 /dev/urandom > $D/starts; go; [ -s /tmp/app.out ] && ok "starts: random bytes, the program runs" || bad "starts: random bytes stop the start"; reset
  { echo "08 08 $boot"; for i in 1 2 3 4; do echo "$((now - 60 * i)) 08 $boot"; done; } > $D/starts; s "four starts between damaged fields still count" stock "" "4 preloaded starts within 30 min\$"
  # a last line without its newline must not swallow the start that is added
  two() { go; g=$(awk -v t=$((now - 1800)) 'length($1) == 10 && $1 >= t' $D/starts | wc -l); [ $((g)) = $2 ] && [ "$(tail -n 1 $D/starts | tr -d "\000" | awk '{ print NF, $3 }')" = "3 $boot" ] && ok "$1: $2 whole starts afterwards" || bad "$1: $(tr '\n' '|' < $D/starts)"; rm -f /tmp/app.out; : > $D/launch.log; }
  printf '%s\n%s\n%s' $((now - 300)) $((now - 200)) $((now - 100)) > $D/starts; two "starts: no newline at the end" 4; s "   and the next one is refused" stock "" "4 preloaded starts within 30 min\$"
  { printf '%s\n' $((now - 300)) $((now - 200)) $((now - 100)); head -c 64 /dev/zero; } > $D/starts; two "starts: zeros at the end" 4; s "   and the next one is refused" stock "" "4 preloaded starts within 30 min\$"
  printf '%s\n1798' $((now - 100)) > $D/starts; two "starts: cut in the last number" 2; reset
  # lines that cannot be read count as starts, as they always did, and stay in the file
  for i in 1 2 3 4; do echo "garbage$i"; done > $D/starts; s "starts: four unreadable lines count" stock "" "4 preloaded starts within 30 min\$"
  for i in 1 2 3 4; do echo "$now$now $up $boot"; done > $D/starts; s "starts: four glued lines of the older launch.sh count" stock "" "4 preloaded starts within 30 min\$"
  { echo "garbage x  y"; echo "$now$now $up $boot"; } > $D/starts; cp $D/starts /tmp/odd; go; head -n 2 $D/starts | cmp -s - /tmp/odd && [ $(wc -l < $D/starts) = 3 ] && ok "starts: odd lines stay as they are" || bad "starts: odd lines changed: $(tr '\n' '|' < $D/starts)"; reset
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do echo "$i"; done > $D/starts; go; [ "$(cut -d' ' -f1 $D/starts | head -n 9 | tr '\n' ' ')$(wc -l < $D/starts | tr -d ' ')" = "6 7 8 9 10 11 12 13 14 10" ] && ok "starts: the last 9 and this one" || bad "starts: $(tr '\n' '|' < $D/starts)"; reset
  for x in 08 0 99999999999999999999; do echo $x > $D/ready_timeout; touch /tmp/app.stay; rm -f /tmp/app.stayed; go; [ -e /tmp/app.stayed ] && ok "ready_timeout '$x': the program is left alone" || bad "ready_timeout '$x': the program was killed"; reset; done; rm -f /tmp/app.stay
}
chain() { # launch.sh -> firmware loader -> libkppcc.so (this tree) -> program, with the stage times switched on
  cp $T/app-kindle /app/bin/KPPMainApp; cp /o/after/libkppcc.so $L/; ( cd $L && sha256sum *.so > SHA256SUMS ); echo $L/libkppcc.so > $D/preload.list
  printf 'KPPCC=1\nKPPCC_BOOK=1\n' > $D/env; S=$D/covercache; mkdir -p $S/book /mnt/kfxcache/kpp; $T/ccfiles make $S 1 280; $T/ccfiles make $S/book 1000 130; chown -R 9000:21 $S; echo "9000 21 770" > $S/book/.dirmeta
  touch $D/timing; go; cat /tmp/kppfast.timing; n=$(awk '/ launch /{ print $5 }/ kppcc /{ print $4 }' /tmp/kppfast.timing | tr '\n' ' ')
  s=$(sed 's/^\([0-9.]*\) \([a-z]*\) [0-9]* /\2 /; s/ [a-z]*=[0-9]*//g' /tmp/kppfast.timing | tr '\n' ',')
  w="launch start,launch gates,launch libraries checked: 1,launch exec,kppcc constructor,kppcc scanned,kppcc restored,kppcc done,kppcc scanned,kppcc restored,kppcc done,kppcc end,"
  [ "$s" = "$w" ] && ok "stages in order" || bad "stages: $s"
  [ "$(awk '{ print $3 }' /tmp/kppfast.timing | sort -u | wc -l)" = 1 ] && ok "one process from launch.sh to the program" || bad "several pids"
  awk '{ t = $1 + 0; if (t < p - 0.02) exit 1; p = t }' /tmp/kppfast.timing && ok "both clocks agree" || bad "times go back"
  [ "$(ls /mnt/kfxcache/kpp | wc -l)+$(ls /mnt/kfxcache/kppbook | wc -l)" = 280+130 ] && ok "280 + 130 files restored with the firmware's glibc" || bad "restored $(ls /mnt/kfxcache/kpp | wc -l)+$(ls /mnt/kfxcache/kppbook | wc -l)"
  [ "$(stat -c %u:%g:%a /mnt/kfxcache/kppbook)" = 9000:21:770 ] && ok "item cache owned by the app" || bad "owner of the item cache"
  for l in 8 9 10 12 14; do for v in before after; do rm -rf /mnt/kfxcache/kpp/* /mnt/kfxcache/kppbook/*; ( ulimit -n $l; KPPCC=1 KPPCC_BOOK=1 LD_PRELOAD=/o/$v/libkppcc.so /app/bin/KPPMainApp ) 2>/dev/null; echo "$v $(ls /mnt/kfxcache/kpp | wc -l)+$(ls /mnt/kfxcache/kppbook | wc -l)"; done > /tmp/lim
    [ "$(sed -n 's/^after //p' /tmp/lim)" = "$(sed -n 's/^before //p' /tmp/lim)" ] && grep -q "after 280+130" /tmp/lim && ok "at most $l open files: all restored" || bad "at most $l open files: $(tr '\n' ' ' < /tmp/lim)"; done
  rm -rf $D/timing /tmp/kppfast.* /tmp/app.out; go; [ ! -e /tmp/kppfast.timing ] && ! grep -q KPPTIMING /tmp/app.out && grep -q "^LD_PRELOAD $L/libkppcc.so" /tmp/app.out && ok "without the flag file: no times" || bad "times without the flag file"
}
bench() { # until the program runs, alternating before / after
  one() { SRC=$1; reset; w=$($T/ccfiles time "" /bin/sh $D/launch.sh 2>/dev/null); echo "$2 $w $(awk '/^pid/{ p = $2 }/^next/{ print $2 - p }' /tmp/app.out)"; }
  n=0; while [ $n -lt ${N:-15} ]; do one /src/tests/startup/before/launch.sh before; one /src/install/launch.sh after; n=$((n + 1)); done > /tmp/b
  st() { awk -v v=$1 -v c=$2 -v d=$3 '$1 == v { print $c / d }' /tmp/b | sort -n | awk '{ a[NR] = $1 } END { printf "%7.1f %7.1f", a[1], a[int((NR + 1) / 2)] }'; }
  echo "launch.sh, 13 libraries; ms          wall min  median  CPU min  median  processes started (min, median)"
  for v in before after; do echo "$v                               $(st $v 2 1000) $(st $v 3 1000) $(st $v 4 1)"; done
  SRC=/src/install/launch.sh; reset; touch $D/timing; go; cat /tmp/kppfast.timing
}
$DO; [ $DO$V = benchafter ] || [ $V = before ] || [ $N1 -gt 0 ] || bad "nothing was checked"; echo "== FAILS: $F, passed $N1"; exit $F
