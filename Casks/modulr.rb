cask "modulr" do
  version "1.0.3"
  sha256 "82018690944b7554a6021906e679e0b2dc936f36eeb04e7f4e1dbaca0a7dca5c"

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
