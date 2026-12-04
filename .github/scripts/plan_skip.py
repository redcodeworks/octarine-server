#!/usr/bin/env python3
"""Decide whether a SCHEDULED run may skip the image build, and print one line:
`skipped: ...` or `build: <reason>`.

The decision is a pure function of its environment (tests/test_plan_skip.py tries it):

  EVENT           github.event_name; anything but `schedule` always builds
  REF             github.ref; the skip only applies on refs/heads/main
  BASE_NOW        digest of the base image's manifest list now
  LATEST_BASE     the same digest recorded in the published `latest` (label
                  io.github.redcodeworks.octarine-server.base-index-digest)
  REVISION        the commit `latest` was built from (label org.opencontainers.image.revision)
  HEAD_SHA        the commit of this run (the tip of main)
  LATEST_CREATED  org.opencontainers.image.created of `latest` (ISO 8601)
  NOW_EPOCH       seconds since the epoch, default: now
  MAX_AGE_DAYS    `latest` older than this always rebuilds (default 7: package updates reach the
                  image through the base's own rebuilds, but a week is the longest we trust a copy)
  SIGNED          `true` when `latest` has a valid signature

Anything missing or unreadable means build (fail safe).
"""

import os
import sys
import time
from datetime import datetime

env = os.environ.get


def decide() -> str:
    """Return one line, `skipped: ...` or `build: <reason>`, from the environment."""
    # only the scheduled run on main may skip
    if env("EVENT") != "schedule":
        return f"build: not a scheduled run ({env('EVENT') or 'unset'})"
    if env("REF") != "refs/heads/main":
        return f"build: not main ({env('REF') or 'unset'})"
    base_now, latest_base = env("BASE_NOW", ""), env("LATEST_BASE", "")
    # without both digests nothing can be compared
    if not (base_now and latest_base):
        return f"build: base digest unknown (now '{base_now}', in latest '{latest_base}')"
    if base_now != latest_base:
        return "build: base image changed"
    # content that differs from the commit latest was built from needs a rebuild
    revision, head = env("REVISION", ""), env("HEAD_SHA", "")
    if not (revision and head) or revision != head:
        return "build: main differs from, or is unknown for, the commit latest was built from"
    created_text = env("LATEST_CREATED", "")
    if not created_text:
        return "build: age of latest unknown"
    # a date that cannot be read counts as unknown
    try:
        created = datetime.fromisoformat(created_text).timestamp()
    except ValueError:
        return f"build: cannot read created date '{created_text}'"
    now = int(env("NOW_EPOCH") or time.time())
    maximum = env("MAX_AGE_DAYS") or "7"
    if not maximum.isdigit():
        return "build: MAX_AGE_DAYS is not a number"
    # an image older than the limit is rebuilt even when nothing changed
    if not now - created < int(maximum) * 86400:
        return f"build: latest is {int(now - created) // 86400} days old (limit {maximum})"
    # an image that cannot be verified as signed is not kept
    if env("SIGNED") != "true":
        return "build: latest is not verified as signed"
    return "skipped: base, repository and age unchanged"


if __name__ == "__main__":
    print(decide())
