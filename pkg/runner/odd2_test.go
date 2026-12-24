package runner

import (
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"gopkg.in/yaml.v3"

	"github.com/umputun/spot/pkg/config"
	"github.com/umputun/spot/pkg/executor"
)

type odd2m = map[string]any

func odd2Run(t *testing.T, dir, shell string, cmds ...odd2m) (string, ProcResp) {
	b, err := yaml.Marshal(odd2m{"local_shell": shell, "ssh_shell": shell, "tasks": []any{odd2m{"name": "t1", "commands": cmds}}})
	require.NoError(t, err)
	pb := filepath.Join(t.TempDir(), "spot.yml")
	require.NoError(t, os.WriteFile(pb, b, 0o600))
	book, err := config.New(pb, nil, nil)
	if err != nil {
		return "CONFIG " + err.Error(), ProcResp{}
	}
	t.Chdir(dir)
	log.SetOutput(io.Discard)
	p := Process{Concurrency: 1, Playbook: book, Local: true, Logs: executor.MakeLogs(false, true, nil)}
	r, err := p.Run(t.Context(), "t1", "localhost")
	if err != nil {
		return "ERR", r
	}
	return "ok", r
}

func TestOdd2GL(t *testing.T) {
	vals := map[string]string{
		"v01 cron": "0 5 * * *", "v02 one word": "*.txt", "v03 second word": "x *.txt", "v04 dollar": "$HOME *", "v05 backtick": "`id` *",
		"v06 backslash": `a\tb * \n`, "v07 double quotes": `say "hi" *`, "v08 blank line": "l1 *\n\nl3 ?.txt", "v09 star first": "* x",
		"v10 dash e": "-e *", "v11 operators": "a;b|c&d> *", "v12 class": "x [a-b].txt", "v13 ends with newline": "x *\n",
		"v14 command": "$(id) *", "v15 dir": "x sub/*", "v16 backslash star": `x \*`, "v17 quote star": `x "*"`, "v18 crlf": "x *\r",
	}
	scripts := map[string]string{
		"s01 false && then two names": "CAP=x\nTWO=y\nfalse &&",
		"s02 true && then two names":  "CAP=x\nTWO=y\ntrue &&",
		"s03 ends with ||":            "CAP=x\nTWO=y\nfalse ||",
		"s04 cd, relative pattern":    "cd sub\nCAP='-cp *.jar'",
		"s05 readonly":                "readonly CAP='x *'",
		"s06 own echo function":       "echo() { printf '%s\\n' \"$*\"; }\nCAP='x *'",
		"s07 ERR trap":                "#!/bin/bash\nset -E\ntrap 'echo err >> trap.out' ERR\nCAP='x *'",
		"s08 DEBUG trap":              "#!/bin/bash\nset -T\ntrap 'echo d >> trap.out' DEBUG\nCAP='x *'",
		"s09 set +e and a failure":    "set +e\nCAP='x *'\nfalse",
		"s10 set -u, no TWO":          "set -u\nCAP='x *'",
		"s11 set +e -u, no TWO":       "set +e -u\nCAP='x *'",
		"s12 background job":          "sleep 0.1 &\nCAP='x *'",
		"s13 set -x":                  "set -x\nCAP='x *'",
		"s14 noexec exec redirect":    "exec 3>&1\nCAP='x *'",
		"s15 ends with a backslash":   "CAP='x *'\ntrue \\",
		"s16 heredoc at the end":      "CAP='x *'\ncat > /dev/null <<EOF\ntext\nEOF",
	}
	for _, sh := range []string{"/bin/dash", "/bin/bash", "/bin/zsh", "/bin/ksh93", "/bin/mksh", "/tmp/sh2/ash", "/bin/tcsh"} {
		if _, err := exec.LookPath(sh); err != nil {
			t.Logf("ODD2|GL|%s|missing", sh)
			continue
		}
		all := map[string]string{}
		for k, v := range vals {
			f := filepath.Join(t.TempDir(), "v")
			require.NoError(t, os.WriteFile(f, []byte(v), 0o600))
			all[k] = "CAP=$(cat " + f + ")\nTWO=2"
			if sh == "/bin/tcsh" {
				all[k] = "set CAP=\"`cat " + f + "`\"\nset TWO=2"
			}
		}
		if sh != "/bin/tcsh" {
			for k, v := range scripts {
				all[k] = v
			}
		}
		for name, script := range all {
			t.Run(sh+" "+name, func(t *testing.T) {
				dir := t.TempDir()
				require.NoError(t, os.Mkdir(filepath.Join(dir, "sub"), 0o700))
				for _, f := range []string{"a.txt", "b.txt", "sub/app-1.jar"} {
					require.NoError(t, os.WriteFile(filepath.Join(dir, f), nil, 0o600))
				}
				st, r := odd2Run(t, dir, sh, odd2m{"name": "c", "script": script, "register": []string{"CAP", "TWO"}})
				trap, _ := os.ReadFile(filepath.Join(dir, "trap.out"))
				t.Logf("ODD2|GL|%s|%s|%s CAP=%q TWO=%q trap=%d", sh, name, st, r.Vars["CAP"], r.Vars["TWO"], strings.Count(string(trap), "\n"))
			})
		}
	}
	fish, err := exec.LookPath("fish")
	require.NoError(t, err)
	for name, shell := range map[string]string{"plain": fish, "from a variable": "{FISH}"} {
		t.Run("fish "+name, func(t *testing.T) {
			t.Setenv("SHELL", fish)
			st, r := odd2Run(t, t.TempDir(), shell, odd2m{"name": "c", "script": "export CAP=new\ntrue", "env": odd2m{"CAP": "old", "FISH": fish}})
			t.Logf("ODD2|GL|fish %s|%s CAP=%q", name, st, r.Vars["CAP"])
		})
	}
	t.Run("next command", func(t *testing.T) {
		for name, use := range map[string]string{"single": "echo '$CAP' > o", "double": `echo "$CAP" > o`, "bare": "echo $CAP > o"} {
			dir := t.TempDir()
			require.NoError(t, os.WriteFile(filepath.Join(dir, "a.txt"), nil, 0o600))
			st, _ := odd2Run(t, dir, "/bin/sh", odd2m{"name": "c", "script": "export CAP=\"x *.txt\""}, odd2m{"name": "d", "script": use})
			o, _ := os.ReadFile(filepath.Join(dir, "o"))
			t.Logf("ODD2|GL|next %s|%s %q", name, st, string(o))
		}
	})
}

func TestOdd2Remote(t *testing.T) {
	host, teardown := startTestContainer(t)
	defer teardown()
	logs := executor.MakeLogs(false, false, nil)
	connector, err := executor.NewConnector("testdata/test_ssh_key", time.Second*10, logs)
	require.NoError(t, err)
	pb := filepath.Join(t.TempDir(), "spot.yml")
	require.NoError(t, os.WriteFile(pb, []byte(`
user: test
targets:
  default: {hosts: [{host: "localhost", name: "local"}]}
tasks:
  - name: glob
    commands:
      - {name: f, script: "mkdir -p /tmp/g && touch /tmp/g/a.txt /tmp/g/b.txt"}
      - name: c
        script: |
          cd /tmp/g
          SCHEDULE="0 5 * * *"
          export LINES="$(printf 'l1 *\nl2')"
        register: [SCHEDULE]
  - name: work
    commands:
      - {name: w, script: "mkdir /tmp/work", cond: "! test -d /tmp/work", on_exit: "rm -rf /tmp/work"}
      - {name: s, script: "echo ran", cond: "test -f /tmp/later", on_exit: "touch /tmp/skipped-exit"}
      - {name: l, script: "touch /tmp/later"}
  - name: look
    commands:
      - name: c
        script: |
          WORK=$(test -d /tmp/work && echo left || echo removed)
          SKIPPED=$(test -f /tmp/skipped-exit && echo ran || echo no)
        register: [WORK, SKIPPED]
  - name: sudo
    commands:
      - {name: w, script: "touch /root/x", cond: "! test -f /root/x", on_exit: "touch /tmp/sudo-exit", options: {sudo: true}}
  - name: looksudo
    commands:
      - {name: c, script: "SUDO=$(test -f /tmp/sudo-exit && echo ran || echo no)", register: [SUDO]}
`), 0o600))
	book, err := config.New(pb, nil, nil)
	require.NoError(t, err)
	p := Process{Concurrency: 1, Connector: connector, Playbook: book, Logs: logs}
	for _, task := range []string{"glob", "work", "look", "sudo", "looksudo"} {
		r, err := p.Run(t.Context(), task, host)
		t.Logf("ODD2|REMOTE|%s|err=%v %q", task, err, r.Vars)
	}
}
