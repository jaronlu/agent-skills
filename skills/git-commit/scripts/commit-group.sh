#!/usr/bin/env bash
# Commit one intent group atomically in a single call: stage the group,
# preserve other staged content through a temporary index, commit with -F
# (hooks stay enabled), verify the result, clean up, delete the message file.
# Bash 3.2 compatible (macOS system bash). Paths are handled NUL-safely;
# only the final sorted comparison assumes paths without embedded newlines.
set -e

usage() {
  cat <<'USAGE'
usage: commit-group.sh <msg-file> [--staged] [-- <path>...]

  <msg-file>  commit message file (outside the repo); deleted on success
  no paths    commit the staged index as-is (fast path)
  paths       stage them from the worktree, then commit only their staged
              content; aborts if a path mixes staged and unstaged edits
  --staged    commit only already-staged content of the paths; never reads
              the worktree, so use it when splitting staged changes while
              the worktree holds other edits

Other staged content stays staged. On failure the message file is kept, the
temp index is removed, and the reason is printed to stderr.
USAGE
}

msg=""
staged_only=0
paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --staged) staged_only=1 ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        paths+=("$1")
        shift
      done
      break
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [ -z "$msg" ]; then msg=$1; else paths+=("$1"); fi
      ;;
  esac
  shift
done

if [ -z "$msg" ]; then
  usage >&2
  exit 2
fi
if [ ! -f "$msg" ] || [ ! -s "$msg" ]; then
  echo "message file missing or empty: $msg" >&2
  exit 2
fi
# Resolve before cd so a relative path keeps working from the repo root.
msg=$(cd "$(dirname "$msg")" && pwd)/$(basename "$msg")

root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "not a git repository" >&2
  exit 2
}
cd "$root"

for h in MERGE_HEAD REBASE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
  p=$(git rev-parse --git-path "$h")
  if [ -e "$p" ]; then
    echo "in-progress operation: $h exists; finish or abort it first" >&2
    exit 1
  fi
done

if git rev-parse --verify -q HEAD >/dev/null; then
  base=HEAD
else
  base=$(git hash-object -t tree /dev/null)
fi

tmpdir=$(mktemp -d)
tmpindex=""
trap 'rm -rf "$tmpdir"; if [ -n "$tmpindex" ]; then rm -f "$tmpindex"; fi' EXIT

read_list() { # read_list <file> -> fills global LIST
  LIST=()
  while IFS= read -r -d '' p; do LIST+=("$p"); done <"$1"
}

git diff --cached --name-only --no-renames -z "$base" >"$tmpdir/before"
read_list "$tmpdir/before"
before=("${LIST[@]}")

if [ ${#paths[@]} -gt 0 ]; then
  if [ "$staged_only" -eq 1 ]; then
    for p in "${paths[@]}"; do
      if ! git diff --cached --name-only --no-renames "$base" -- "$p" | grep -q .; then
        echo "no staged changes for: $p" >&2
        exit 1
      fi
    done
  else
    for p in "${paths[@]}"; do
      if git diff --cached --name-only --no-renames "$base" -- "$p" | grep -q . &&
        git diff --name-only -- "$p" | grep -q .; then
        echo "path has both staged and unstaged edits: $p" >&2
        echo "stage the intended content and rerun with --staged, or resolve the mix first" >&2
        exit 1
      fi
    done
    git add -- "${paths[@]}"
  fi
  git diff --cached --name-only --no-renames -z "$base" -- "${paths[@]}" >"$tmpdir/group"
else
  cp "$tmpdir/before" "$tmpdir/group"
fi
read_list "$tmpdir/group"
group=("${LIST[@]}")
if [ ${#group[@]} -eq 0 ]; then
  echo "nothing staged for the selected changes" >&2
  exit 1
fi

# other = staged-before minus group; it must survive the commit untouched.
other=()
for p in "${before[@]}"; do
  in_group=0
  for g in "${group[@]}"; do
    if [ "$p" = "$g" ]; then
      in_group=1
      break
    fi
  done
  if [ "$in_group" -eq 0 ]; then other+=("$p"); fi
done

if [ ${#other[@]} -gt 0 ]; then
  # Commit from a copy of the index with the other paths unstaged, so the
  # real index (and any unstaged worktree edits) stays exactly as it was.
  tmpindex="$(git rev-parse --absolute-git-dir)/index-commit-group.$$"
  cp "$(git rev-parse --absolute-git-dir)/index" "$tmpindex"
  if ! out=$(GIT_INDEX_FILE="$tmpindex" git restore --staged --source="$base" -- "${other[@]}" 2>&1); then
    printf '%s\n' "$out" >&2
    echo "failed to isolate the group in a temp index; message file kept: $msg" >&2
    exit 1
  fi
  if ! out=$(GIT_INDEX_FILE="$tmpindex" git commit -F "$msg" 2>&1); then
    printf '%s\n' "$out" >&2
    echo "commit failed; message file kept: $msg" >&2
    exit 1
  fi
else
  if ! out=$(git commit -F "$msg" 2>&1); then
    printf '%s\n' "$out" >&2
    echo "commit failed; message file kept: $msg" >&2
    exit 1
  fi
fi

# Verify against the real index (no GIT_INDEX_FILE here).
git show --no-renames --name-only --format= -z HEAD >"$tmpdir/committed"
git diff --cached --name-only --no-renames -z >"$tmpdir/after"

sorted() { # sorted <NUL-list-file>
  while IFS= read -r -d '' p; do printf '%s\n' "$p"; done <"$1" | LC_ALL=C sort
}
sorted "$tmpdir/group" >"$tmpdir/group.sorted"
sorted "$tmpdir/committed" >"$tmpdir/committed.sorted"
sorted "$tmpdir/after" >"$tmpdir/after.sorted"
if [ ${#other[@]} -gt 0 ]; then
  printf '%s\n' "${other[@]}" | LC_ALL=C sort >"$tmpdir/other.sorted"
else
  : >"$tmpdir/other.sorted"
fi

if ! cmp -s "$tmpdir/group.sorted" "$tmpdir/committed.sorted" ||
  ! cmp -s "$tmpdir/other.sorted" "$tmpdir/after.sorted"; then
  echo "verification mismatch; stop before the next group" >&2
  echo "--- expected group paths ---" >&2
  cat "$tmpdir/group.sorted" >&2
  echo "--- committed paths ---" >&2
  cat "$tmpdir/committed.sorted" >&2
  echo "--- expected remaining staged ---" >&2
  cat "$tmpdir/other.sorted" >&2
  echo "--- actual remaining staged ---" >&2
  cat "$tmpdir/after.sorted" >&2
  echo "message file kept: $msg" >&2
  exit 1
fi

echo "committed $(git rev-parse --short HEAD) $(git log -1 --format=%s)"
echo "remaining staged: ${#other[@]} path(s)"
rm -f "$msg"
