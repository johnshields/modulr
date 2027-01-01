# build-output
# Shortens build paths and retains labelled progress updates.

BEGIN { root = ENVIRON["PWD"] "/" }

{
    while ((at = index($0, root)) != 0)
        $0 = substr($0, 1, at - 1) substr($0, at + length(root))
    sub(/^Package\.swift: Modulr(-product|DSP): /, "")
    sub(/^Another instance of SwiftPM.*finished execution\.\.\./, "Waiting for SwiftPM...\n")
}

/^[[:space:]]*$/ { next }
/^[[:space:]]*\[[0-9]+[[:space:] ]*\/[[:space:] ]*[0-9]+\][[:space:]]*$/ { next }
/^\[Planning deferred tasks\]$/ { next }
/^ld: warning: search path '\/Library\/Developer\/CommandLineTools\/Developer\/(usr\/lib|Library\/Frameworks)' not found$/ { next }
/(^|\/)vtool warning: code signature will be invalid for \.build\/Modulr\.app\/Contents\/MacOS\/Modulr$/ { next }
/^\.build\/Modulr\.app: replacing existing signature$/ { next }

/^Building for debugging\.\.\.$/ { $0 = "Building Modulr (debug)..." }
/^Building for production\.\.\.$/ { $0 = "Building Modulr (release)..." }
{ print; fflush() }
