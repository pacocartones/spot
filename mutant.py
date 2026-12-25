import sys
R=lambda p:open(p,encoding='utf-8').read()
def sub(p,a,b):
    s=R(p); assert s.count(a)==1,(p,a); open(p,'w',encoding='utf-8').write(s.replace(a,b))
C,L,X='pkg/config/command.go','pkg/executor/local.go','pkg/runner/commands.go'
COND='len(strings.Fields(shell)) == 1 && !strings.Contains(shell, "/")'
M={
'only-sh':lambda:sub(C,COND,'shell == "sh"'),
'before-variables':lambda:(sub(C,'shell := render(cmd.shell())','shell := cmd.shell()'),sub(C,'head.WriteString("#!" + shell + "\\n")','head.WriteString("#!" + render(shell) + "\\n")')),
'no-empty-guard':lambda:sub(C,COND,'!strings.ContainsAny(shell, "/ ")'),
'no-option-guard':lambda:sub(C,COND,'len(strings.Fields(shell)) > 0 && !strings.Contains(shell, "/")'),
'no-path-guard':lambda:sub(C,COND,'len(strings.Fields(shell)) == 1'),
'filled-twice':lambda:sub(C,'return head.String() + envs','return render(head.String()) + envs'),
'shebang-not-filled':lambda:sub(C,'render(lines[0]) + "\\n"','lines[0] + "\\n"'),
'shell-picked-twice':lambda:sub(L,'''		cmd = body
	}
''','''		cmd = body
		if !strings.HasPrefix(cmd, "sh -c") && os.Getenv("SHELL") != "" {
			shell = os.Getenv("SHELL")
		}
	}
'''),
'body-sh-c-runs-in-sh':lambda:sub(L,'''		cmd = body
	}
''','''		cmd = body
		if strings.HasPrefix(cmd, "sh -c") {
			shell = "sh"
		}
	}
'''),
'prepscript-rule-kept':lambda:sub(X,'''		shell, _, _ := strings.Cut(s, " -c '")
''','''		shell, _, _ := strings.Cut(s, " -c '")
		if _, local := ec.exec.(*executor.Local); local && shell == "sh" && !ec.cmd.Options.Sudo {
			shell = os.Getenv("SHELL")
		}
'''),
}
if len(sys.argv)>1: M[sys.argv[1]]()
else: print('\n'.join(M))
