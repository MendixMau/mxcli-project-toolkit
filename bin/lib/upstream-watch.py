#!/usr/bin/env python3
"""upstream-watch.py — engine of bin/upstream-watch.sh (read that header; no CLI of its own beyond
what the wrapper passes). Python 3 stdlib only. Never talks to the network: the wrapper fetches
and hands files in, so every decision here is replayable from captured JSON.

  numbers --watch F                     print each distinct upstream number in the watch list
  tracker --issues F --title T --out-body F
                                        print "<number> <state>" of the tracking issue, its body
                                        to --out-body, or "none"
  decide  --releases F --watch F --issues-dir D --prev-body F|- --out-body F --upstream R
                                        print CHANGED or UNCHANGED, the body to --out-body
"""
import argparse
import json
import os
import re
import sys
import urllib.parse

MARKER = re.compile(r"<!--\s*mxcli-upstream-watch:\s*release=(\S*)\s+actionable=(\S*)\s*-->")


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def read_watch(path):
    """Rows: dict(upstream, probe, waiting, unlocks). '#' comment and blank lines skipped; a
    row with neither an upstream number nor a probe is ignored (nothing to check)."""
    rows = []
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\r\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        c = line.split("\t")
        c += [""] * (4 - len(c))
        up, probe, waiting, unlocks = (x.strip() for x in c[:4])
        up = "" if up == "-" else up
        probe = "" if probe == "-" else probe
        if not up and not probe:
            continue
        rows.append({"upstream": up, "probe": probe, "waiting": waiting, "unlocks": unlocks})
    return rows


def row_id(r):
    return r["upstream"] if r["upstream"] else "probe:" + r["probe"]


def semver_key(r):
    """Descending semver; a tag that is not vX.Y.Z sorts after those, in listed order (sort is stable)."""
    m = re.match(r"v?(\d+)\.(\d+)\.(\d+)", r.get("tag_name") or "")
    return (0, -int(m.group(1)), -int(m.group(2)), -int(m.group(3))) if m else (1, 0, 0, 0)


def cmd_numbers(a):
    seen = []
    for r in read_watch(a.watch):
        if r["upstream"] and r["upstream"] not in seen:
            seen.append(r["upstream"])
    print("\n".join(seen))


def cmd_tracker(a):
    for i in load(a.issues):
        if "pull_request" in i:
            continue
        if i.get("title") == a.title:
            with open(a.out_body, "w", encoding="utf-8") as f:
                f.write(i.get("body") or "")
            print("%s %s" % (i["number"], i.get("state", "open")))
            return
    print("none")


def issue_evidence(d):
    """None while open; else a short description of how it closed."""
    if d.get("state") != "closed":
        return None
    pr = d.get("pull_request") or {}
    when = (d.get("closed_at") or "")[:10]
    if pr.get("merged_at"):
        return "merged %s" % pr["merged_at"][:10]
    if pr:
        return "PR closed %s (this endpoint does not say merged or not; check the PR)" % when
    if d.get("state_reason") == "not_planned":
        return "closed as not planned %s (check: may be declined, not shipped)" % when
    return "closed %s" % when


def cmd_decide(a):
    raw = load(a.releases)
    if not raw:
        print("ERROR: no releases in %s" % a.releases, file=sys.stderr)
        sys.exit(2)
    # Upstream publishes daily `nightly*` prereleases that swamp the list; only stable releases
    # count for the "new release" signal and for probe search.
    rel = [r for r in raw if not r.get("draft") and not r.get("prerelease")
           and not (r.get("tag_name") or "").startswith("nightly")]
    rel.sort(key=semver_key)  # newest first by semver; the API lists by creation time
    latest = rel[0].get("tag_name", "") if rel else "none"
    tags = [r.get("tag_name", "") for r in rel]
    prev_rel, prev_act = None, set()
    if a.prev_body != "-" and os.path.exists(a.prev_body):
        m = MARKER.search(open(a.prev_body, encoding="utf-8").read())
        if m:
            prev_rel = m.group(1)
            prev_act = set(urllib.parse.unquote(x) for x in m.group(2).split(",") if x and x != "none")
    # new releases: everything listed before the previously seen tag (newest first). First run,
    # or a previous tag older than the page we fetched: the latest one only / the whole page.
    if prev_rel is None:
        new_rel = rel[:1]
    elif prev_rel in tags:
        new_rel = rel[: tags.index(prev_rel)]
    else:
        new_rel = rel

    actionable = []  # (id, row, evidence)
    unverified = []
    carried = []
    for r in read_watch(a.watch):
        ev = None
        if r["upstream"]:
            p = os.path.join(a.issues_dir, r["upstream"] + ".json")
            if os.path.exists(p):
                ev = issue_evidence(load(p))
            else:
                unverified.append(r)
                # a failed read keeps the row's previous state: never a change by itself
                if row_id(r) in prev_act and not r["probe"]:
                    carried.append(r)
                    actionable.append((row_id(r), r, "state carried from the previous run (this week's read of it failed)"))
                    continue
        if ev is None and r["probe"]:
            # oldest listed release that mentions it = the one that shipped it
            for x in reversed(rel):
                if r["probe"] in (x.get("body") or "") or r["probe"] in (x.get("name") or ""):
                    ev = "release %s notes mention `%s`" % (x.get("tag_name"), r["probe"])
                    break
        if ev is not None:
            actionable.append((row_id(r), r, ev))

    cur_act = set(i for i, _, _ in actionable)
    changed = (prev_rel != latest) or (cur_act != prev_act)
    new_act = cur_act - prev_act
    # a tracking issue a maintainer closed stays closed unless something NEW became actionable
    reopen = a.tracker_state == "closed" and changed and bool(new_act)
    if a.tracker_state == "closed" and not reopen:
        changed = False

    out = []
    out.append("Weekly check of upstream `%s`. This issue is edited in place by `.github/workflows/mxcli-upstream-watch.yml`; never open a second one." % a.upstream)
    out.append("")
    if reopen:
        out.append("**Reopened by the weekly check: newly actionable: %s.** (This issue had been closed; it reopens only for a newly actionable item, never for a release alone.)" % ", ".join(sorted(new_act)))
        out.append("")
    out.append("Latest stable release: **%s** (nightly and other prereleases are ignored; %d of the last %d fetched are stable)" % (latest, len(rel), len(raw)))
    out.append("")
    out.append("## New releases since the last run")
    if prev_rel == latest or not rel:
        out.append("- none")
    else:
        for x in new_rel:
            out.append("- [%s](%s) (%s)" % (x.get("tag_name"), x.get("html_url", ""), (x.get("published_at") or "")[:10]))
        if prev_rel is None:
            out.append("- (first run: baseline set at this release)")
    out.append("")
    out.append("## Awaited items now actionable")
    if not actionable:
        out.append("- none")
    for rid, r, ev in actionable:
        flag = "NEW " if rid not in prev_act else ""
        ours = r["waiting"] if r["waiting"] not in ("", "-") else "(no toolkit issue recorded)"
        up = ("upstream #%s: " % r["upstream"]) if r["upstream"] else ""
        out.append("- %s**%s**%s: %s. Pick up: %s. Unlocks: %s" % (flag, rid, "", up + ev, ours, r["unlocks"] or "-"))
    if unverified:
        out.append("")
        out.append("## Could not read upstream state this run")
        for r in unverified:
            out.append("- upstream #%s (toolkit: %s)" % (r["upstream"], r["waiting"] or "-"))
    out.append("")
    out.append("Watch list: `docs/upstream-watch.tsv`. Once an item is picked up, delete its row there.")
    out.append("")
    out.append("<!-- mxcli-upstream-watch: release=%s actionable=%s -->" % (latest, ",".join(urllib.parse.quote(x, safe=":") for x in sorted(cur_act)) or "none"))
    with open(a.out_body, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    print("CHANGED" if changed else "UNCHANGED")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("numbers"); p.add_argument("--watch", required=True); p.set_defaults(f=cmd_numbers)
    p = sub.add_parser("tracker")
    p.add_argument("--issues", required=True); p.add_argument("--title", required=True)
    p.add_argument("--out-body", required=True); p.set_defaults(f=cmd_tracker)
    p = sub.add_parser("decide")
    for k in ("releases", "watch", "issues-dir", "prev-body", "out-body", "upstream"):
        p.add_argument("--" + k, required=True)
    p.add_argument("--tracker-state", default="none")
    p.set_defaults(f=cmd_decide)
    a = ap.parse_args()
    a.f(a)


if __name__ == "__main__":
    main()
