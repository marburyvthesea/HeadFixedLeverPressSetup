#!/usr/bin/env bash
# Run from Git Bash inside LeverPress-buffered. Requires Git 2.26 or newer.
# Preserves local files; combines commits not on the fetched target into one.
# Does NOT push. The original commits remain on a local backup branch.
set -euo pipefail

lever_target='experiment/buffered-trial-logging'
lever_remote='origin'
lever_rules=''
lever_paths=''
trap '[[ -z "$lever_rules" ]] || rm -f -- "$lever_rules"; [[ -z "$lever_paths" ]] || rm -f -- "$lever_paths"' EXIT

fail() { printf 'Stopped: %s\n' "$*" >&2; exit 1; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail 'Run this from inside your LeverPress-buffered Git checkout.'
lever_root=$(git rev-parse --show-toplevel)
cd -- "$lever_root"
lever_branch=$(git symbolic-ref --quiet --short HEAD) || fail 'Check out your working branch before running this script.'
lever_rm_help=$(git rm -h 2>&1 || true)
[[ "$lever_rm_help" == *'--pathspec-from-file'* ]] || fail 'This helper needs Git 2.26 or newer. Update Git for Windows before proceeding.'
for lever_state in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply; do
    [[ ! -e "$(git rev-parse --git-path "$lever_state")" ]] || fail 'Finish or abort the current merge/rebase/cherry-pick first.'
done
if ! git diff --quiet --ignore-submodules=none || ! git diff --cached --quiet --ignore-submodules=none; then
    fail 'There are uncommitted tracked-file changes. Commit or stash those changes first, then rerun. No history has been changed.'
fi
if [[ -f .gitignore ]] && grep -Fq '# BEGIN LEVER GENERATED DATA' .gitignore && ! grep -Fq '# END LEVER GENERATED DATA' .gitignore; then
    fail 'The generated-data block in .gitignore is incomplete. Restore or remove that incomplete block before rerunning. No history has been changed.'
fi

printf 'Fetching %s/%s...\n' "$lever_remote" "$lever_target"
git fetch "$lever_remote" "refs/heads/$lever_target:refs/remotes/$lever_remote/$lever_target"
lever_base=$(git rev-parse "refs/remotes/$lever_remote/$lever_target")
git merge-base --is-ancestor "$lever_base" HEAD || fail 'The remote target is not an ancestor of this branch. Do not force-push; share git status and git log --oneline --graph --decorate -12 for the next step.'
lever_count=$(git rev-list --count "$lever_base..HEAD")
lever_backup="backup-before-data-cleanup-$(date +%Y%m%d-%H%M%S)-$$"
git branch "$lever_backup" HEAD
printf 'Backup created: %s\n' "$lever_backup"
printf 'Combining %s outgoing commit(s) into one code-only commit.\n' "$lever_count"

lever_rules=$(mktemp)
lever_paths=$(mktemp)
cat > "$lever_rules" <<'LEVER_DATA_RULES'
# BEGIN LEVER GENERATED DATA
# GUI/runner session folders, anywhere in the checkout: mouse_YYYYMMDD_HHMMSS_mmm
**/*_[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]_[0-9][0-9][0-9][0-9][0-9][0-9]_[0-9][0-9][0-9]/

# Numeric recordings and videos (including uppercase extensions)
*.[mM][aA][tT]
*.[aA][vV][iI]
*.[mM][pP]4
*.[mM][oO][vV]
*.[mM][kK][vV]
*.[mM][jJ][pP][gG]
*.[mM][jJ][pP][eE][gG]
*.[hH]5
*.[hH][dD][fF]5

# Generated tables/logs outside timestamped session folders
*_trials.csv
*_presses.csv
*_vi_cycles.csv
*_vi_rewards.csv
*_results.csv
*_results.xlsx
serial.log

# Other CSVs remain trackable: mouse-to-lever configuration and examples.
# END LEVER GENERATED DATA
LEVER_DATA_RULES
if [[ ! -f .gitignore ]] || ! grep -Fq '# BEGIN LEVER GENERATED DATA' .gitignore; then
    printf '\n' >> .gitignore
    cat "$lever_rules" >> .gitignore
fi

# Soft reset removes the data-adding commits from this branch's ancestry while
# retaining their final source tree in the index and all worktree files on disk.
git reset --soft "$lever_base"
git ls-files --cached --ignored --exclude-from="$lever_rules" -z > "$lever_paths"
if [[ -s "$lever_paths" ]]; then
    git --literal-pathspecs rm -r --cached --ignore-unmatch --pathspec-from-file="$lever_paths" --pathspec-file-nul
fi
git add -- .gitignore
if git diff --cached --quiet; then
    printf 'No source changes remain to commit.\n'
else
    git commit -m 'Keep lever-task code and exclude generated session data'
fi

# Catch any large blob of an unrecognized file type, including in intermediate
# outgoing commits. GitHub rejects blobs above 100 MiB; use a conservative bound.
lever_large=$(git rev-list --objects --no-object-names "$lever_base..HEAD" |
    git cat-file --batch-check='%(objecttype) %(objectname) %(objectsize)' |
    awk '$1 == "blob" && $3 >= 100000000 { print }')
if [[ -n "$lever_large" ]]; then
    printf 'Large outgoing objects still need review:\n%s\n' "$lever_large" >&2
    fail "No push was attempted. Your original history is on $lever_backup. Share the large-object list before proceeding."
fi

printf '\nCleanup complete on %s. Local data files were kept.\n' "$lever_branch"
printf 'Original history remains on local branch %s.\n' "$lever_backup"
printf 'Review with: git status --short\n'
printf 'Then push only this branch:\n  git push origin HEAD:experiment/buffered-trial-logging\n'
printf 'Avoid git push --all: the local backup intentionally retains the old data history.\n'
