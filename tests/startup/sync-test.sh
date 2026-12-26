#!/bin/sh
# Inside the ARM compiler container, everything in tmpfs: libkppcc.so's initial_sync, "before" against "after" on equal copies of the same
# directories. Every scenario must leave the same files (type, mode, owner, time, content) in STORE and CACHE and write the same log line.
#   sync-test.sh same | odd | errors | limits | sizes | meta | calls | small (container with a 37 MB /mnt) | bench (container with a slowed-down disk at /disk)
O=/o; T=$O/test; C=/mnt/kfxcache; W=/tmp/w; F=0; N1=0
ok() { printf 'PASS %s\n' "$*"; N1=$((N1 + 1)); }; bad() { printf 'FAIL %s\n' "$*"; F=$((F + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1: got '$2' want '$3'"; fi; }
cp $T/cctest6 /tmp/KPPMainApptest; mkdir -p /tmp/fix /tmp/res
A="/tmp/KPPMainApptest none"
fix() { X=/tmp/fix/$1; rm -rf $X; mkdir -p $X/store/book $X/kpp $X/kppbook; }           # a scenario: STORE, CACHE and CACHE of the item tiles
put() { rm -rf $W $C; mkdir -p $W $C; cp -a /tmp/fix/$1/store $W/store; for d in kpp kppbook; do [ -d /tmp/fix/$1/$d ] && cp -a /tmp/fix/$1/$d $C/$d; done; rm -f /tmp/cc.log; }
snap() { ( cd "$1" 2>/dev/null || exit; find . -type d -printf '%P d %m %U:%G\n'; find . ! -type d -printf '%P %y %m %U:%G %s %T@ %l\n'; find . -type f -size -10240k -exec sha256sum {} + ) | sed '/dirmeta f /s/ [0-9.]* *$//' | sort; }   # .dirmeta is written anew: its time is not compared
sync1() { # SCENARIO before|after [VAR=VALUE...] -> /tmp/res/SCENARIO.before|after
  s=$1 v=$2; shift 2; put $s
  env KPPCC=1 KPPCC_BOOK=1 KPPCC_STORE=$W/store KPPCC_LOG=/tmp/cc.log "$@" LD_PRELOAD=$PRE$O/$v/libkppcc.so timeout 60 ${LIM:+prlimit --nofile=$LIM} $A 2>/dev/null; echo "exit $?" > /tmp/res/$s.$v
  { echo "== store"; snap $W/store; echo "== cache"; snap $C; echo "== log"; sed 's/ pid [0-9]*//' /tmp/cc.log; } >> /tmp/res/$s.$v
}
both() { # SCENARIO TITLE [VAR=VALUE...]; LIM = limit of open files, NEW = build to compare with "before"
  s=$1 t=$2 a=${NEW:-after}; shift 2; sync1 $s before "$@"; sync1 $s $a "$@"
  if cmp -s /tmp/res/$s.before /tmp/res/$s.$a; then ok "$t: same result as before; $(sed -n 's/^init dir 0: //p' /tmp/res/$s.$a | cut -d, -f1-6)"; else bad "$t: differs"; diff /tmp/res/$s.before /tmp/res/$s.$a | head -20; fi
}
stored() { ls $W/store | grep -c '^[0-9a-f]\{32\}$'; }; cached() { ls $C/kpp | grep -c '^[0-9a-f]\{32\}$'; }
nth() { ls "$1" | grep '^[0-9a-f]\{32\}$' | sed -n "$2p"; }

fix_cold() { fix cold; $T/ccfiles make $X/store 1 410; }
fix_warm() { fix warm; cp -a /tmp/fix/cold/store/[0-9a-f]* $X/store/; rm -f $X/store/*.tmp; cp -a $X/store/[0-9a-f]* $X/kpp/; rm -rf $X/kpp/book; }
fix_mixed() { fix mixed; $T/ccfiles make $X/store 1 40; $T/ccfiles make $X/kpp 21 40; $T/ccfiles make $X/store/book 500 20; $T/ccfiles make $X/kppbook 510 20; }
same() {
  echo "== same result as before"
  fix_cold; touch -d '2026-01-02 03:04:05' $X/store/*; chown 9000:21 $X/store/0* $X/store/1*; chmod 600 $X/store/2*; echo x > $X/store/$(nth $X/store 5).tmp; echo x > $X/kpp/$(nth $X/store 6).tmp; echo y > $X/kpp/foreign.tmp; echo z > $X/store/README
  both cold "after a reboot, 410 files"
  chk "all restored" "$(cached)" 410; d=0; for i in 1 77 205 333 410; do n=$(nth $W/store $i); cmp -s $W/store/$n $C/kpp/$n || d=1; done; chk "restored files identical" $d 0
  fix_warm; both warm "restart without a reboot, all 410 in both"
  fix_mixed; f=$X/kpp/$(nth $X/kpp 3); g=$X/store/${f##*/}; [ -f $g ] || cp $f $g; printf 'newer in the cache' > $f
  both mixed "20 only in the store, 20 in both, 20 only in the cache, item tiles too"; n=${f##*/}
  chk "a file already in the cache is not replaced" "$(cat $C/kpp/$n)" "newer in the cache"; chk "cache-only files are saved" "$(stored)" 60
}
odd() {
  echo "== damaged, foreign and missing things: same result as before"
  fix bad; $T/ccfiles make $X/store 1 30; S=$X/store; a=$(nth $S 2); head -c 900 $S/$a > /tmp/q; cat /tmp/q > $S/$a; a=$(nth $S 9); : > $S/$a; a=$(nth $S 15); z=$(stat -c %s $S/$a); { head -c 48 $S/$a; head -c $((z - 48)) /dev/zero; } > /tmp/q; cat /tmp/q > $S/$a
  a=$(nth $S 30); head -c 5000000 /dev/zero > $S/$a; cp $S/$(nth $S 4) $X/kpp/; a=$(nth $S 4); echo junk > $S/$a   # the last one is bad in the store but present in the cache: stays
  both bad "damaged store files (cut, empty, zeros, 5 MB)"; chk "damaged ones dropped, the rest kept" "$(stored)/$(cached)" 26/26
  fix odd; $T/ccfiles make $X/store 1 12; $T/ccfiles make /tmp 900 1; o=$(ls /tmp | grep '^[0-9a-f]\{32\}$'); S=$X/store; P=000000000000000000000000000000
  mkfifo $S/${P}a1; mkdir $S/${P}a2; ln -s /tmp/$o $S/${P}a3; ln -s /nonexistent $S/${P}a4; mknod $S/${P}a5 c 1 3 2>/dev/null; mkdir $X/kpp/$(nth $S 9); ln -s /nonexistent $X/kpp/$(nth $S 11); mkdir $S/${P}b1.tmp; cp /tmp/$o $S/ABCDEF00000000000000000000000000
  both odd "pipe, directory, links, device among the files"
  fix nometa; $T/ccfiles make $X/store 1 5; rm -rf $X/kpp $X/kppbook; both nometa "cache directory missing, no .dirmeta"; [ -e $C/kpp ] && bad "directory invented" || ok "no directory invented"
  fix meta; $T/ccfiles make $X/store 1 5; rm -rf $X/kpp $X/kppbook; echo "9000 21 770" > $X/store/.dirmeta; echo "0 0 7777" > $X/store/book/.dirmeta; both meta "cache directory missing, .dirmeta good / bad"; chk "directory recreated as recorded" "$(stat -c %u:%g:%a $C/kpp)" 9000:21:770
  fix limit; $T/ccfiles make $X/store 1 20; $T/ccfiles make $X/kpp 100 40; both limit "store limit of 1 MB" KPPCC_MAX_MB=1; [ $(cat $W/store/[0-9a-f]* 2>/dev/null | wc -c) -le 1048576 ] && ok "store within its limit" || bad "store above its limit"
  fix empty; both empty "nothing to do"
}
errors() {
  echo "== errors while restoring: store untouched, nothing half-written"
  fix err; $T/ccfiles make $X/store 1 60; echo "0 0 755" > $X/store/.dirmeta; echo "0 0 755" > $X/store/book/.dirmeta; h=$(cd $X/store && sha256sum [0-9a-f]* 2>/dev/null | sha256sum)
  for f in open write close rename read; do PRE=$T/libfault.so:; both err "$f fails" KPPFAULT=$f; PRE=
    chk "$f: store intact, cache empty" "$( (cd $W/store && sha256sum [0-9a-f]* 2>/dev/null) | sha256sum | cut -c1-12)/$(ls $C/kpp | wc -l)" "$(echo $h | cut -c1-12)/0"; done
  put err; env KPPFAULT=kill KPPFAULT_N=33 KPPCC=1 KPPCC_STORE=$W/store LD_PRELOAD=$T/libfault.so:$O/after/libkppcc.so $A 2>/dev/null; chk "killed at file 33: finished files + one leftover" "$(cached)+$(ls $C/kpp | grep -c tmp)" 32+1
  d=0; for f in $C/kpp/*; do case $f in *.tmp) ;; *) cmp -s $f $W/store/${f##*/} || d=1 ;; esac; done; chk "the finished ones are whole" $d 0
  env KPPCC=1 KPPCC_STORE=$W/store LD_PRELOAD=$O/after/libkppcc.so $A; chk "next start completes it" "$(cached)+$(ls $C/kpp | grep -c tmp), store $(stored)" "60+0, store 60"
  echo "== switches"
  fix_mixed; put mixed; rm -f /tmp/t; env KPPCC_STORE=$W/store KPPTIMING=/tmp/t LD_PRELOAD=$O/after/libkppcc.so $A; chk "KPPCC off: nothing restored" "$(cached)" 40; grep -q restored /tmp/t && bad "sync ran" || ok "KPPCC off: no sync"
  put mixed; rm -f /tmp/t; env KPPCC=1 KPPCC_BOOK=1 KPPCC_STORE=$W/store KPPTIMING=/tmp/t LD_PRELOAD=$O/after/libkppcc.so $A; cat /tmp/t
  chk "stages with KPPTIMING" "$(awk '{ print $4 }' /tmp/t | tr '\n' ' ')" "constructor dir=0 dir=0 dir=0 dir=1 dir=1 dir=1 end "; awk '{ if ($1 + 0 < p) exit 1; p = $1 + 0 }' /tmp/t && ok "times ascend" || bad "times do not ascend"
  grep -q "dir=0 restored store=40 restored=20 " /tmp/t && ok "counts in the stage lines" || bad "counts in the stage lines"
}
limits() { # few descriptors
  echo "== not enough descriptors: as many files restored as with one at a time"
  fix few; $T/ccfiles make $X/store 1 16; $T/ccfiles make $X/store/book 500 10; $T/ccfiles make $X/kpp 13 8; full=0; started=0
  for LIM in 4 5 6 8 9 10 12 20; do both few "at most $LIM open files"; [ "$(head -n 1 /tmp/res/few.after)" = "exit 0" ] && started=$((started + 1)); [ "$(cached)+$(ls $C/kppbook | wc -l)" = 20+10 ] && { full=$((full + 1)); [ $LIM -le 9 ] && low=1; }; done; LIM=
  [ $started -ge 7 ] && [ $full -ge 7 ] && [ "$low" = 1 ] && ok "everything restored at $full of $started limits, also below the queue of 8" || bad "restored at $full of $started limits (low: $low)"
  PRE=$T/libfault.so:; for e in 23 24; do for k in 1 3 7; do both few "errno $e beyond $k open" KPPFAULT=nofile KPPFAULT_N=$k KPPFAULT_ERRNO=$e; chk "   all restored" "$(cached)+$(ls $C/kppbook | wc -l)" 20+10; done; done; PRE=
}
sizes() { # "trap": the build that dies at a signed overflow
  echo "== huge files next to ordinary ones"; NEW=trap
  P=0000000000000000000000000000; for z in 2147483000 2147483647 2147479553 4194304 4194305; do fix big; $T/ccfiles make $X/store 1 6; truncate -s $z $X/store/${P}00c1; $T/ccfiles make $X/store 7 6; truncate -s $z $X/store/${P}00c2; $T/ccfiles make $X/store 13 6
    both big "two files of $z bytes among 18"; chk "   exit status, ordinary files restored" "$(head -n 1 /tmp/res/big.trap), $(cached)" "exit 0, 18"; done; NEW=
}
meta() { # .dirmeta: who may use the cache directory after the next boot
  M=$W/store/.dirmeta; run() { env KPPCC=1 KPPCC_STORE=$W/store KPPCC_LOG=/tmp/cc.log "$@" $A; }; now=$O/after/libkppcc.so
  fix rec; $T/ccfiles make $X/store 1 3; rm -rf $X/kpp $X/kppbook
  try() { put rec; printf -- "$1" > $M; run LD_PRELOAD=$O/${2:-after}/libkppcc.so; [ -d $C/kpp ] && r="$(stat -c %u:%g:%a $C/kpp) $(cached)" || r=none; [ "$(stored)" = 3 ] || r="$r, store damaged"; echo "$r"; }
  echo "== directory missing: only the whole line recreates it"; echo "   the reference copy with a cut line '9000 21 7': $(try '9000 21 7' before)"
  chk "whole line" "$(try '9000 21 770\n')" "9000:21:770 3"; chk "owner only" "$(try '0 0 700\n')" "0:0:700 3"
  l='9000 21 770'; i=0; r=""; while [ $i -le ${#l} ]; do r="$r$(try "$(printf %s "$l" | head -c $i)") "; i=$((i + 1)); done; chk "cut after 0..${#l} characters" "$r" "$(printf 'none %.0s' 0 1 2 3 4 5 6 7 8 9 10 11)"
  for x in '9000 21 7\n' '9000 21 070\n' '9000 21 077\n' '9000 21 577\n' '9000 21 1770\n' '9000 21 0770\n' '9000 21\n' '9000 770\n' '9000 21 770 \n' '9000 21 770\nx' '9000 21 770\n\0' '9000  21 770\n' ' 9000 21 770\n' '+9000 21 770\n' '-1 21 770\n' '9000 21 778\n' '9000 21 770\r\n' '99999999999 21 770\n' 'x\n' '\0\0\0\0'; do
    r=$(try "$x"); [ "$r" = none ] && ok "refused: '$x'" || bad "accepted: '$x' -> $r"; done
  echo "== replaced as a whole or not at all"
  fix old; $T/ccfiles make $X/store 1 3; rm -rf $X/kppbook; chown 9000:21 $X/kpp; chmod 770 $X/kpp; echo "9000 21 750" > $X/store/.dirmeta
  for f in open write fsync close rename; do put old; run KPPFAULT=$f LD_PRELOAD=$T/libfault.so:$now; chk "$f fails: the old line stays, no leftover" "$(cat $M), $(ls -A $W/store | grep -c dirmeta), $(grep -c 'dirmeta not written' /tmp/cc.log)" "9000 21 750, 1, 1"; done
  put old; run KPPFAULT=kill LD_PRELOAD=$T/libfault.so:$now 2>/dev/null; chk "killed before the rename: the old line stays" "$(cat $M)" "9000 21 750"
  run LD_PRELOAD=$now; chk "next start: new line, no leftover" "$(cat $M), $(ls -A $W/store | grep -c dirmeta)" "9000 21 770, 1"
  i=$(stat -c '%i %Y %Z' $M); sleep 1; run LD_PRELOAD=$now; chk "unchanged directory: not written again" "$(stat -c '%i %Y %Z' $M)" "$i"
  printf '9000 21 7' > $M; run LD_PRELOAD=$now; chk "cut line repaired while the directory exists" "$(cat $M)" "9000 21 770"
  chmod 007 $C/kpp; run LD_PRELOAD=$now; chk "a mode that locks the owner out is not recorded" "$(cat $M)" "9000 21 770"
}
calls() {
  echo "== system calls (whole process), before -> after"
  fix_cold; fix_warm
  for s in cold warm; do for v in before after; do put $s; QEMU_STRACE=1 KPPCC=1 KPPCC_STORE=$W/store LD_PRELOAD=$O/$v/libkppcc.so $A 2> /tmp/st.$v; done
    echo "CALLS $s: $(wc -l < /tmp/st.before) -> $(wc -l < /tmp/st.after); with a full path to resolve: $(grep -c '"/' /tmp/st.before) -> $(grep -c '"/' /tmp/st.after)"
    [ $(wc -l < /tmp/st.after) -lt $(wc -l < /tmp/st.before) ] && ok "$s: fewer calls" || bad "$s: not fewer calls"; done
  sed 's/^[0-9]* \([a-z0-9_]*\)(.*/\1/' /tmp/st.after | sort | uniq -c | sort -rn | head -4 | tr '\n' ' '; echo
}
small() { # the tmpfs of the caches has room for only a part of the store: the same files are left out, the reserve stays free
  fix_cold; both cold "tmpfs of $(df -k /mnt | awk 'NR == 2 { print $2 }') KB"
  k=$(df -k /mnt | awk 'NR == 2 { print $4 }'); [ "$k" -ge 30000 ] && [ "$(cached)" -gt 50 ] && [ "$(cached)" -lt 410 ] && ok "$(cached) of 410 restored, $k KB left free" || bad "$(cached) restored, $k KB free"; chk "store complete" "$(stored)" 410
}
bench() { # start of a program with the library, alternating before / after: wall clock and CPU time, milliseconds
  S=/disk/store; mkdir -p $S; $T/ccfiles make $S 1 410; echo "$(ls $S | wc -l) files, $(du -sk $S | cut -f1) KB, load $(cut -d' ' -f1-2 /proc/loadavg)"
  export KPPCC=1 KPPCC_STORE=$S; r=$T/libreaddir.so; V=${VARIANTS:-before after}
  cold() { rm -rf $C; mkdir -p $C/kpp; $T/ccfiles evict $S; }; warm() { rm -rf $C; mkdir -p $C/kpp; }; kept() { :; }
  for m in cold warm kept; do n=0; while [ $n -lt ${N:-15} ]; do for v in $V; do $m; echo "$m $v $($T/ccfiles time $r:$O/$v/libkppcc.so $A)"; done; n=$((n + 1)); done; chk "$m: all files there" "$(ls $C/kpp | wc -l)" 410; done > /tmp/b
  n=0; while [ $n -lt 9 ]; do echo "none - $($T/ccfiles time $r $A)"; n=$((n + 1)); done >> /tmp/b
  grep '^FAIL' /tmp/b && F=$((F + 1))
  st() { awk -v m=$1 -v v=$2 -v c=$3 '$1 == m && $2 == v { print $c / 1000 }' /tmp/b | sort -n | awk '{ a[NR] = $1 } END { printf "%7.1f %7.1f", a[1], a[int((NR + 1) / 2)] }'; }
  echo "                      wall min  median  CPU min  median"; printf '%-22s%s %s\n' "no library" "$(st none - 3)" "$(st none - 4)"
  for m in cold warm kept; do for v in $V; do printf '%-22s%s %s\n' "$m $v" "$(st $m $v 3)" "$(st $m $v 4)"; done; done
  echo "cold: empty cache, store read from the disk; warm: empty cache, store in memory; kept: everything already in the cache"
}
"$1"; [ $1 = bench ] || [ $N1 -gt 0 ] || bad "nothing was checked"; echo "== FAILS: $F, passed $N1"; exit $F
