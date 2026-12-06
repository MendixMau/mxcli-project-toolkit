# `mxcli marketplace update` refuses every module that ships jars without `--force`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (mxcli) — retest on v0.34.0+ before filing
**Field evidence:** one app, 2026-11-02, mxcli v0.29.0 linux-arm64, Mendix 11.15.0: `marketplace diff` on CommunityCommons 11.3.0 → 11.5.1 reported no local modifications but 6 JAR_DEPENDENCY elements `unknown`, and `marketplace update` refused on them.
**Proposed target:** mxcli `marketplace diff` / `marketplace update` (JAR_DEPENDENCY handling), as a new `bug-logs/pending-github-issues/` entry. Related to, but not covered by, U49 in `bug-logs/pending-github-issues/2026-10-12-mxcli-0.26-round-trip-report.md` (which is about JavaScript actions).

---

## Already fixed — not proposed

The same field run also hit `open package target.mpk: no such file or directory` on a module with
bundled files, leaving the project mid-update. That was fixed in mxcli v0.31.0 (57568d817,
mendixlabs/mxcli#1732: correct package path and a pre-flight before the drop). What is left is
below.

## What changes

JAR_DEPENDENCY elements are reported `unknown` by `marketplace diff` because mxcli cannot
DESCRIBE that type (`describe_auto_test.go` in mxcli still lists it as not auto-describable), so
`update` refuses without `--force` on every module that ships jars, even with no local edits.
Expected: compare them (name + version) or exclude them from the "local modifications" check.

## Field evidence

App A, 2026-11-02, mxcli v0.29.0 linux-arm64, Mendix 11.15.0, CommunityCommons
(content 170) 11.3.0 → 11.5.1:

- `mxcli marketplace diff 170 --to 11.5.1`: no local modifications, 7 elements touched, none
  modified; 6 JAR_DEPENDENCY elements (guava, owasp-java-html-sanitizer, commons-io,
  commons-lang3, commons-text, pdfbox) `unknown`.
- `mxcli marketplace update 170 --to 11.5.1` → refused on the 6 unknown elements.

**To retest:** v0.29.0 is old; rerun both commands on mxcli v0.34.0+ before filing.

## The bad output it prevents

`--force` becoming the habit for every jar-shipping module, which also silences real local
modifications.
