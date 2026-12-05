#!/bin/sh
# Create the buckets of the lakehouse in SeaweedFS (the Iceberg warehouse and Trino's spill area). Idempotent.
# `weed shell` reads its commands from stdin and talks to the master and filer in SEAWEEDFS_MASTER and SEAWEEDFS_FILER (set by the unit).
set -eu

# SeaweedFS may still be starting: wait up to three minutes for the master.
tries=0
until echo 'cluster.check' | weed shell -master="${SEAWEEDFS_MASTER}" -filer="${SEAWEEDFS_FILER}" >/dev/null 2>&1; do
	tries=$((tries + 1))
	[ "$tries" -le 60 ] || {
		echo "SeaweedFS master at ${SEAWEEDFS_MASTER} does not answer" >&2
		exit 1
	}
	sleep 3
done

weed_shell() { echo "$1" | weed shell -master="${SEAWEEDFS_MASTER:?}" -filer="${SEAWEEDFS_FILER:?}" 2>/dev/null; }

for bucket in warehouse exchange; do
	if weed_shell "s3.bucket.list" | grep -qE "^>?[[:space:]]*${bucket}([[:space:]]|\$)"; then
		echo "bucket $bucket: exists"
	else
		weed_shell "s3.bucket.create -name $bucket" >/dev/null
		weed_shell "s3.bucket.list" | grep -qE "^>?[[:space:]]*${bucket}([[:space:]]|\$)" || {
			echo "bucket $bucket: creation could not be verified" >&2
			exit 1
		}
		echo "bucket $bucket: created"
	fi
done
