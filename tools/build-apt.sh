#!/bin/sh
# Build the apt repository from a directory of .deb files.
#
#   tools/build-apt.sh DEBS SITE
#
# Writes SITE/deb: pool/main/<l>/<package>/<package>_<version>_<arch>.deb
# and dists/stable (Packages per architecture, by-hash copies, and a
# Release signed as InRelease and Release.gpg). Signs with the key
# SIGNING_KEY (a fingerprint) from gpg's keyring. Needs apt-utils and gpg.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"
debs=$(cd "$1" && pwd)
site=$2
: "${SIGNING_KEY:?set SIGNING_KEY to the signing key's fingerprint}"
: "${APT_ARCHES:=amd64 arm64}"

mkdir -p "$site/deb"
cd "$site/deb"
for f in "$debs"/*.deb; do
  [ -e "$f" ] || continue
  p=$(dpkg-deb -f "$f" Package) v=$(dpkg-deb -f "$f" Version) a=$(dpkg-deb -f "$f" Architecture)
  v=${v#*:}
  case $p in lib?*) l=$(printf %.4s "$p") ;; *) l=$(printf %.1s "$p") ;; esac
  rel=pool/main/$l/$p/${p}_${v}_$a.deb
  place "$f" "$rel"
done
if [ -d pool ]; then
  for rel in $(find pool -name '*.deb' | sort); do
    case $(published "deb/$rel" "$rel") in
      differs) echo "deb/$rel is already published with other contents" >&2; exit 1 ;;
    esac
  done
fi

# Each run indexes only what it downloaded (each project's current
# release); older .deb files stay in the bucket for clients that have an
# older index.
dist=dists/stable
rm -rf "$dist"
for arch in $APT_ARCHES; do
  d=$dist/main/binary-$arch
  mkdir -p "$d"
  if [ -d pool ]; then
    apt-ftparchive --arch "$arch" packages pool > "$d/Packages"
  else
    : > "$d/Packages"
  fi
  gzip -9nk "$d/Packages"
  xz -k "$d/Packages"
  printf 'Archive: stable\nOrigin: cgull\nLabel: cgull\nComponent: main\nArchitecture: %s\n' "$arch" > "$d/Release"
done

apt-ftparchive \
  -o APT::FTPArchive::DoByHash=true \
  -o APT::FTPArchive::Release::Origin=cgull \
  -o APT::FTPArchive::Release::Label=cgull \
  -o APT::FTPArchive::Release::Suite=stable \
  -o APT::FTPArchive::Release::Codename=stable \
  -o "APT::FTPArchive::Release::Architectures=$APT_ARCHES" \
  -o APT::FTPArchive::Release::Components=main \
  -o "APT::FTPArchive::Release::Description=cgull packages (https://pkg.cgull.org)" \
  release "$dist" > "$dist/.Release"
mv "$dist/.Release" "$dist/Release"
gpg --batch --yes --local-user "$SIGNING_KEY" --digest-algo SHA512 --clearsign -o "$dist/InRelease" "$dist/Release"
gpg --batch --yes --local-user "$SIGNING_KEY" --digest-algo SHA512 -abs -o "$dist/Release.gpg" "$dist/Release"
cat "$dist/Release"
