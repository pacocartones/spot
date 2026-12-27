#!/bin/bash
# review-193, one line per case: base => with the change
B=$1; export HOME=$(mktemp -d); T=$(mktemp -d)
lim() { perl -e 'alarm 20; exec @ARGV' "$@"; }
one() { # binary shell commands
  local d=$(mktemp -d "$T/c.XXXX")
  printf 'local_shell: %s\ntasks: [{name: t1, options: {local: true}, commands: [%s]}]\n' "$2" "$3" | sed "s#OUT#$d/out#g" > $d/p.yml
  printf 'x\ny\nz\n' > $d/out.txt; touch $d/out
  lim $B/$1 -p $d/p.yml > $d/log 2>&1; local rc=$?
  printf 'rc=%s out=%s %s' $rc "$(tr '\n\t' '|~' < $d/out)" "$(grep -oE 'exit status [0-9]+|timeout exceeded|yaml: .*' $d/log | sort -u | tr '\n' ';')"
}
c() { local a b; a=$(one base "$2" "$3"); b=$(one rh1 "$2" "$3"); [ "$a" = "$b" ] && printf 'RH same    %s\t%s\n' "$1" "$a" || printf 'RH CHANGED %s\t%s  =>  %s\n' "$1" "$a" "$b"; }
N=', {script: "echo \"next [$V]\" >> OUT"}'
r() { c "$1" "$2" "{script: \"$3\", register: [V]}$N"; }
for s in sh bash zsh busybox mksh ksh; do
 S=$(command -v $s) || { echo "RH missing $s"; continue; }
 [ $s = busybox ] && S="$S sh"
 r "$s ok" "$S" 'V=1'
 r "$s cd && V" "$S" 'cd /missing && V=1'
 r "$s exact status" "$S" 'V=1\n(exit 42) && true'
 r "$s read loop, last line no match" "$S" 'while read l; do [ $l = x ] && V=$l; done < OUT.txt'
 r "$s read loop, last line matches" "$S" 'while read l; do [ $l = z ] && V=$l; done < OUT.txt'
 r "$s empty loop" "$S" 'V=1\nfor i in; do false; done'
 r "$s while false" "$S" 'V=1\nwhile false; do :; done'
 r "$s case no match" "$S" 'V=1\ncase a in b) false;; esac'
 r "$s subshell last ok" "$S" 'V=1\n(true)'
 r "$s subshell last hidden" "$S" 'V=1\n(cd /missing && true)'
 r "$s group last hidden" "$S" 'V=1\n{ cd /missing && true; }'
 r "$s function call, hidden inside" "$S" 'f() { [ -f /none ] && V=1; }\nf'
 r "$s background false" "$S" 'V=1\nfalse &'
 r "$s background and wait" "$S" 'V=1\ntrue &\nwait'
 r "$s hidden in background" "$S" '[ -f /none ] && V=1 &'
 r "$s set +e, grep last" "$S" 'set +e\nV=1\ngrep -q nope /etc/passwd'
 r "$s set +e, status kept by user" "$S" 'set +e\nfalse\nV=$?'
 r "$s set +e then set -e last" "$S" 'set +e\nfalse\nV=1\nset -e'
 r "$s EXIT trap ending false, ok script" "$S" "trap '[ -f /none ] && echo a' EXIT\\nV=1"
 r "$s EXIT trap reads status, hidden" "$S" "trap 'echo t \$? >> OUT' EXIT\\nV=1\\n(exit 4) && true"
 r "$s heredoc unterminated" "$S" 'V=1\ncat >> OUT <<E\nhi'
 r "$s heredoc, no newline after end" "$S" 'V=1\ncat >> OUT <<E\nhi\nE'
 r "$s comment ends in backslash" "$S" 'V=1\n# note \\'
 r "$s escaped backslash at end" "$S" 'V=1\necho a \\\\'
 r "$s ends with && backslash" "$S" 'V=1\ntrue && \\'
 r "$s ends with && backslash, false" "$S" 'V=1\nfalse && \\'
 r "$s ends with | backslash" "$S" 'V=1\necho a | \\'
 r "$s ends with ; backslash" "$S" 'V=1; \\'
 r "$s assignment then backslash" "$S" 'V=1 \\'
 r "$s stdout closed" "$S" 'V=1\nexec >&2'
 r "$s cd into gone dir" "$S" 'V=1\nd=$(mktemp -d); cd $d; rmdir $d'
 r "$s set -f -u -x" "$S" 'set -fux\nV=1'
 r "$s CR at the end" "$S" 'V=1\ntrue || false\r'
 r "$s two pipes last fails hidden" "$S" 'V=1\ntrue | false && true'
 c "$s export one line, ; test" "$S" "{script: \"export V=1; [ -f /none ] && true\"}$N"
 c "$s old value, ignore_errors" "$S" "{script: \"V=old\", register: [V]}, {script: \"V=new\\n[ -f /none ] && true\", register: [V], options: {ignore_errors: true}}$N"
 c "$s export in a heredoc, ok" "$S" "{script: \"cat > /dev/null <<E\\nexport V=1\\nE\"}$N"
 c "$s on_exit plain with register" "$S" "{script: \"V=1\", register: [V], on_exit: \"[ -f /none ] && rm /none\"}$N"
 c "$s cond ends in comment" "$S" "{script: \"echo ran >> OUT\", cond: \"export A=1\\n[ -f /etc/passwd ]\\n# c\"}$N"
done
S=/bin/sh
c "shebang tcsh" $S "{script: \"#!$(command -v tcsh)\\nset V = 1\", register: [V]}$N"
c "shebang bash -eu" $S "{script: \"#!/bin/bash -eu\\nV=1\", register: [V]}$N"
c "shebang bash, exit function" $S "{script: \"#!/bin/bash\\nexit() { echo mine >> OUT; builtin exit \$1; }\\nV=1\", register: [V]}$N"
c "shebang bash, exit function, hidden" $S "{script: \"#!/bin/bash\\nexit() { echo mine >> OUT; builtin exit \$1; }\\nV=1\\n(builtin exit 3) && true\", register: [V]}$N"
c "shebang bash, inherit_errexit posix" $S "{script: \"#!/bin/bash\\nset -o posix; shopt -s inherit_errexit 2>/dev/null || true\\nV=1\", register: [V]}$N"
c "shebang zsh, ZERR trap" $S "{script: \"#!$(command -v zsh)\\ntrap 'echo z >> OUT' ZERR\\nV=1\\n(exit 3) && true\", register: [V]}$N"
exit 0
