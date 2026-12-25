#!/bin/bash
# one line per case: real binary, local playbooks
unset XDG_CONFIG_HOME; export HOME=$(mktemp -d); T=$(mktemp -d); BIN=$T/spot
GOCACHE=${GOCACHE:-/home/runner/.cache/go-build} GOPATH=${GOPATH:-/home/runner/go} go build -o $BIN ./cmd/spot || exit 1
run() { # name SHELL flags yaml
  rm -rf $T/out $T/dir; mkdir $T/dir
  printf '%s\n' "$4" | sed "s#OUT#$T/out#g; s#DIR#$T/dir#g" > $T/p.yml
  SHELL=$2 timeout 20 $BIN -p $T/p.yml $3 -n t1 > $T/log 2>&1; rc=$?
  printf '%s\trc=%s %s dir=%s\n' "$1" $rc "$(cat $T/out 2>/dev/null | tr '\n\t' '|~')" "$(ls $T/dir | tr '\n' ',')"
}
L='tasks: [{name: t1, options: {local: true}, commands: ['
R='tasks: [{name: t1, commands: ['
ONE='{script: "echo ran >> OUT"'; TWO='{script: "true\necho ran >> OUT"'
for s in bash zsh fish; do S=$(command -v $s) || { echo "$s	missing"; continue; }
 # 1. forms of the shell, one and two lines, three ways to set it
 for sh in sh bash fish /bin/bash 'bash -e' 'zsh -f' '/bin/bash -u' '$SHELL'; do
  for n in ONE TWO; do
   run "SHELL=$s local_shell='$sh' $n" $S "" "local_shell: '$sh'
$L${!n}}]}]"
   run "SHELL=$s --local ssh_shell='$sh' $n" $S "--local" "ssh_shell: '$sh'
$R${!n}}]}]"
  done
 done
 for sh in sh bash /bin/bash; do for n in ONE TWO; do run "SHELL=$s --local --shell $sh $n" $S "--local --shell $sh" "$R${!n}}]}]"; done; done
 for v in bash '/bin/bash -u' 'bash -u' ''; do for n in ONE TWO; do
   run "SHELL=$s local_shell={SH} SH='$v' $n" $S "" "local_shell: '{SH}'
$L${!n}, env: {SH: '$v'}}]}]"
   run "SHELL=$s --local ssh_shell={SH} SH='$v' $n" $S "--local" "ssh_shell: '{SH}'
$R${!n}, env: {SH: '$v'}}]}]"
   run "SHELL=$s --local --shell {SH} SH='$v' $n" $S "--local --shell {SH}" "$R${!n}, env: {SH: '$v'}}]}]"
 done; done
 # 2. other script files: export, register, sudo, on_exit, inverted cond, own hashbang
 for sh in sh bash; do H="local_shell: $sh
$L"
  run "SHELL=$s local_shell=$sh export" $S "" "$H{script: 'export A=5'}, {script: 'echo \$A >> OUT'}]}]"
  run "SHELL=$s local_shell=$sh register" $S "" "$H{script: 'A=5', register: [A]}, {script: 'echo \$A >> OUT'}]}]"
  run "SHELL=$s local_shell=$sh sudo two lines" $S "" "$H{script: \"true\\necho ran >> OUT\", options: {sudo: true}}]}]"
  run "SHELL=$s local_shell=$sh on_exit two lines" $S "" "$H{script: 'true', on_exit: \"true\\necho exit >> OUT\"}]}]"
  run "SHELL=$s local_shell=$sh cond ! two lines, true" $S "" "$H{script: 'echo ran >> OUT', cond: \"! true\\ntrue\"}]}]"
  run "SHELL=$s local_shell=$sh own #!bash" $S "" "$H{script: \"#!bash\\necho own >> OUT\"}]}]"
 done
 run "SHELL=$s --local --shell sh own #!bash" $S "--local --shell sh" "$R{script: \"#!bash\\necho own >> OUT\"}]}]"
 run "SHELL=$s local_shell=fish two lines, first fails" $S "" "local_shell: fish
$L{script: \"false\\necho after >> OUT\"}]}]"
 run "SHELL=$s local_shell=/usr/bin/fish two lines, first fails" $S "" "local_shell: /usr/bin/fish
$L{script: \"false\\necho after >> OUT\"}]}]"
 # 3. no local_shell, the command starts with sh -c
 run "SHELL=$s none, sh -c true; echo done" $S "" "$L{script: 'sh -c true; echo done >> OUT'}]}]"
 run "SHELL=$s none, sh -c true; [[" $S "" "$L{script: 'sh -c true; [[ a == a ]] && echo done >> OUT'}]}]"
 run "SHELL=$s none, sh -c true; for" $S "" "$L{script: 'sh -c true; for i in 1 2; do echo \$i >> OUT; done'}]}]"
 # 4. what changes with dash, and the way out: a full path
 for m in "local_shell sh" "local_shell /bin/sh" "local_shell /bin/bash" "--shell sh" "--shell /bin/bash" "ssh_shell /bin/bash"; do
  read -r k v <<< "$m"; F=""; H="$k: $v
$L"
  [ "$k" = --shell ] && { F="--local --shell $v"; H="$R"; }
  [ "$k" = ssh_shell ] && { F="--local"; H="$k: $v
$R"; }
  n="SHELL=$s $m"
  run "$n cond tool &> null, missing" $S "$F" "$H{script: 'echo ran >> OUT', cond: 'command -v nosuchtool &> /dev/null'}]}]"
  run "$n cond ! tool &> null, missing" $S "$F" "$H{script: 'echo ran >> OUT', cond: '! command -v nosuchtool &> /dev/null'}]}]"
  run "$n cond [[ true" $S "$F" "$H{script: 'echo ran >> OUT', cond: '[[ a == a ]]'}]}]"
  run "$n cond ! [[ true" $S "$F" "$H{script: 'echo ran >> OUT', cond: '! [[ a == a ]]'}]}]"
  run "$n wait false &> null" $S "$F" "$H{wait: {cmd: 'false &> /dev/null', timeout: 300ms, interval: 50ms}}, {script: 'echo after >> OUT'}]}]"
  run "$n wait [[ true" $S "$F" "$H{wait: {cmd: '[[ a == a ]]', timeout: 300ms, interval: 50ms}}, {script: 'echo after >> OUT'}]}]"
  run "$n script [[" $S "$F" "$H{script: '[[ a == a ]] && echo ran >> OUT'}]}]"
  run "$n echo hi &> file" $S "$F" "$H{script: 'echo hi &> OUT'}, {script: 'echo after >> OUT'}]}]"
  run "$n false > file 2>&1" $S "$F" "$H{script: 'false > /dev/null 2>&1'}, {script: 'echo after >> OUT'}]}]"
  run "$n mkdir braces" $S "$F" "$H{script: 'mkdir -p DIR/{a,b}'}]}]"
  run "$n echo -e" $S "$F" "$H{script: 'echo -e hi >> OUT'}]}]"
  run "$n echo a\\tb" $S "$F" "$H{script: \"echo 'a\\\\tb' >> OUT\"}]}]"
 done
done
echo 'export PATH="$PATH:/zshonly"' > $HOME/.zshenv
run "SHELL=zsh local_shell sh, PATH of .zshenv" $(command -v zsh) "" "local_shell: sh
$L{script: 'case \$PATH in */zshonly*) echo seen >> OUT;; *) echo unseen >> OUT;; esac'}]}]"
exit 0
