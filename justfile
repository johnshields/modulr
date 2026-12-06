sdk := "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
sign := "Modulr Local Signing"
busy := "/usr/local/bin/sockseek|scripts/analyze.py"
running := "Modulr.app/Contents/MacOS/Modulr$"

# Install the Homebrew and Python dependencies (ffmpeg, essentia, madmom and the rest)
install:
    bash scripts/setup.sh

# Rebuild, install and relaunch the dock app, waiting for downloads and analysis to finish first
reboot:
    #!/usr/bin/env zsh
    set -e
    export SDKROOT="{{sdk}}" MODULR_SIGN_IDENTITY="{{sign}}"
    swift build -c release
    if pgrep -f "{{busy}}" >/dev/null; then
        print "Sockseek or analysis is running, waiting for it to finish..."
        while pgrep -f "{{busy}}" >/dev/null; do sleep 2; done
    fi
    osascript -e 'quit app id "com.fromlost.modulr"'
    for i in {1..40}; do pgrep -f "{{running}}" >/dev/null || break; sleep 0.5; done
    if pgrep -f "{{running}}" >/dev/null; then print "Modulr did not quit"; exit 1; fi
    bash scripts/run.sh --install
    print "Modulr rebooted"

# Debug build, to check it compiles
build:
    SDKROOT="{{sdk}}" swift build

# Run the Python unit tests
test:
    python3 -m unittest discover -s scripts/tests

# Follow the Sockseek log live
log:
    tail -f ~/Library/Logs/Modulr/sockseek.log
