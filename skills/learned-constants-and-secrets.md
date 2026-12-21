# Constants and secrets — decide the channel before you write the value

**Applies to:** any mxcli project
**Purpose:** for any value that differs between environments — an encryption key, an API base
URL, an integration username and password, a batch size, a feature toggle — decide **which
channel supplies it** before it is written anywhere, and make a value that is missing in a
deployed environment fail loudly instead of surfacing as a bug in an unrelated subsystem.

Companion instrument: `project-bin/constants-audit.sh` (installed as `bin/constants-audit.sh`).
It fetches the facts; this file is the judgement.

---

## The failure this exists to prevent

A Mendix build project on a free-node sandbox, 2026-09-16. The coaching agent on the deployed sandbox sat loading forever. The model
looked right, the three Mendix Cloud GenAI keys were valid, the app started clean. Pasting a
key by hand into the connector's own **Import key** dialog was refused with:

> For the key import to work, the Encryption module must be configured correctly. Contact your
> system administrator to make sure the Encryption key constant is set and has the right number
> of characters (32).

The cause was one constant: `Encryption.EncryptionKey`, shipped by its marketplace module as
`default ''`. MxGenAIConnector encrypts a key's access token while storing it, so the empty
constant blocked **every** route at once — Import key, Create key, and the startup microflow
that registers the keys. The error names *Encryption*; the symptom is in *GenAI*; half a day
went into "the Cloud GenAI resource pack must be missing".

Locally it had always worked, because the value came from `app/.mxcli/constants.json` —
gitignored, machine-local, invisible to a deployed environment and to every other clone.

**The whole defect is one sentence: nobody decided where that value comes from in a deployed
environment, so the answer was "nowhere", and the app said so in the wrong language.**

---

## Step 1 — The rule

> **No value that varies by environment is ever a literal in a microflow, a page, a Java action
> or a theme file. It is a constant, and the constant's channel is decided at the same moment
> the constant is created.**

What varies by environment, in practice (this is the list to sweep for, not a taxonomy):

| Kind | Examples | Almost always |
|---|---|---|
| Crypto material | `Encryption.EncryptionKey`, signing keys | **secret**, 32 chars exactly for Encryption |
| Integration credentials | API username, password, bearer token, client secret, API key | **secret** |
| Endpoints | REST base URL, OData service root, SMTP host, database of record | not secret, but always differs |
| Identity | mail-from address, environment name shown in the header, support URL | not secret |
| Behaviour | batch size, page size, timeouts, retry counts, feature toggles | not secret |

**From Studio Pro 11.18 (beta): the Authentication document.** It defines once how the app
authenticates to an external service (Basic or OAuth 2.0); microflows use it through the Get
Authentication Data activity, and Java actions and connectors can use it too. On 11.18+, prefer
it to credentials assembled in each integration, and keep its secret values in the channels below,
never in a committed file (#893, #904). Sources: [release notes](https://docs.mendix.com/releasenotes/studio-pro/11.18/),
[Get Authentication Data](https://docs.mendix.com/refguide/get-authentication-data/).

---

## Step 2 — The five channels, and which one wins

| # | Channel | Where it lives | Reaches a deployed cloud environment? |
|---|---|---|---|
| 1 | **Model default** | the constant itself, in the `.mpr`, in git and Team Server | **yes — and it is the only channel a free node has** |
| 2 | Per-configuration override | the `.mpr`'s configurations (`ALTER SETTINGS CONSTANT … IN CONFIGURATION …`) | no — Studio Pro / local runs only |
| 3 | Local constant store | `app/.mxcli/constants.json`, gitignored | no — the machine it is on, only |
| 4 | Runtime environment variable | `CONSTANTS_<MODULE>_<NAME>` | yes, wherever you control the container |
| 5 | Developer Portal constant | Environments → *env* → Constants | yes — **licensed nodes only** |

Later numbers win at runtime where they exist. Read that table as a hierarchy of *reach*, not
of preference: 1 reaches everywhere and is the least private; 5 is the most private and reaches
the fewest environments you will actually be standing in.

### The free-node rule — measured, not assumed

A Mendix **free / sandbox** environment has **no Constants tab at all**, and the Deploy API
does not offer a way in either: with a Personal Access Token, v4 returns **404** for both
`/api/v4/apps/{app}/environments/{env}/settings/constants` and `…/constants`, and v1 rejects a
PAT outright (`INVALID_CREDENTIALS`, HTTP 400). Verified 2026-09-16 against a live free node.

> **On a free node, channel 1 is the only channel. A constant with no model default is empty
> there, permanently, and no browser session, API call or agent can change that.**

So a demo or sandbox that must simply work is a deliberate decision to put working values in
the model — and to treat them as burned. Say so on the constant and in the register; do not
discover it later.

**Ask the platform which tier it is, at architecture time.** One `GET /apps/{id}` on the Deploy
API returns `licenseType` and `planName`; `free` means channel 1 only, so decide the defaults then,
not at the first deploy (2026-09-16: the answer had been in hand for days). Hiding a credential is
entity access, not a constant property: Mendix has **no** "mark as password" setting on a constant.

---

## The Mendix PAT — resolve it before you report it missing

The Personal Access Token is the one secret the *agent* needs rather than the app: marketplace
installs (`mxcli auth login`), the Deploy API, and Team Server push all take it. It is not a
constant and it has no channel table — it has a resolution ladder, and the ladder starts one rung
lower than most sessions start it.

> **Rung 0 — look in the environment:
> `env | grep -iE '^(MX_PAT|PAT|MENDIX_PAT)='`. Never tell the user a token is unavailable
> without having run that.**

`MX_PAT` is first because it is the name this toolkit's own convention stores the token under —
`platform-link.md` §"Create the token" says to keep it in `~/Mendix/.env` as `MX_PAT=…`. A ladder
that only knew `PAT`/`MENDIX_PAT` would miss a token stored exactly the way the toolkit told the
user to store it, and then report it missing — which is the failure this whole rung exists to
prevent, one level up.

Only if rung 0 comes back empty, ask — one batch, per `interview-protocol.md`, then stop:

| Rung | Ask the user to | Then |
|---|---|---|
| 1 | export it into the session environment (`MX_PAT=…`, the name `platform-link.md` prescribes) | nothing further — scripts that read `$MX_PAT` now work |
| 2 | configure it in Studio Pro / `mxcli auth login --token <PAT>` | it lands in `~/.mxcli/auth.json` (mode 0600); marketplace commands find it, platform scripts still need rung 1 or 3 |
| 3 | point at the file that already holds it | **wire it in** — see below |

**Rung 3 is only half done when they point.** A path named in chat is gone by the next session, so
the pointing is followed immediately by wiring: record the path in the project's gitignored env
file (`~/Mendix/.env` as `MX_PAT=`, or `.ts-sync.env` / `.docker/.env` — whatever that project
already sources), have the project's
platform wrapper source it, and say in the constants register which file holds it — the *path*,
never the value. A session that has to ask again has not finished this step.

**The failure this rung 0 exists to prevent (same project, 2026-09-17).** Mid-task, a session needed to
push a fix to Team Server, grepped `.docker/.env`, `.docker/.env.example` and `stack.env`, found
nothing, and told the user the token was gone and would have to be re-provided. It never ran
`env`, and it never tried `MX_PAT`. The token was in
the session environment the whole time; one `env | grep` would have returned it. The user's
correction was four words long. **Absence from the files you happened to grep is not absence.**

### Creating a PAT for Marketplace installs

Asked at kickoff (intake Q14) so that a confirmed Stage 3 "Buy" is not blocked at build time;
`gate-check.sh <p> build-ready` and `exec.sh` (before a domain-model script) refuse on a
confirmed Buy missing from the model.

1. **Create it** at `https://user-settings.mendix.com` → Developer Settings → Personal Access
   Tokens. The host is the one `platform-link.md` uses; the menu path is the text mxcli's own
   `auth login` prompt prints — UNVERIFIED against the portal itself.
2. **Scope:** the Marketplace one — scope name UNVERIFIED (no capture in this repo). mxcli checks
   a token against the Marketplace content API (`marketplace-api.mendix.com`) before storing it
   and refuses one that is rejected there (mxcli source, not a captured run — UNVERIFIED).
3. **Give it to mxcli:** run `mxcli auth login` in your own terminal and paste the token at its
   prompt (no echo) → `~/.mxcli/auth.json` (rung 2 above). Prefer this to
   `mxcli auth login --token ...`: a token on the command line lands in shell history and the
   process list. mxcli also reads a `MENDIX_PAT` environment variable directly (mxcli source —
   UNVERIFIED by a run); note the name differs from this toolkit's `MX_PAT`.
   `mxcli auth status --offline` should show the stored credential without a network call —
   UNVERIFIED, which is why `bin/doctor.sh` reports "Marketplace login: not checked" instead of
   reading it.
4. **Cannot create one** (policy, no Developer Settings): ask your Mendix admin to enable
   Developer Settings for you, or to run the install themselves; record who in `PROJECT.md`, and
   never paste a token into chat.

### Feeding it to git — `pat` is the username, the token is the password

Team Server (`https://git.api.mendix.com/<appId>.git`) authenticates with the **literal string
`pat` as the username** and the token as the password. An askpass helper that echoes `$PAT` for
every prompt sends the token as the *username* and fails with `Invalid username or password` —
which reads exactly like an expired token, and sends the next hour into re-issuing a perfectly
good one. The working helper answers the two prompts differently:

```bash
#!/usr/bin/env bash
case "$1" in
  *[Uu]sername*) echo "pat" ;;
  *[Pp]assword*) echo "$PAT" ;;
esac
```

Three rules hold wherever the token is used, and they are why a project keeps **one** wrapper
script (that project's `bin/platform/mx-platform.sh`) rather than an ad-hoc helper per session:

1. **Never in argv** — `ps` shows it to every process on the machine.
2. **Never in the remote URL** — git writes that verbatim into `.git/config` and every reflog entry.
3. **Never in a credential helper or any committed file** — that is the token on disk, permanently.

Do not print, echo or truncate the token to "check it" either: a permission classifier will refuse
it, and it should. Verify by *using* it; debug by reading the wrapper.

---

## Step 3 — Give every constant a default that tells the truth

Three defaults, three meanings. Pick on purpose:

| Default | Means | Use when |
|---|---|---|
| a real working value | "this is the value everywhere unless overridden" | non-secret config; **and** secrets on a demo whose only channel is the model (say it is burned) |
| `__SET_ME__` (or any obviously-wrong sentinel) | "every environment must override this" | a secret that must never ship — the app fails fast, naming *your* constant |
| `''` empty | "empty is a valid value here" | genuinely optional values, and nothing else |

**Never leave a required secret at `''`.** That is precisely how the free-node incident read as a
GenAI problem: an empty string is a legal value that downstream code accepts and then fails on,
several layers away, in someone else's error message. A sentinel fails at the first use, with
your constant's name in the message.

**A sentinel needs a guard wherever code acts on it** — e.g. create the API account at startup
only when the password constant is not `__SET_ME__`. **One integration secret, two stores:** an
app-to-app service password lives in both apps' machine-local stores; rotate both together.
**API account passwords must satisfy the Mendix password policy** — a policy failure inside the
after-startup account create aborts the boot (`M2EE: Starting Mendix Runtime failed.`;
`mendix-service-seam.md` P11).

For `Encryption.EncryptionKey` specifically: **exactly 32 characters**. 31 or 33 fails at
runtime inside the same misleading error family.

**Validate a secret's shape at ingest, never by whether a tool accepted it.** Node's base64 decoder
ignores a stray trailing `=` that Mendix's strict decoder rejects with a "copy the correct key from
the Portal" message (a 1345-character key, `1345 % 4 == 1`). Check length, `length % 4`, a strict
round trip, and stray whitespace or newline, and print the length and a verdict, never the value.

---

## Secret-bearing files and commands — never print them, never stage them

Six leak events in one five-app lab run (mxcli v0.26.0, Mendix 11.15) reached agent transcripts, and a
rendered login page with the demo password reached git. Every one started with a reasonable
request: "check how the app was started", "see the constant", "list the run state". A transcript is
a place a secret cannot be taken back from, so the rule is about what an agent **prints**, not what
it stores.

| Never print or paste | Why it holds a secret | Read this instead |
|---|---|---|
| `.mxcli/run-local.json` | `bootConfig` holds the database password and every constant passed at start, in clear. A key filter that looks at top-level keys still prints them | One named field (`app port`, `admin port`, `pid`), or print only a length or an equality result |
| The `mxcli run --local` command line: `ps -o args=`, `start.cmd`, a start script | `--db-password` and `--constant Module.Name=<value>` carry the values | `./bin/app-restart.sh --dry-run` (masks flag values; a `--constant` value is a separate fix, see the toolkit issue list) |
| `.mxcli/run-state.json` and other run records | Same bootConfig copy | Fields by name |
| `describe constant`, `show constants` on a secret constant | They print the default value, which is the secret on a demo | `bin/constants-audit.sh` (verdicts, not values) |
| `.env`, `.env.*` | The values themselves | `grep -c KEY .env`, or test presence with `[ -n "$VAR" ]` |
| Rendered files that interpolate a secret (a login page with the demo password filled in) | Tracked by accident, it puts the value in HEAD | Track only the `*.template.*` file; git-ignore the rendered one |

Three habits that make it hold:

1. **Read a secret by testing it, not showing it.** `[ "${#VAR}" -ge 12 ]`, `[ "$A" = "$B" ] && echo same`, an HTTP status from `curl -u "$USER:$PASS"` with output discarded. Never `echo`, never `set -x`.
2. **Put the ban in the lane rules** of any multi-agent build: one line naming these files. An agent that was not told will `cat` them to be helpful.
3. **Scan what git will store.** `bin/check-staged-secrets.sh` (staged blobs) and `--tree` (everything tracked at HEAD) compare your real `.env`, `.docker/.env` and `bootConfig` values against the blobs and print only the file and the key name. It skips values under 8 characters, well-known defaults such as `mendix`, a value equal to the same key in `.env.example`, and a `bootConfig.MicroflowConstants` value that is already in the committed model (`run --local` writes every constant's model default there; a credential in a model default is `bin/constants-audit.sh`'s job), so a weak demo password like `mendix` is NOT protected by it (the default sits in thousands of tracked files, and a check that fails every commit gets turned off). It is not wired into the generated pre-commit hook; add it yourself. `git commit -- <path>` re-adds an ignored tracked file at commit time, so a `.gitignore` entry is not a guard.

A value that reached a transcript or a remote is spent: **rotate it.** Deleting the commit or the
transcript does not un-leak it. The demo password on a free-node sandbox is the lowest stakes; a
shared database or API credential is not.

---

**`describe constant` and `show constants` print the stored default verbatim (mxcli v0.26.0 and v0.27.0, no masking).** Never run them on a project whose constants may hold a credential: the value lands in the transcript. Keep secret constants empty in the model and pass them with `--constant Module.Name=value`.

## Step 4 — Write the decision down where the next session will read it

One file per project: `docs/constants-register.md`. It carries two things.

1. **A channel table** — which of the five channels this project actually uses, for what, with
   the local paths and env var names spelled out. Write what this project does; do not copy
   another project's table, which goes stale the day it scaffolds differently.
2. **One waiver line per accepted finding**, in exactly this form, anywhere in the file:

   ```
   Waived constant <Module.Name>: <reason>
   ```

   The audit reads those lines and reports `WAIVED` with the reason attached. A waiver is a
   decision on the record, not a mute button — if you cannot write the reason, you have not
   made the decision.

Record it on the constant too: `mxcli` keeps a constant's documentation, and that is the copy a
developer sees in Studio Pro without leaving the model.

---

## Step 5 — Run the audit, and read all five verdicts

```bash
bin/constants-audit.sh            # table + summary
bin/constants-audit.sh --json     # same data, machine-readable
```

It never prints a value — only `EMPTY` vs `SET`, the type, and the flags.

| Verdict | What it means | What to do |
|---|---|---|
| `CLIENT-SECRET` | a secret-named constant marked *exposed to client* — the value is served to every browser session | **fix; never waive.** No environment setting can hide it |
| `EMPTY` | no model default | fine on a licensed node whose Portal sets it; on a free node, in a Docker run, or in a fresh clone it is blank at runtime. Give it a value or a sentinel |
| `MODEL-SECRET` | a secret-named constant that does carry a model default | deliberate on a demo (the value is in git, Team Server and every clone — say "burned"); never right for anything holding real data |
| `WAIVED` | a finding with a register line | nothing — but re-read the reason at each stage gate |
| `SENTINEL` | the default is a `__NAME__` placeholder (`__SET_ME__`, Step 3) — not a finding, and no value of that shape is a secret | make sure every environment you run in overrides it; the app fails fast where one does not |

**Completion criterion, with the denominator:** the run states the total (`N constants`) and
ends at **0 unwaived findings**. `WAIVED` is legal; silence is not — an audit nobody ran is not
a clean audit, and `EMPTY` is never green-by-absence.

**The secret test is a name heuristic, and it is a floor.** It matches `…Key`, `Secret`,
`Password`, `Pwd`, `Token`, `Credential`, `ApiKey`, `Passphrase`, `PrivateKey`. It therefore
over-reports (that project's `FeedbackModule.LocalStorageKey` is a browser bucket name, waived with
that reason) and it will miss a secret named `Foo`. The register, not the regex, is what makes
a classification real.

---

## When to run it

| Moment | Why |
|---|---|
| When adding any constant | the channel decision belongs at creation time, not at deploy time |
| After installing or updating any marketplace module | modules ship their own constants, usually as `default ''` — that is where the free-node defect came from |
| **Before any first deploy to a new environment**, and always before a free-node deploy | the one moment the free-node rule bites |
| At the build gate / module review | cheap, mechanical, and the register line is the artifact |

## Editing a marketplace module's constant

Setting a default on a constant owned by a marketplace module (as that project did to
`Encryption.EncryptionKey`, content 1011) is a **local modification**. `mxcli marketplace
update <id>` will report it and discard it. That is the desired behaviour, not a problem: it is
the prompt to re-decide the trade rather than carry it forward silently. Run `mxcli marketplace
diff <id> -p <app>.mpr` before any such update, and note the modification in the register.
