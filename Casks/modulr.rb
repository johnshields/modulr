cask "modulr" do
  version "1.0"
  sha256 "dac5a4fcf14b91678f5f71754163634acff7b63bff2a06ba4020d5fe855b3a24"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "DJ track analyzer and library manager"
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
