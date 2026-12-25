#!/usr/bin/env bash
# Render, inspect and update the managed core of a repository's init.sh. Offline; bash 3.2 or newer.
set -u -o pipefail

usage() {
  cat <<'TEXT'
Usage: harness-template.sh <command>

  profiles                 List the available profiles
  render <profile>         Print a complete init.sh to standard output
  status <init.sh>         Print current, outdated, modified, unmanaged or malformed
  update <init.sh>         Replace the managed core with this template's; the repository section is untouched
  verify-core              Maintainers: check that the template's recorded core hash is right
  stamp-core               Maintainers: record the core hash after editing core.sh

Exit codes: 0 success or current, 1 error or refused, 2 usage error,
status only: 10 outdated, 11 modified, 12 unmanaged, 13 malformed
TEXT
}

die() { printf 'harness-template: %s\n' "$1" >&2; exit "${2:-1}"; }

here="$(CDPATH='' cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
templates="$here/../templates/init"
core="$templates/core.sh"
tmp=""
trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

if command -v sha256sum >/dev/null 2>&1; then sha() { sha256sum | cut -c1-64; }
elif command -v shasum >/dev/null 2>&1; then sha() { shasum -a 256 | cut -c1-64; }
else die "sha256sum or shasum is required"; fi

# header <file>: print "<version> <hash>", or unmanaged or malformed (HS-TPL-2, HS-TPL-3).
header() {
  LC_ALL=C awk '
    /^[ \t]*# >>> firstsun-harness core/ { o++; ol = NR; if ($0 ~ /^# >>> firstsun-harness core [0-9]+\.[0-9]+\.[0-9]+ sha256:[0-9a-f]+ >>>$/) { v = $5; h = substr($6, 8) } }
    /^[ \t]*# <<< firstsun-harness core/ { c++; cl = NR; if ($0 != "# <<< firstsun-harness core <<<") bad = 1 }
    END { if (!o && !c) print "unmanaged"; else if (o != 1 || c != 1 || bad || cl < ol || length(h) != 64) print "malformed"; else print v, h }' "$1"
}
body_hash() {
  LC_ALL=C awk '/^# <<< firstsun-harness core/ { exit } on { print } /^# >>> firstsun-harness core/ { on = 1 }' "$1" | sha
}

# status_of <file>: set state, and version for a managed file.
status_of() {
  local head
  [ -f "$1" ] && [ -r "$1" ] || die "cannot read $1"
  head="$(header "$1")" || die "cannot read $1"
  version="${head%% *}"
  case "$head" in unmanaged | malformed) state="$head"; return ;; esac
  if [ "$(body_hash "$1")" != "${head#* }" ]; then state=modified
  elif [ "$version" != "$core_version" ]; then state=outdated
  elif [ "$head" != "$core_head" ]; then state=modified # same version, but not the published core
  else state=current; fi
}

newer() { # newer <a> <b>: version a is greater than b
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 > y[i] + 0); exit 1 }'
}

[ $# -gt 0 ] || { usage >&2; exit 2; }
command="$1"
shift
case "$command" in
  render | status | update) [ $# -eq 1 ] || die "$command takes exactly one argument" 2 ;;
  profiles | verify-core | stamp-core) [ $# -eq 0 ] || die "$command takes no argument" 2 ;;
  -h | --help) usage; exit 0 ;;
  *) die "unknown command '$command'; see --help" 2 ;;
esac

core_head="$(header "$core")" || die "cannot read $core"
core_version="${core_head%% *}"
case "$core_head" in unmanaged | malformed) die "the template core is $core_head" ;; esac
if [ "$command" = stamp-core ]; then
  { hash="$(body_hash "$core")" && tmp="$(mktemp "$core.XXXXXX")"; } || die "cannot stamp $core"
  { sed "1s/sha256:[0-9a-f]*/sha256:$hash/" "$core" >"$tmp" && cat "$tmp" >"$core"; } || die "cannot write $core"
  echo "stamped $core_version sha256:$hash"
  exit 0
fi
[ "$(body_hash "$core")" = "${core_head#* }" ] || die "the template core does not match its recorded hash; reinstall the skill"

case "$command" in
  profiles) for file in "$templates"/profiles/*.sh; do file="${file##*/}"; echo "${file%.sh}"; done ;;
  verify-core) echo "core $core_version is intact" ;;
  render)
    case "$1" in "" | *[!a-z-]*) die "invalid profile '$1'" 2 ;; esac
    [ -f "$templates/profiles/$1.sh" ] || die "unknown profile '$1'; run: harness-template.sh profiles" 2
    printf '#!/usr/bin/env bash\n# Prepares and verifies this repository; see ./init.sh --help.\n# shellcheck disable=SC2329 # the managed core calls the hooks\n\n'
    cat "$templates/profiles/$1.sh"
    echo
    cat "$core"
    ;;
  status)
    status_of "$1"
    case "$state" in
      current) echo "current $version"; exit 0 ;;
      outdated) echo "outdated $version (template $core_version)"; exit 10 ;;
      modified) echo "modified $version (the managed core was edited)"; exit 11 ;;
      unmanaged) echo "unmanaged (no managed core)"; exit 12 ;;
      malformed) echo "malformed (broken core markers)"; exit 13 ;;
    esac
    ;;
  update)
    status_of "$1"
    case "$state" in
      current) echo "already current $version"; exit 0 ;;
      outdated) ;;
      *) die "refusing to update: $1 is $state; see references/init-template.md" ;;
    esac
    [ ! -L "$1" ] || die "refusing to update: $1 is a symlink"
    if newer "$version" "$core_version"; then die "refusing to downgrade $version to $core_version; update the skill instead"; fi
    { tmp="$(mktemp "$1.XXXXXX")" && cp -p "$1" "$tmp"; } || die "cannot write next to $1"
    LC_ALL=C awk -v core="$core" '
      /^# >>> firstsun-harness core/ { while ((getline line <core) > 0) print line; skip = 1 }
      !skip { print }
      /^# <<< firstsun-harness core/ { skip = 0 }' "$1" >"$tmp" || die "cannot write $tmp"
    { [ "$(header "$tmp")" = "$core_head" ] && [ "$(body_hash "$tmp")" = "${core_head#* }" ] && bash -n "$tmp"; } ||
      die "the updated file is not valid; $1 is unchanged"
    mv -f "$tmp" "$1" || die "cannot replace $1"
    tmp=""
    echo "updated $version to $core_version"
    ;;
esac
