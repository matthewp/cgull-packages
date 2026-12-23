#!/bin/sh
# Build the FreeBSD pkg repositories from a directory of .pkg files. Runs
# on FreeBSD (it needs pkg) and curl.
#
#   tools/build-freebsd.sh PKGS SITE KEYFILE
#
# Writes SITE/freebsd/<ABI>/All/<name>-<version>.pkg for each package's
# ABI (FreeBSD:14:amd64, ...) and each ABI's signed catalogue (meta.conf,
# data.pkg, packagesite.pkg) made by `pkg repo` with the RSA key KEYFILE.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"
pkgs=$(cd "$1" && pwd)
site=$2
key=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")

mkdir -p "$site/freebsd"
cd "$site/freebsd"
rm -rf FreeBSD:*
for f in "$pkgs"/*.pkg; do
  [ -e "$f" ] || continue
  abi=$(pkg query -F "$f" %q)
  nv=$(pkg query -F "$f" %n-%v)
  case $abi in FreeBSD:[0-9]*:*) ;; *) echo "$f: unexpected ABI $abi" >&2; exit 1 ;; esac
  place "$f" "$abi/All/$nv.pkg"
done

for rel in FreeBSD:*/All/*.pkg; do
  [ -e "$rel" ] || continue
  case $(published "freebsd/$rel" "$rel") in
    differs) echo "freebsd/$rel is already published with other contents" >&2; exit 1 ;;
  esac
done

for d in FreeBSD:*; do
  [ -d "$d" ] || continue
  pkg repo "$d" "$key"
  ls -l "$d"
done
