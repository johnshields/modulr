# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.34"
  sha256 "0e0a3f8bae208860fac1599075fe262f276cc9086f023c14cd0ca009d63e666e"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "Open-source DJ toolkit to tidy your library, check audio quality and record sets"
  homepage "https://github.com/johnshields/modulr"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
