#!/bin/bash
# respuestas-36: what can stand in a shell setting. Real binary, one line per case; six cases at a time, 3 s limit each.
# «LOOP» is a run that the limit had to stop.
unset XDG_CONFIG_HOME; export HOME=$(mktemp -d) T=$(mktemp -d) KEY=$PWD/pkg/runner/testdata/test_ssh_key; export BIN=$T/spot
GOCACHE=${GOCACHE:-/home/runner/.cache/go-build} GOPATH=${GOPATH:-/home/runner/go} go build -o $BIN ./cmd/spot || exit 1
chmod 0600 $KEY
LONG=$(printf 'n%.0s' $(seq 245)); D=$(printf 'd%.0s' $(seq 150))
mkdir -p $T/names "$T/my shells" $T/$D/$D $T/cwd/bin
for n in bash-5.2 bash5 b+sh .hidden $LONG; do ln -s /bin/bash $T/names/$n; done
ln -s /bin/bash "$T/my shells/bash"; ln -s /bin/bash $T/$D/$D/bash; ln -s /bin/bash $T/cwd/bin/bash
export PATH=$T/names:$PATH SECRET_MARK=whole-environment
docker run -d --name sshd -p 2222:2222 -e PUBLIC_KEY="$(cat $KEY.pub)" -e USER_NAME=test -e SUDO_ACCESS=true lscr.io/linuxserver/openssh-server:latest > /dev/null
for _ in $(seq 60); do docker logs sshd 2>&1 | grep -q 'done\.' && break; sleep 0.5; done; sleep 1

case_() { # id name SHELL where shell form flags
  local d=$T/w$1; mkdir -p $d; local out=$d/out tgt="" sh; sh=$(printf %s "$5" | jq -Rs .)
  local two="\"true\\necho ran >> $out\"" c
  case $6 in
    one)     c="{script: \"echo ran >> $out\"}";;
    two)     c="{script: $two}";;
    fail2)   c="{script: \"false\\necho after >> $out\"}";;
    cond2)   c="{script: \"echo ran >> $out\", cond: \"true\\ntest 1 = 2\"}";;
    notcond2) c="{script: \"echo ran >> $out\", cond: \"! true\\ntest 1 = 2\"}";;
    wait2)   c="{wait: {cmd: \"true\\ntest 1 = 2\", timeout: 500ms, interval: 100ms}}, {script: \"echo ran >> $out\"}";;
    reg)     c="{script: \"REV=ready\", register: [REV]}, {script: \"echo got {REV} >> $out\"}";;
    exp)     c="{script: \"export REV=ready\"}, {script: \"echo got {REV} >> $out\"}";;
  esac
  local o="options: {local: true}, " h="" fl=()
  case $4 in
    local_shell) h="local_shell: $sh";;
    --shell)     o=""; fl=(--local --shell "$5");;
    var)         h='local_shell: "{SH}"'; printf 'vars:\n  SH: %s\n' "$sh" > $d/env.yml; fl=(-E $d/env.yml);;
    varopt)      h='local_shell: "{SH} -u"'; printf 'vars:\n  SH: %s\n' "$sh" > $d/env.yml; fl=(-E $d/env.yml);;
    envunset)    h='local_shell: "{SH} -u"'; printf 'vars:\n  SH: $NOT_SET_ANYWHERE\n' > $d/env.yml; fl=(-E $d/env.yml);;
    nameopt)     h='local_shell: "{SH} {OPT}"'; printf 'vars:\n  SH: %s\n  OPT: ""\n' "$sh" > $d/env.yml; fl=(-E $d/env.yml);;
    SHELL)       ;;
    ssh_shell)   o=""; h="ssh_shell: $sh"; tgt=1;;
    ssh--shell)  o=""; fl=(--shell "$5"); tgt=1;;
  esac
  [ -n "$tgt" ] && { c=${c//$out//tmp/out$1}; fl+=(-t localhost:2222 -k $KEY --temp /tmp/s$1); }
  printf 'user: test\n%s\ntasks: [{name: t1, %scommands: [%s]}]\n' "$h" "$o" "$c" > $d/p.yml
  local S; S=$(command -v $3); [ $4 = SHELL ] && S=$5
  cd $T/cwd
  SHELL=$S timeout -k 1 3 $BIN -p $d/p.yml "${fl[@]}" $7 -n t1 > $d/log 2>&1; local rc=$?
  [ -n "$tgt" ] && docker exec sshd cat /tmp/out$1 > $out 2>/dev/null
  case $rc in 124|137) rc=LOOP; [ -n "$tgt" ] && docker exec sshd pkill -9 -f /tmp/s$1/;; esac
  printf '%s\trc=%s out=[%s]%s\n' "$2" $rc "$(tr '\n\t' '|~' < $out 2>/dev/null)" \
    "$([ "$7" = -v ] && echo " env printed=$(grep -c 'SECRET_MARK=whole-environment' $d/log)")" > $d/res
  rm -f $out
}
export -f case_
N=0; LIST=$T/list
add() { N=$((N+1)); printf '%s\0' $((10000+N)) "$@" >> $LIST; }

# 1. his two claims, first
for s in bash zsh fish; do
  for f in one two cond2 notcond2 wait2; do
    add "claim SHELL=$s '{SH} -u', SH empty, $f" $s varopt "" $f ""
    add "claim SHELL=$s '{SH} -u', SH from an unset OS variable, $f" $s envunset "" $f ""
    add "claim SHELL=$s SH=A=B, $f" $s var A=B $f ""
  done
  add "claim SHELL=$s '{SH} -u', SH empty, two, -v" $s varopt "" two -v
done
# 2. what can stand there
NAMES=(empty spaces 'lead space' 'trail space' 'both spaces' 'lead newline' 'trail newline' option 'space option' 'long option' 'NAME=value' 'NAME=value sh' name 'name opt' path 'path opt'
  'path two opts' 'path with a space' 'relative path' './path' 'double quotes' 'single quotes' 'name-version' 'name digits' 'name plus' 'dot name' env 'env sh' '/usr/bin/env' '/usr/bin/env sh'
  nice /usr/bin/nice true /bin/true cat /bin/cat 'no such name' 'no such path' unfilled '$SHELL' tilde number '245 letters' '300 letter path' 'sh -c')
VALS=("" "  " " bash" "bash " " bash " $'\nbash' $'bash\n' "-u" " -u" "--login" "A=B" "A=B sh" bash "bash -u" /bin/bash "/bin/bash -u"
  "/bin/bash -e -u" "$T/my shells/bash" bin/bash ./bin/bash '"bash"' "'bash'" bash-5.2 bash5 b+sh .hidden env "env sh" /usr/bin/env "/usr/bin/env sh"
  nice /usr/bin/nice true /bin/true cat /bin/cat nosuchshell /no/such/shell "{NOPE}" '$SHELL' '~/bash' 5 $LONG "$T/$D/$D/bash" "sh -c")
for i in "${!NAMES[@]}"; do n=${NAMES[$i]} v=${VALS[$i]}
  for f in one two cond2 notcond2; do for s in bash zsh; do add "local_shell $n, SHELL=$s, $f" $s local_shell "$v" $f ""; done; done
  add "local_shell $n, SHELL=fish, two" fish local_shell "$v" two ""
  add "local_shell $n, SHELL=bash, wait2" bash local_shell "$v" wait2 ""
  add "--local --shell $n, two" bash --shell "$v" two ""
  add "SHELL=$n, two" bash SHELL "$v" two ""
  add "ssh_shell $n, two" bash ssh_shell "$v" two ""
  add "ssh_shell $n, cond2" bash ssh_shell "$v" cond2 ""
  add "ssh --shell $n, two" bash ssh--shell "$v" two ""
  add "local_shell '{SH}', SH $n, two" bash var "$v" two ""
done
for v in sh bash /bin/bash ""; do add "local_shell '{SH} {OPT}', SH='$v', OPT empty, one" bash nameopt "$v" one ""
  add "local_shell '{SH} {OPT}', SH='$v', OPT empty, two" bash nameopt "$v" two ""; done
# 3. the two lines for the description
for sh in fish /usr/bin/fish sh bash; do for f in reg exp; do add "local_shell $sh, $f" bash local_shell "$sh" $f ""; done; done

xargs -0 -n 7 -P 6 bash -c 'case_ "$@"' _ < $LIST
cat $T/w*/res

# 4. variables that dash doesn't set, and a list set in fish
one() { printf 'local_shell: %s\ntasks: [{name: t1, options: {local: true}, commands: [{script: %s}]}]\n' $2 "$(printf %s "$3" | sed "s#OUT#$T/o#g" | jq -Rs .)" > $T/p.yml
  rm -f $T/o; SHELL=$(command -v $1) timeout 5 $BIN -p $T/p.yml -n t1 > /dev/null 2>&1; printf 'SHELL=%s local_shell=%s %s\trc=%s out=[%s]\n' $1 $2 "$3" $? "$(cat $T/o 2>/dev/null)"; }
for v in sh /bin/sh; do
  for s in bash zsh; do one $s $v 'test -n "$UID" && echo set > OUT || echo empty > OUT'; one $s $v 'test -n "$RANDOM" && echo set > OUT || echo empty > OUT'; done
  one fish $v 'set DIR x; echo "[$DIR]" > OUT'
done

# 5. mutants of the condition, only where the new one is; the named unit test must fail
F=pkg/config/command.go
if grep -q bareShellRe $F; then cp $F $T/orig
  mut() { cp $T/orig $F; perl -0pi -e "$2" $F; cmp -s $T/orig $F && { printf 'mutant %s\tNOT APPLIED\n' "$1"; return; }
    r=$(go test -count=1 -run 'TestCmd_scriptFileShellInVariable' ./pkg/config 2>&1); printf 'mutant %s\t%s\n' "$1" "$(echo "$r" | grep -o -- '--- FAIL: TestCmd_scriptFileShellInVariable/[^ ]*' | cut -d/ -f2 | tr '\n' ' ' | sed 's/^$/SURVIVED/')"; }
  mut control 's/not a bare name/not a bare  name/'
  mut no-trim 's/strings\.TrimSpace\(shell\); bare/shell; bare/'
  mut old-condition 's/bareShellRe\.MatchString\(name\)/len(strings.Fields(shell)) == 1 \&\& !strings.Contains(shell, "\/")/'
  mut any-first-char 's/\^\\w\[\\w\.\+-\]\*\$/^[\\w.+-]+\$/'
  mut no-end 's/\]\*\$`/]*`/'
  mut no-start 's/`\^\\w/`\\w/'
  mut letters-only 's/\\w\[\\w\.\+-\]\*/\\w+/'
  mut empty-matches 's/`\^\\w\[/`^[/'
  cp $T/orig $F
else for m in control no-trim old-condition any-first-char no-end no-start letters-only empty-matches; do printf 'mutant %s\tn/a\n' $m; done
fi
docker rm -f sshd > /dev/null
exit 0
