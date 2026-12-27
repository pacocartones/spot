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

for S in /bin/sh $(command -v bash) $(command -v zsh) $(command -v fish) $(command -v pwsh); do for dir in ./-x tmp a=b; do
 L='options: {local: true}, '
 run "D $S $dir script" "$S" "$dir" --local "" '{script: "echo a >> OUT\necho b >> OUT"}' "$L"
 run "D $S $dir ! cond true" "$S" "$dir" --local "" '{script: "echo ran >> OUT", cond: "! echo checked >> OUT\ntrue"}, {script: "echo next >> OUT"}' "$L"
 run "D $S $dir wait false" "$S" "$dir" --local "" '{wait: {cmd: "echo c >> OUT\nfalse", timeout: 50ms, interval: 20ms}}, {script: "echo next >> OUT"}' "$L"
done; done
( cd $T; $BIN -p none.yml --local --temp -x 2>&1 | head -2 | tr '\n' ' ' | sed 's/^/flag --temp -x\t/' ); echo
exit 0
