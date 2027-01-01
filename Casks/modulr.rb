# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.23"
  sha256 "6c6acecbc25af9bd8c297163578999223218bb9d0934a820b64643f1be202c12"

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
