#!/bin/bash
# respuestas-42 (table of caza-202, with the maintainer's cases), spot-RH1: a script with register or export, real binary, local playbooks, then SSH
export HOME=$(mktemp -d); T=$(mktemp -d); BIN=$T/spot
export GOCACHE=/home/runner/.cache/go-build GOPATH=/home/runner/go
go build -o $BIN ./cmd/spot || exit 1
run() { # name shell flags commands [task fields]
  local d=$(mktemp -d $T/c.XXXX)
  printf 'local_shell: %s\ntasks: [{name: t1, %soptions: {local: true}, commands: [%s]}, {name: t2, options: {local: true}, commands: [{script: "echo \\"t2 [$V]\\" >> OUT"}]}]\n' "$2" "$5" "$4" | sed "s#OUT#$d/out#g; s#DIR#$d#g" > $d/p.yml
  touch $d/out
  timeout 20 $BIN -p $d/p.yml $3 > $d/log 2>&1; local rc=$?
  printf '%s\trc=%s out=%s %s\n' "$1" $rc "$(tr '\n\t' '|~' < $d/out)" "$(grep -o 'exit status [0-9]*\|timeout exceeded\|failed command "[^"]*"\|failed on-exit\|yaml: .*' $d/log | sort -u | tr '\n' ';')"
}
N=', {script: "echo \"next [$V]\" >> OUT"}'
one() { # name shell script-as-yaml-string
  run "$1 | register" "$2" "" "{script: \"$3\", register: [V]}$N"
}
for s in sh dash bash zsh busybox fish; do
 S=$(command -v $s); [ $s = sh ] && S=/bin/sh; [ -n "$S" ] || { printf '%s\tmissing\n' $s; continue; }
 [ $s = busybox ] && S="$S sh"
 (
 one "$s known good" "$S" 'V=1'
 one "$s cd missing && V=1" "$S" 'cd /missing && V=1'
 one "$s [ -f ] && V=yes, no file" "$S" '[ -f /none ] && V=yes'
 one "$s [ -f ] && V=yes, file" "$S" '[ -f /etc/passwd ] && V=yes'
 one "$s if [ -f ]" "$S" 'if [ -f /none ]; then V=yes; fi'
 one "$s V then grep && echo" "$S" 'V=1\ngrep -q nope /etc/passwd && echo found'
 one "$s hidden failure, then echo" "$S" 'V=1\n(exit 3) && true\necho done'
 one "$s loop, last test false" "$S" 'for i in a b; do [ $i = a ] && V=$i; done'
 one "$s loop with if" "$S" 'for i in a b; do if [ $i = a ]; then V=$i; fi; done'
 one "$s ! true" "$S" 'V=1\n! true'
 one "$s ! false" "$S" 'V=1\n! false'
 one "$s pipe, first fails" "$S" 'V=1\nfalse | true'
 one "$s plain failure" "$S" 'V=1\nfalse'
 one "$s set +e, last fails" "$S" 'set +e\nV=1\nfalse'
 one "$s set +e, middle fails" "$S" 'set +e\nfalse\nV=1'
 one "$s set -u" "$S" 'set -u\nV=1'
 one "$s set -u, V unset" "$S" 'set -u\ntrue'
 one "$s exit 0 early" "$S" 'V=1\nexit 0'
 one "$s exit 5" "$S" 'V=1\nexit 5'
 one "$s status 127" "$S" 'V=1\nnosuchcmd && true'
 one "$s status 255" "$S" 'V=1\n(exit 255) && true'
 one "$s killed by a signal" "$S" "V=1\\nsh -c 'kill -9 \$\$' && true"
 one "$s IFS=3, status 3" "$S" 'IFS=3\nV=1\n(exit 3) && true'
 one "$s IFS=0, ok" "$S" 'IFS=0\nV=1'
 one "$s trap EXIT, ok" "$S" "trap 'echo trap \$? >> OUT' EXIT\\nV=1"
 one "$s trap EXIT, fails" "$S" "trap 'echo trap \$? >> OUT' EXIT\\nV=1\\n(exit 3) && true"
 one "$s heredoc at the end" "$S" 'V=1\ncat <<E >> OUT\nhi\nE'
 one "$s function at the end" "$S" 'V=1\nf() { false; }'
 one "$s background at the end" "$S" 'V=1\nfalse &'
 one "$s comment and blank at the end" "$S" 'V=1\n# note\n\n'
 one "$s comment after a hidden failure" "$S" '(exit 3) && V=1\n# note\n\n'
 one "$s only a comment" "$S" '# note'
 one "$s backslash at the very end" "$S" 'V=1\necho ok >> OUT \\'
 one "$s backslash, then newline at the end" "$S" 'V=1\necho ok >> OUT \\\n'
 one "$s ends with &&" "$S" 'V=1\ntrue &&'
 one "$s r204 true, backslash" "$S" 'V=1\ntrue \\'
 one "$s r204 hidden failure, backslash" "$S" 'V=1\n(exit 3) && true \\'
 one "$s r204 two backslashes" "$S" 'V=1\necho a >> OUT \\\\'
 one "$s r204 comment, backslash" "$S" 'V=1\n# note \\'
 one "$s r204 and, backslash" "$S" 'V=1\ntrue && \\'
 one "$s r204 heredoc with no end" "$S" 'V=1\ncat <<E >> OUT\nhi'
 one "$s r204 hidden failure, background" "$S" 'V=1\n(exit 3) && true &'
 one "$s r204 case, no match" "$S" 'V=1\ncase a in b) false;; esac'
 one "$s r204 while, last test false" "$S" 'V=1\ni=0; while [ $i -lt 2 ]; do i=$((i+1)); [ $i = 1 ] && V=2; done'
 one "$s r204 set +e, failure, then blank lines" "$S" 'set +e\nV=1\nfalse\n\n\n'
 run "$s r204 export, backslash" "$S" "" "{script: \"export V=1\\ntrue \\\\\"}$N"
 run "$s r204 on_exit, backslash" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"echo x >> OUT \\\\\"}$N"
 one "$s ends with |" "$S" 'V=1\necho a |'
 one "$s failed command substitution" "$S" 'V=$(false)'
 one "$s set -x" "$S" 'set -x\nV=1'
 run "$s export, hidden failure" "$S" "" "{script: \"export V=1\\n(exit 3) && true\"}$N"
 run "$s export, quoted, ok" "$S" "" "{script: \"export V='1'\\ntrue\"}$N"
 run "$s export of a failed substitution" "$S" "" "{script: \"export V=\$(false)\"}$N"
 run "$s ignore_errors, V then hidden failure" "$S" "" "{script: \"V=1\\n(exit 3) && true\", register: [V], options: {ignore_errors: true}}$N"
 run "$s ignore_errors, next has V in env" "$S" "" "{script: \"V=1\\n(exit 3) && true\", register: [V], options: {ignore_errors: true}}, {script: 'echo \"next [\$V]\" >> OUT', env: {V: old}}"
 run "$s sudo, hidden failure" "$S" "" "{script: \"V=1\\n(exit 3) && true\", register: [V], options: {sudo: true}}$N"
 run "$s sudo, ok" "$S" "" "{script: \"V=1\", register: [V], options: {sudo: true}}$N"
 run "$s on_exit one line, hidden failure" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"cd /missing && echo x >> OUT\"}$N"
 run "$s on_exit, false; echo x" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"false; echo x >> OUT\"}$N"
 run "$s on_exit, no register, hidden failure" "$S" "" "{script: \"true\", on_exit: \"cd /missing && echo x >> OUT\"}$N"
 run "$s on_error after a hidden failure" "$S" "" "{script: \"cd /missing && V=1\", register: [V]}$N" 'on_error: "echo on_error >> OUT", '
 run "$s on_error with export" "$S" "" "{script: \"false\"}$N" 'on_error: "export A=1; echo on_error >> OUT; (exit 3) && true", '
 one "$s sh -c exit 7 && V=1" "$S" "sh -c 'exit 7' && V=1"
 one "$s IFS=0 at the end" "$S" 'V=1\nIFS=0'
 run "$s env has rc" "$S" "" "{script: \"V=1\", register: [V], env: {rc: 5, ret: 5, status: 5}}$N"
 run "$s on_exit, no file" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"[ -f DIR/x ] && rm DIR/x\"}$N"
 run "$s on_exit, file" "$S" "" "{script: \"touch DIR/x; V=1\", register: [V], on_exit: \"[ -f DIR/x ] && rm DIR/x\"}$N"
 run "$s on_exit, no file, || true" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"[ -f DIR/x ] && rm DIR/x || true\"}$N"
 run "$s on_exit, no file, if" "$S" "" "{script: \"V=1\", register: [V], on_exit: \"if [ -f DIR/x ]; then rm DIR/x; fi\"}$N"
 run "$s on_exit, no file, no register" "$S" "" "{script: \"V=1\", on_exit: \"[ -f DIR/x ] && rm DIR/x\"}$N"
 run "$s ignore_errors, fails in the middle" "$S" "" "{script: \"V=1\\nfalse\\ntrue\", register: [V], options: {ignore_errors: true}}$N"
 run "$s ok, next has V in env" "$S" "" "{script: \"V=1\", register: [V]}, {script: 'echo \"next [\$V]\" >> OUT', env: {V: old}}"
 run "$s two lines, no register" "$S" "" "{script: \"echo a >> OUT\\necho b >> OUT\"}$N"
 run "$s two lines, no register, last fails" "$S" "" "{script: \"echo a >> OUT\\nfalse\"}$N"
 run "$s register, V in env" "$S" "" "{script: \"echo a >> OUT\", register: [V], env: {V: old}}$N"
 run "$s register, V in env, last fails" "$S" "" "{script: \"echo a >> OUT\\nfalse\", register: [V], env: {V: old}}$N"
 run "$s export, V in env" "$S" "" "{script: \"echo a >> OUT\\nexport V=new\", env: {V: old}}$N"
 for c in "export A=1\\nsh -c 'exit 3' && true" "export A=1\\ntrue" "export A=DIR\\ntest -d \$A && true" "export A='1'\\nfalse" \
   "set -u\\nif false; then\\nexport A=1\\nfi\\ntrue" "set -u\\nif false; then\\nexport A=1\\nfi\\nfalse" \
   "#!/usr/bin/env python3\\nx = '''\\nexport A=1\\n'''" "export A=1\\ntrue \\\\"; do
  run "$s cond $c" "$S" "" "{script: \"echo ran >> OUT\", cond: \"$c\"}$N"
  run "$s cond ! $c" "$S" "" "{script: \"echo ran >> OUT\", cond: \"! $c\"}$N"
  run "$s wait $c" "$S" "" "{wait: {cmd: \"$c\", timeout: 400ms, interval: 20ms}}$N"
 done
 for c in 'export A=1\n(exit 3) && true' 'export A=1\n[ -f /etc/passwd ] && [ -f /none ]' 'export A=1\n[ -f /etc/passwd ] && true' 'A=1\n(exit 3) && true' 'export A=1\nfalse'; do
  run "$s cond $c" "$S" "" "{script: \"echo ran >> OUT\", cond: \"$c\"}$N"
  run "$s cond ! $c" "$S" "" "{script: \"echo ran >> OUT\", cond: \"! $c\"}$N"
  run "$s wait $c" "$S" "" "{wait: {cmd: \"$c\", timeout: 400ms, interval: 20ms}}$N"
 done
 ) > $T/res.$s &
done
wait; cat $T/res.*
S=/bin/sh
run "shebang bash, hidden failure" $S "" "{script: \"#!/bin/bash\\n(exit 3) && V=1\", register: [V]}$N"
run "shebang bash, ERR trap, ok" $S "" "{script: \"#!/bin/bash\\nset -E; trap 'echo err >> OUT' ERR\\nV=1\", register: [V]}$N"
run "shebang bash, ERR trap, hidden failure" $S "" "{script: \"#!/bin/bash\\nset -E; trap 'echo err >> OUT' ERR\\nV=1; (exit 3) && true\", register: [V]}$N"
run "shebang bash -x, ok" $S "" "{script: \"#!/bin/bash -x\\nV=1\", register: [V]}$N"
run "shebang bash, pipefail" $S "" "{script: \"#!/bin/bash\\nset -o pipefail\\nV=1\\nfalse | true && true\", register: [V]}$N"
run "shebang env zsh, hidden failure" $S "" "{script: \"#!/usr/bin/env zsh\\n(exit 3) && V=1\", register: [V]}$N"
run "shebang python, export in a string" $S "" "{script: \"#!/usr/bin/env python3\\nx = '''\\nexport A=1\\n'''\\nopen('OUT','a').write('py')\"}$N"
while read -r w x; do
 command -v $w > /dev/null || { printf 'r204 %s\tmissing\n' "$x"; continue; }
 run "r204 shebang $x, V in env" $S "" "{script: \"#!$x\\necho a >> OUT\", register: [V], env: {V: old}}$N"
 run "r204 shebang $x, hidden failure, V in env" $S "" "{script: \"#!$x\\nsh -c 'exit 3' && true\", register: [V], env: {V: old}}$N"
done <<'L'
fish /usr/bin/env -S fish
fish /usr/bin/fish --no-config
pwsh /usr/bin/env pwsh
bash /bin/bash -u
dash /bin/dash
L
command -v pwsh > /dev/null && run "r204 shebang pwsh, Stop, V in env" $S "" "{script: \"#!/usr/bin/env pwsh\\n\$ErrorActionPreference = 'Stop'\\nWrite-Output ran\", register: [V], env: {V: old}}$N"
run "shebang python, register" $S "" "{script: \"#!/usr/bin/env python3\\nprint('setvar V=1')\", register: [V]}$N"
run "shebang perl, __END__, register" $S "" "{script: \"#!/usr/bin/perl\\nprint 'setvar V=1';\\n__END__\", register: [V]}$N"
run "name with a variable" $S "" "{script: \"V_x=1\", env: {T: x}, register: [\"V_{T}\"]}, {script: \"echo next [\$V_x] >> OUT\"}"
run "echo command" $S "" "{echo: hi}$N"
printf 'tasks: [{name: t1, options: {local: true}, commands: [{name: c, script: "V=1", register: [V]}]}]\n' > $T/d.yml
for f in "--dry" "--dry -v" "-v" "-v -v"; do printf 'lines of the new check in the output with %s\t%s\n' "$f" "$($BIN -p $T/d.yml $f 2>&1 | grep -c 'exit "[$]')"; done

cat > pkg/runner/zz_probe_test.go <<'GO'
package runner

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/umputun/spot/pkg/config"
	"github.com/umputun/spot/pkg/executor"
)

func TestZZ(t *testing.T) {
	h, down := startTestContainer(t)
	defer down()
	c, err := executor.NewConnector("testdata/test_ssh_key", time.Second*10, executor.MakeLogs(false, true, nil))
	require.NoError(t, err)
	r, err := c.Connect(t.Context(), h, "", "test")
	require.NoError(t, err)
	defer r.Close()
	for _, sh := range []string{"/bin/sh", "sh", "/bin/bash"} {
		for _, s := range []string{`{script: "cd /missing && V=1", register: [V]}`, `{script: "export V=1\n(exit 3) && true"}`, `{script: "V=1", register: [V]}`,
			`{script: "V=1\n(exit 3) && true", register: [V], options: {ignore_errors: true}}`,
			`{script: "V=1", register: [V], on_exit: "(exit 3) && true"}`, `{script: "echo ran >> /tmp/o", cond: "export A=1\n(exit 3) && true"}`,
			`{script: "echo ran >> /tmp/o", cond: "! export A=1\n(exit 3) && true"}`, `{wait: {cmd: "export A=1\n(exit 3) && true", timeout: 1s, interval: 50ms}}`,
			`{script: "echo ran >> /tmp/o", cond: "export A=1\ntrue"}`, `{wait: {cmd: "export A=1\ntrue", timeout: 1s, interval: 50ms}}`,
			`{script: "V=1", register: [V], on_exit: "[ -f /tmp/none ] && rm /tmp/none"}`, `{script: "sh -c 'exit 7' && V=1", register: [V]}`} {
			_, _ = r.Run(t.Context(), "rm -f /tmp/o; touch /tmp/o", nil)
			f := filepath.Join(t.TempDir(), "p.yml")
			require.NoError(t, os.WriteFile(f, []byte("ssh_shell: "+sh+"\nuser: test\ntasks: [{name: t1, commands: ["+s+`, {script: "echo next [$V] >> /tmp/o"}]}]`+"\n"), 0o600))
			pb, err := config.New(f, &config.Overrides{}, nil)
			require.NoError(t, err)
			p := Process{Concurrency: 1, Connector: c, Playbook: pb, Logs: executor.MakeLogs(false, true, nil)}
			_, err = p.Run(t.Context(), "t1", h)
			res, _ := r.Run(t.Context(), "cat /tmp/o", nil)
			e := "ok"
			if err != nil {
				e = "failed"
				for _, w := range []string{"status 1", "status 2", "status 3", "status 7", "timeout exceeded"} {
					if strings.Contains(err.Error(), w) {
						e = "failed: " + w
					}
				}
			}
			fmt.Printf("\nZZ ssh %s %s\t%s %v\n", sh, s, e, res)
		}
	}
}
GO
chmod 0600 pkg/runner/testdata/test_ssh_key
go test -count=1 -run 'TestZZ$' -v ./pkg/runner > $T/zz 2>&1
grep -a '^ZZ' $T/zz | sed 's/^ZZ //'; grep -a -q '^ZZ' $T/zz || { printf 'ssh\tdid not run\n'; tail -20 $T/zz >&2; }
rm -f pkg/runner/zz_probe_test.go
exit 0
