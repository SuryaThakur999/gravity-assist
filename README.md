# gravity-assist

Let Claude Code hand its searches and routine coding to Google's Antigravity CLI, which runs Gemini for free on any Google account. Your Claude plan goes to planning, judgment and review.

A gravity assist is how space probes pick up speed: they swing past a planet and borrow its pull instead of burning their own fuel. This tool does the same with your Claude usage.

```
$ gravity-assist search "In one sentence: what does 'git stash pop' do?"
`git stash pop` reapplies the most recently stashed changes to your working directory and removes that entry from the stash list unless a merge conflict occurs.

$ gravity-assist code "Fix the bug in calc.py so add() returns the sum"
files changed by agy:
calc.py
```

Once it's in your `CLAUDE.md`, Claude Code calls it on its own, in the background, then reads the answer or reviews the diff before anything ships.

## Why bother

Grepping a codebase, reading docs and writing boilerplate use up the same Claude plan limits as hard design work. gravity-assist moves that work to Antigravity, so it runs on Google's quota instead.

The closest public measurement is [agy-staff Bench v1](https://github.com/keli-wen/agy-staff), a third-party benchmark of a similar setup. With `agy` doing the side work, Claude Code's spend fell by 16% to 39% across three benchmarks, and research tasks saved the most. Tasks took longer, though. Median time per task rose from 2 to 8 minutes to 13 to 26 minutes, and tasks solved stayed the same or dropped by one.

gravity-assist logs every run, so you can check what it saves you (see [Measure it](#measure-it)).

## What it costs

| Google plan | Models gravity-assist uses | Quota |
|---|---|---|
| Free (any Google account), also Google AI Plus | Gemini 4 Hydrogen for everything | weekly |
| Google AI Pro | Hydrogen for search, Neon for code, Carbon for review, Claude Opus 5.5 for `code --hard` | refreshes every 5 hours, with a weekly cap |

Plan details: [Antigravity plans](https://antigravity.google/docs/plans). Google sets the limits and can change them. Antigravity measures quota by work done, so simple tasks cost less than long ones.

For reference, Vals AI's [Terminal-Bench 4.1](https://www.vals.ai/benchmarks/terminal-bench-4-1) results from 10 December 2026: Carbon 64.1%, Neon 63.6%, Claude Opus 5.5 62.1%, Hydrogen 53.5%. Those runs use a different agent harness, so your results will differ.

## Quick start

1. Install the Antigravity CLI from the [official instructions](https://antigravity.google/docs/cli/install), then run `agy` once to sign in.
2. Clone this repo and put the command on your PATH:
   ```
   git clone https://github.com/SuryaThakur999/gravity-assist.git ~/gravity-assist
   ln -s ~/gravity-assist/bin/gravity-assist ~/.local/bin/gravity-assist
   ```
3. If you have Google AI Pro, switch to the stronger models:
   ```
   mkdir -p ~/.config/gravity-assist && echo pro > ~/.config/gravity-assist/plan
   ```

Check it works with `gravity-assist search "What does git stash pop do?"`.

Requirements: zsh, git and Python 3. Tested on macOS.

## Tell Claude Code to use it

Add this to your `CLAUDE.md`:

```markdown
Send searches, lookups and routine coding to gravity-assist. Run it in the background and outside the sandbox:
- `gravity-assist search "<question>"` for lookups and finding code
- `gravity-assist code "<task>"` for tests, boilerplate and small fixes (git repos only)
- `gravity-assist code --hard "<task>"` for harder code
- `gravity-assist review "<plan or diff>"` for a second opinion from another model family
Check every answer, review the diff of every code run and run the tests yourself.
Then rate the run: `gravity-assist rate <run-id> good|weak|bad "reason"`.
If it exits 2 (quota or sign-in), fall back to a Claude subagent.
Never send secrets, security work, payment logic or production deploys to gravity-assist.
```

If you use Claude Code's auto mode or sandbox, allow the command in `settings.json`:

```json
{ "permissions": { "allow": ["Bash(gravity-assist:*)"] } }
```

`agy` can't verify Google's TLS certificates inside Claude Code's sandbox, so Claude has to run gravity-assist outside it. The allow rule above lets it do that for this one command and nothing else.

## Commands

| Command | What it does | Free plan | Pro plan | Time limit |
|---|---|---|---|---|
| `search "<question>"` | read-only lookup | Hydrogen (medium) | Hydrogen (medium) | 5 min |
| `review "<request>"` | read-only second opinion | Hydrogen (high) | Carbon (high) | 15 min |
| `code "<task>"` | edits files in the current git repo, inside agy's sandbox | Hydrogen (medium) | Neon (medium) | 30 min |
| `code --hard "<task>"` | same, stronger model | Hydrogen (high) | Claude Opus 5.5 (high) | 30 min |

`--model <id>` picks any model from `agy models`. `GRAVITY_ASSIST_PLAN=free|pro` overrides the plan file.

`code` ends by listing exactly which files agy changed, even when the repo already had uncommitted edits. `search` and `review` run in agy's plan mode and its sandbox. For that run only, they may use plain `rg`, `grep` and `ls` commands to search code, with nothing chained on. agy matches the whole command line, so pipes, `||`, `&&` and other commands are still refused. Inside a git repo, gravity-assist also checks that these runs changed no files.

`code` runs use the same sandbox. For that run only, they may also run the project's own test and type-check binaries: `./node_modules/.bin/vitest`, `./node_modules/.bin/jest`, `./node_modules/.bin/tsc` and `pytest`, as single plain commands. Nothing that installs or downloads (`npm`, `npx`, `pip`, `go`) is on the list. Before this, one refused test command ended a `code` run with nothing edited. Any other command is still refused, and gravity-assist prints a note when that happens. Claude runs the full test suite afterwards either way. Every run also sets `AGY_CLI_DISABLE_AUTO_UPDATE=1` to keep agy from updating itself mid-task. agy 1.5.31 updated itself anyway on 2026-12-16, so if runs start behaving differently, check `agy --version` first.

### Exit codes

| Code | Meaning | What Claude should do |
|---|---|---|
| 0 | done | read the answer or review the changed files |
| 2 | quota or sign-in problem | fall back to a Claude subagent |
| 3 | refused (bad usage, `code` outside a git repo) | fix the call |
| 4 | timeout or other agy failure | read the log, retry once or fall back |
| 5 | a `search` or `review` run changed files in the repo | check `git status` and undo anything unexpected |

## Measure it

Every run adds a line to `logs/runs.jsonl` with the project, command, model, duration and outcome. The task text stays out of it. Claude rates each result after checking it:

```
gravity-assist rate 20261214-151034-13641 good "correct file, cited the line"
gravity-assist stats
```

`stats` prints one table per model and one per project, with run counts, typical and slowest times, outcomes and ratings.

## Things to know

Your code goes to Google. With telemetry on, Antigravity collects your interactions to improve Antigravity and its models. To check or turn it off, open `agy`, run `/config` and search for "Enable Telemetry". The setting is saved with your Google account. Google's docs don't say what happens to retention or human review once it's off, so keep client code and secrets out either way.

Delegated tasks take minutes, so run them in the background. When the quota runs out, exit code 2 tells Claude to fall back, and work carries on.

The model names are hard-coded. If Google renames them, edit the model lines near the top of `bin/gravity-assist`.

## Tests

`zsh tests/run-tests.zsh` runs 46 offline tests against a fake agy, so they don't need a Google account.

## Credits and license

[agy-staff](https://github.com/keli-wen/agy-staff) also uses agy as a worker for Claude Code, as a full plugin with five personas and two orchestration modes. Its benchmark is the one quoted above. gravity-assist is one shell script with logging and ratings.

Not affiliated with Google or Anthropic. Antigravity, Gemini and Claude are trademarks of their owners.

MIT license.
