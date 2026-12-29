set lazy

sdk := `bash scripts/sdk.sh`
sign := "Modulr Local Signing"
busy := "/sockseek( |$)|scripts/analyze.py"
running := "Modulr.app/Contents/MacOS/Modulr$"
built := ".build/local-builds"
build_status := "local-build"
ci := "modulr CI"

# Install dependencies, then set up rekordbox sync and Sockseek
install:
    bash scripts/setup.sh

# Rebuild, install and relaunch the dock app, waiting for downloads and analysis to finish first
reboot:
    #!/usr/bin/env zsh
    set -eo pipefail
    export SDKROOT="{{sdk}}" MODULR_SIGN_IDENTITY="{{sign}}"
    trap 'print "\nReboot canceled"; exit 0' INT
    just _build-release
    if pgrep -f "{{busy}}" >/dev/null; then
        print "Sockseek or analysis is running, waiting for it to finish..."
        while pgrep -f "{{busy}}" >/dev/null; do sleep 2; done
    fi
    # Only when running: osascript fails on an app that is not installed yet.
    # Modulr refuses to quit while a dialog is open, and is then stopped.
    if pgrep -f "{{running}}" >/dev/null; then
        osascript -e 'quit app id "com.fromlost.modulr"' 2>/dev/null || pkill -TERM -f "{{running}}"
    fi
    for i in {1..40}; do pgrep -f "{{running}}" >/dev/null || break; sleep 0.5; done
    if pgrep -f "{{running}}" >/dev/null; then print "Modulr did not quit"; exit 1; fi
    MODULR_BUILT=1 bash scripts/run.sh --install
    print "Modulr rebooted"

# Delete Modulr's local database after a yes: playlists, recents, favorites, settings and Sockseek history
[confirm("Delete Modulr's database (playlists, recents, favorites, settings, Sockseek history)? [y/N]")]
reset:
    #!/usr/bin/env zsh
    set -e
    db="$HOME/Library/Application Support/Modulr/modulr.sqlite"
    was_running=0
    if pgrep -f "{{running}}" >/dev/null; then
        was_running=1
        osascript -e 'quit app id "com.fromlost.modulr"'
        for i in {1..40}; do pgrep -f "{{running}}" >/dev/null || break; sleep 0.5; done
        if pgrep -f "{{running}}" >/dev/null; then print "Modulr did not quit"; exit 1; fi
    fi
    rm -f "$db" "$db-shm" "$db-wal"
    print "Modulr database deleted"
    if (( was_running )); then open -b com.fromlost.modulr; fi

# Debug build, to check it compiles
build:
    SDKROOT="{{sdk}}" swift build

# Package and publish the next release from main after a yes, then merge the cask bump; `just release 1.1` names the version
release version="": _build-release
    @SDKROOT="{{sdk}}" MODULR_BUILT=1 bash scripts/release.sh {{version}}

# Release build, without the step counts that name nothing, and linker warnings without the package path in front of them
_build-release:
    #!/usr/bin/env zsh
    set -eo pipefail
    export SDKROOT="{{sdk}}"
    key=$(just _build-key)
    swift build -c release 2>&1 | sed -l -E -e '/^\[[0-9]+[^]0-9]*\/[^]0-9]*[0-9]+\][[:space:]]*$/d' -e 's|^.*/Package\.swift: Modulr-product: ||'
    print "$key" >> "{{built}}"

# Build this commit unless it was built here already, push the branch, and confirm the build for CI
push:
    #!/usr/bin/env zsh
    set -eo pipefail
    head=$(git rev-parse HEAD)
    upstream=$(git rev-parse -q --verify "@{u}" 2>/dev/null || true)
    just _ensure-built
    MODULR_PUSH=1 git push -u origin HEAD
    just _confirm-build "$head"
    print "Local build confirmed for CI"
    # Restarts the CI run of a commit that was pushed before.
    [[ "$upstream" == "$head" ]] || exit 0
    run=$(gh run list --commit "$head" --workflow "{{ci}}" --limit 1 --json databaseId -q '.[0].databaseId')
    [[ -n "$run" ]] || exit 0
    gh run cancel "$run" >/dev/null 2>&1 || true
    gh run watch "$run" >/dev/null 2>&1 || true
    gh run rerun "$run"
    print "CI run restarted"

# Make a plain git push from this checkout build and confirm as just push does
hooks:
    git config core.hooksPath scripts/hooks

# Build the checked-out commit unless its Swift sources were built here already
_ensure-built:
    #!/usr/bin/env zsh
    set -eo pipefail
    key=$(just _build-key HEAD)
    grep -qx "$key" "{{built}}" 2>/dev/null && exit 0
    if [[ "$(just _build-key)" != "$key" ]]; then
        print "Swift sources have changes that are not committed: commit or stash them, then push again"
        exit 1
    fi
    just _build-release

# Tell CI that a commit on GitHub was built here
_confirm-build sha:
    @gh api "repos/{owner}/{repo}/statuses/{{sha}}" \
        -f state=success -f context="{{build_status}}" -f description="Built locally" >/dev/null

# What the Swift build reads, as one hash: of a commit, or of the working tree when none is named
_build-key ref="":
    #!/usr/bin/env zsh
    set -eo pipefail
    tree="{{ref}}"
    if [[ -z "$tree" ]]; then
        index=$(mktemp)
        trap 'rm -f "$index"' EXIT
        cp "$(git rev-parse --git-dir)/index" "$index"
        GIT_INDEX_FILE="$index" git add -A
        tree=$(GIT_INDEX_FILE="$index" git write-tree)
    fi
    objects=$(git rev-parse "${tree}:Modulr" "${tree}:ModulrDSP" "${tree}:Package.swift")
    print -r -- "$objects" | shasum -a 256 | cut -d' ' -f1

# Regenerate the effect code from its Faust source; needs `brew install faust`
dsp:
    faust -lang c -cn BeatFX ModulrDSP/beatfx.dsp -o ModulrDSP/generated/beatfx.h

# Run the Python unit tests
test:
    python3 -m unittest discover -s scripts/tests

# Follow the Sockseek log live
log:
    tail -f ~/Library/Logs/Modulr/sockseek.log
