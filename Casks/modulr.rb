# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.26"
  sha256 "cdce416db6ddc84841ba0495908a5d0cf05c7d73276b0776b8cc847703cf2f9f"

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
