# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.31"
  sha256 "287e7c850178367b83b5cc44cc3cc2971671325c777b307a13111d6ed3abca82"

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
