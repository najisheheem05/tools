#!/usr/bin/env bash
# Daily backup of the paths listed in each repo's paths.txt.
set -u

CONFIG="$HOME/.config/git-backups"
STATE="$HOME/.local/state/git-backups"

REPOS_FILE="$CONFIG/repos.txt"
LAST_RUN="$STATE/last-run"
LOCK="$STATE/backup.lock"

TODAY=$(date +'%d %b %Y')

mkdir -p "$STATE"

# Under systemd, write straight to the log file so the last lines are not lost
# when the unit's cgroup is torn down; in a terminal, still echo to the screen.
if [[ -t 1 ]]; then
    exec > >(tee -a "$STATE/backup.log") 2>&1
else
    exec >>"$STATE/backup.log" 2>&1
fi

# Never block on a passphrase or host-key prompt when running unattended.
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=15"

# Prevent simultaneous executions
exec 9>"$LOCK"
flock -n 9 || exit 0

# Run only once per calendar day
if [[ -f "$LAST_RUN" ]] && [[ "$(cat "$LAST_RUN")" == "$TODAY" ]]; then
    exit 0
fi

# Only run while Wi-Fi is up. At boot the link can take a few seconds, so wait
# briefly; if it never comes up, skip quietly and leave the day unmarked so the
# next start (next boot, or a manual run) tries again.
wifi_connected() {
    command -v nmcli >/dev/null 2>&1 || return 0   # not NetworkManager: don't block
    nmcli -t -f TYPE,STATE device status 2>/dev/null | grep -qx 'wifi:connected'
}

if ! wifi_connected; then
    echo "Wi-Fi not connected; waiting up to 5 minutes"
    for _ in {1..20}; do
        sleep 15
        wifi_connected && break
    done
fi

if ! wifi_connected; then
    echo "Wi-Fi not connected. Skipping the backup."
    exit 0
fi

if [[ ! -f "$REPOS_FILE" ]]; then
    echo "Repository list not found: $REPOS_FILE"
    exit 1
fi

FAILED=0

while IFS= read -r repo || [[ -n "$repo" ]]; do

    # Trim whitespace/CR, then ignore empty lines and comments
    repo="${repo%$'\r'}"
    repo="${repo#"${repo%%[![:space:]]*}"}"
    repo="${repo%"${repo##*[![:space:]]}"}"
    [[ -z "$repo" || "$repo" == \#* ]] && continue

    echo "Processing: $repo"

    if [[ ! -d "$repo/.git" ]]; then
        echo "ERROR: Not a Git repository: $repo"
        FAILED=1
        continue
    fi

    if [[ ! -f "$repo/paths.txt" ]]; then
        echo "ERROR: paths.txt missing in $repo"
        FAILED=1
        continue
    fi

    # Start from a clean index. Recovers from a run that was killed after
    # staging but before committing (previously this deadlocked the backup).
    git -C "$repo" reset -q 2>/dev/null || true

    # Stage exactly what paths.txt lists. A path that is gone from disk but
    # still tracked is kept (so the deletion is recorded); a path that is
    # neither on disk nor tracked is skipped with a warning instead of
    # aborting the whole backup.
    if ! (
        while IFS= read -r path || [[ -n "$path" ]]; do
            path="${path%$'\r'}"
            # paths.txt is read literally, but tolerate a shell-style escape for
            # spaces ("Rockstar\ Games"), which otherwise looks like a missing dir.
            path="${path//\\ / }"
            [[ -z "$path" || "$path" == \#* ]] && continue
            if [[ -e "$repo/$path" ]] || git -C "$repo" ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
                printf '%s\n' "$path"
            else
                echo "WARNING: skipping missing path: $path" >&2
            fi
        done < "$repo/paths.txt"
    ) | git -C "$repo" add -A --pathspec-from-file=-; then
        echo "ERROR: Git add failed in $repo"
        FAILED=1
        continue
    fi

    # Commit only when there are changes
    if ! git -C "$repo" diff --cached --quiet; then

        if ! git -C "$repo" commit -q -m "Daily backup: $TODAY"; then
            echo "ERROR: Commit failed in $repo"
            FAILED=1
            continue
        fi
        echo "Committed changes in $repo"

    else
        echo "No changes to commit in $repo"
    fi

    # Push, retrying while the network/DNS comes up at boot. `origin HEAD`
    # works even when the branch has no upstream configured.
    pushed=0
    for attempt in {1..10}; do
        if git -C "$repo" push origin HEAD; then
            pushed=1
            break
        fi
        echo "Push attempt $attempt failed in $repo; retrying in 30s"
        sleep 30
    done

    if [[ "$pushed" -ne 1 ]]; then
        echo "ERROR: Push failed in $repo"
        FAILED=1
        continue
    fi

    echo "Successfully processed: $repo"

done < "$REPOS_FILE"

# Mark the day complete only if every repository succeeded
if [[ "$FAILED" -eq 0 ]]; then
    printf '%s\n' "$TODAY" > "$LAST_RUN"
    echo "Daily backup completed: $TODAY"
else
    echo "Some repositories failed. Will retry later."
    exit 1
fi
