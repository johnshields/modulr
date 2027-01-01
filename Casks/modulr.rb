# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.20"
  sha256 "07440a175fe8c8a74e143a7a9a3c14c09e70ad9fa33a1a01669bade01f18704f"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "DJ library manager and two-deck player"
  homepage "https://github.com/johnshields/modulr"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
