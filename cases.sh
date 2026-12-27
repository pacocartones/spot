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
# review-200: relative names, and pwsh as $SHELL
for s in sh bash zsh fish pwsh; do
 S=$(command -v $s); [ $s = sh ] && S=/bin/sh; [ -n "$S" ] || { printf '%s\tmissing\n' $s; continue; }
 (
 L='options: {local: true}, '
 for dir in tmp ./tmp tmp/ '#h' '~' '~/t' 'a+=b' '$HOME/t' 'a,b' '100%' '!x' '=x' '-x' $'x\n' '{a,b}' "$T/abs" "$T/abs sp"; do
  q=$(printf %q "${dir#$T/}"); case $dir in /*) q="ABS/$q";; esac
  for o in "$L" ""; do
   run "R $s $q [$o] script" "$S" "$dir" --local "" "$two" "$o"
   run "R $s $q [$o] cond false" "$S" "$dir" --local "" '{script: "echo ran >> OUT", cond: "echo checked >> OUT\nfalse"}, {script: "echo next >> OUT"}' "$o"
  done
 done
 ) > $T/res2.$s &
done
wait; cat $T/res2.*
# review-200: the same over SSH, with the command as spot prints it
sudo mkdir -p /run/sshd; ssh-keygen -q -t ed25519 -N '' -f $T/k; ssh-keygen -q -t ed25519 -N '' -f $T/hk; cp $T/k.pub $T/ak
sudo /usr/sbin/sshd -p 2222 -h $T/hk -o AuthorizedKeysFile=$T/ak -o StrictModes=no -o PidFile=$T/sshd.pid || echo "sshd	did not start"
sleep 1
printf 'user: runner\ntargets: {t: {hosts: [{host: 127.0.0.1, port: 2222}]}}\ntasks: [{name: t1, commands: [{wait: {cmd: "true\\ntrue", interval: 20ms, timeout: 5s}}, {script: "echo a >> %s/rout\\necho b >> %s/rout", cond: "! false\\nfalse"}]}]\n' $T $T > $T/s.yml
for dir in "" "$T/r" "$T/r/" "$T/a b" "$T/x"$'\n' '~' '$HOME' '-x' "$T/a=b" 'tmp'; do
 : > $T/rout; if [ -n "$dir" ]; then set -- --temp "$dir"; else set --; fi
 timeout 30 $BIN -p $T/s.yml -t t -k $T/k "$@" > $T/log 2>&1; rc=$?
 printf 'ssh %s\trc=%s out=%s %s %s\n' "$(printf %q "${dir#$T/}")" $rc "$(tr '\n' '|' < $T/rout)" "$(grep -o '{wait: [^,]*' $T/log | sed "s#$T#T#g; s/[0-9][0-9]*/N/g" | head -1)" "$(grep -o 'is not an absolute path' $T/log | head -1)"
done
sudo kill $(cat $T/sshd.pid)
exit 0
