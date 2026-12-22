# CSS mechanics — the keyboard-only focus ring, and Atlas carriers a plain rule loses to

**Applies to:** any mxcli project styling pages on Atlas.
**Purpose:** two narrow mechanics moved verbatim from `learned-css-that-never-applied.md` (2026-12-22, baseline
trim #879): the script and CSS that show a `:focus-visible` ring only after keyboard use, and the table of Atlas
carriers that outrank a plain descendant rule. The rules and the completion line stay in that file.

**When to read it:** you are writing a `:focus-visible` / outline style, or a rule for an Atlas list view,
page-body button or timeline that does not apply.

---

## The opposite case: a focus ring that paints on every page landing

Added 2026-10-12 from a 20-task UX-fix run over three apps. **On page load Mendix focuses the
first navigation item from script, and Chrome counts that as `:focus-visible`.** So a plain
`:focus-visible { outline: … }` ring, added for accessibility, paints on every landing. A mouse
user sees one tab ringed as if selected. Every journey stayed green: each clicked the page body
first, and the count looked at `inset` box-shadows, not outlines.

The fix: draw the ring only after the user has used the keyboard. A small script loaded from
`theme/web/index.html` (or wherever the theme loads its own scripts):

```js
// set html.kbd-nav on the first Tab/arrow key; clear it on any pointer press
(function () {
  var KEYS = { Tab: 1, ArrowUp: 1, ArrowDown: 1, ArrowLeft: 1, ArrowRight: 1 };
  var el = document.documentElement;
  document.addEventListener('keydown', function (e) { if (KEYS[e.key]) el.classList.add('kbd-nav'); }, true);
  document.addEventListener('pointerdown', function () { el.classList.remove('kbd-nav'); }, true);
})();
```

```css
:focus-visible { outline: none; }
html.kbd-nav :focus-visible { outline: 2px solid var(--focus-ring); outline-offset: 2px; }
```

**Check every focus style twice, in this order, and before any click:** sign in with the mouse
and read the computed `outline-style` of the focused element (expect `none`), then press Tab once
and read it again (expect your ring). A check that clicks first has already cleared the state it
is supposed to see, and a check that counts box-shadows cannot see an outline. Completion line:
"N of N roles: no ring on landing, ring after Tab".

## Atlas carriers that beat a plain descendant rule

Lab observations; confirm with a computed-style read on your Atlas version.

| You write | What happens | Write it as |
|---|---|---|
| `.my-cards li` for a list view with `Class` `my-cards` | `Class` lands on the root `div.mx-listview`; Atlas's `.mx-listview > ul > li` outranks you | `.mx-listview.my-cards > ul > li` |
| `.my-content { display: flex }` in the page body; a top-level button | Body is a flex column (`mx-placeholder`); the button stretches full width | `.region-content .mx-placeholder > .btn { align-self: flex-start; }`; region classes cannot be set by `alter layout`, so put padding on `.<shell> .region-content` |
| `.my-timeline { display: flex }` | Items sit in a child `ul`: strip renders vertical | `.my-timeline > ul { display: flex; }` |
| `.my-step:first-child` | Every step is its own `li`'s first child | `.my-timeline > ul > li:first-child .my-step` |

Fix these in the shared stylesheet. A theme-only change needs an app restart.
