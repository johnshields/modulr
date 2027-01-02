# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.33"
  sha256 "5c64c7f5c1ac4022548c8a28c5c155b93bb1ec3da0c467c0669aed91fd58839b"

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
