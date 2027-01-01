# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.28"
  sha256 "28c3744971c19edd31942df9b4786b33a3e7a4a4b06043b23c9d5eb680c67edd"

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
