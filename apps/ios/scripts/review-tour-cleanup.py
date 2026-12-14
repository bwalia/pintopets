#!/usr/bin/env python3
"""Undo what one review-tour run wrote to a PintoPets server, pass or fail.

    review-tour-cleanup.py <run-start ISO-8601 UTC> [--dry-run]

Needs PP_OPSAPI_URL (default https://opsapi.workstation.co.uk),
PP_OPSAPI_NAMESPACE (default pintopets) and PP_OPSAPI_KEY: an opsk_ key for that
workspace with read/delete on the pintopets_* modules.

It only touches rows created since the run started, and only ones the tour makes:
  - discussions titled TOUR_TITLE (or what account deletion leaves of them),
    and the reports on them
  - the throwaway member who posted them (community profile, settings, replies,
    votes, blocks), when that account wasn't deleted by the tour itself
  - the demo account's blocks and its TOUR_WEIGHT_GRAMS weight entry
    (the demo account is the one that reported the tour's discussion)

The throwaway sign-in (OpsAPI identity) can't be closed with a workspace key; the
tour closes it itself in its last step, so a run that fails before then leaves it.
"""
import json
import os
import sys
import urllib.error
import urllib.request

TOUR_TITLE = "Best way to keep a puppy's teeth clean?"
TOUR_WEIGHT_GRAMS = 12400
# What deleting an account leaves of its discussions (apps/web/src/server/account/delete.ts).
DELETED_TITLE = "Deleted discussion"

BASE = os.environ.get("PP_OPSAPI_URL", "https://opsapi.workstation.co.uk").rstrip("/") + "/api/v2/pintopets"
NAMESPACE = os.environ.get("PP_OPSAPI_NAMESPACE", "pintopets")
KEY = os.environ.get("PP_OPSAPI_KEY", "")


def request(method, path):
    req = urllib.request.Request(BASE + path, method=method, headers={
        "Authorization": f"Bearer {KEY}",
        "X-Namespace-Slug": NAMESPACE,
        "Content-Type": "application/json",
    })
    try:
        with urllib.request.urlopen(req, timeout=20) as res:
            body = res.read()
            return json.loads(body) if body else {}
    except urllib.error.HTTPError as e:
        if method == "DELETE" and e.code == 404:
            return {}
        raise SystemExit(f"{method} {path}: HTTP {e.code} {e.read()[:300]!r}")


def list_all(resource):
    rows, page = [], 1
    while True:
        data = request("GET", f"/{resource}?page={page}&per_page=100").get("data", [])
        rows += data
        if len(data) < 100 or page >= 50:
            return rows
        page += 1


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    if not KEY:
        raise SystemExit("PP_OPSAPI_KEY isn't set")
    since = sys.argv[1].replace("T", " ").rstrip("Z")
    dry = "--dry-run" in sys.argv

    def new(r):  # created during this run (timestamps are UTC, "YYYY-MM-DD HH:MM:SS…")
        return str(r.get("created_at", "")) >= since

    # A run that reached its last step deleted the throwaway account, which turns its
    # discussion into a reply-less "Deleted discussion" with a random author.
    threads = [t for t in list_all("forum-threads") if new(t) and (
        t.get("title") == TOUR_TITLE
        or (t.get("title") == DELETED_TITLE and t.get("status") == "removed" and not t.get("reply_count")))]
    thread_ids = {t["uuid"] for t in threads}
    authors = {t["author_user_uuid"] for t in threads if t.get("title") == TOUR_TITLE}
    reports = [r for r in list_all("forum-reports") if r.get("target_uuid") in thread_ids or r.get("thread_uuid") in thread_ids]
    demo = {r["reporter_user_uuid"] for r in reports} - authors

    plan = [("forum-reports", r) for r in reports]
    plan += [("forum-threads", t) for t in threads]
    plan += [("forum-replies", r) for r in list_all("forum-replies") if new(r) and r.get("author_user_uuid") in authors]
    plan += [("forum-votes", v) for v in list_all("forum-votes") if new(v) and v.get("user_uuid") in authors]
    plan += [("forum-blocks", b) for b in list_all("forum-blocks")
             if new(b) and (b.get("blocker_user_uuid") in authors | demo or b.get("blocked_user_uuid") in authors)]
    plan += [("forum-members", m) for m in list_all("forum-members") if new(m) and m.get("user_uuid") in authors]
    plan += [("account-settings", s) for s in list_all("account-settings") if new(s) and s.get("user_uuid") in authors]
    plan += [("weights", w) for w in list_all("weights")
             if new(w) and w.get("created_by_user_uuid") in demo and w.get("weight_grams") == TOUR_WEIGHT_GRAMS]

    if not plan:
        print("    nothing to clean up")
    for resource, row in plan:
        print(f"    {'would delete' if dry else 'deleting'} {resource} {row['uuid']}")
        if not dry:
            request("DELETE", f"/{resource}/{row['uuid']}")


if __name__ == "__main__":
    main()
