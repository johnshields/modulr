# modulr
# Installs the Modulr macOS release through Homebrew.

cask "modulr" do
  version "1.0.19"
  sha256 "9087f978aeba89c1a8ee81a3487c2db04246449859abe83bc2b01dbcdcf7d94e"

  url "https://github.com/johnshields/modulr/releases/download/v#{version}/Modulr-#{version}.dmg"
  name "Modulr"
  desc "Open-source DJ toolkit for library cleanup, audio analysis and mix recording"
  homepage "https://github.com/johnshields/modulr"

  depends_on arch: :arm64
  depends_on formula: "ffmpeg"
  depends_on formula: "python@3.14"
  depends_on macos: :sonoma

  app "Modulr.app"

  zap trash: [
    "~/Library/Preferences/com.fromlost.modulr.plist",
    "~/Library/Saved Application State/com.fromlost.modulr.savedState",
  ]
end
