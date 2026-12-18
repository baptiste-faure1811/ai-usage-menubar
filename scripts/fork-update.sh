#!/bin/bash
# Fork feature: updates this fork to an upstream release and rebuilds the app.
#
#   fork-update.sh prepare <tag>
#       Merges the upstream release <tag> into main and builds the app. Prints
#       the built app's path on its last line. On any failure the repository
#       is put back as it was and the running app is left untouched.
#
#   fork-update.sh install <built app> <installed app> <pid> <tag>
#       Waits for the running app (<pid>) to quit, replaces it with the built
#       app, opens it, then pushes main to the fork on GitHub. Writes a status
#       file the new app reads to say how it went.

set -uo pipefail

export PATH="/usr/local/git/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export GIT_TERMINAL_PROMPT=0

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_directory="$(dirname "$script_directory")"
support_directory="$HOME/Library/Application Support/AI Usage Fork"
log_directory="$HOME/Library/Logs/AI Usage Fork"
log_file="$log_directory/update.log"
status_file="$support_directory/update-status.json"
derived_data_directory="$repository_directory/DerivedData-Install"
built_application="$derived_data_directory/Build/Products/Release/AI Usage.app"
upstream_url="https://github.com/burakgon/ai-usage-menubar.git"

mkdir -p "$support_directory" "$log_directory"

log() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$log_file"
}

fail() {
    log "FAILED: $*"
    printf '%s\n' "$*" >&2
    exit 1
}

json_string() {
    /usr/bin/python3 -c 'import json, sys; print(json.dumps(sys.argv[1]))' "$1"
}

prepare() {
    local tag="$1"
    cd "$repository_directory" || fail "The project folder is missing."
    log "Preparing update to $tag"

    [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] ||
        fail "The project folder isn't on the main branch."
    [[ -z "$(git status --porcelain --untracked-files=no)" ]] ||
        fail "The project folder has uncommitted changes."

    git remote get-url upstream >/dev/null 2>&1 ||
        git remote add upstream "$upstream_url" >>"$log_file" 2>&1
    git fetch --quiet upstream --tags >>"$log_file" 2>&1 ||
        fail "Couldn't download the new version from GitHub."
    git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null ||
        fail "Release $tag wasn't found."

    local before
    before="$(git rev-parse HEAD)"
    if ! git merge --no-edit -m "Merge upstream release $tag" "refs/tags/$tag" >>"$log_file" 2>&1; then
        git merge --abort >>"$log_file" 2>&1
        git reset --hard --quiet "$before"
        fail "Your changes and release $tag touch the same code. Ask Claude to merge it."
    fi

    log "Building"
    if ! xcodebuild \
        -quiet \
        -project "$repository_directory/AIUsage.xcodeproj" \
        -scheme AIUsage \
        -configuration Release \
        -destination 'platform=macOS' \
        -derivedDataPath "$derived_data_directory" \
        ENABLE_HARDENED_RUNTIME=NO \
        build >>"$log_file" 2>&1; then
        git reset --hard --quiet "$before"
        fail "The new version didn't build. Your app wasn't changed."
    fi

    [[ -d "$built_application" ]] || {
        git reset --hard --quiet "$before"
        fail "The build produced no app."
    }
    log "Built $built_application"
    printf '%s\n' "$built_application"
}

install() {
    local built="$1" installed="$2" pid="$3" tag="$4"
    log "Installing $tag over $installed"

    # Wait up to 30 s for the running app to quit.
    for _ in $(seq 1 60); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
    done
    kill -0 "$pid" 2>/dev/null && kill "$pid" 2>/dev/null && sleep 1

    local backup="${installed%.app}.previous.app"
    rm -rf "$backup"
    if [[ -d "$installed" ]]; then
        mv "$installed" "$backup" || { log "Couldn't move the old app"; open "$installed"; exit 1; }
    fi
    if ! /usr/bin/ditto "$built" "$installed"; then
        log "Copy failed, restoring the old app"
        rm -rf "$installed"
        mv "$backup" "$installed"
        open "$installed"
        exit 1
    fi
    rm -rf "$backup"

    local pushed=true push_message=""
    cd "$repository_directory" || exit 1
    if ! git push --quiet origin main >>"$log_file" 2>&1; then
        pushed=false
        push_message="Your GitHub fork wasn't updated. The next update will send it."
        log "Push failed"
    fi

    printf '{"version": %s, "pushed": %s, "message": %s}\n' \
        "$(json_string "${tag#v}")" "$pushed" "$(json_string "$push_message")" >"$status_file"
    log "Done"
    open "$installed"
}

case "${1:-}" in
    prepare)
        [[ $# -eq 2 ]] || fail "Usage: $0 prepare <tag>"
        prepare "$2"
        ;;
    install)
        [[ $# -eq 5 ]] || fail "Usage: $0 install <built app> <installed app> <pid> <tag>"
        install "$2" "$3" "$4" "$5"
        ;;
    *)
        fail "Usage: $0 prepare <tag> | install <built app> <installed app> <pid> <tag>"
        ;;
esac
