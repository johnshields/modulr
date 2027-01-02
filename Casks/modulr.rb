# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.32"
  sha256 "1aa0265a0e4036c6bd69dca7f476f0a5689efb41426a7e3b4a6f7faded5897c9"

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
