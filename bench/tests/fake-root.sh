# sourced by device-cases.sh and selftest.sh: new = an empty stand-in for the Kindle in $KB_ROOT (needs $T and $HERE)
new() {
  # another folder every time: what an interrupted case has left behind may still be writing into the old one
  [ -z "${KB_ROOT:-}" ] || { chmod -R u+w "$KB_ROOT"; rm -rf "$KB_ROOT"; } 2>/dev/null
  nr=$((${nr:-0}+1)); export KB_ROOT="$T/kindle$nr"; S=$KB_ROOT/state; K=$KB_ROOT/var/local/kppfast
  mkdir -p "$S/shadow" "$K/lib" "$KB_ROOT/bin" "$KB_ROOT/dev" "$KB_ROOT/tmp" "$KB_ROOT/proc/100" "$KB_ROOT/var/local/kpp2"
  [ -x "$T/fake" ] || { cp "$HERE/tests/fake-kindle.sh" "$T/fake" && chmod 755 "$T/fake"; }
  for c in usleep sleep pidof flock lipc-get-prop lipc-set-prop stop start powerd_test kinject; do ln -s "$T/fake" "$KB_ROOT/bin/$c"; done
  # the scripts as they are, except line 1: the Kindle's shell prefers its built-in usleep, pidof... to PATH, but not to functions
  for f in kpp-bench.sh dismiss-error.sh; do
    { for c in usleep sleep pidof flock; do printf '%s() { "$KB_ROOT/bin/%s" "$@"; }; ' $c $c; done; echo 'md5sum() { [ ! -e "$KB_ROOT/state/blind" ] && command md5sum "$@"; }'; tail -n +2 "$HERE/$f"; } > "$KB_ROOT/bin/$f"; done
  # his configuration: more than any old baseline knows
  printf 'KPPFS_STAT=1\nKPPSEARCH=1\nKPPWINDOW=5\n' > "$K/env"; echo /var/local/kppfast/lib/libkppfs.so > "$K/preload.list"; echo "00 libkppfs.so" > "$K/lib/SHA256SUMS"
  conf_files=$(cat "$K/env" "$K/preload.list" "$K/lib/SHA256SUMS")
  echo KPPMainApp > "$KB_ROOT/proc/100/comm"; echo "100 (KPPMainApp) S 1 1 1 0 -1 0 0 0 0 0 100 50 0 0 20 0 80 0 1000 0 0" > "$KB_ROOT/proc/100/stat"
  echo "cpu 1 1 1 1 1 1 1 0" > "$KB_ROOT/proc/stat"; echo "MemFree: 1 kB" > "$KB_ROOT/proc/meminfo"; echo "100.00 0.00" > "$KB_ROOT/proc/uptime"
  # started 10 s after the boot, now 100 s: young, so that an exit would count as a crash
  for f in pid:100 last:100 born:10 us:100000000 app:com.lab126.KPPMainApp power:active saver:0 pos:0; do echo "${f#*:}" > "$S/${f%%:*}"; done
  : > "$S/events"; : > "$S/calls"; : > "$S/actions"; : > "$S/ssh"
  dd if=/dev/zero bs=1280 count=1680 2>/dev/null | tr '\0' z > "$KB_ROOT/dev/fb0"
  [ "$("$KB_ROOT/bin/pidof" KPPMainApp)" = 100 ] && [ "$(PATH=$KB_ROOT/bin:$PATH; command -v stop)" = "$KB_ROOT/bin/stop" ] || real
}
# without the stand-ins the real commands would run, on a Kindle the real "stop kppmainapp" (a /tmp mounted noexec is enough)
real() { echo "FAIL: the stand-ins in $KB_ROOT/bin do not run, nothing was tested"; exit 1; }
keep() { for f in tmp/kppmainapp_crash_counter.txt tmp/kppfast.fails var/local/kppfast/starts var/local/kppfast/disabled; do cp "$KB_ROOT/$f" "$S/shadow/" 2>/dev/null; done; }      # what a case has put there itself
