cask "modulr" do
  version "1.0.1"
  sha256 "72fc68679282cf8161373b00e2a0cb00d2db203a23297989e456fd02bcfd9ee1"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "DJ library manager and two-deck player"
  homepage "https://github.com/johnshields/modulr"

  license :mit

  depends_on formula: "ffmpeg"
  depends_on formula: "python@3.14"
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
