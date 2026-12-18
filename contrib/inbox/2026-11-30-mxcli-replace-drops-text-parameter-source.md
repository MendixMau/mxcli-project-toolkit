# `alter page … replace` drops a text parameter's source variable (outer widget)

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug
**Field evidence:** one app, mxcli v0.32.0, 2026-11-18: after a `replace`, mxbuild CE1613 then CE1365 on a dynamic text whose parameter read an outer widget; `mxcli check` and `mxcli diff` passed; the exec.sh mxbuild delta gate caught it.
**Proposed target:** mxcli (a `bug-logs/pending-github-issues/` entry after a minimal repro), and `skills/learned-mdl-preflight.md` (a checklist row until fixed).

---

## Relation to BUG-114

`bug-logs/mxcli-bugs.md` BUG-114 (:4082) is `REPLACE` re-scoping an inherited `ContentParams`
reference to the page's outer data context; :4594 records it fixed in v0.22.0
(mendixlabs/mxcli#1076). This is a different variant, seen on v0.32.0: the parameter explicitly
names an **outer** widget, and the replace loses that source so it resolves against the
**inner** container. Cross-link both.

## What changes

1. **mxcli (defect).** When `replace <widget> with { … }` re-creates content that holds a dynamic
   text whose parameter reads an outer widget's object (`{2} = $dataGrid1.AttrX`), the new
   `Forms$ClientTemplateParameter.SourceVariable` (a `Forms$PageVariable` naming
   `Widget: dataGrid1`) is written as null. The attribute is then resolved against the innermost
   data container's entity. Expected: the source variable is kept as written.
2. **Toolkit, until fixed.** A row in the `learned-mdl-preflight.md` checklist:

   ```diff
   +| NN | `replace` (or re-create) content holding a dynamic text whose parameter reads an **outer** widget (`$someGrid.Attr`) | After the exec, `describe` the text and check its parameter still names the outer widget. If not, restore `SourceVariable` with a `bin/exec.sh --patch` that captures it before the MDL runs and writes it back afterwards. | Parameter re-resolved against the inner entity: mxbuild CE1613 ("attribute … no longer exists"), then CE1365 once the path is fixed. `mxcli check` and `mxcli diff` see neither. Different from BUG-114 (fixed v0.22). | page |
   ```

## Field evidence

App A, mxcli v0.32.0, 2026-11-18.
`alter page … { replace <widget> with { <link widget> … { template { <copied content> } } } }`. The
content was a repeat with a dynamic text using `ContentParams: ({2} = $dataGrid1.AttrX)`.
After the replace, mxbuild reported
`CE1613 The selected attribute 'ModuleA.EntityX.AttrX' no longer exists`. After only the path
was corrected, it reported `CE1365 … is not an attribute of entity 'ModuleA.EntityX'`. The
`exec.sh` mxbuild delta gate caught it; `mxcli check` and `mxcli diff` passed. A `--patch` that
captured and restored `SourceVariable` built clean.

Not yet reduced to a minimal repro on a probe project, and no later mxcli commit touching
`SourceVariable` was found (main, 2026-11-30). Do the repro before filing upstream.

## The bad output it prevents

A replaced link or container whose text shows the wrong object's attribute, or a build broken by
an error the agent then "fixes" by repointing the attribute path, which makes it worse.
