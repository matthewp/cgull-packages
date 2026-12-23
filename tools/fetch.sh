#!/bin/sh
# Download the packages of each project's release.
#
#   tools/fetch.sh PROJECTS OUT
#
# For each file in PROJECTS (see projects/README.md), downloads the .deb,
# .rpm and .pkg assets of its release into OUT/deb, OUT/rpm and OUT/pkg,
# checking them against the release's SHA256SUMS when it has one. Writes
# OUT/sources, one line per project: name, repository and tag.
# Needs gh (GH_TOKEN) and jq.
set -eu

projects=$1 out=$2
mkdir -p "$out/deb" "$out/rpm" "$out/pkg"
: > "$out/sources"

field() { sed -n "s/^$1:[[:space:]]*//p" "$2" | head -n 1 | tr -d '[:space:]'; }

for f in "$projects"/*; do
  name=$(basename "$f")
  case $name in *.md | .*) continue ;; esac
  repo=$(field repo "$f")
  tag=$(field tag "$f")
  [ -n "$repo" ] || { echo "$f: no repo" >&2; exit 1; }
  if [ -z "$tag" ] || [ "$tag" = latest ]; then
    tag=$(gh release view -R "$repo" --json tagName -q .tagName)
  fi
  echo "== $name: $repo $tag"

  dl=$(mktemp -d)
  gh release view "$tag" -R "$repo" --json assets -q '.assets[].name' > "$dl/.assets"
  set --
  while read -r a; do
    case $a in *.deb | *.rpm | *.pkg | SHA256SUMS) set -- "$@" -p "$a" ;; esac
  done < "$dl/.assets"
  if [ $# -eq 0 ]; then
    echo "$repo $tag has no packages" >&2
    rm -rf "$dl"
    continue
  fi
  gh release download "$tag" -R "$repo" -D "$dl" "$@"

  if [ -f "$dl/SHA256SUMS" ]; then
    for p in "$dl"/*.deb "$dl"/*.rpm "$dl"/*.pkg; do
      [ -e "$p" ] || continue
      grep -q "[[:space:]]\*\{0,1\}$(basename "$p")\$" "$dl/SHA256SUMS" ||
        { echo "$(basename "$p") isn't in SHA256SUMS" >&2; exit 1; }
    done
    (cd "$dl" && sha256sum --quiet -c --ignore-missing SHA256SUMS)
  fi

  # Releases may carry the same package under two names (a versioned one
  # and a stable latest/download one): the build scripts name each by its
  # own metadata and drop the duplicates.
  for kind in deb rpm pkg; do
    for p in "$dl"/*."$kind"; do
      [ -e "$p" ] || continue
      cp "$p" "$out/$kind/$name--$(basename "$p")"
    done
  done
  echo "$name $repo $tag" >> "$out/sources"
  rm -rf "$dl"
done

ls -l "$out"/deb "$out"/rpm "$out"/pkg
