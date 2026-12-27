#!/bin/bash
B=$1; export HOME=$(mktemp -d); T=$(mktemp -d); T=$(cd "$T" && pwd -P)
lim() { perl -e 'alarm 20; exec @ARGV' "$@"; }
two='{script: "echo a >> OUT\necho b >> OUT"}'
n=0
one() { # binary SHELL temp head commands flags...
  local bin=$1 sh=$2 tmp=$3 head=$4 cmds=$5; shift 5
  local d=$(mktemp -d "$T/c.XXXX")
  printf '%s\ntasks: [{name: t1, options: {local: true}, commands: [%s]}]\n' "$head" "$cmds" | sed "s#OUT#$d/out#g; s#DIR#$d#g" > $d/p.yml
  touch $d/out $d/f; tmp=${tmp//DIR/$d}
  ( cd $d; if [ "$sh" = unset ]; then unset SHELL; else export SHELL=$sh; fi; lim $B/$bin -p $d/p.yml --local --temp="$tmp" "$@" > $d/log 2>&1 ); local rc=$?
  printf 'rc=%s out=%s copied=%s left=%s %s' $rc "$(tr '\n\t' '|~' < $d/out)" "$(ls $d/dst 2>/dev/null | tr '\n' ',')" "$(find $d $HOME -name 'spot-script*' 2>/dev/null | wc -l | tr -d ' ')" "$(grep -aoE "exit status [0-9]+|timeout exceeded|not an absolute|invalid argument|can't [a-z ]+" $d/log | sort -u | tr '\n' ';')"
}
c() { local name=$1 a b; shift; a=$(one base "$@"); b=$(one td1 "$@"); [ "$a" = "$b" ] && printf 'TD same    %s\t%s\n' "$name" "$a" || printf 'TD CHANGED %s\t%s  =>  %s\n' "$name" "$a" "$b"; }
for s in sh bash zsh fish mksh ksh tcsh; do
 S=$(command -v $s) || { echo "TD missing $s"; continue; }
 for t in 'DIR/plain' 'DIR/a b' 'DIR/trail ' ' lead' 'DIR/a b/' 'DIR//a b' 'DIR/x/../a b' './a b' '../a b.TMP' '.' 'tmp' '-x' '--' '~' '~/t' '$HOME/t' 'DIR/$(touch zz)' 'DIR/a!b' 'DIR/a%sb' "DIR/''" "DIR/'" "DIR/\\'" 'DIR/\\' 'DIR/a\nb' 'DIR/{a,b}' 'DIR/a?' 'DIR/=x' '=x' 'DIR/x=y' $'DIR/tab\tx' $'DIR/cr\r' $'DIR/nl\n' 'DIR/ñ é' 'DIR/日本 語' $'DIR/nbsp\u00a0x' $'DIR/bad\xff' 'if' 'DIR/^a' 'DIR/a|b' 'DIR/<a>' 'a+=b' 'a[1]=b'; do
  c "$s $(printf %q "$t")" "$S" "$t" "" "$two"
 done
 c "$s inverted cond, a b" "$S" 'DIR/a b' "" '{script: "echo ran >> OUT", cond: "! true\ntrue"}'
 c "$s copy sudo, a b" "$S" 'DIR/a b' "" '{copy: {src: DIR/f, dst: DIR/dst/, mkdir: true}, options: {sudo: true}}'
 c "$s copy sudo, it's" "$S" "DIR/it's \$X" "" '{copy: {src: DIR/f, dst: DIR/dst/, mkdir: true}, options: {sudo: true}}'
 c "$s copy sudo, line break" "$S" $'DIR/a\nb' "" '{copy: {src: DIR/f, dst: DIR/dst/, mkdir: true}, options: {sudo: true}}'
done
c "SHELL unset, a b" unset 'DIR/a b' "" "$two"
c "SHELL bash, local_shell with an option" /bin/bash 'DIR/a b' "local_shell: /bin/bash -u" "$two"
c "SHELL bash, local_shell env bash" /bin/bash 'DIR/a b' "local_shell: /usr/bin/env bash" "$two"
c "SHELL bash, custom shebang" /bin/bash 'DIR/a b' "" '{script: "#!/bin/bash\necho a >> OUT\necho $0 | grep -c spot-script >> OUT"}'
c "dry run, a b" /bin/bash 'DIR/a b' "" "$two" --dry
c "env SPOT_TEMP only" /bin/bash 'DIR/a b' "" "$two" -v
printf 'targets: {t: {hosts: [{host: h.invalid}]}}\ntasks: [{name: t1, commands: [{script: "true\\ntrue", options: {local: true}}, {script: "true\\ntrue"}]}]\n' > $T/r.yml
$B/td1 -p $T/r.yml -t t --temp "$T/a b" 2>&1 | grep -aoE 'is not an absolute path' | sed 's/^/TD mixed local and remote, space: /'
exit 0
