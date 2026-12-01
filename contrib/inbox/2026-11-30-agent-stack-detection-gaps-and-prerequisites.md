# Agent-stack builds that `mx check` passes and mxbuild rejects (AE410), and the stack's missing prerequisites

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning + bug (detection gap)
**Field evidence:** one app, 2026-11-27 to 2026-11-30, Mendix 11.12.2 converted to 11.12.8, Agent Editor 2.6.0 / MCP Server 5.4.0 / AgentCommons 4.4.0 / ConversationalUI 7.4.0; `mx check` and mxbuild output quoted below.
**Proposed target:** `skills/learned-detection-gaps.md` (one register row); `skills/mendix-agents.md` → "Prerequisites" (:57-58) and the callout at :25-26; mxcli's bundled `mcp-server` skill (upstream, one qualifying sentence).

---

## What changes

1. **`learned-detection-gaps.md`: a row for the Agent Editor document check.** The register says
   `mx check` cannot see a Java compile. It does not say `mx check` also passes an Agent Editor
   rule that only full mxbuild enforces:

   ```diff
   +| A published MCP service whose authentication microflow returns a **specialization** of `System.User` (e.g. a `MendixSSOUser`-style subclass), Agent Editor 2.6.0 / MCP Server 5.4.0 | rungs 1–4 **as far as native `mx check`**: "The app contains: 0 errors" | full mxbuild: `AE410 Microflow <M>.<Flow> must return System.User.` | Declare `returns System.User` and still return the specialized object. On an agent-stack app, only a full mxbuild is evidence that it builds | Mendix 11.12.8 field run, 2026-11-30 |
   ```

2. **`mendix-agents.md` :25-26 is contradicted.** The callout says "mxbuild contains no
   agent-editor strings at all, so `mx check` and the build both stay green". On Agent Editor 2.6.0
   mxbuild does enforce at least AE410 (item 1). Narrow the sentence to what it was measured on
   (the free-form `Provider` value) and add that AE-coded errors exist from 2.6.0 and only full
   mxbuild reports them.

3. **`mendix-agents.md` :57-58: prerequisites seen on newer versions.** Today the section lists
   only Markdown viewer and Events, with no model-version or `Administration.Account` prerequisite.

   ```diff
   -- **Two widgets the pages need:** *Markdown viewer* and *Events* (both Mendix marketplace
   -  widgets). Without them the agent pages fail mxbuild with 22 × CE0462 (missing widget).
   -  Install them like any widget, then `mxcli fix widgets`.
   +- **Widgets the pages need:** *Markdown viewer* and *Events* (both Mendix marketplace
   +  widgets). Without them the agent pages fail mxbuild with 22 × CE0462 (missing widget).
   +  ConversationalUI 7.4.0 also needs *Tooltip*, *Range Slider* and *Slider*, which its package
   +  does not name (113 × CE0462). Read each `.mpk`'s `package.xml` before installing it.
   +  Install them like any widget, then `mxcli fix widgets`.
   +- **Package `model-version`.** `unzip -p <pkg>.mpk manifest.json` shows it. MCP Server 5.4.0
   +  and AgentEditorCommons 2.6.0 need Mendix ≥ 11.12.5 (the patch counts). An older app fails
   +  with `mx module-import failed: exit status 117 … created with a newer version of Mendix
   +  Studio Pro (11.12.5)`.
   +- **AgentCommons 4.4.0 reads `Administration.Account`** in `Account_GetCurrentUser` and
   +  `Agent_Create` (only `$Account/Name`). An app whose Administration module has no `Account`
   +  gets 3 × CE1613.
   ```

   How to clear the 3 × CE1613 without editing a Marketplace module in place is left open here:
   the field run changed the module, which conflicts with the usual "do not patch someone else's
   Marketplace module" rule. A maintainer decides what the skill recommends.

4. **mxcli `mcp-server` skill (upstream).** Qualify "it may return a specialization of
   System.User": that holds for the runtime setting, but Agent Editor's document check (AE410)
   requires the declared return type to be exactly `System.User`.

## Field evidence

App A, 2026-11-27/30, Mendix 11.12.2 converted to 11.12.8:

- `mx check`: "The app contains: 0 errors". `./bin/verify-model.sh` (mxbuild):
  `AE410 Microflow ModuleA.MCP_Authenticate must return System.User.` The flow declared a
  specialization of `System.User`. After `returns System.User`, mxbuild got past AE410 (and then
  failed on 342 javac errors from missing MCP SDK jars, an environment fault fixed separately).
- After ConversationalUI 7.4.0 (Marketplace 239450), Markdown viewer (230248) and Events (224259):
  113 × CE0462 for 'Tooltip', 'Range Slider' and 'Slider'. With Slider (48786), Range Slider
  (52704) and Tooltip 1.5.1 installed, the remaining 108 CE0462 cleared.
- `marketplace install --file` of MCP Server 5.4.0 on 11.12.2: exit 117, message as above. The
  manifests of all five agent-stack packages read `"model-version": "11.12.5"`.
- AgentCommons 4.4.0: 3 × CE1613
  `The selected entity 'Administration.Account' no longer exists`.

## The bad output it prevents

A commit that says "0 errors" from `mx check` on an app full mxbuild rejects. An agent-stack
install that the toolkit says is complete but that fails 113 widget checks. A plan built on
packages the app's Mendix version cannot import.
