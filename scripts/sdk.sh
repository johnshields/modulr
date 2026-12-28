#!/bin/bash
# Prints the newest installed macOS SDK this toolchain can build SwiftUI with.
# A newer SDK can need compiler plugins that the command line tools lack.
set -e
SDKS="$(dirname "$(xcrun --sdk macosx --show-sdk-path)")"
PROBE='import SwiftUI
struct Probe: View { @State private var on = false; var body: some View { Toggle("", isOn: $on) } }'
for sdk in $(ls -d "$SDKS"/MacOSX[0-9]*.sdk | xargs -n1 realpath | sort -uVr); do
  if echo "$PROBE" | xcrun swiftc -typecheck -sdk "$sdk" - 2>/dev/null; then
    echo "$sdk"
    exit 0
  fi
done
echo "No installed macOS SDK builds SwiftUI with this toolchain." >&2
exit 1
