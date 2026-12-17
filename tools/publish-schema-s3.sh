#!/usr/bin/env bash
# Publish a built platform FileDescriptorSet to S3, as the object runtime
# services load the schema from.
#
# Usage: publish-schema-s3.sh <commit> <descriptor-set-file> <key> <region:bucket,...>
#
# Writes <descriptor-set-file> to <key> in each bucket, with the BSR commit it
# was built from in the bsr-commit user metadata. A bucket whose object already
# has that bsr-commit is skipped, so running this again is a no-op and a later
# run repairs a bucket an earlier run missed. A failure on one bucket doesn't
# stop the rest; the script exits non-zero if any bucket failed.
#
# Bucket names are kept out of the output: buckets are reported by position
# and region, and AWS error messages have the bucket name removed. In GitHub
# Actions, each bucket name is also registered as a mask.
#
# Uses the AWS credentials in the environment.
set -euo pipefail

if [ "$#" -ne 4 ]; then
  echo "usage: $0 <commit> <descriptor-set-file> <key> <region:bucket,...>" >&2
  exit 2
fi
commit=$1
file=$2
key=$3
buckets=$4

[[ "$commit" =~ ^[0-9a-f]{32}$ ]] || { echo "commit '$commit' is not a 32-hex BSR commit ID" >&2; exit 2; }
[ -s "$file" ] || { echo "descriptor set '$file' is missing or empty" >&2; exit 2; }
[ -n "$key" ] || { echo "key is empty" >&2; exit 2; }

IFS=',' read -ra pairs <<< "$buckets"

# Mask every bucket name before anything is printed.
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  for pair in "${pairs[@]}"; do
    pair="${pair//[[:space:]]/}"
    bucket=${pair#*:}
    if [ -n "$bucket" ]; then
      echo "::add-mask::$bucket"
    fi
  done
fi

failed=0
n=0
for pair in "${pairs[@]}"; do
  n=$((n + 1))
  pair="${pair//[[:space:]]/}"
  region=${pair%%:*}
  bucket=${pair#*:}
  if [ -z "$pair" ] || [ "$region" = "$pair" ] || [ -z "$region" ] || [ -z "$bucket" ]; then
    echo "bucket $n is invalid: expected region:bucket" >&2
    failed=1
    continue
  fi
  location="bucket $n ($region)"

  # A missing object, or one without bsr-commit metadata, is stale. Any other
  # read failure also falls through to the upload, which reports it.
  current=$(aws s3api head-object --region "$region" --bucket "$bucket" --key "$key" \
    --query 'Metadata."bsr-commit"' --output text 2>/dev/null) || current=""
  if [ "$current" = "$commit" ]; then
    echo "$location is up to date at $commit"
    continue
  fi

  # A single-part upload, so the object's ETag is the MD5 of the bytes.
  if error=$(aws s3api put-object --region "$region" --bucket "$bucket" --key "$key" \
    --body "$file" --content-type application/octet-stream \
    --metadata "bsr-commit=$commit" 2>&1 >/dev/null); then
    echo "published $commit to $location (was ${current:-absent})"
  else
    echo "failed to publish $commit to $location: ${error//"$bucket"/<bucket>}" >&2
    failed=1
  fi
done
exit "$failed"
