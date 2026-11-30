# `pgrep -f` / `pkill -f` in an agent's shell call matches and kills that shell

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, two agent runs on 2026-11-23, in the agent's Bash tool: both pattern kills ended the call with exit 144 and no output.
**Proposed target:** `skills/agent-permission-friction.md` (a new section; today it covers only permission rules and the classifier).

---

## What changes

A third way a command "fails" that is neither a permission rule nor a classifier. Proposed section:

```diff
+## Not refused at all: the command killed its own shell
+
+An agent's shell tool runs your command line inside a shell whose own command line contains
+it. `pgrep -f <word>` / `pkill -f <word>` match that shell too, so the call ends with a signal
+exit (seen: 144) and no output. It looks like a block; it is not. Match with a bracket so the
+pattern does not match itself — `pgrep -f "[G]radleDaemon"` — or kill by recorded PID.
```

## Field evidence

App A, 2026-11-23, both runs, in the agent's Bash tool:
`for p in $(pgrep -f GradleDaemon); do kill $p; done` and `pkill -f helper.py` (script name genericised) both ended the
call with exit 144. `pgrep -f "[G]radleDaemon"` was the working form.

This is shell behaviour (any `-f` match against a command line that contains the pattern), not
Mendix or mxcli. The toolkit's own scripts already avoid `pgrep -f`
(`tests/wave2/test-app-restart.sh` guards for it); what is missing is the rule for commands an
agent types.

## The bad output it prevents

A session that reads exit 144 as a blocked command and spends turns on permission rules, or
leaves the process it meant to stop running.
