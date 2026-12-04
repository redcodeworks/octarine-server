#!/usr/bin/env bash
# Print the version stamped on every image build, testing or main: <YYYYMMDD>-<7 character sha>, for example 20261204-b8a6aba.
# It names no channel on purpose: an image keeps its version when it moves from testing to latest.
# Overrides for tests: VERSION_DATE, VERSION_SHA.
set -euo pipefail

date=${VERSION_DATE:-$(date -u +%Y%m%d)}
sha=${VERSION_SHA:-$(git rev-parse --short=7 HEAD)}
echo "${date}-${sha}"
