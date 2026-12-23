#!/bin/sh
# Upload a built site to the R2 bucket behind pkg.cgull.org.
#
#   tools/upload.sh SITE
#
# Packages and content-addressed index files go first, with a long cache
# time; the files that point at them (InRelease, repomd.xml, meta.conf...)
# go last with a short one, so a client never sees an index naming
# something that isn't there yet. Nothing is deleted: older packages stay
# for clients holding an older index.
# Needs the aws CLI and R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY,
# R2_ENDPOINT and R2_BUCKET.
set -eu

site=$1
: "${R2_ACCESS_KEY_ID:?}" "${R2_SECRET_ACCESS_KEY:?}" "${R2_ENDPOINT:?}" "${R2_BUCKET:?}"
export AWS_ACCESS_KEY_ID=$R2_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY=$R2_SECRET_ACCESS_KEY
export AWS_DEFAULT_REGION=auto
# R2 doesn't take the checksums newer aws CLIs add by default
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

long='public, max-age=31536000, immutable'
short='public, max-age=300'
static='public, max-age=3600'

# put CACHE FILE...: upload each file under its path in SITE
put() {
  cache=$1; shift
  for f in "$@"; do
    case $f in
      *.deb) type=application/vnd.debian.binary-package ;;
      *.rpm) type=application/x-rpm ;;
      *.xml) type=application/xml ;;
      *.gz) type=application/gzip ;;
      *.xz) type=application/x-xz ;;
      *.asc | *.pub | *.sources | *.repo | *.conf | */InRelease | */Release | */Packages) type='text/plain; charset=utf-8' ;;
      *) type=application/octet-stream ;;
    esac
    aws s3 cp --only-show-errors --endpoint-url "$R2_ENDPOINT" \
      --cache-control "$cache" --content-type "$type" \
      "$f" "s3://$R2_BUCKET/$f"
    echo "  $f"
    n=$((n + 1))
  done
}

cd "$site"
n=0
list() { find * -type f \( "$@" \) | sort; }

echo "packages:"
# shellcheck disable=SC2046
put "$long" $(list \( -name '*.deb' -o -name '*.rpm' -o -path '*/All/*' \))
echo "content-addressed indexes:"
put "$long" $(list \( -path '*/by-hash/*' -o \( -path '*/repodata/*' ! -name 'repomd.xml*' \) \))
echo "indexes:"
put "$short" $(list \( -path 'deb/dists/*' ! -path '*/by-hash/*' ! -name InRelease ! -name Release ! -name Release.gpg \) -o \( -path 'freebsd/*:*' ! -path '*/All/*' ! -name meta.conf \))
echo "release files:"
put "$short" $(list \( -path 'deb/dists/*' \( -name Release -o -name Release.gpg -o -name InRelease \) \) -o -name 'repomd.xml*' -o -name meta.conf)
echo "keys and configuration:"
put "$static" $(list -path 'cgull.*' -o -path 'freebsd/cgull.*')

# everything went up
all=$(find * -type f | sort | wc -l)
[ "$all" -eq "$n" ] || { echo "uploaded $n of $all files" >&2; exit 1; }
