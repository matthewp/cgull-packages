#!/bin/sh
# Build the dnf repositories from a directory of .rpm files.
#
#   tools/build-rpm.sh RPMS SITE
#
# Writes SITE/rpm/<arch>/Packages/<name>-<version>-<release>.<arch>.rpm
# (noarch packages go in every architecture) and SITE/rpm/<arch>/repodata
# with repomd.xml signed as repomd.xml.asc. Packages are signed with the
# key SIGNING_KEY (a fingerprint) the first time they're published; a
# package already at pkg.cgull.org is used as it is there. Meant for a
# Fedora container: needs rpm-sign, createrepo_c, gnupg2 and curl.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"
rpms=$(cd "$1" && pwd)
site=$2
: "${SIGNING_KEY:?set SIGNING_KEY to the signing key's fingerprint}"
: "${RPM_ARCHES:=x86_64 aarch64}"

# rpm checks signatures against its own keyring
tmpkey=$(mktemp)
gpg --batch --armor --export "$SIGNING_KEY" > "$tmpkey"
rpmkeys --import "$tmpkey"
rm -f "$tmpkey"

mkdir -p "$site/rpm"
cd "$site/rpm"
for arch in $RPM_ARCHES; do
  rm -rf "$arch/repodata"
  mkdir -p "$arch/Packages"
done

for f in "$rpms"/*.rpm; do
  [ -e "$f" ] || continue
  file=$(rpm -qp --nosignature --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}.rpm' "$f")
  a=$(rpm -qp --nosignature --qf '%{ARCH}' "$f")
  case $a in noarch) arches=$RPM_ARCHES ;; *) arches=$a ;; esac
  for arch in $arches; do
    case " $RPM_ARCHES " in *" $arch "*) ;; *) echo "skipping $file: no $arch repository" >&2; continue ;; esac
    rel=$arch/Packages/$file
    [ -e "$rel.unsigned" ] && { cmp -s "$f" "$rel.unsigned" || { echo "two different packages would be $rel" >&2; exit 1; }; continue; }
    cp "$f" "$rel.unsigned"
  done
done

# The signature makes each signing's bytes different, so a package is
# signed once: after that the published copy is the package.
digest() {
  d=$(rpm -qp --nosignature --qf '%{SHA256HEADER} %{PAYLOADSHA256}' "$1")
  case $d in *[!0-9a-f\ ]* | '' | ' ') echo "can't read the digests of $1: $d" >&2; return 1 ;; esac
  echo "$d"
}
for u in */Packages/*.rpm.unsigned; do
  [ -e "$u" ] || continue
  rel=${u%.unsigned}
  cp "$u" "$rel"
  case $(published "rpm/$rel" "$rel") in
    same) ;;   # can't happen for an unsigned copy, but harmless
    differs)
      pub=$(digest "$rel.published") orig=$(digest "$u")
      if [ "$pub" = "$orig" ]; then
        mv "$rel.published" "$rel"
        echo "$rel: already published"
      else
        echo "rpm/$rel is already published with other contents" >&2
        exit 1
      fi ;;
    new)
      rpmsign --define "_gpg_name $SIGNING_KEY" --addsign "$rel" >/dev/null
      echo "$rel: signed" ;;
  esac
  rpmkeys --checksig "$rel"
  rm -f "$u"
done

for arch in $RPM_ARCHES; do
  createrepo_c --quiet --general-compress-type=gz "$arch"
  gpg --batch --yes --local-user "$SIGNING_KEY" --digest-algo SHA512 --detach-sign --armor "$arch/repodata/repomd.xml"
done
find . -type f | sort
