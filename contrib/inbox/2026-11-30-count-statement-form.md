# Write `count $List`, not `count($List)`, in the REST skill's live examples

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (stale skill text)
**Field evidence:** one app, mxcli v0.33.1, 2026-11-23, in an `mdl 1;` test file: `count($List)` gave warning MDL-DEPR004, `count $List` was clean with `--deprecations=error`.
**Proposed target:** `skills/rest-integration-first-time-right.md` :141 and :248 (the two code blocks), :161-162 (the "Why each line is there" table).

---

## What changes

`skills/learned-rules-archive.md` (the retired v0.25 dialect gotcha) already names `count $L` as
the new spelling and `count($L)` as deprecated (`MDL-DEPR*`, "refused from `mdl 2`"). The live REST
skill still teaches the old form and calls it "the aggregate form", so an agent copying it gets a
deprecation warning, or a failed check with `--deprecations=error`.

```diff
-  $Count = count($Routes);
+  $Count = count $Routes;
```

(both code blocks, :141 and :248)

```diff
-| `$Count = count($Routes)` | bare `$x = count(...)` is the aggregate form; `length()` is for strings |
-| counters from `$Page` | `count($Routes)` only sees one page, never the true total |
+| `$Count = count $Routes` | the statement form of the list aggregate (`count(...)` is MDL-DEPR004 under `mdl 1;`, refused from `mdl 2`); `length()` is for strings |
+| counters from `$Page` | `count $Routes` only sees one page, never the true total |
```

Caveat to keep from the archive: mxcli v0.24 fails `check` on `count $L`; a team still on v0.24
keeps the old form.

## Field evidence

App A, mxcli v0.33.1, 2026-11-23, in an `mdl 1;` test file:

- `$N = count($List);` → `mxcli check` passes with warning MDL-DEPR004 (refused under `mdl 2`).
- `$N = count $List;` → clean with `--deprecations=error`.
- Command, both ways:
  `./mxcli check <setup>.mdl <file>.test.mdl --deprecations=error -p App.mpr`.

## The bad output it prevents

A script copied from the toolkit's REST example that fails a deprecations-as-errors check, or
breaks the day the team moves to `mdl 2`.
