# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.24"
  sha256 "bd797260ca96db6cd7a4ccba96dc98507b5c3210add27fd382267bed9a3299d0"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "Open-source DJ toolkit for library cleanup, audio analysis and mix recording"
  homepage "https://github.com/johnshields/modulr"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
