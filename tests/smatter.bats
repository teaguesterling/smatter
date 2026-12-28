#!/usr/bin/env bats

setup() {
  SM="$BATS_TEST_DIRNAME/../smatter"
  CASES="$BATS_TEST_DIRNAME/cases"
  D=$(mktemp -d)
  cat >"$D/a.sh" <<'EOS'
#!/bin/sh
#---
#title: demo
# a comment
#hosts: node01
#---
echo hi
EOS
}

teardown() { rm -rf "$D"; }

@test "golden cases: validate output and exit code match every .expect" {
  cd "$CASES"
  n=0
  for f in *.sh; do
    name=${f%.sh}
    got=$({ "$SM" validate "$f" 2>&1; echo "exit: $?"; })
    [ "$got" == "$(cat "$name.expect")" ] || { echo "FAIL $name: $got"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -ge 20 ]
}

@test "every golden case has an expect file" {
  cd "$CASES"
  for f in *.sh; do [ -f "${f%.sh}.expect" ]; done
}

@test "extract prints key lines only" {
  run "$SM" extract "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'title: demo\nhosts: node01' ]
}

@test "get prints a value; value with ': ' kept whole" {
  printf '#---\n#title: a: b\n#---\n' >"$D/b.sh"
  run "$SM" get title "$D/b.sh"
  [ "$status" -eq 0 ]
  [ "$output" == "a: b" ]
}

@test "get of a missing key exits 2 and prints nothing" {
  run "$SM" get nope "$D/a.sh"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
}

@test "get on an invalid file exits 1" {
  printf '#---\n#bad\n#---\n' >"$D/b.sh"
  run "$SM" get title "$D/b.sh"
  [ "$status" -eq 1 ]
}

@test "split: front matter to stderr, rest to stdout" {
  "$SM" split "$D/a.sh" >"$D/out" 2>"$D/err"
  [ "$(cat "$D/out")" == $'#!/bin/sh\necho hi' ]
  [ "$(cat "$D/err")" == $'---\ntitle: demo\n a comment\nhosts: node01\n---' ]
}

@test "split of a file with no block copies it to stdout" {
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  run "$SM" split "$D/b.sh"
  [ "$output" == $'#!/bin/sh\ntrue' ]
}

@test "inject puts the block after shebang and SBATCH lines" {
  printf '#!/bin/bash\n#SBATCH -c 4\nsrun true\n' >"$D/s.sh"
  printf 'title: job\nhosts: a\n' >"$D/fm.yml"
  run "$SM" inject "$D/fm.yml" "$D/s.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/bash\n#SBATCH -c 4\n#---\n#title: job\n#hosts: a\n#---\nsrun true' ]
  # not in place: file unchanged
  [ "$(wc -l <"$D/s.sh")" -eq 3 ]
}

@test "inject handles an sbang double shebang" {
  printf '#!/bin/sh /opt/sbang\n#!/bin/bash\ntrue\n' >"$D/s.sh"
  printf 'title: x\n' >"$D/fm.yml"
  run "$SM" inject "$D/fm.yml" "$D/s.sh"
  [ "$output" == $'#!/bin/sh /opt/sbang\n#!/bin/bash\n#---\n#title: x\n#---\ntrue' ]
}

@test "inject refuses a file that already has a block" {
  printf 'title: x\n' >"$D/fm.yml"
  run "$SM" inject "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 1 ]
}

@test "inject refuses front matter that makes an invalid block" {
  printf 'not valid\n' >"$D/fm.yml"
  run "$SM" inject "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 1 ]
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  run "$SM" inject "$D/fm.yml" "$D/b.sh"
  [ "$status" -eq 1 ]
  [ "$(cat "$D/b.sh")" == $'#!/bin/sh\ntrue' ]
}

@test "inject -i edits in place and keeps the mode" {
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  chmod 750 "$D/b.sh"
  printf 'title: x\n' >"$D/fm.yml"
  run "$SM" inject -i "$D/fm.yml" "$D/b.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(stat -c %a "$D/b.sh")" == 750 ]
  [ "$(cat "$D/b.sh")" == $'#!/bin/sh\n#---\n#title: x\n#---\ntrue' ]
  [ -z "$(ls -A "$D" | grep '^\.smatter')" ]
}

@test "add does not overwrite, adds new keys at the end of the block" {
  run "$SM" add "title: other" "class: change" "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\n#---\n#title: demo\n# a comment\n#hosts: node01\n#class: change\n#---\necho hi' ]
}

@test "set overwrites in place" {
  run "$SM" set "title: other" "$D/a.sh"
  [ "$output" == $'#!/bin/sh\n#---\n#title: other\n# a comment\n#hosts: node01\n#---\necho hi' ]
}

@test "set with an empty value is refused: an empty value is not in the grammar" {
  run "$SM" set "title:" "$D/a.sh"
  [ "$status" -eq 1 ]
  [[ "$output" != *"#title:"* ]]
}

@test "add creates a block when there is none" {
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  run "$SM" add "title: x" "hosts: a" "$D/b.sh"
  [ "$output" == $'#!/bin/sh\n#---\n#title: x\n#hosts: a\n#---\ntrue' ]
}

@test "rm removes keys; a missing key is not an error" {
  run "$SM" rm hosts nope "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\n#---\n#title: demo\n# a comment\n#---\necho hi' ]
}

@test "rm on a file with no block leaves it as is" {
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  run "$SM" rm title "$D/b.sh"
  [ "$output" == $'#!/bin/sh\ntrue' ]
}

@test "set -i keeps the mode and edits in place" {
  chmod 700 "$D/a.sh"
  run "$SM" set -i "title: new" "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$(stat -c %a "$D/a.sh")" == 700 ]
  run "$SM" get title "$D/a.sh"
  [ "$output" == new ]
}

@test "add -i and rm -i work in place" {
  run "$SM" add -i "class: change" "$D/a.sh"
  run "$SM" get class "$D/a.sh"
  [ "$output" == change ]
  run "$SM" rm -i class "$D/a.sh"
  run "$SM" get class "$D/a.sh"
  [ "$status" -eq 2 ]
}

@test "a missing final newline survives an edit" {
  printf '#!/bin/sh\n#---\n#title: x\n#---\ntrue' >"$D/b.sh"
  "$SM" set -i "title: y" "$D/b.sh"
  [ "$(tail -c4 "$D/b.sh")" == true ]
}

@test "an edit with a bad item fails and writes nothing" {
  run "$SM" set "Bad Key: x" "$D/a.sh"
  [ "$status" -eq 64 ]
  run "$SM" set "title: caf$(printf '\xc3\xa9')" "$D/a.sh"
  [ "$status" -eq 1 ]
}

@test "commands refuse an invalid file with exit 1" {
  printf '#---\n#bad\n#---\n' >"$D/b.sh"
  for c in extract split; do
    run "$SM" "$c" "$D/b.sh"
    [ "$status" -eq 1 ]
  done
  run "$SM" set "title: x" "$D/b.sh"
  [ "$status" -eq 1 ]
}

@test "validate reports FILE:LINE: message" {
  printf '#---\n#bad\n#---\n' >"$D/b.sh"
  run "$SM" validate "$D/b.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == "$D/b.sh:2: "* ]]
}

@test "usage error exits 64" {
  run "$SM"
  [ "$status" -eq 64 ]
  run "$SM" frobnicate
  [ "$status" -eq 64 ]
}

@test "sourcing defines the function and runs nothing" {
  run bash -c "source '$SM'; declare -F smatter; smatter get title '$D/a.sh'"
  [ "$status" -eq 0 ]
  [[ "$output" == $'smatter\ndemo' ]]
}

@test "a body NUL is valid, but no command rewrites a file that holds one" {
  printf '#!/bin/sh\n#---\n#title: x\n#---\necho a\000b\n' >"$D/n.sh"
  cp "$D/n.sh" "$D/n.orig"
  run "$SM" validate "$D/n.sh"
  [ "$status" -eq 0 ]
  run "$SM" get title "$D/n.sh"
  [ "$output" == x ]
  run "$SM" set -i "title: y" "$D/n.sh"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  run "$SM" add -i "class: change" "$D/n.sh"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  run "$SM" rm -i title "$D/n.sh"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  run "$SM" split "$D/n.sh"
  [ "$status" -eq 1 ]
}

@test "inject -f replaces an existing block; --force and -i -f work too" {
  printf 'title: new\n' >"$D/fm.yml"
  run "$SM" inject "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 1 ]
  run "$SM" inject -f "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\n#---\n#title: new\n#---\necho hi' ]
  run "$SM" inject --force "$D/fm.yml" "$D/a.sh"
  [ "$output" == $'#!/bin/sh\n#---\n#title: new\n#---\necho hi' ]
  # not in place: file unchanged
  [ "$(wc -l <"$D/a.sh")" -eq 7 ]
  run "$SM" inject -i -f "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(cat "$D/a.sh")" == $'#!/bin/sh\n#---\n#title: new\n#---\necho hi' ]
  printf '#!/bin/sh\n#---\n#title: x\n#---\ntrue\n' >"$D/c.sh"
  run "$SM" inject -f -i "$D/fm.yml" "$D/c.sh"
  [ "$(cat "$D/c.sh")" == $'#!/bin/sh\n#---\n#title: new\n#---\ntrue' ]
}

@test "inject -f on a file with no block acts as inject" {
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  printf 'title: x\n' >"$D/fm.yml"
  run "$SM" inject -f "$D/fm.yml" "$D/b.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\n#---\n#title: x\n#---\ntrue' ]
}

@test "inject -f refuses an invalid existing block and invalid new front matter; nothing is written" {
  printf '#!/bin/sh\n#---\nbad\n#---\ntrue\n' >"$D/b.sh"
  cp "$D/b.sh" "$D/b.orig"
  printf 'title: x\n' >"$D/fm.yml"
  run "$SM" inject -i -f "$D/fm.yml" "$D/b.sh"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/b.orig"
  printf 'not valid\n' >"$D/fm.yml"
  cp "$D/a.sh" "$D/a.orig"
  run "$SM" inject -i -f "$D/fm.yml" "$D/a.sh"
  [ "$status" -eq 1 ]
  cmp "$D/a.sh" "$D/a.orig"
}

@test "clear removes the block; -i edits in place and keeps the mode" {
  run "$SM" clear "$D/a.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\necho hi' ]
  [ "$(wc -l <"$D/a.sh")" -eq 7 ]
  chmod 750 "$D/a.sh"
  run "$SM" clear -i "$D/a.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(cat "$D/a.sh")" == $'#!/bin/sh\necho hi' ]
  [ "$(stat -c %a "$D/a.sh")" == 750 ]
  [ -z "$(ls -A "$D" | grep '^\.smatter')" ]
}

@test "clear of a file with no block leaves it as is and exits 0" {
  printf '#!/bin/sh\ntrue' >"$D/b.sh"
  cp "$D/b.sh" "$D/b.orig"
  run "$SM" clear "$D/b.sh"
  [ "$status" -eq 0 ]
  [ "$output" == $'#!/bin/sh\ntrue' ]
  run "$SM" clear -i "$D/b.sh"
  [ "$status" -eq 0 ]
  cmp "$D/b.sh" "$D/b.orig"
}

@test "clear of an invalid block exits 1 and writes nothing" {
  printf '#!/bin/sh\n#---\nbad\n#---\ntrue\n' >"$D/b.sh"
  cp "$D/b.sh" "$D/b.orig"
  run "$SM" clear -i "$D/b.sh"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/b.orig"
}

@test "clear then inject round-trips; clear usage errors exit 64" {
  run "$SM" clear
  [ "$status" -eq 64 ]
  run "$SM" clear a b
  [ "$status" -eq 64 ]
  printf 'title: x\n' >"$D/fm.yml"
  printf '#!/bin/sh\ntrue\n' >"$D/b.sh"
  "$SM" inject -i "$D/fm.yml" "$D/b.sh"
  "$SM" clear -i "$D/b.sh"
  [ "$(cat "$D/b.sh")" == $'#!/bin/sh\ntrue' ]
}

@test "a failed temp write leaves the script as it was and no temp file" {
  cp "$D/a.sh" "$D/a.orig"
  run bash -c "source '$SM'; trap '' XFSZ; ulimit -f 0; smatter set -i 'title: other' '$D/a.sh'"
  [ "$status" -ne 0 ]
  cmp "$D/a.sh" "$D/a.orig"
  [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
}

@test "a result over 64 KiB is refused and nothing is written" {
  python3 -I - "$D/big.sh" <<'EOS'
import sys
head = b"#!/bin/sh\n"
body = b"echo " + b"a" * 100 + b"\n"
data = head + body
pad = 65530 - len(data)
data += b"#" + b"y" * (pad - 2) + b"\n"
open(sys.argv[1], "wb").write(data)
EOS
  [ "$(wc -c <"$D/big.sh")" -eq 65530 ]
  printf 'title: t\n' >"$D/fm.yml"
  cp "$D/big.sh" "$D/big.orig"
  run "$SM" inject -i "$D/fm.yml" "$D/big.sh"
  [ "$status" -ne 0 ]
  cmp "$D/big.sh" "$D/big.orig"
}

@test "inject refuses a NUL in FM.yml" {
  printf 'a: b\000c\n' >"$D/fm.yml"
  printf '#!/bin/sh\necho hi\n' >"$D/p.sh"
  cp "$D/p.sh" "$D/p.orig"
  run "$SM" inject -i "$D/fm.yml" "$D/p.sh"
  [ "$status" -ne 0 ]
  cmp "$D/p.sh" "$D/p.orig"
}

@test "clear and inject -f share the write guards: failed write, 64 KiB cap, NUL in FM.yml" {
  cp "$D/a.sh" "$D/a.orig"
  run bash -c "source '$SM'; trap '' XFSZ; ulimit -f 0; smatter clear -i '$D/a.sh'"
  [ "$status" -ne 0 ]
  cmp "$D/a.sh" "$D/a.orig"
  printf 'title: new\n' >"$D/fm.yml"
  run bash -c "source '$SM'; trap '' XFSZ; ulimit -f 0; smatter inject -f -i '$D/fm.yml' '$D/a.sh'"
  [ "$status" -ne 0 ]
  cmp "$D/a.sh" "$D/a.orig"
  [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
  printf 'title: x\000y\n' >"$D/nul.yml"
  run "$SM" inject -f -i "$D/nul.yml" "$D/a.sh"
  [ "$status" -ne 0 ]
  cmp "$D/a.sh" "$D/a.orig"
  # a valid file of 65,530 bytes with a small block: the new block would pass the cap
  python3 -I - "$D/big.sh" <<'EOS'
import sys
d = b"#!/bin/sh\n#---\n#t: x\n#---\n"
d += b"#" + b"y" * (65530 - len(d) - 2) + b"\n"
open(sys.argv[1], "wb").write(d)
EOS
  [ "$(wc -c <"$D/big.sh")" -eq 65530 ]
  cp "$D/big.sh" "$D/big.orig"
  printf 'title: a long new title here\n' >"$D/fm2.yml"
  run "$SM" inject -f -i "$D/fm2.yml" "$D/big.sh"
  [ "$status" -ne 0 ]
  cmp "$D/big.sh" "$D/big.orig"
}

@test "inject -i refuses a missing or unreadable FM.yml; script unchanged, no temp file" {
  printf '#!/bin/sh\necho hi\n' >"$D/orig.sh"
  cp "$D/orig.sh" "$D/b.sh"
  run "$SM" inject -i "$D/none.yml" "$D/b.sh"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/orig.sh"
  run bash -c "source '$SM'; smatter inject -i '$D/none.yml' '$D/b.sh'"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/orig.sh"
  [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
  if [ "$(id -u)" -eq 0 ]; then skip "root reads a mode 000 file"; fi
  printf 'x: 1\n' >"$D/locked.yml"
  chmod 000 "$D/locked.yml"
  run "$SM" inject -i "$D/locked.yml" "$D/b.sh"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/orig.sh"
  run bash -c "source '$SM'; smatter inject -i '$D/locked.yml' '$D/b.sh'"
  [ "$status" -eq 1 ]
  cmp "$D/b.sh" "$D/orig.sh"
  [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
}

@test "inject -i without -f refuses a missing FM.yml on a file with no block" {
  printf '#!/bin/sh\necho hi\n' >"$D/n.sh"
  cp "$D/n.sh" "$D/n.orig"
  run "$SM" inject -i "$D/none.yml" "$D/n.sh"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  run bash -c "source '$SM'; smatter inject -i '$D/none.yml' '$D/n.sh'"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
}

@test "inject -i refuses a folder as FM.yml; - and a process substitution still work" {
  printf '#!/bin/sh\necho hi\n' >"$D/n.sh"
  cp "$D/n.sh" "$D/n.orig"
  mkdir "$D/dir"
  run "$SM" inject -i "$D/dir" "$D/n.sh"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  run bash -c "source '$SM'; smatter inject -i '$D/dir' '$D/n.sh'"
  [ "$status" -eq 1 ]
  cmp "$D/n.sh" "$D/n.orig"
  printf 'title: via stdin\n' | "$SM" inject -i - "$D/n.sh"
  grep -q '^#title: via stdin$' "$D/n.sh"
  printf '#!/bin/sh\necho hi\n' >"$D/p.sh"
  run bash -c "'$SM' inject -i <(printf 'title: via fd\n') '$D/p.sh'"
  [ "$status" -eq 0 ]
  grep -q '^#title: via fd$' "$D/p.sh"
}

@test "inject -f -i with a missing, folder or unreadable FM.yml keeps a good existing block" {
  cp "$D/a.sh" "$D/a.orig"
  mkdir "$D/dir"
  for fm in "$D/none.yml" "$D/dir"; do
    run "$SM" inject -f -i "$fm" "$D/a.sh"
    [ "$status" -eq 1 ]
    cmp "$D/a.sh" "$D/a.orig"
    run bash -c "source '$SM'; smatter inject --force -i '$fm' '$D/a.sh'"
    [ "$status" -eq 1 ]
    cmp "$D/a.sh" "$D/a.orig"
  done
  if [ "$(id -u)" -ne 0 ]; then
    printf 'x: 1\n' >"$D/locked.yml"
    chmod 000 "$D/locked.yml"
    run "$SM" inject -f -i "$D/locked.yml" "$D/a.sh"
    [ "$status" -eq 1 ]
    cmp "$D/a.sh" "$D/a.orig"
  fi
  [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
}

# A stand-in tr on PATH: call number $TR_FAIL_ON passes 12 bytes and then exits 1; others run the real tr.
make_bad_tr() {
  mkdir -p "$D/bin"
  REAL_TR=$(command -v tr)
  cat >"$D/bin/tr" <<EOS
#!/bin/bash
n=\$(cat "$D/trcount" 2>/dev/null || echo 0)
n=\$((n + 1))
echo "\$n" >"$D/trcount"
if [ "\$n" -eq "\${TR_FAIL_ON:-0}" ]; then head -c 12; exit 1; fi
exec "$REAL_TR" "\$@"
EOS
  chmod +x "$D/bin/tr"
}

# bad_read_case N CMD...: run each command in command and sourced mode with call N of tr failing.
bad_read_case() {
  local n=$1 mode
  shift
  for mode in cmd src; do
    printf '#!/bin/sh\n#---\n#title: demo\n#---\necho x\n' >"$D/t.sh"
    printf 'title: new\nowner: me\n' >"$D/fm.yml"
    cp "$D/t.sh" "$D/t.orig"
    rm -f "$D/trcount"
    if [ "$mode" = cmd ]; then
      PATH="$D/bin:$PATH" TR_FAIL_ON=$n run "$SM" "$@"
    else
      PATH="$D/bin:$PATH" TR_FAIL_ON=$n run bash -c 'source "$1"; shift; smatter "$@"' _ "$SM" "$@"
    fi
    [ "$status" -ne 0 ] || { echo "exit 0 in $mode mode: $*"; return 1; }
    cmp "$D/t.sh" "$D/t.orig" || { echo "script changed in $mode mode: $*"; return 1; }
    [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ] || { echo "temp file left in $mode mode: $*"; return 1; }
  done
}

@test "a failed read of the script (tr fails after 12 bytes) writes nothing: set, rm, inject" {
  make_bad_tr
  bad_read_case 1 set -i 'title: other' "$D/t.sh"
  bad_read_case 1 rm -i title "$D/t.sh"
  bad_read_case 1 add -i 'x: 1' "$D/t.sh"
  bad_read_case 1 inject -i "$D/fm.yml" "$D/t.sh"
}

@test "a failed read of FM.yml (tr fails after 12 bytes) writes nothing: inject" {
  make_bad_tr
  printf '#!/bin/sh\necho x\n' >"$D/t.sh"
  for mode in cmd src; do
    printf 'title: new\nowner: me\n' >"$D/fm.yml"
    cp "$D/t.sh" "$D/t.orig"
    rm -f "$D/trcount"
    if [ "$mode" = cmd ]; then
      PATH="$D/bin:$PATH" TR_FAIL_ON=2 run "$SM" inject -i "$D/fm.yml" "$D/t.sh"
    else
      PATH="$D/bin:$PATH" TR_FAIL_ON=2 run bash -c 'source "$1"; smatter inject -i "$2" "$3"' _ "$SM" "$D/fm.yml" "$D/t.sh"
    fi
    [ "$status" -ne 0 ]
    cmp "$D/t.sh" "$D/t.orig"
    [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ]
  done
}

# A stand-in wc on PATH: mode "fail" exits 1 with no output; mode "empty" prints nothing and exits 0.
make_bad_wc() {
  mkdir -p "$D/bin"
  export REAL_WC D
  REAL_WC=$(command -v wc)
  cat >"$D/bin/wc" <<'EOS'
#!/bin/bash
n=$(cat "$D/wccount" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" >"$D/wccount"
[ "$n" -lt "${WC_FROM:-1}" ] && exec "$REAL_WC" "$@"
cat >/dev/null
[ "$WC_MODE" = empty ] && exit 0
exit 1
EOS
  chmod +x "$D/bin/wc"
}

# bad_wc_case MODE CMD...: run in command and sourced mode with a wc that fails or prints nothing.
bad_wc_case() {
  local wmode=$1 mode
  shift
  for mode in cmd src; do
    printf '#!/bin/sh\n#---\n#title: demo\n#---\necho x\n' >"$D/t.sh"
    printf 'title: new\nowner: me\n' >"$D/fm.yml"
    cp "$D/t.sh" "$D/t.orig"
    rm -f "$D/wccount"
    if [ "$mode" = cmd ]; then
      PATH="$D/bin:$PATH" WC_MODE=$wmode run "$SM" "$@"
    else
      PATH="$D/bin:$PATH" WC_MODE=$wmode run bash -c 'source "$1"; shift; smatter "$@"' _ "$SM" "$@"
    fi
    [ "$status" -ne 0 ] || { echo "exit 0 in $mode mode, wc $wmode: $*"; return 1; }
    cmp "$D/t.sh" "$D/t.orig" || { echo "script changed in $mode mode, wc $wmode: $*"; return 1; }
    [ -z "$(ls -A "$D" | grep '^\.smatter\.')" ] || { echo "temp file left in $mode mode, wc $wmode: $*"; return 1; }
  done
}

@test "a wc that fails or prints nothing writes nothing: set, add, rm, inject" {
  make_bad_wc
  local w
  for w in fail empty; do
    bad_wc_case $w set -i 'title: other' "$D/t.sh"
    bad_wc_case $w add -i 'x: 1' "$D/t.sh"
    bad_wc_case $w rm -i title "$D/t.sh"
    bad_wc_case $w inject -i "$D/fm.yml" "$D/t.sh"
  done
}

@test "a wc that fails on the result size check (second call) writes nothing" {
  make_bad_wc
  export WC_FROM=2
  bad_wc_case fail set -i 'title: other' "$D/t.sh"
  bad_wc_case empty set -i 'title: other' "$D/t.sh"
  bad_wc_case fail inject -i "$D/fm.yml" "$D/t.sh"
}

@test "inject - with stdin closed exits 1 and writes nothing" {
  printf '#!/bin/sh\necho x\n' >"$D/t.sh"
  cp "$D/t.sh" "$D/t.orig"
  run timeout 5 bash -c '"$1" inject -i - "$2" <&-' _ "$SM" "$D/t.sh"
  [ "$status" -eq 1 ]
  cmp "$D/t.sh" "$D/t.orig"
  run timeout 5 bash -c 'source "$1"; smatter inject -i - "$2" <&-' _ "$SM" "$D/t.sh"
  [ "$status" -eq 1 ]
  cmp "$D/t.sh" "$D/t.orig"
}

@test "inject refuses an FM.yml over 64 KiB before it is held in a variable; script unchanged" {
  printf '#!/bin/sh\necho x\n' >"$D/t.sh"
  cp "$D/t.sh" "$D/t.orig"
  head -c 65537 /dev/zero | tr '\0' 'a' >"$D/big.yml"
  run "$SM" inject -i "$D/big.yml" "$D/t.sh"
  [ "$status" -eq 1 ]
  [[ $output == *"larger than 64 KiB"* ]]
  cmp "$D/t.sh" "$D/t.orig"
  run bash -c "source '$SM'; smatter inject -i '$D/big.yml' '$D/t.sh'"
  [ "$status" -eq 1 ]
  [[ $output == *"larger than 64 KiB"* ]]
  cmp "$D/t.sh" "$D/t.orig"
  run bash -c "head -c 70000 /dev/zero | tr '\0' 'a' | timeout 5 '$SM' inject -i - '$D/t.sh'"
  [ "$status" -eq 1 ]
  [[ $output == *"larger than 64 KiB"* ]]
  cmp "$D/t.sh" "$D/t.orig"
  head -c 65536 /dev/zero | tr '\0' 'a' >"$D/edge.yml"
  run "$SM" inject -i "$D/edge.yml" "$D/t.sh"
  [[ $output != *"larger than 64 KiB"* ]]
}

@test "a failed read (tr fails after 12 bytes) writes nothing: clear -i and inject -f -i, both reads" {
  make_bad_tr
  bad_read_case 1 clear -i "$D/t.sh"
  bad_read_case 1 inject -f -i "$D/fm.yml" "$D/t.sh"
  bad_read_case 2 inject -f -i "$D/fm.yml" "$D/t.sh"
}

@test "a wc that fails or prints nothing writes nothing: clear -i and inject -f -i, first and second call" {
  make_bad_wc
  local w
  for w in fail empty; do
    export WC_FROM=1
    bad_wc_case $w clear -i "$D/t.sh"
    bad_wc_case $w inject -f -i "$D/fm.yml" "$D/t.sh"
    export WC_FROM=2
    bad_wc_case $w clear -i "$D/t.sh"
    bad_wc_case $w inject -f -i "$D/fm.yml" "$D/t.sh"
  done
}

@test "inject -f refuses an FM.yml over 64 KiB and keeps the old block" {
  printf '#!/bin/sh\n#---\n#title: demo\n#---\necho x\n' >"$D/t.sh"
  cp "$D/t.sh" "$D/t.orig"
  head -c 65537 /dev/zero | tr '\0' 'a' >"$D/big.yml"
  run "$SM" inject -f -i "$D/big.yml" "$D/t.sh"
  [ "$status" -eq 1 ]
  [[ $output == *"larger than 64 KiB"* ]]
  cmp "$D/t.sh" "$D/t.orig"
}
