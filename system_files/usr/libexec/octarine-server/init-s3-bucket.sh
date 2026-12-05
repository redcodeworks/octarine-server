#!/bin/sh
# Create the buckets of the lakehouse in SeaweedFS (the Iceberg warehouse and Trino's spill area). Idempotent.
# `weed shell` reads one command from stdin per invocation (not a terminal) and talks to the master and filer in SEAWEEDFS_MASTER and
# SEAWEEDFS_FILER (set by the unit). Only the LAST command of an invocation decides its exit status, so there is exactly one command per call.
# `s3.bucket.create` is not idempotent (it fails when the bucket exists), hence list first, then create. Buckets are created without
# `-owner`, which makes them admin-only: the S3 identity in seaweedfs-s3-config has the Admin action (see `ujust secrets`), and it is the
# one every service uses. The format of the list output is not a stable interface, so the check is a loose word match.
set -eu

: "${SEAWEEDFS_MASTER:?}" "${SEAWEEDFS_FILER:?}"
weed_shell() { echo "$1" | weed shell -master="${SEAWEEDFS_MASTER}" -filer="${SEAWEEDFS_FILER}" 2>&1; }
exists() { weed_shell "s3.bucket.list" | grep -qw -- "$1"; }

# SeaweedFS may still be starting, or on another host: wait up to three minutes until the shell can list buckets.
tries=0
until weed_shell "s3.bucket.list" >/dev/null; do
	tries=$((tries + 1))
	[ "$tries" -le 60 ] || {
		echo "SeaweedFS at ${SEAWEEDFS_MASTER} does not answer" >&2
		exit 1
	}
	sleep 3
done

for bucket in warehouse exchange; do
	if exists "$bucket"; then
		echo "bucket $bucket: exists"
		continue
	fi
	weed_shell "s3.bucket.create -name $bucket" >/dev/null || true
	exists "$bucket" || {
		echo "bucket $bucket: creation could not be verified" >&2
		exit 1
	}
	echo "bucket $bucket: created"
done
