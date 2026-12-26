#!/usr/bin/env bash
# Render, inspect and update the managed core of a repository's init.sh. Offline; bash 3.2 or newer.
set -u -o pipefail

usage() {
  cat <<'TEXT'
Usage: harness-template.sh <command>

  profiles                 List the available profiles
  render <profile>         Print a complete init.sh to standard output
  status <init.sh>         Print the status and template identity, <id>@<version>, of the managed core
  update <init.sh>         Replace the managed core with this template's; the repository section is untouched
  verify-core              Maintainers: check that every recorded core hash is right
  stamp-core               Maintainers: record the core hash after editing core.sh

Exit codes: 0 success or current, 1 error or refused, 2 usage error,
status only: 10 outdated, 11 modified, 12 unmanaged, 13 malformed, 14 unknown template ID
TEXT
}

die() { printf 'harness-template: %s\n' "$1" >&2; exit "${2:-1}"; }

here="$(CDPATH='' cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
templates="$here/../templates/init"
# core_for <id>: the core body of a template. All share core.sh unless cores/<id>.sh exists (HS-TPL-1).
core_for() { if [ -f "$templates/cores/$1.sh" ]; then echo "$templates/cores/$1.sh"; else echo "$templates/core.sh"; fi; }
tmp=""
trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

if command -v sha256sum >/dev/null 2>&1; then sha() { sha256sum | cut -c1-64; }
elif command -v shasum >/dev/null 2>&1; then sha() { shasum -a 256 | cut -c1-64; }
else die "sha256sum or shasum is required"; fi

# header <file>: print "<id>@<version> <hash>", or unmanaged or malformed (HS-TPL-2, HS-TPL-3).
header() {
  LC_ALL=C awk '
    /^[ \t]*# >>> firstsun-harness core/ { o++; ol = NR; if ($0 ~ /^# >>> firstsun-harness core [a-z0-9]+(-[a-z0-9]+)*@[0-9]+\.[0-9]+\.[0-9]+ sha256:[0-9a-f]+ >>>$/) { v = $5; h = substr($6, 8) } }
    /^[ \t]*# <<< firstsun-harness core/ { c++; cl = NR; if ($0 != "# <<< firstsun-harness core <<<") bad = 1 }
    END { if (!o && !c) print "unmanaged"; else if (o != 1 || c != 1 || bad || cl < ol || length(h) != 64) print "malformed"; else print v, h }' "$1"
}
body_hash() {
  LC_ALL=C awk '/^# <<< firstsun-harness core/ { exit } on { print } /^# >>> firstsun-harness core/ { on = 1 }' "$1" | sha
}

load_core() { # load_core <file>: set core, core_version, core_hash
  local head
  core="$1"
  head="$(header "$core")" || die "cannot read $core"
  case "$head" in unmanaged | malformed) die "the template core $core is $head" ;; esac
  core_version="${head%% *}" core_hash="${head#* }"
  core_version="${core_version#*@}"
}
intact() { [ "$(body_hash "$core")" = "$core_hash" ] || die "$core does not match its recorded hash; reinstall the skill"; }

# status_of <file>: set state, and id, version and the matching core for a managed file (HS-TPL-5).
status_of() {
  local head
  [ -f "$1" ] && [ -r "$1" ] || die "cannot read $1"
  head="$(header "$1")" || die "cannot read $1"
  case "$head" in unmanaged | malformed) state="$head"; return ;; esac
  id="${head%%@*}" version="${head%% *}"
  version="${version#*@}"
  if [ "$(body_hash "$1")" != "${head#* }" ]; then state=modified; return; fi
  if [ ! -f "$templates/profiles/$id.sh" ]; then state=unknown; return; fi
  load_core "$(core_for "$id")"
  intact
  if [ "$version" != "$core_version" ]; then state=outdated
  elif [ "${head#* }" != "$core_hash" ]; then state=modified # same identity, but not the released core
  else state=current; fi
}

# with_id <id>: the loaded core, with the template ID in its opening line.
with_id() { LC_ALL=C awk -v id="$1" -v version="$core_version" -v hash="$core_hash" '
  NR == 1 { print "# >>> firstsun-harness core " id "@" version " sha256:" hash " >>>"; next } { print }' "$core"; }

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

if [ "$command" = stamp-core ]; then
  for file in "$templates/core.sh" "$templates"/cores/*.sh; do
    [ -f "$file" ] || continue
    load_core "$file"
    { hash="$(body_hash "$core")" && tmp="$(mktemp "$core.XXXXXX")"; } || die "cannot stamp $core"
    { sed "1s/sha256:[0-9a-f]*/sha256:$hash/" "$core" >"$tmp" && cat "$tmp" >"$core"; } || die "cannot write $core"
    rm -f "$tmp"
    echo "stamped $core_version sha256:$hash"
  done
  exit 0
fi

case "$command" in
  profiles) for file in "$templates"/profiles/*.sh; do file="${file##*/}"; echo "${file%.sh}"; done ;;
  verify-core)
    for file in "$templates/core.sh" "$templates"/cores/*.sh; do
      [ -f "$file" ] || continue
      load_core "$file"
      intact
      echo "${file##*/} $core_version is intact"
    done
    ;;
  render)
    case "$1" in "" | *[!a-z0-9-]*) die "invalid profile '$1'" 2 ;; esac
    [ -f "$templates/profiles/$1.sh" ] || die "unknown profile '$1'; run: harness-template.sh profiles" 2
    load_core "$(core_for "$1")"
    intact
    printf '#!/usr/bin/env bash\n# Prepares and verifies this repository; see ./init.sh --help.\n# shellcheck disable=SC2329 # the managed core calls the hooks\n\n'
    cat "$templates/profiles/$1.sh"
    echo
    with_id "$1"
    ;;
  status)
    status_of "$1"
    case "$state" in
      current) echo "current $id@$version"; exit 0 ;;
      outdated) echo "outdated $id@$version (template $core_version)"; exit 10 ;;
      modified) echo "modified $id@$version (the managed core was edited)"; exit 11 ;;
      unmanaged) echo "unmanaged (no managed core)"; exit 12 ;;
      malformed) echo "malformed (broken core markers)"; exit 13 ;;
      unknown) echo "unknown $id@$version (this skill has no such template)"; exit 14 ;;
    esac
    ;;
  update)
    status_of "$1"
    case "$state" in
      current) echo "already current $id@$version"; exit 0 ;;
      outdated) ;;
      *) die "refusing to update: $1 is $state; see references/init-template.md" ;;
    esac
    [ ! -L "$1" ] || die "refusing to update: $1 is a symlink"
    if newer "$version" "$core_version"; then die "refusing to downgrade $version to $core_version; update the skill instead"; fi
    { tmp="$(mktemp "$1.XXXXXX")" && cp -p "$1" "$tmp"; } || die "cannot write next to $1"
    with_id "$id" | LC_ALL=C awk '
      /^# >>> firstsun-harness core/ { while ((getline line <"-") > 0) print line; skip = 1 }
      !skip { print }
      /^# <<< firstsun-harness core/ { skip = 0 }' "$1" >"$tmp" || die "cannot write $tmp"
    { [ "$(header "$tmp")" = "$id@$core_version $core_hash" ] && [ "$(body_hash "$tmp")" = "$core_hash" ] && bash -n "$tmp"; } ||
      die "the updated file is not valid; $1 is unchanged"
    mv -f "$tmp" "$1" || die "cannot replace $1"
    tmp=""
    echo "updated $id@$version to $core_version"
    ;;
esac
