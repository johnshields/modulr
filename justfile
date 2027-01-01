# justfile
# Provides local build, test and release recipes.

set lazy

sdk := `bash scripts/sdk.sh`
busy := "/sockseek( |$)|scripts/analyze.py"
running := "Modulr.app/Contents/MacOS/Modulr$"
app_id := "com.fromlost.modulr"
built := ".build/local-builds"
debug_cache := ".build/dev"
build_status := "local-build"
ci := "modulr CI"

# Install dependencies and set up
install:
    bash scripts/setup.sh

[doc: "Rebuild incrementally and relaunch the app"]
reboot: (_reboot "debug")

[doc: "Rebuild and relaunch the production app"]
reboot-release: (_reboot "release")

_reboot configuration:
    #!/usr/bin/env zsh
    set -eo pipefail
    zmodload zsh/system
    mkdir -p .build
    : >> .build/reboot.lock
    if ! zsystem flock -t 0 .build/reboot.lock 2>/dev/null; then
        print -u2 "Another Modulr reboot is in progress."
        exit 1
    fi
    trap 'print "\nReboot canceled"; exit 0' INT
    export SDKROOT="{{sdk}}"
    if [[ "{{configuration}}" == debug ]]; then
        just build
        binary="{{debug_cache}}/debug/Modulr"
    else
        just _build-release
        binary=".build/release/Modulr"
    fi
    if pgrep -f "{{busy}}" >/dev/null; then
        print "Sockseek or analysis is running, waiting for it to finish..."
        while pgrep -f "{{busy}}" >/dev/null; do sleep 2; done
    fi
    if pgrep -f "{{running}}" >/dev/null; then
        osascript -e 'quit app id "{{app_id}}"' 2>/dev/null || pkill -TERM -f "{{running}}"
    fi
    just _await-quit
    MODULR_BUILT=1 bash scripts/run.sh --install "$binary" 2>&1 | awk -f scripts/build-output.awk
    print "Modulr rebooted at $(date +%H:%M:%S)"

# Delete the local database, asks first
[confirm("Delete Modulr's database (playlists, recents, favorites, settings, Sockseek history)? [y/N]")]
reset:
    #!/usr/bin/env zsh
    set -e
    db="$HOME/Library/Application Support/Modulr/modulr.sqlite"
    was_running=0
    if pgrep -f "{{running}}" >/dev/null; then
        was_running=1
        osascript -e 'quit app id "{{app_id}}"'
        just _await-quit
    fi
    rm -f "$db" "$db-shm" "$db-wal"
    print "Modulr database deleted"
    if (( was_running )); then open -b "{{app_id}}"; fi

# Wait for the app to quit
_await-quit:
    #!/usr/bin/env zsh
    for i in {1..40}; do pgrep -f "{{running}}" >/dev/null || break; sleep 0.5; done
    if pgrep -f "{{running}}" >/dev/null; then print "Modulr did not quit"; exit 1; fi

_dependencies:
    @bash scripts/setup.sh --check

[doc: "Build the debug app incrementally"]
build: _dependencies
    #!/usr/bin/env zsh
    set -eo pipefail
    SDKROOT="{{sdk}}" swift build --scratch-path "{{debug_cache}}" 2>&1 | awk -f scripts/build-output.awk

# Publish the next release, asks first
release version="":
    #!/usr/bin/env bash
    set -euo pipefail
    version={{quote(version)}}
    if [[ "$version" != preview ]]; then
        [[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash changes before releasing." >&2; exit 1; }
        git switch main
        git pull --ff-only origin main
        [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || { echo "Local main is ahead of origin/main." >&2; exit 1; }
    fi
    exec bash scripts/release.sh "$version"

# Release build with quiet output
_build-release: _dependencies
    #!/usr/bin/env zsh
    set -eo pipefail
    export SDKROOT="{{sdk}}"
    key=$(just _build-key)
    swift build -c release 2>&1 | awk -f scripts/build-output.awk
    print "$key" >> "{{built}}"

# Build, push and confirm the build for CI
push:
    #!/usr/bin/env zsh
    set -eo pipefail
    head=$(git rev-parse HEAD)
    upstream=$(git rev-parse -q --verify "@{u}" 2>/dev/null || true)
    just _ensure-built
    MODULR_PUSH=1 git push -u origin HEAD
    just _confirm-build "$head"
    print "Local build confirmed for CI"
    [[ "$upstream" == "$head" ]] || exit 0
    run=$(gh run list --commit "$head" --workflow "{{ci}}" --limit 1 --json databaseId -q '.[0].databaseId')
    [[ -n "$run" ]] || exit 0
    gh run cancel "$run" >/dev/null 2>&1 || true
    gh run watch "$run" >/dev/null 2>&1 || true
    gh run rerun "$run"
    print "CI run restarted"

# Make git push act as just push
hooks:
    git config core.hooksPath scripts/hooks

# Build unless already built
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

# Tell CI a commit was built here
_confirm-build sha:
    @gh api "repos/{owner}/{repo}/statuses/{{sha}}" \
        -f state=success -f context="{{build_status}}" -f description="Built locally" >/dev/null

# Hash of what the Swift build reads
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

# Regenerate the effect code from Faust
dsp:
    faust -lang c -cn BeatFX ModulrDSP/beatfx.dsp -o ModulrDSP/generated/beatfx.h

# Python unit tests
test:
    python3 -m unittest discover -s scripts/tests

# Follow the Sockseek log
log:
    tail -f ~/Library/Logs/Modulr/sockseek.log

[positional-arguments]
_urls target:
    #!/usr/bin/env python3
    import json
    import sys
    from html import escape
    from pathlib import Path
    from string import Template
    from urllib.parse import urljoin, urlsplit

    urls = json.loads(Path("assets/web/urls.json").read_text())
    urls["siteName"] = urlsplit(urls["site"]).netloc
    repo = urlsplit(urls["repository"]).path.strip("/")
    urls["guidePreview"] = urls["guidePreview"].format(repository=repo)
    urls["releases"] = urljoin(urls["repository"].rstrip("/") + "/", urls["releases"])
    for name in ("releaseNotes", "feed"):
        urls[name] = urljoin(urls["releases"].rstrip("/") + "/", urls[name])
    for name in ("site", "repository", "releases", "releaseNotes", "coffee", "feed", "guidePreview", "markdownIt"):
        url = urlsplit(urls[name])
        if url.scheme != "https" or not url.hostname:
            sys.exit(f"Invalid URL for {name}")
    if not urls["guide"].startswith("#") or len(urls["guide"]) == 1:
        sys.exit("Expected a guide anchor")

    target = sys.argv[1]
    if target == "html":
        urls["guideId"] = urls["guide"][1:]
        template = Template(sys.stdin.read())
        sys.stdout.write(template.substitute({key: escape(value) for key, value in urls.items()}))
    elif target == "app":
        urls["guide"] = urljoin(urls["site"], urls["guide"])
        print(json.dumps({key: urls[key] for key in ("guide", "repository", "coffee", "releaseNotes", "feed")}))
    else:
        print(urls[target])

_web-index tag:
    #!/usr/bin/env bash
    awk -v tag={{quote(tag)}} '
        { count += gsub(/<small>v[0-9.]+ · /, "<small>" tag " · "); print }
        END {
            if (count == 1) exit 0
            print "Expected one release tag in the download page." > "/dev/stderr"
            exit 1
        }
    '

web:
    #!/usr/bin/env bash
    set -euo pipefail
    release=$(gh release view --json tagName,assets --jq '[.tagName, (.assets[] | select(.name | endswith(".dmg")) | .url)] | @tsv')
    read -r tag dmg extra <<< "$release"
    [[ -n "$dmg" && -z "$extra" ]] || { echo "Expected one DMG for $tag." >&2; exit 1; }
    [[ "$tag" =~ ^v[0-9]+(\.[0-9]+)+$ ]]
    releases=$(just _urls releases)
    prefix="$releases/download/$tag/"
    [[ "$dmg" == "$prefix"* && "${dmg#"$prefix"}" =~ ^[a-zA-Z0-9._-]+\.dmg$ ]]
    status=$(curl -qfsSL --retry 2 --range 0-0 --max-filesize 1 -o /dev/null -w '%{http_code}' "$dmg")
    [[ "$status" = 206 ]] || { echo "Cannot download $tag anonymously." >&2; exit 1; }
    site=.build/pages
    mkdir -p "$site/img"
    cp assets/web/{app.js,style.css,modulr.svg} assets/user-guide.md "$site/"
    cp assets/img/*.png "$site/img/"
    sed "s|__DMG_URL__|$dmg|" assets/web/_worker.js > "$site/_worker.js"
    css=$(git hash-object "$site/style.css")
    js=$(git hash-object "$site/app.js")
    just _web-index "$tag" < assets/web/index.html | just _urls html |
        sed "s|href=\"style\.css\"|href=\"style.css?v=$css\"|; s|src=\"app\.js\"|src=\"app.js?v=$js\"|" > "$site/index.html"

deploy: web
    npx --yes wrangler@4 pages deploy .build/pages --project-name modulr-web --branch main
