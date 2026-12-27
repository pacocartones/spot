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
for s in sh dash bash zsh fish; do
 S=$(command -v $s); [ $s = sh ] && S=/bin/sh; [ -n "$S" ] || { printf '%s\tmissing\n' $s; continue; }
 (
 for dir in "" "plain" "Deploy Staging" "two  spaces " "it's" 'q"q' 'a$HOME' 'b`c`' 'back\slash' '\' "a;b" "a&b" "(x)" "[ab]" "*" "~" "-x" "#h" "a'\\b \$X" $'new\nline' "ñandú"; do
  if [ -n "$dir" ]; then D="$T/$s/$dir"; else D=""; fi
  for f in "--local" ""; do
   o='options: {local: true}, '
   run "$s flag[$f] temp=$(printf %q "$dir") script" "$S" "$D" "$f" "" "$two" "$o"
  done
 done
 for dir in "plain" "Deploy Staging" "it's" 'back\slash' "it's \\ \$X" "a=b"; do D="$T/$s.k/$dir"; [ "$dir" = a=b ] && D=a=b; q=$(printf %q "$dir"); o='options: {local: true}, '
  run "$s $q cond" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "true\ntrue"}' "$o"
  run "$s $q ! cond true" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "! true\ntrue"}' "$o"
  run "$s $q cond false" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "true\nfalse"}' "$o"
  for o2 in "$o" ""; do
  run "$s $q [$o2] cond checked, false" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "echo checked >> OUT\nfalse"}, {script: "echo next >> OUT"}' "$o2"
  run "$s $q [$o2] ! cond checked, true" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "! echo checked >> OUT\ntrue"}, {script: "echo next >> OUT"}' "$o2"
  run "$s $q [$o2] ! cond checked, false" "$S" "$D" --local "" '{script: "echo ran >> OUT", cond: "! echo checked >> OUT\nfalse"}, {script: "echo next >> OUT"}' "$o2"
  run "$s $q [$o2] wait, false" "$S" "$D" --local "" '{wait: {cmd: "true\nfalse", timeout: 200ms, interval: 20ms}}, {script: "echo next >> OUT"}' "$o2"
  run "$s $q [$o2] on_exit, fails" "$S" "$D" --local "" '{script: "true", on_exit: "echo x >> OUT\nexit 3"}' "$o2"
  done
  run "$s $q wait" "$S" "$D" --local "" '{wait: {cmd: "true\ntrue", timeout: 400ms, interval: 20ms}}, {script: "echo next >> OUT"}' "$o"
  run "$s $q register" "$S" "$D" --local "" '{script: "V=1", register: [V]}, {script: "echo $V >> OUT"}' "$o"
  run "$s $q on_exit" "$S" "$D" --local "" '{script: "true", on_exit: "echo x >> OUT\necho y >> OUT"}' "$o"
  run "$s $q on_error" "$S" "$D" --local "" '{script: "false"}' "$o"'on_error: "echo x >> OUT\necho y >> OUT", '
  run "$s $q sudo" "$S" "$D" --local "" '{script: "echo a >> OUT\nid -un >> OUT", options: {sudo: true, local: true}}'
  run "$s $q exit status 3" "$S" "$D" --local "" '{script: "true\nexit 3"}' "$o"
  run "$s $q no local option" "$S" "$D" --local "" "$two"
  for v in sh bash /bin/bash; do
   run "$s $q local_shell $v" "$S" "$D" --local "local_shell: $v" "$two" "$o"
   run "$s $q --shell $v" "$S" "$D" "--local --shell $v" "" "$two"
  done
 done
 run "$s relative dir with a space" "$S" "my tmp" --local "" "$two" 'options: {local: true}, '
 run "$s relative dir" "$S" "tmp" --local "" "$two" 'options: {local: true}, '
for dd in "a=b" "a=b c"; do run "$s relative $dd" "$S" "$dd" --local "" "$two"; done
 run "$s one line, dir with a space" "$S" "$T/one line" --local "" '{script: "echo a >> OUT"}' 'options: {local: true}, '
 ) > $T/res.$s &
done
wait; cat $T/res.*
printf 'targets: {t: {hosts: [{host: h.invalid}]}}\ntasks: [{name: t1, commands: [{script: "true\\ntrue"}]}]\n' > $T/r.yml
$BIN -p $T/r.yml -t t --temp "$T/a b" > $T/log 2>&1; printf 'remote run, dir with a space\trc=%s %s\n' $? "$(grep -c 'is not an absolute path' $T/log)"
printf 'tasks: [{name: t1, options: {local: true}, commands: [{name: c, script: "true\\ntrue"}]}]\n' > $T/v.yml
for d in plain "a b"; do printf 'report line, %s\t%s\n' "$d" "$(SHELL=/bin/bash $BIN -p $T/v.yml --local --temp "$T/v/$d" 2>&1 | grep 'completed command' | sed 's/([0-9.]*[mµ]*s)//; s/\x1b\[[0-9;]*m//g; s/^.*completed/completed/')"; done
for d in plain "a b"; do printf 'dry run, %s\t%s\n' "$d" "$(SHELL=/bin/bash $BIN -p $T/v.yml --local --dry --temp "$T/v/$d" 2>&1 | grep -c 'spot-script')"; done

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

# respuestas-42-b: shells that take a quoted path for text. each row has to stay as on the base
pipx install xonsh > $T/x.log 2>&1; sudo npm i -g nushell > $T/n.log 2>&1; export PATH=$PATH:$HOME/.local/bin:/opt/pipx_bin
for s in pwsh nu xonsh; do
 S=$(command -v $s) || { printf 'P %s\tmissing\n' $s; continue; }
 for dir in "$T/p$s/plain" "$T/p$s/abs sp" "$T/p$s/it's" 'a,b' 'a=b' '100%' '~/t'; do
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
