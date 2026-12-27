#!/bin/bash
B=$1; export HOME=$(mktemp -d); T=$(mktemp -d)
two='{script: "echo a >> OUT\necho b >> OUT"}'; inv='{script: "echo ran >> OUT", cond: "! true\ntrue"}'
go() { # label bin shell local? cmds args...
  local l=$1 b=$2 s=$3 o=$4 c=$5; shift 5; local d=$(mktemp -d $T/c.XXXX)
  printf 'tasks: [{name: t1, %scommands: [%s]}]\n' "$o" "$c" | sed "s#OUT#$d/out#g" > $d/p.yml; touch $d/out
  ( cd $d; SHELL=$s $B/$b -p $d/p.yml --local -v -v "$@" > $d/log 2>&1 ); local rc=$?
  printf 'P2 %s %s %s [%s] args=%s\trc=%s out=%s path=%s\n' "$l" $b $s "$o" "$*" $rc "$(tr '\n' '|' < $d/out)" "$(grep -ao 'script: [^ ]*spot-script.*' $d/log | head -1)"
}
for t in 'a=b' 'a+=b' 'a[1]=b' '-x'; do for s in /bin/sh /bin/bash /usr/bin/bash; do for o in "" "options: {local: true}, "; do for b in base td1; do
 go sep $b $s "$o" "$two" --temp "$t"
 go eq $b $s "$o" "$two" "--temp=$t"
done; done; done; done
for b in base td1; do go inv $b /bin/bash "" "$inv" --temp=-x; go inv $b /bin/bash "" "$inv" "--temp=a=b"; done
mkdir -p "$T/w/a+=b/s"; cd $T/w; printf '#!/bin/bash\necho ran\n' > 'a+=b/s/x'; chmod +x 'a+=b/s/x'
for s in sh bash zsh; do printf 'P2 direct %s: ' $s; $s -c 'a+=b/s/x'; echo "rc $?"; done
exit 0
