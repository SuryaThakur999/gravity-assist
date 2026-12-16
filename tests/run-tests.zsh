#!/bin/zsh
# Offline tests for gravity-assist, using tests/stub-agy instead of the real agy.
emulate -L zsh
setopt no_unset pipe_fail

HERE="${0:A:h}"
GA="$HERE/../bin/gravity-assist"
export AGY_BIN="$HERE/stub-agy"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ga-tests.XXXXXX")"
export STUB_ARGS_FILE="$WORK/args" STUB_ENV_FILE="$WORK/env"
export GRAVITY_ASSIST_LOG_DIR="$WORK/logs" GRAVITY_ASSIST_PLAN=pro
export XDG_CONFIG_HOME="$WORK/config"
pass=0 fail=0
# Must match READ_ONLY_NOTE in bin/gravity-assist: search and review tell agy to stay off the shell.
READ_ONLY_SETTINGS='{"permissions":{"allow":["command(rg)","command(grep)","command(ls)"]}}'
READ_ONLY_NOTE=$'Read-only task. Use your built-in web search, URL reading and file reading tools. The only shell commands this run can approve are single plain commands that start with grep, rg or ls: no pipes, no ||, no &&, no redirects, no environment prefixes. Any other command will be refused. If something cannot be checked that way, answer from what you have and say what you could not check.\n\nTask: '
# Must match CODE_SETTINGS and CODE_NOTE in bin/gravity-assist: code runs may run the project's tests.
CODE_SETTINGS='{"permissions":{"allow":["command(rg)","command(grep)","command(ls)","command(./node_modules/.bin/vitest)","command(./node_modules/.bin/jest)","command(./node_modules/.bin/tsc)","command(pytest)"]}}'
CODE_NOTE=$'Edit files to do the task. The only shell commands this run can approve are single plain commands that start with rg, grep, ls, ./node_modules/.bin/vitest, ./node_modules/.bin/jest, ./node_modules/.bin/tsc or pytest: no pipes, no ||, no &&, no redirects, no environment prefixes, no installs. Any other command will be refused. A refused command must not stop you: finish every edit the task needs, then say which checks you could not run. The caller runs the full test suite afterwards.\n\nTask: '

ok()  { pass=$((pass+1)); print "PASS  $1"; }
bad() { fail=$((fail+1)); print "FAIL  $1"; [[ -n "${2:-}" ]] && print "      $2"; }
args() { local -a a; a=("${(@0)${$(<"$STUB_ARGS_FILE")%$'\0'}}"); print -r -- "${(j: :)a}"; }
expect_exit() { # name expected actual
  [[ "$3" == "$2" ]] && ok "$1" || bad "$1" "exit $3, wanted $2"
}

# Plain folder that is not a git repo.
NOGIT="$WORK/nogit"; mkdir -p "$NOGIT"
# Scratch repo with one committed file and one uncommitted edit.
REPO="$WORK/repo"; mkdir -p "$REPO/sub"
( cd "$REPO" && git init -q && print one > a.txt && print two > b.txt && print keep > sub/c.txt \
  && git add . && git -c user.name=t -c user.email=t@t commit -qm init && print changed-by-claude >> a.txt )

cd "$NOGIT"

STUB_MODE=ok "$GA" search "find x" >/dev/null; rc=$?
expect_exit "search exits 0" 0 $rc
[[ "$(args)" == "-p ${READ_ONLY_NOTE}find x --model gemini-4-hydrogen-medium --mode plan --sandbox --settings $READ_ONLY_SETTINGS --print-timeout 5m" ]] \
  && ok "search args" || bad "search args" "$(args)"

STUB_MODE=ok "$GA" review "check y" >/dev/null
[[ "$(args)" == "-p ${READ_ONLY_NOTE}check y --model gemini-4-carbon-high --mode plan --sandbox --settings $READ_ONLY_SETTINGS --print-timeout 15m" ]] \
  && ok "review args" || bad "review args" "$(args)"

STUB_MODE=ok "$GA" search --model gemini-4-neon-low "q" >/dev/null
[[ "$(args)" == *"--model gemini-4-neon-low"* ]] && ok "--model overrides" || bad "--model overrides" "$(args)"

tricky='a "b" $(echo hi) -c
second line'
STUB_MODE=ok "$GA" search "$tricky" >/dev/null
local -a got; got=("${(@0)$(<"$STUB_ARGS_FILE")}")
[[ "${got[2]}" == "${READ_ONLY_NOTE}$tricky" ]] && ok "task text passed as one untouched argument" || bad "task text" "${got[2]}"

[[ "$(<"$STUB_ENV_FILE")" == "AGY_CLI_DISABLE_AUTO_UPDATE=1" ]] && ok "auto-update disabled" || bad "auto-update disabled" "$(<"$STUB_ENV_FILE")"

STUB_MODE=quota "$GA" search "q" >/dev/null 2>&1; expect_exit "quota error gives 2" 2 $?
STUB_MODE=talks-429 "$GA" search "q" >/dev/null 2>&1; expect_exit "an answer that mentions 429, quota or sign in is not a quota error" 0 $?
STUB_MODE=auth-exit0 "$GA" search "q" >/dev/null 2>&1; expect_exit "sign-in message with exit 0 gives 2" 2 $?
STUB_MODE=timeout "$GA" search "q" >/dev/null 2>&1; expect_exit "timeout gives 4" 4 $?
"$GA" >/dev/null 2>&1; expect_exit "no subcommand gives 3" 3 $?
"$GA" search >/dev/null 2>&1; expect_exit "missing task gives 3" 3 $?
STUB_MODE=ok "$GA" code "t" >/dev/null 2>&1; expect_exit "code outside git gives 3" 3 $?
AGY_BIN=/nonexistent/agy "$GA" search "q" >"$WORK/out" 2>&1; rc=$?
[[ $rc == 4 && "$(<"$WORK/out")" == *"agy not found"* ]] && ok "missing agy gives 4" || bad "missing agy gives 4" "exit $rc: $(<"$WORK/out")"

cd "$REPO"
STUB_MODE=ok "$GA" search "q" >/dev/null 2>&1; expect_exit "read-only search in a repo that changes nothing gives 0" 0 $?
STUB_EDIT_FILE="$REPO/b.txt" STUB_MODE=edit "$GA" search "q" >/dev/null 2>"$WORK/err"; rc=$?
[[ $rc == 5 && "$(<"$WORK/err")" == *"read-only search run changed files"* ]] && ok "read-only run that edits gives 5 and warns" || bad "read-only edit guard" "exit $rc: $(<"$WORK/err")"
git -C "$REPO" checkout -q -- b.txt
out="$(STUB_MODE=edit STUB_EDIT_FILE="$REPO/b.txt" "$GA" code --hard "fix b" 2>&1)"; rc=$?
expect_exit "code in repo exits 0" 0 $rc
[[ "$(args)" == "-p ${CODE_NOTE}fix b --model claude-opus-5-5-high --mode accept-edits --sandbox --settings $CODE_SETTINGS --print-timeout 30m" ]] \
  && ok "code --hard args" || bad "code --hard args" "$(args)"
listed="${out#*files changed by agy:$'\n'}"
[[ "$listed" == "b.txt" ]] && ok "lists only agy's file in a dirty tree" || bad "changed-files list" "$out"

cd "$REPO/sub"
out="$(STUB_MODE=edit STUB_EDIT_FILE="$REPO/sub/new.txt" "$GA" code "add file" 2>&1)"
listed="${out#*files changed by agy:$'\n'}"
[[ "$listed" == "sub/new.txt" ]] && ok "works from a subfolder, new file listed" || bad "subfolder run" "$out"

out="$(STUB_MODE=ok "$GA" code "no-op" 2>&1)"
[[ "$out" == *"files changed by agy:"$'\n'"none" ]] && ok "reports none when nothing changed" || bad "none case" "$out"

out="$(STUB_MODE=denied "$GA" code "run tests" 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"note: agy tried a shell command outside its allow list"* ]] && ok "blocked command gives a clear note, exit 0" || bad "blocked command note" "exit $rc: $out"

[[ -n "$(ls "$GRAVITY_ASSIST_LOG_DIR" 2>/dev/null)" ]] && ok "log files written" || bad "log files written"

# ---------- free and pro plans ----------
cd "$NOGIT"
STUB_MODE=ok GRAVITY_ASSIST_PLAN= "$GA" search "q" >/dev/null 2>&1
[[ "$(args)" == *"--model gemini-4-hydrogen-medium"* ]] && ok "free is the default plan (search)" || bad "free default search" "$(args)"
STUB_MODE=ok GRAVITY_ASSIST_PLAN=free "$GA" review "q" >/dev/null 2>&1
[[ "$(args)" == *"--model gemini-4-hydrogen-high"* ]] && ok "free review uses Hydrogen high" || bad "free review" "$(args)"
cd "$REPO"
STUB_MODE=ok GRAVITY_ASSIST_PLAN=free "$GA" code "q" >/dev/null 2>&1
[[ "$(args)" == *"--model gemini-4-hydrogen-medium"* ]] && ok "free code uses Hydrogen medium" || bad "free code" "$(args)"
STUB_MODE=ok GRAVITY_ASSIST_PLAN=free "$GA" code --hard "q" >/dev/null 2>&1
[[ "$(args)" == *"--model gemini-4-hydrogen-high"* ]] && ok "free code --hard uses Hydrogen high" || bad "free hard" "$(args)"
cd "$NOGIT"
mkdir -p "$XDG_CONFIG_HOME/gravity-assist" && print pro > "$XDG_CONFIG_HOME/gravity-assist/plan"
STUB_MODE=ok GRAVITY_ASSIST_PLAN= "$GA" review "q" >/dev/null 2>&1
[[ "$(args)" == *"--model gemini-4-carbon-high"* ]] && ok "plan file sets pro" || bad "plan file" "$(args)"
rm -f "$XDG_CONFIG_HOME/gravity-assist/plan"
GRAVITY_ASSIST_PLAN=ultra "$GA" search "q" >/dev/null 2>&1; expect_exit "unknown plan gives 3" 3 $?
[[ "$("$GA" 2>&1)" == "usage: gravity-assist"* ]] && ok "usage shows the command name" || bad "usage name"

# ---------- run records ----------
RUNS="$GRAVITY_ASSIST_LOG_DIR/runs.jsonl"
jq_last() { python3 -I -c "import json,sys;l=open(sys.argv[1]).read().splitlines()[-1];d=json.loads(l);print(d.get(sys.argv[2]))" "$RUNS" "$1"; }

cd "$NOGIT"
err="$(STUB_MODE=ok "$GA" search "secret task text 123" 2>&1 >/dev/null)"
[[ "$err" == *"gravity-assist run id: "* ]] && ok "run id printed on stderr" || bad "run id printed" "$err"
[[ "$(jq_last cmd) $(jq_last model) $(jq_last outcome) $(jq_last project)" == "search gemini-4-hydrogen-medium ok nogit" ]] \
  && ok "search run recorded" || bad "search run recorded" "$(tail -1 "$RUNS")"
[[ "$(jq_last duration_s)" == <-> ]] && ok "duration recorded as a number" || bad "duration" "$(jq_last duration_s)"
! grep -q "secret task text" "$RUNS" && ok "task text kept out of runs.jsonl" || bad "task text leaked into runs.jsonl"

STUB_MODE=quota "$GA" search "q" >/dev/null 2>&1;   [[ "$(jq_last outcome)" == quota ]]   && ok "quota recorded"   || bad "quota recorded" "$(jq_last outcome)"
STUB_MODE=timeout "$GA" search "q" >/dev/null 2>&1; [[ "$(jq_last outcome)" == failed ]]  && ok "failure recorded" || bad "failure recorded" "$(jq_last outcome)"
STUB_MODE=ok "$GA" code "t" >/dev/null 2>&1;        [[ "$(jq_last outcome)" == refused ]] && ok "refusal recorded" || bad "refusal recorded" "$(jq_last outcome)"

cd "$REPO"
STUB_MODE=denied "$GA" code "t" >/dev/null 2>&1
[[ "$(jq_last outcome)" == blocked-command ]] && ok "blocked command recorded" || bad "blocked command recorded" "$(jq_last outcome)"
STUB_MODE=edit STUB_EDIT_FILE="$REPO/b.txt" "$GA" code "t" >/dev/null 2>&1
[[ "$(jq_last files_changed) $(jq_last project)" == "1 repo" ]] && ok "code run records files changed and project" || bad "files_changed/project" "$(tail -1 "$RUNS")"

out="$(GRAVITY_ASSIST_LOG_DIR="$REPO/inner-logs" STUB_MODE=ok "$GA" code "no-op" 2>/dev/null)"
[[ "$out" == *"files changed by agy:"$'\n'"none" ]] && ok "own log files inside the repo are not reported as changes" || bad "log dir inside repo" "$out"
STUB_MODE=ok "$GA" code "no-op" >/dev/null 2>&1
[[ "$(jq_last files_changed)" == 0 ]] && ok "code run with no changes records 0 files" || bad "files_changed for no-op" "$(tail -1 "$RUNS")"

SPACED="$WORK/my proj"; mkdir -p "$SPACED"; cd "$SPACED"
STUB_MODE=ok "$GA" search "q" >/dev/null 2>&1
[[ "$(jq_last project)" == "my proj" ]] && ok "project name with a space" || bad "spaced project" "$(tail -1 "$RUNS")"

# ---------- rate ----------
rid="$(STUB_MODE=ok "$GA" search "q" 2>&1 >/dev/null | sed -n 's/^gravity-assist run id: //p')"
"$GA" rate "$rid" good "fine" >/dev/null 2>&1; expect_exit "rate a real run" 0 $?
reason='a "b" \ c
second line'
"$GA" rate "$rid" weak "$reason" >/dev/null 2>&1
back="$(python3 -I -c "import json,sys;print(json.loads(open(sys.argv[1]).read().splitlines()[-1])['reason'])" "$GRAVITY_ASSIST_LOG_DIR/ratings.jsonl")"
[[ "$back" == "$reason" ]] && ok "reason with quotes, backslash and newline round-trips" || bad "reason round-trip" "$back"
lines_before=$(wc -l < "$GRAVITY_ASSIST_LOG_DIR/ratings.jsonl")
"$GA" rate 19990101-000000-1 good "x" >/dev/null 2>&1; expect_exit "unknown run id gives 3" 3 $?
"$GA" rate "$rid" great "x" >/dev/null 2>&1; expect_exit "bad verdict gives 3" 3 $?
[[ $(wc -l < "$GRAVITY_ASSIST_LOG_DIR/ratings.jsonl") == $lines_before ]] && ok "rejected ratings write nothing" || bad "rejected ratings wrote lines"

# ---------- stats ----------
out="$("$GA" stats 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *gemini-4-hydrogen-medium* && "$out" == *"by project"* && "$out" == *"my proj"* && "$out" == *good* ]] \
  && ok "stats shows models, projects and verdicts" || bad "stats output" "$out"
out="$(GRAVITY_ASSIST_LOG_DIR="$WORK/empty-logs" "$GA" stats 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"no runs yet"* ]] && ok "stats with no runs" || bad "stats empty" "exit $rc: $out"

rm -rf "$WORK"
print "\n$pass passed, $fail failed"
(( fail == 0 ))
