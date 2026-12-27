#!/bin/bash
# respuestas-42 (table of caza-202, with the maintainer's cases), spot-TD1: a script file in a local temp directory, real binary, local playbooks
export HOME=$(mktemp -d); T=$(mktemp -d); BIN=$T/spot
export GOCACHE=/home/runner/.cache/go-build GOPATH=/home/runner/go
go build -o $BIN ./cmd/spot || exit 1
n=0
run() { # name SHELL tempdir(relative to the case) flags head commands
  n=$((n+1)); local d=$T/c$BASHPID.$n; mkdir $d
  printf '%s\ntasks: [{name: t1, %scommands: [%s]}]\n' "$5" "$7" "$6" | sed "s#OUT#$d/out#g" > $d/p.yml
  touch $d/out
  ( cd $d; export SHELL=$2; f="$4"; if [ -n "$3" ]; then set -- --temp "$3"; else set --; fi; timeout 20 $BIN -p $d/p.yml $f "$@" > $d/log 2>&1 ); local rc=$?
  printf '%s\trc=%s out=%s left=%s %s\n' "$1" $rc "$(tr '\n\t' '|~' < $d/out)" "$(find $d ${3:+"$3"} -name '*spot-script*' 2>/dev/null | wc -l)" "$(grep -o 'exit status [0-9]*\|timeout exceeded' $d/log | sort -u | tr '\n' ';')"
}
two='{script: "echo a >> OUT\necho b >> OUT"}'

# respuestas-42-b: shells that take a quoted path for text. each row has to stay as on the base
pipx install xonsh > $T/x.log 2>&1; sudo npm i -g nushell > $T/n.log 2>&1; export PATH=$PATH:$HOME/.local/bin:/opt/pipx_bin
for s in nu xonsh; do
 S=$(command -v $s) || { printf 'P %s\tmissing\n' $s; continue; }
 for dir in "$T/p$s/plain" "$T/p$s/abs sp" "$T/p$s/it's" 'a,b' 'a=b'; do
 (
  q=$(printf %q "${dir##*/}"); L='options: {local: true}, '; N=', {script: "echo next >> OUT"}'
  # mode: $SHELL, flags, task options
  while IFS='|' read -r m sh fl o <&3; do
   P="P $s [$m] $q"
   run "$P script" "$sh" "$dir" "$fl" "" "$two" "$o"
   run "$P cond false" "$sh" "$dir" "$fl" "" '{script: "echo ran >> OUT", cond: "echo checked >> OUT\nfalse"}'"$N" "$o"
   run "$P cond true" "$sh" "$dir" "$fl" "" '{script: "echo ran >> OUT", cond: "echo checked >> OUT\ntrue"}'"$N" "$o"
   run "$P ! cond true" "$sh" "$dir" "$fl" "" '{script: "echo ran >> OUT", cond: "! echo checked >> OUT\ntrue"}'"$N" "$o"
   run "$P ! cond false" "$sh" "$dir" "$fl" "" '{script: "echo ran >> OUT", cond: "! echo checked >> OUT\nfalse"}'"$N" "$o"
   run "$P wait false" "$sh" "$dir" "$fl" "" '{wait: {cmd: "true\nfalse", timeout: 200ms, interval: 20ms}}'"$N" "$o"
   run "$P on_exit" "$sh" "$dir" "$fl" "" '{script: "true", on_exit: "echo x >> OUT\necho y >> OUT"}' "$o"
  done 3<<M
\$SHELL|$S|--local|
\$SHELL, options.local|$S|--local|$L
\$SHELL, options.local and --shell|$S|--local --shell /bin/sh|$L
--shell under bash|/bin/bash|--local --shell $S|
M
 ) > "$T/res3.$s.$(printf %s "$dir" | md5sum | cut -c1-8)" &
 done; wait
done
cat $T/res3.*
exit 0
