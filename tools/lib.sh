# Shared by the build scripts. Source it.

: "${PKG_URL:=https://pkg.cgull.org}"

# published REL FILE: what's already at $PKG_URL/REL. Prints "new" if
# nothing, "same" if it's FILE byte for byte, and otherwise leaves the
# published copy in FILE.published and prints "differs". Packages are
# never replaced once published: clients and caches keep them by name.
published() {
  rm -f "$2.published"
  code=$(curl -sS --retry 3 -o "$2.published" -w '%{http_code}' "$PKG_URL/$1") || code=000
  case $code in
    200) if cmp -s "$2" "$2.published"; then rm -f "$2.published"; echo same; else echo differs; fi ;;
    404) rm -f "$2.published"; echo new ;;
    *) rm -f "$2.published"; echo "fetching $PKG_URL/$1: HTTP $code" >&2; return 1 ;;
  esac
}

# place FILE DST: copy FILE to DST, which may already hold the same file
# (a release can list one package under two names), but not another.
place() {
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ]; then
    cmp -s "$1" "$2" || { echo "two different packages would be $2" >&2; return 1; }
    return 0
  fi
  cp "$1" "$2"
}
