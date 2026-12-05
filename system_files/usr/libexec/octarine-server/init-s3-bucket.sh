#!/bin/sh
# Create the buckets of the lakehouse in SeaweedFS (the Iceberg warehouse and Trino's spill area). Idempotent.
# `weed shell` reads its commands from stdin and talks to the master and filer of the seaweedfs container on the lakehouse network.
set -eu

weed_shell() { echo "$1" | weed shell -master=seaweedfs:9333 -filer=seaweedfs:8888 2>/dev/null; }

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
