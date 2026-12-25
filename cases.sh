#!/bin/bash
# review-164: cases that the piece's table does not have. One line per case, real binary, local playbooks
unset XDG_CONFIG_HOME; export HOME=$(mktemp -d); T=$(mktemp -d); BIN=$T/spot
GOCACHE=${GOCACHE:-/home/runner/.cache/go-build} GOPATH=${GOPATH:-/home/runner/go} go build -o $BIN ./cmd/spot || exit 1
run() { # name SHELL flags yaml
  rm -rf $T/out $T/dir; mkdir $T/dir; echo 'V=loaded' > $T/dir/env
  printf '%s\n' "$4" | sed "s#OUT#$T/out#g; s#DIR#$T/dir#g" > $T/p.yml
  SHELL=$2 timeout 20 $BIN -p $T/p.yml $3 -n t1 > $T/log 2>&1; rc=$?
  printf '%s\trc=%s %s\n' "$1" $rc "$(cat $T/out 2>/dev/null | tr '\n\t' '|~')"
}
L='tasks: [{name: t1, options: {local: true}, commands: ['
R='tasks: [{name: t1, commands: ['
printf 'known\tsh is %s\n' "$(readlink -f /bin/sh)"
for s in bash zsh fish; do S=$(command -v $s) || { echo "$s	missing"; continue; }
 for v in sh /bin/sh /bin/bash; do n="SHELL=$s local_shell=$v"; H="local_shell: $v
$L"
  run "$n control" $S "" "$H{script: 'echo ran >> OUT'}]}]"
  run "$n cond [ a == a ]" $S "" "$H{script: 'echo ran >> OUT', cond: '[ a == a ]'}]}]"
  run "$n cond ! [ a == a ]" $S "" "$H{script: 'echo ran >> OUT', cond: '! [ a == a ]'}]}]"
  run "$n cond test a == a" $S "" "$H{script: 'echo ran >> OUT', cond: 'test a == a'}]}]"
  run "$n source; next" $S "" "$H{script: 'source DIR/env; echo \"next \$V\" >> OUT'}]}]"
  run "$n source && next" $S "" "$H{script: 'source DIR/env && echo \"next \$V\" >> OUT'}]}]"
  run "$n [[ b == c ]] || next" $S "" "$H{script: '[[ a == a ]] || echo other >> OUT'}]}]"
  run "$n if [[ ; else" $S "" "$H{script: 'if [[ a == a ]]; then echo yes >> OUT; else echo no >> OUT; fi'}]}]"
  run "$n for 1..3" $S "" "$H{script: 'for i in {1..3}; do echo \$i >> OUT; done'}]}]"
  run "$n pipefail" $S "" "$H{script: 'set -o pipefail; false | true; echo \"rc \$?\" >> OUT'}]}]"
  run "$n array" $S "" "$H{script: 'a=(x y); echo ran >> OUT'}]}]"
  run "$n here-string" $S "" "$H{script: 'cat <<< hi >> OUT'}]}]"
  run "$n false &> file; next" $S "" "$H{script: 'false &> /dev/null && echo yes >> OUT'}]}]"
 done
 # the body starts with sh -c, and the shell is set to the same path as SHELL
 run "SHELL=$s local_shell=\$SHELL path, sh -c true; probe" $S "" "local_shell: $S
$L{script: 'sh -c true; echo \$0 >> OUT'}]}]"
 run "SHELL=$s none, env set, sh -c true; probe" $S "" "$L{script: 'sh -c true; echo \$0 >> OUT', env: {A: b}}]}]"
 run "SHELL=$s none, on_error sh -c true; probe" $S "" "tasks: [{name: t1, on_error: 'sh -c true; echo \$0 >> OUT', options: {local: true}, commands: [{script: 'false'}]}]"
 # forms of the name
 for sh in ' sh ' ' /bin/bash ' 'C:\tools\bash.exe'; do
  run "SHELL=$s local_shell='$sh' one" $S "" "local_shell: '$sh'
$L{script: 'echo ran >> OUT'}]}]"
  run "SHELL=$s local_shell='$sh' two" $S "" "local_shell: '$sh'
$L{script: \"true\\necho ran >> OUT\"}]}]"
 done
 run "SHELL=$s (bare name in SHELL) two" $s "" "$L{script: \"true\\necho ran >> OUT\"}]}]"
 run "SHELL=sh, local_shell sh, sh -c true; probe" sh "" "local_shell: sh
$L{script: 'sh -c true; echo \$0 >> OUT'}]}]"
 # a script file in dash
 for sh in sh /bin/sh; do
 run "SHELL=$s local_shell=$sh two lines, false &> null" $S "" "local_shell: $sh
$L{script: \"false &> /dev/null\\necho after >> OUT\"}]}]"
 run "SHELL=$s local_shell=$sh cond two lines, false &> null" $S "" "local_shell: $sh
$L{script: 'echo ran >> OUT', cond: \"true\\nfalse &> /dev/null\"}]}]"
 done
done
# PATH of the user's shell files: spot started without it, and from a shell that has it
echo 'export PATH="$PATH:/only"' > $HOME/.zshenv
mkdir -p $HOME/.config/fish; echo 'set -gx PATH $PATH /only' > $HOME/.config/fish/config.fish
G="local_shell: sh
$L{script: 'env | grep ^PATH= | grep -c /only >> OUT'}]}]"
run "zshenv, not inherited" $(command -v zsh) "" "$G"
run "config.fish, not inherited" $(command -v fish) "" "$G"
export PATH="$PATH:/only"
run "zshenv, inherited" $(command -v zsh) "" "$G"
run "config.fish, inherited" $(command -v fish) "" "$G"
cd $T
for s in bash zsh fish; do S=$(command -v $s) || { echo "$s	missing"; continue; }
 for v in sh /bin/sh; do n="SHELL=$s local_shell=$v"; H="local_shell: $v
$L"
  run "$n control" $S "" "$H{script: 'echo ran >> OUT'}]}]"
  run "$n test; or exit 1; next" $S "" "$H{script: 'test -f DIR/none; or exit 1; echo next >> OUT'}]}]"
  run "$n test || exit 1; next" $S "" "$H{script: 'test -f DIR/none || exit 1; echo next >> OUT'}]}]"
  run "$n empty glob; exit status" $S "" "$H{script: 'echo DIR/*.none > /dev/null && echo next >> OUT'}]}]"
  run "$n rm -f empty glob" $S "" "$H{script: 'rm -f DIR/*.none'}, {script: 'echo next >> OUT'}]}]"
  run "$n unquoted path with a space" $S "" "$H{script: 'D=\"DIR/my env\"; mkdir -p \"\$D\"; rm -rf \$D; ls DIR >> OUT'}]}]"
  run "$n exit PIPESTATUS" $S "" "$H{script: 'false | cat; exit \$PIPESTATUS'}, {script: 'echo next >> OUT'}]}]"
  run "$n if ((5 > 3)); exit 1" $S "" "$H{script: 'if (( 5 > 3 )); then exit 1; fi'}, {script: 'echo next >> OUT'}]}]"
  run "$n cond ! here-string" $S "" "$H{script: 'echo ran >> OUT', cond: '! grep -q hi <<< hi'}]}]"
  run "$n cond ! dev tcp style redirect" $S "" "$H{script: 'echo ran >> OUT', cond: '! (( 5 > 3 ))'}]}]"
 done
done
exit 0
