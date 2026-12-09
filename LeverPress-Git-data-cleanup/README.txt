Remove generated data from a rejected Git push without deleting recordings

The rejected AVI is in local commit history, so deleting it in a later commit
or adding .gitignore alone will not make that history acceptable to GitHub.
This helper rebuilds the not-yet-pushed changes as one commit without data.

1. Save clean_unpushed_session_data.sh to Downloads (outside the repository).
2. Finish any running acquisition. In Git Bash, go to your repository:
     cd ~/Documents/MATLAB/LeverPress-buffered
3. Check your changes with git status --short. The helper refuses to proceed
   if tracked files have uncommitted changes. Commit or stash those first.
4. Run the helper, adjusting its path if needed:
     bash ~/Downloads/clean_unpushed_session_data.sh
5. Review its output and git status --short. If it reports success, retry:
     git push origin HEAD:experiment/buffered-trial-logging

The helper fetches the target and verifies it is already in your current
branch's history. If not, it stops before rewriting anything. It creates a
backup-before-data-cleanup-* branch, appends generated-data ignore rules,
soft-resets to the target, removes matching data paths from Git's index only,
and commits the remaining changes. It never runs git push or deletes data.

All outstanding local commits relative to the target become ONE commit.
Their original history remains on the local backup branch. Push the current
branch only: git push --all would also try pushing the data-containing backup.
The backup means large Git objects remain on your PC; this fixes the push,
not local disk usage.

Ignored: timestamped session folders at any depth, MAT/HDF5 recordings, videos,
generated trial/press/result CSVs, result spreadsheets and serial.log.
Ordinary CSV configuration files (including mouse-to-lever lookup tables) and
source/documentation files remain trackable outside recording folders.
New files of other data types may need an additional .gitignore entry. A final
check flags any remaining outgoing blob of 100,000,000 bytes or larger.

No remote branch or published history is rewritten; no force-push is required.
The current remote .gitignore rules are left intact and extended locally.
Do not use reset --hard, git clean, or git rm without --cached for this cleanup.

If the helper stops unexpectedly after creating its backup, do not force-push.
Keep its output and the backup branch; share git status --short for help.
