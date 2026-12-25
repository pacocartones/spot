package runner

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/umputun/spot/pkg/config"
	"github.com/umputun/spot/pkg/executor"
)

func TestProbeSSH(t *testing.T) {
	host, stop := startTestContainer(t)
	defer stop()
	logs := executor.MakeLogs(false, true, nil)
	conn, err := executor.NewConnector("testdata/test_ssh_key", 10*time.Second, logs)
	if err != nil {
		t.Fatal(err)
	}
	rem, err := conn.Connect(t.Context(), host, "", "test")
	if err != nil {
		t.Fatal(err)
	}
	cmds := []struct{ name, text string }{
		{"one", `{script: "echo ran >> /tmp/o", ENV}`},
		{"two", `{script: "true\necho ran >> /tmp/o", ENV}`},
		{"two sudo", `{script: "true\necho ran >> /tmp/o", options: {sudo: true}, ENV}`},
		{"export", `{script: "export A=ran", ENV}, {script: "echo $A >> /tmp/o", ENV}`},
		{"cond two", `{script: "echo ran >> /tmp/o", cond: "true\ntrue", ENV}`},
		{"cond ! two", `{script: "echo ran >> /tmp/o", cond: "! true\ntrue", ENV}`},
		{"wait two", `{wait: {cmd: "true\ntrue", timeout: 500ms, interval: 20ms}, ENV}, {script: "echo ran >> /tmp/o", ENV}`},
	}
	shells := []struct{ sh, env string }{{"/bin/sh", ""}, {"/bin/bash", ""}, {"sh", ""}, {"bash", ""}, {"bash -e", ""},
		{"{SH}", "sh"}, {"{SH}", "bash"}, {"{SH}", "/bin/bash -u"}, {"{SH}", "bash -u"}, {"{SH}", ""}}
	for _, flag := range []bool{false, true} {
		for _, s := range shells {
			for _, c := range cmds {
				_, _ = rem.Run(t.Context(), "sudo rm -f /tmp/o", nil)
				body, ov := "ssh_shell: '"+s.sh+"'\n", &config.Overrides{}
				p := Process{Concurrency: 1, Connector: conn, Logs: logs}
				if flag {
					body, ov.SSHShell, p.SSHShell = "", s.sh, s.sh
				}
				body += "user: test\ntasks: [{name: t1, commands: [" + strings.ReplaceAll(c.text, "ENV", "env: {SH: '"+s.env+"'}") + "]}]\n"
				f := filepath.Join(t.TempDir(), "p.yml")
				if err := os.WriteFile(f, []byte(body), 0o600); err != nil {
					t.Fatal(err)
				}
				if p.Playbook, err = config.New(f, ov, nil); err != nil {
					t.Fatal(err)
				}
				_, rerr := p.Run(t.Context(), "t1", host)
				msg := "ok"
				if rerr != nil {
					msg = rerr.Error()
					msg = "FAILED" + msg[strings.LastIndex(msg, ":"):]
				}
				out, _ := rem.Run(t.Context(), "cat /tmp/o", nil)
				fmt.Printf("CASE --shell=%v %s SH=%q %s\t%s %v\n", flag, s.sh, s.env, c.name, msg, out)
			}
		}
	}
}
