cask "railbar" do
  version :latest
  sha256 :no_check

  url "https://github.com/mosdevstudio/railbar/releases/latest/download/Railbar.dmg"
  name "Railbar"
  desc "Track your SNCF train in real time from the macOS menu bar"
  homepage "https://github.com/mosdevstudio/railbar"

  depends_on macos: ">= :sonoma"

  app "Railbar.app"

  zap trash: [
    "~/Library/Preferences/fr.mosdev.railbar.plist",
  ]
end
