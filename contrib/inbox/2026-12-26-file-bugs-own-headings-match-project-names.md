# file-bugs.sh refuses every bug when a project name equals one of its own body headings ("Versions", "Expected", ...)

**From:** an AWS console Mendix app (Mendix 11.18.0, mxcli v0.39.0)
**Date:** 2026-12-26
**Kind:** bug (finding, reproduced; one proposal)
**Field evidence:** the dry run `bin/file-bugs.sh --project .` (toolkit e211fa70) refused a clean bug with
"WARNING: redaction left suspicious content (name survives)". The project has an entity attribute named `Versions`,
added a week earlier. From then on every bug from this project is refused, whatever its text. The probe below
reproduces it without a project.
**Proposed target:** `bin/lib/file-bugs.py`: `build()`, and `protect()` or the scan in `build()`.

---

## What happens (finding)

`build()` composes the body from text the script itself supplies plus the row's redacted fields:

```python
parts = ["### Steps to reproduce\n" + ..., "### Expected\n" + ..., "### Actual\n" + ...]
if b.get("workaround"): parts.append("### Workaround\n" + ...)
body = "**Versions:** " + versions_line(...) + "\n\n" + r.redact("\n\n".join(parts))
return title, body, r.scan(title + "\n" + body)
```

Two consequences when a project name (entity, attribute, module, page, microflow) equals one of those literal words:

1. **`**Versions:**` is never redacted but is scanned**, so `scan()` reports "name survives" and the bug is refused.
   Every bug is refused, not just the one that mentions the name. Nothing in the row can fix it: the word comes from
   the script.
2. **The section headings go through `redact()`**, so "### Expected" becomes "### Module1" (or similar) in the posted
   body, and "name survives" is reported again because the matcher still fires on the joined text.

The same applies to "Steps", "Actual" and "Workaround", and to any future heading. Common Mendix attribute names
collide easily: `Versions`, `Expected`, `Actual`, `Steps`.

## Probe (one minute, no project needed)

```python
import importlib.util, sys
spec = importlib.util.spec_from_file_location('fb', '<toolkit>/bin/lib/file-bugs.py')
fb = importlib.util.module_from_spec(spec); sys.argv = ['x']; spec.loader.exec_module(fb)
R = fb.Redactor('/path/to/any/project', ['Expected', 'Workaround', 'Versions'])
b = {'id': 'X', 'target': 'toolkit', 'title': 'plain title', 'repro': 'run a thing',
     'expected': 'it works', 'actual': 'it fails', 'workaround': 'none', 'versions': {'mxcli': 'v0.39.0'}}
title, body, problems = fb.build(R, b)
print(problems)   # ['name survives']
print(body)       # ### Module1 / ### Module3 where Expected / Workaround were
```

Output of the probe (toolkit e211fa70; the field run on a real project gave other placeholder numbers):

```
['name survives']
**Versions:** mxcli v0.39.0, toolkit 1a56c3a1

### Steps to reproduce
run a thing

### Module1
it works

### Actual
it fails

### Module3
none
```

## Proposal

Redact and scan only the user-supplied text; add the script's own scaffolding afterwards:

```python
fields = [("Steps to reproduce", b.get("repro")), ("Expected", b.get("expected")),
          ("Actual", b.get("actual"))] + ([("Workaround", b["workaround"])] if b.get("workaround") else [])
red = [(h, r.redact(text_of(v) or "-")) for h, v in fields]
title = re.sub(r"\s+", " ", r.redact(str(b.get("title", ""))))
vline = versions_line(...)
problems = r.scan(title + "\n" + vline + "\n" + "\n\n".join(t for _h, t in red))
body = "**Versions:** " + vline + "\n\n" + "\n\n".join("### %s\n%s" % (h, t) for h, t in red)
```

Only the literal `**Versions:**` prefix leaves the scan: the version keys come from the row and are only stripped to
`[A-Za-z0-9 _-]{16}`, never redacted, so `versions_line()`'s output stays in it. The log section is redacted and
scanned on its own already, and is still appended after the scan. A regression case: the probe above should give
`problems == []` and keep the four headings as written.

Workaround until then: build the body with `build()`, check by eye that only the headings tripped the scan, and file
with `gh issue create --body-file`. Or temporarily add the colliding word to the generic-name allowlist (not tried).
