cask "modulr" do
  version "1.0.10"
  sha256 "8259113212fa15b6bec53566fd90f4794a4cebc79cdc5b9f31412f820a9be932"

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
