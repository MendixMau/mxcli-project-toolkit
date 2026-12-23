# CAC-4 — Design Checkpoint

**Fires after:** Phase 6 Rearchitect sign-off (.mx-brd.json complete)
**Feeds into:** `design-artifacts.md` (design system + wireframes)
**Template:** See `checkpoint-template.md` for format rules.

---

## What to Surface

Pull from `.mx-brd.json` and source KB screens:
- Screens/pages in scope
- Key user flows (group screens by journey: auth, main feature, settings, etc.)
- Source layout patterns (sidebar, top nav, card grid, list-detail, modal forms)
- Screens with no direct Atlas widget equivalent (flag)
- `process-map.md`, if drawn: walk questions by step; pass 2 at the Stage 3 gate

## What's Next

`design-artifacts.md` produces the design system decisions (Atlas layout, spacing tokens, component
naming) andted without design decisions produce
generic Atlas output needing rework.

---

## Brainstorm First (before any predefined question)

Users most want to *talk about* design direction, not pick from a list.
Open with a divergent conversation: show references (the source app's look, the client's brand,
2–3 mood directions described concretely or as quick HTML swatches — with no client brand,
take them from the ideation library when the user says yes to it, `design-artifacts.md` Step 0b
question D1) and discuss — what should this app *feel* like,
what carries over from the brand, what changes?
If the user says anything like "let's ideate on the design" at any point, this conversation IS
the response — do not generate the design system or launch agents until it converges and the
user says to proceed. Then run the predefined questions to record the direction.

## Predefined Questions

### Q1 — Atlas layout pattern

**When to ask:** Always.

**How to generate options:** Inspect source screens for navigation pattern:
- Left sidebar + content area → recommend Atlas_Default
- Top navigation bar → recommend Atlas_TopBar
- No persistent nav (auth-only app, wizard-style) → recommend Atlas_Blank or Atlas_Default
- Tabs + content → recommend Atlas_TopBar

> "The source uses [detected pattern]. Which Atlas base layout should we target?"
> - A) Atlas_Default (persistent left sidebar + content area) *(recommended — closest to source)*
> - B) Atlas_TopBar (horizontal navigation)
> - C) Atlas_Blank (no chrome — build from scratch)
> - D) I'll describe a custom layout

**Record as:** `PROJECT.md` → `## Decisions` → `Atlas layout:`

### Q1b — Who lands where

**When to ask:** Always, with Q1. Layout is not navigation.

> "Who lands where, and how does each role find its work?" Propose a home and an inbox per role
> from `design/interaction-model.md` (`interaction-model.md`).

**Record as:** `PROJECT.md` → `## Decisions` → `Role homes:`

**At the Stage 3 ✋ gate, once screens are drawn:** ask the user to pick home-screen layout A or B per role that has a `design/options/` file (`design-artifacts.md` Step 3 → "Home-screen options").

**Same gate:** ask for approval of the whole prototype, listing each `RUBRIC-FAIL` screen; record `Screens approved:` as in `conversion-runbook.md`, Stage 3 Gate.

---

### Q2 — Responsive / platform target

**When to ask:** Always.

**How to generate options:** Check if source was a mobile-first app (React Native, Ionic, PWA)
or desktop-first. Use that to set the recommended option.

> "What is the platform target for this Mendix build?"
> - A) Web only — desktop-first, no responsive requirement *(fastest for POC)*
> - B) Responsive web — works on desktop and tablet/mobile via Atlas responsive grid
> - C) Native mobile — Mendix Native profile (separate build pipeline)
> - D) Web + Native — both profiles, more complex

**Record as:** `PROJECT.md` → `## Decisions` → `Platform target:`

---

## Open Question

> "Do you have branding guidelines, a Figma file, or an existing design system?
>
> Drop a link, paste the key details (colors, fonts, logo), or describe the visual direction.
> If there is none, say so — the next question is where the look comes from."

This question is `user-only`: no default answer is offered in it. A "none" leads to
`design-artifacts.md` Step 0b question D1 (ideation-library directions vs Atlas defaults), a
`choice` with its own recommendation — Atlas defaults are one answer to D1, not the default
answer to this question.

**What to do with the answer:**

| Answer type | Action |
|---|---|
| Figma link | Add to `PROJECT.md` → `## Decisions` → `Design assets:`. Note which flows are designed vs wireframe-only. |
| Brand doc / PDF | Same as above. Extract: primary color, font family, logo usage rules. |
| Verbal description | Record key decisions (primary color, font, tone) in `design-artifacts.md` inputs. |
| "None" | Ask D1 (`design-artifacts.md` Step 0b). On "Atlas defaults": note it, no custom tokens, skip Atlas customization in the MDL layer. On "ideation library": fetch at the pinned commit, propose three directions, record the chosen one. |
| Existing Mendix design system | Identify the theme module. Use its layout + widget naming conventions throughout. |

---

## Decision Recording

```
PROJECT.md → ## Decisions:
  Atlas layout: [chosen layout]
  Role homes: [role → home page, inbox]
  Platform target: [web / responsive / native / both]
  Design assets: [Figma URL / brand doc link / 'none' / description]
  Design direction: [brand / Atlas defaults / <name> — ui-ux-pro-max @ <sha7> + source rows]
```
