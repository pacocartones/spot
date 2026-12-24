package runner

import (
	"bytes"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	"gopkg.in/yaml.v3"

	"github.com/umputun/spot/pkg/config"
	"github.com/umputun/spot/pkg/executor"
)

func oddRun(t *testing.T, dir, shell string, dry bool, cmds []map[string]any) (string, ProcResp) {
	t.Setenv("SHELL", shell)
	b, err := yaml.Marshal(map[string]any{"local_shell": shell, "ssh_shell": shell,
		"tasks": []any{map[string]any{"name": "t1", "commands": cmds}}})
	require.NoError(t, err)
	pb := filepath.Join(t.TempDir(), "spot.yml")
	require.NoError(t, os.WriteFile(pb, b, 0o600))
	book, err := config.New(pb, nil, nil)
	if err != nil {
		return "CONFIG " + err.Error(), ProcResp{}
	}
	t.Chdir(dir)
	var buf bytes.Buffer
	log.SetOutput(&buf)
	defer log.SetOutput(io.Discard)
	p := Process{Concurrency: 1, Playbook: book, Local: true, Dry: dry, Logs: executor.MakeLogs(false, true, nil)}
	r, err := p.Run(t.Context(), "t1", "localhost")
	if err != nil {
		return "ERR", r
	}
	return "ok", r
}

func TestOddGL(t *testing.T) {
	type tc struct{ name, value, script string }
	vals := []tc{
		{"cron", "0 5 * * *", ""}, {"star", "*", ""}, {"star txt", "x *.txt", ""}, {"question", "x ?.txt", ""},
		{"class", "x [ab].txt", ""}, {"no match", "x *.none", ""}, {"abs path", "x /etc/host*", ""}, {"select", "select * from t", ""},
		{"empty", "", ""}, {"plain", "abc", ""}, {"two spaces", "a  b", ""}, {"tab", "a\tb", ""}, {"lines", "l1\nl2 *", ""},
		{"json", `{"a": [1, 2], "b": "*"}`, ""}, {"apostrophe", "it's *", ""}, {"tilde", "x ~ *", ""}, {"braces", "x {a,b} *", ""},
		{"unicode", "ñandú * €", ""}, {"dash n", "-n *", ""}, {"hash", "a # *", ""}, {"parens", "f(x) * (y)", ""},
		{"long", strings.Repeat("ab * ", 3), ""},
	}
	scripts := []tc{
		{"user set -f", "", "set -f\nCAP='x *.txt'"},
		{"exit trap with glob", "", "trap 'ls *.txt | wc -l > trap.out' EXIT\nCAP='x *.txt'"},
		{"exit trap fires once", "", "trap 'echo t >> trap.out' EXIT\nCAP=x"},
		{"ends with &&", "", "CAP=x\ntrue &&"},
		{"ends with a comment", "", "CAP='x *'\n# done"},
		{"ends inside a function", "", "f() { CAP='x *'; }\nf"},
		{"exit 0 before the end", "", "CAP=x\nexit 0"},
		{"last command fails", "", "CAP=x\nfalse"},
		{"set -u, name not set", "", "set -u\ntrue"},
		{"name not set", "", "true"},
		{"IFS changed", "", "IFS=:\nCAP='a:b *'"},
		{"cd to another directory", "", "cd /etc\nCAP='x host*'"},
		{"own shebang", "", "#!/bin/bash\nCAP='x *.txt'"},
		{"own shebang, nullglob", "", "#!/bin/bash\nshopt -s nullglob\nCAP='x *.none y'"},
		{"own shebang, failglob", "", "#!/bin/bash\nshopt -s failglob\nCAP='x *.none y'"},
		{"env has the name", "", "ENV"},
		{"export single quotes", "", "export CAP='x *.txt'"},
		{"export double quotes", "", "export CAP=\"x *.txt\""},
		{"export of a command", "", "export CAP=\"$(echo 'x *.txt')\""},
	}
	for _, sh := range []string{"/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/fish"} {
		if _, err := exec.LookPath(sh); err != nil {
			t.Logf("ODD|GL|%s|missing", sh)
			continue
		}
		for _, sudo := range []bool{false, true} {
			if sudo && sh != "/bin/sh" {
				continue
			}
			for _, c := range append(append([]tc{}, vals...), scripts...) {
				t.Run(sh+" "+c.name, func(t *testing.T) {
					dir := t.TempDir()
					for _, f := range []string{"a.txt", "b.txt"} {
						require.NoError(t, os.WriteFile(filepath.Join(dir, f), nil, 0o600))
					}
					valFile := filepath.Join(t.TempDir(), "v")
					require.NoError(t, os.WriteFile(valFile, []byte(c.value), 0o600))
					script := c.script
					if script == "" {
						script = "CAP=$(cat " + valFile + ")\ntrue"
						if strings.HasSuffix(sh, "fish") {
							script = "set CAP (cat " + valFile + ")\ntrue"
						}
					}
					cmd := map[string]any{"name": "c", "script": script, "options": map[string]any{"sudo": sudo}}
					if script == "ENV" {
						cmd["script"], cmd["env"] = "export CAP=new\ntrue", map[string]any{"CAP": "x *.txt"}
					}
					if !strings.HasPrefix(c.name, "export") {
						cmd["register"] = []string{"CAP"}
					}
					st, r := oddRun(t, dir, sh, false, []map[string]any{cmd})
					got, ok := r.Vars["CAP"]
					trap, _ := os.ReadFile(filepath.Join(dir, "trap.out"))
					t.Logf("ODD|GL|%s sudo=%v|%s|%s set=%v %q trap=%q", sh, sudo, c.name, st, ok, got, strings.TrimSpace(string(trap)))
				})
			}
		}
	}
}

func TestOddOX(t *testing.T) {
	type m = map[string]any
	add := func(s string) string { return "echo " + s + " >> o" }
	next := m{"name": "n", "script": add("next")}
	tbl := []struct {
		name string
		dry  bool
		cmds []m
	}{
		{"no cond", false, []m{{"name": "c", "script": add("ran"), "on_exit": add("exit")}}},
		{"cond made false by the command", false, []m{{"name": "c", "script": add("ran"), "cond": "! test -f o", "on_exit": add("exit")}}},
		{"cond made false by a later command", false, []m{{"name": "c", "script": add("ran"), "cond": "! test -f x", "on_exit": add("exit")},
			{"name": "d", "script": "touch x"}}},
		{"cond stays true", false, []m{{"name": "c", "script": add("ran"), "cond": "true", "on_exit": add("exit")}}},
		{"cond stays false", false, []m{{"name": "c", "script": add("ran"), "cond": "false", "on_exit": add("exit")}, next}},
		{"skipped, cond true later", false, []m{{"name": "c", "script": add("ran"), "cond": "test -f o", "on_exit": add("exit")}, next}},
		{"skipped echo, cond true later", false, []m{{"name": "c", "echo": "hi", "cond": "test -f o", "on_exit": add("exit")}, next}},
		{"skipped line, cond true later", false, []m{{"name": "c", "line": m{"file": "o", "match": "a", "delete": true}, "cond": "test -f o",
			"on_exit": add("exit")}, next}},
		{"line that made cond false", false, []m{next, {"name": "c", "line": m{"file": "o", "match": "next", "replace": "done"},
			"cond": "grep -q next o", "on_exit": add("exit")}}},
		{"command fails after making cond false", false, []m{{"name": "c", "script": add("ran") + "; false", "cond": "! test -f o", "on_exit": add("exit")}}},
		{"the same with ignore_errors", false, []m{{"name": "c", "script": add("ran") + "; false", "cond": "! test -f o", "on_exit": add("exit"),
			"options": m{"ignore_errors": true}}, next}},
		{"later command fails", false, []m{{"name": "c", "script": add("ran"), "cond": "! test -f o", "on_exit": add("exit")}, {"name": "d", "script": "false"}}},
		{"multi-line cond and on_exit", false, []m{{"name": "c", "script": add("ran") + "\ntrue", "cond": "true\n! test -f o",
			"on_exit": add("exit") + "\n" + add("exit2")}}},
		{"sudo", false, []m{{"name": "c", "script": "touch x", "cond": "! test -f x", "on_exit": "touch y", "options": m{"sudo": true}}}},
		{"cond fails to run", false, []m{{"name": "c", "script": add("ran"), "cond": "$E", "env": m{"E": ""}, "on_exit": add("exit")}}},
		{"cond with a variable from the command", false, []m{{"name": "c", "script": "export V=1", "cond": "test -z \"$V\"", "on_exit": add("exit-$V")}}},
		{"env loop, cond false", false, []m{{"name": "c", "script": add("ran"), "cond": "false", "env": m{"A": "x$B", "B": "y$A"}, "on_exit": add("exit")}}},
		{"env loop, cond true", false, []m{{"name": "c", "script": add("ran"), "cond": "true", "env": m{"A": "x$B", "B": "y$A"}, "on_exit": add("exit")}}},
		{"copy, cond false", false, []m{{"name": "c", "copy": m{"src": "a", "dst": "b"}, "cond": "false", "on_exit": add("exit")}, next}},
		{"copy, cond made false", false, []m{{"name": "c", "copy": m{"src": "a", "dst": "b"}, "cond": "! test -f b", "on_exit": add("exit")}, next}},
		{"delete, cond made false", false, []m{{"name": "c", "delete": m{"path": "a"}, "cond": "test -f a", "on_exit": add("exit")}, next}},
		{"wait, cond made false", false, []m{{"name": "c", "wait": m{"cmd": add("w"), "interval": "10ms", "timeout": "1s"}, "cond": "! test -f o",
			"on_exit": add("exit")}}},
		{"two commands with on_exit", false, []m{{"name": "c", "script": add("one"), "cond": "! test -f o", "on_exit": add("exit1")},
			{"name": "d", "script": add("two"), "cond": "test -f o", "on_exit": add("exit2")}}},
		{"dry run", true, []m{{"name": "c", "script": add("ran"), "cond": "! test -f o", "on_exit": add("exit")}}},
		{"dry run, plain cond", true, []m{{"name": "c", "script": add("ran"), "cond": "test -f o", "on_exit": add("exit")}}},
	}
	for _, c := range tbl {
		t.Run(c.name, func(t *testing.T) {
			dir := t.TempDir()
			require.NoError(t, os.WriteFile(filepath.Join(dir, "a"), []byte("a\n"), 0o600))
			st, _ := oddRun(t, dir, "/bin/sh", c.dry, c.cmds)
			o, _ := os.ReadFile(filepath.Join(dir, "o"))
			ents, _ := os.ReadDir(dir)
			names := []string{}
			for _, e := range ents {
				names = append(names, e.Name())
			}
			t.Logf("ODD|OX|sh|%s|%s o=%q files=%v", c.name, st, strings.ReplaceAll(strings.TrimSpace(string(o)), "\n", ","), names)
		})
	}
}
