#!/bin/sh
# One-shot, read-only preflight for the git-commit skill.
# Prints everything needed to choose mode, changes, scope and language in a
# single call: in-progress operations, status, diffstats, recent subjects,
# scope candidates, commitlint presence and commit-guidance excerpts.
# Never touches the index, worktree or any Git state.
set -eu

usage() {
  cat <<'USAGE'
usage: preflight.sh

Run from anywhere inside the target repository. Read-only. Sections print in
a fixed order; "(none)" marks an empty section. Diffstats and guidance
excerpts are capped — read the source file when an excerpt is not enough.
USAGE
}

case "${1-}" in
  -h | --help)
    usage
    exit 0
    ;;
  "") ;;
  *)
    echo "unknown argument: $1" >&2
    usage >&2
    exit 2
    ;;
esac

root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "not a git repository" >&2
  exit 2
}
cd "$root"

echo "repo: $root"
echo "branch: $(git symbolic-ref --short -q HEAD || echo '(detached)')"

echo "== special heads =="
found=0
for h in MERGE_HEAD REBASE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
  p=$(git rev-parse --git-path "$h")
  if [ -e "$p" ]; then
    echo "$h"
    found=1
  fi
done
[ "$found" -eq 0 ] && echo "(none)"

echo "== status (porcelain v1) =="
st=$(git status --porcelain=v1)
if [ -n "$st" ]; then printf '%s\n' "$st"; else echo "(clean)"; fi

have_head=1
git rev-parse --verify -q HEAD >/dev/null || have_head=0
empty_tree=$(git hash-object -t tree /dev/null)

# Cap a section at 50 lines and mark truncation explicitly.
cap() {
  awk 'NR<=50{print} NR==51{print "(truncated at 50 lines)"; exit}'
}

print_or_none() {
  if [ -n "$1" ]; then printf '%s\n' "$1"; else echo "(none)"; fi
}

echo "== staged diffstat =="
if [ "$have_head" -eq 1 ]; then
  out=$(git diff --cached --stat | cap)
else
  out=$(git diff --cached --stat "$empty_tree" | cap)
fi
print_or_none "$out"

echo "== unstaged diffstat =="
out=$(git diff --stat | cap)
print_or_none "$out"

echo "== recent subjects =="
if [ "$have_head" -eq 1 ]; then
  git log -5 --format=%s
else
  echo "(no commits)"
fi

echo "== scope candidates =="
candidates=""
if [ "$have_head" -eq 1 ]; then
  dirs=$(git ls-tree -d --name-only HEAD | sed 's/$/\//')
  [ -n "$dirs" ] && candidates="$dirs"
fi
pkg_name() {
  sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1" | head -1
}
if [ -f package.json ]; then
  name=$(pkg_name package.json)
  [ -n "$name" ] && candidates="$candidates
package.json: $name"
fi
for pj in packages/*/package.json apps/*/package.json; do
  [ -f "$pj" ] || continue
  name=$(pkg_name "$pj")
  [ -n "$name" ] && candidates="$candidates
$pj: $name"
done
if [ -f go.mod ]; then
  mod=$(sed -n 's/^module[[:space:]][[:space:]]*//p' go.mod | head -1)
  [ -n "$mod" ] && candidates="$candidates
go.mod module: $mod"
fi
if [ -f Cargo.toml ]; then
  name=$(sed -n '/^\[package\]/,/^\[/{s/^name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p;}' Cargo.toml | head -1)
  [ -n "$name" ] && candidates="$candidates
Cargo.toml: $name"
fi
print_or_none "$candidates"

echo "== commitlint =="
cfg=""
for f in commitlint.config.* .commitlintrc*; do
  [ -e "$f" ] && cfg="$cfg $f"
done
if [ -f package.json ] && grep -q '"commitlint"' package.json; then
  cfg="$cfg package.json#commitlint"
fi
if [ -n "$cfg" ]; then echo "config:$cfg"; else echo "config: (none)"; fi
if [ -x node_modules/.bin/commitlint ]; then
  echo "local bin: yes"
else
  echo "local bin: no"
fi

echo "== commit guidance (excerpts) =="
hits=0
for f in AGENTS.md CLAUDE.md CONTRIBUTING.md; do
  [ -f "$f" ] || continue
  out=$(grep -n -i -E 'commit|提交' "$f" | head -30 || true)
  if [ -n "$out" ]; then
    echo "--- $f ---"
    printf '%s\n' "$out"
    hits=1
  fi
done
if [ -d .github ]; then
  out=$(grep -rn -i -E 'commit|提交' .github | head -20 || true)
  if [ -n "$out" ]; then
    echo "--- .github/ ---"
    printf '%s\n' "$out"
    hits=1
  fi
fi
[ "$hits" -eq 0 ] && echo "(none)"
exit 0
