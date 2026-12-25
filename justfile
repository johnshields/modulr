sdk := "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
sign := "Modulr Local Signing"
busy := "/sockseek( |$)|scripts/analyze.py"
running := "Modulr.app/Contents/MacOS/Modulr$"

# Install dependencies, then set up rekordbox sync and Sockseek
install:
    bash scripts/setup.sh

# Rebuild, install and relaunch the dock app, waiting for downloads and analysis to finish first
reboot:
    #!/usr/bin/env zsh
    set -e
    export SDKROOT="{{sdk}}" MODULR_SIGN_IDENTITY="{{sign}}"
    # Ctrl-C stops quietly; nothing is installed until the build has finished.
    trap 'print "\nReboot cancelled"; exit 0' INT
    # Progress is kept so a long build is seen to be moving; only the linker's missing search path warnings are left out.
    setopt pipefail
    swift build -c release 2>&1 | grep -v "ld: warning: search path"
    if pgrep -f "{{busy}}" >/dev/null; then
        print "Sockseek or analysis is running, waiting for it to finish..."
        while pgrep -f "{{busy}}" >/dev/null; do sleep 2; done
    fi
    # Only when running: osascript fails on an app that is not installed yet.
    if pgrep -f "{{running}}" >/dev/null; then osascript -e 'quit app id "com.fromlost.modulr"'; fi
    for i in {1..40}; do pgrep -f "{{running}}" >/dev/null || break; sleep 0.5; done
    if pgrep -f "{{running}}" >/dev/null; then print "Modulr did not quit"; exit 1; fi
    # The script builds again, which finds nothing to do; its progress lines are left out.
    bash scripts/run.sh --install >/dev/null
    print "Modulr rebooted"

# Delete Modulr's local database after a yes: playlists, recents, favourites, settings and Sockseek history
[confirm("Delete Modulr's database (playlists, recents, favourites, settings, Sockseek history)? [y/N]")]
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

# Run the Python unit tests
test:
    python3 -m unittest discover -s scripts/tests

# Follow the Sockseek log live
log:
    tail -f ~/Library/Logs/Modulr/sockseek.log
