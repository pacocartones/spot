#!/bin/bash
# one line per case: real binary, local playbooks
unset XDG_CONFIG_HOME; export HOME=$(mktemp -d); T=$(mktemp -d); BIN=$T/spot
GOCACHE=${GOCACHE:-/home/runner/.cache/go-build} GOPATH=${GOPATH:-/home/runner/go} go build -o $BIN ./cmd/spot || exit 1
printf '%s\tstatus %s\n' "dash: command -v missing tool" "$(dash -c 'command -v nosuchtool' >/dev/null 2>&1; echo $?)"
printf '%s\tstatus %s\n' "dash: [[ a == a ]]" "$(dash -c '[[ a == a ]]' >/dev/null 2>&1; echo $?)"
printf '%s\tstatus %s\n' "dash: grep in a missing file" "$(dash -c 'grep -q x /nosuchfile' >/dev/null 2>&1; echo $?)"
printf '%s\tstatus %s\n' "dash: syntax error" "$(dash -c 'a=(x y)' >/dev/null 2>&1; echo $?)"
run() { # name shell flags yaml ; OUT is a file, DIR a new directory
  rm -rf $T/out $T/dir; mkdir $T/dir
  printf '%s\n' "$4" | sed "s#OUT#$T/out#g; s#DIR#$T/dir#g" > $T/p.yml
  SHELL=$2 timeout 20 $BIN -p $T/p.yml $3 -n t1 > $T/log 2>&1; rc=$?
  said=silent; grep -qiE 'not found|syntax error|unexpected|unknown' $T/log && said=told
  printf '%s\trc=%s %s dir=%s %s\n' "$1" $rc "$(cat $T/out 2>/dev/null | tr '\n\t' '|~')" "$(ls $T/dir | tr '\n' ',')" "$said"
}
L='{name: t1, options: {local: true}, commands: ['
for s in bash zsh fish; do S=$(command -v $s) || { echo "$s	missing"; continue; }
 n="SHELL=$s sh"; H="local_shell: sh
tasks: [$L"
 run "$n cond tool &> null, tool missing" $S "" "$H{script: 'echo ran >> OUT', cond: 'command -v nosuchtool &> /dev/null'}]}]"
 run "$n cond ! tool &> null, tool missing" $S "" "$H{script: 'echo ran >> OUT', cond: '! command -v nosuchtool &> /dev/null'}]}]"
 run "$n cond ! tool > null 2>&1, tool missing" $S "" "$H{script: 'echo ran >> OUT', cond: '! command -v nosuchtool > /dev/null 2>&1'}]}]"
 run "$n cond [[ false" $S "" "$H{script: 'echo ran >> OUT', cond: '[[ a == b ]]'}]}]"
 run "$n cond ! [[ true" $S "" "$H{script: 'echo ran >> OUT', cond: '! [[ a == a ]]'}]}]"
 run "$n wait false &> null" $S "" "$H{wait: {cmd: 'false &> /dev/null', timeout: 1s, interval: 50ms}}, {script: 'echo after >> OUT'}]}]"
 run "$n script false &> null" $S "" "$H{script: 'false &> /dev/null'}, {script: 'echo after >> OUT'}]}]"
 run "$n mkdir braces" $S "" "$H{script: 'mkdir -p DIR/{a,b}'}]}]"
 run "$n echo -e" $S "" "$H{script: 'echo -e hi >> OUT'}]}]"
 run "$n source" $S "" "$H{script: 'echo V=1 > DIR/env; source DIR/env; echo done >> OUT'}]}]"
 run "SHELL=$s none sh -c then loop" $S "" "tasks: [$L{script: 'sh -c true; for i in 1 2; do echo \$i >> OUT; done'}]}]"
 run "SHELL=$s none sh -c alone" $S "" "tasks: [$L{script: 'sh -c \"echo in >> OUT\"'}]}]"
 for v in "/bin/bash -e" /bin/bash bash; do
  run "SHELL=$s local_shell={SH}, SH=$v, two lines" $S "" "local_shell: '{SH}'
tasks: [$L{env: {SH: '$v'}, script: \"echo one >> OUT\\necho two >> OUT\"}]}]"
  run "SHELL=$s local_shell={SH}, SH=$v, one line" $S "" "local_shell: '{SH}'
tasks: [$L{env: {SH: '$v'}, script: 'echo one >> OUT'}]}]"
 done
 run "SHELL=$s --local --shell sh, own #!python3" $S "--local --shell sh" "tasks: [{name: t1, commands: [{script: \"#!python3\\nopen('OUT', 'w').write('py')\"}]}]"
 run "SHELL=$s --local --shell sh, own #!/usr/bin/env python3" $S "--local --shell sh" "tasks: [{name: t1, commands: [{script: \"#!/usr/bin/env python3\\nopen('OUT', 'w').write('py')\"}]}]"
done
echo; echo "LOG of cond ! [[ :"; H="local_shell: sh
tasks: [$L"
run "log sample" /bin/bash "" "$H{name: c1, script: 'echo ran >> OUT', cond: '! [[ a == a ]]'}]}]" >/dev/null; sed 's/^/  | /' $T/log
