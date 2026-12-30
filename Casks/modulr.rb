cask "modulr" do
  version "1.0.13"
  sha256 "730d0610bb9de39ed76710eab7e596a2d6b110133588b044c2fcb972679e7f47"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "DJ library manager and two-deck player"
  homepage "https://github.com/johnshields/modulr"

  depends_on formula: "ffmpeg"
  depends_on formula: "python@3.14"
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
