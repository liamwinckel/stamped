# Stamped for iOS

Stamped is now an iPhone app: the Stamped web app inside a native shell (same approach as
Lull and Bars), with native features the home-screen version couldn't have.
`Stamped/Web/index.html` is an exact copy of the GitHub Pages version; it switches the
native features on when it detects the app.

## Run it on your iPhone
1. Unzip into `~/Documents/Apps` and open `stamped-ios/Stamped.xcodeproj`.
2. Click the **Stamped** project → **Stamped** target → **Signing & Capabilities**.
   Tick **Automatically manage signing** and pick your paid developer team.
   Bundle ID: `com.liamwinckel.stamped` (change it here if you like).
3. Plug in your iPhone (or use Wi-Fi debugging), pick it as the run destination, press **Run** (⌘R).
4. First run on a new device: if iOS says the developer isn't trusted, go to
   Settings › General › VPN & Device Management and trust your developer profile.

## What the iPhone app adds
- **Location that knows where you are.** "Use my location" names the actual town via
  Apple Maps data, not just the 588 built-in places.
- **Arrival suggestions.** Open the app somewhere new and a banner says "You're in Lisbon —
  tap to stamp it." Once per place, never at home. Toggle in Settings › Feel.
  It only uses location after you've allowed it once (no surprise prompts).
- **Easier shared books.** Shared passports and backups are `.stamped` files. Your friend
  taps the file in Messages or AirDrop, chooses Stamped, and the book joins and merges.
  No "Join a shared passport" step.
- **Automatic backup.** After every change, a copy is saved to Files › On My iPhone ›
  Stamped (with yesterday's copy kept too), and it's included in your iPhone backups.
  If the app ever starts empty, it offers to restore it.
- **Share sheet** for stamp images and backups, **real haptics**, a status bar that follows the
  theme, offline fonts, navy launch screen, portrait only.

## What to test
1. Add a stamp with **Use my location** (allow location when asked).
2. Settings › Feel › turn on arrival suggestions, close the app, reopen it somewhere
   you haven't stamped this week.
3. Share a book (book name › Share) to yourself by AirDrop or Messages, tap the file,
   choose Stamped.
4. Files app › On My iPhone › Stamped › check "Stamped Backup.stamped" is there.
5. Back up from the old home-screen version (cloud button), then in the app use
   Settings › Restore from iCloud Drive to bring your stamps over.

## Updating the web part
Run `./update-web.sh` (downloads the live version) or `./update-web.sh ~/path/to/stamped`
(copies from a local clone), then rebuild. No Swift changes needed.

## Files
- `AppDelegate.swift`: app and window setup, opening `.stamped` files.
- `WebViewController.swift`: the web view, share sheet, haptics, theme colour, file delivery.
- `LocationProvider.swift`: Core Location plus Apple's geocoder for real place names.
- `AutoBackup.swift`: the automatic copy in Files › On My iPhone › Stamped.
- `BundleSchemeHandler.swift`: serves the bundled files at `stamped://localhost/`.
- `NativeBridge.swift`: JavaScript that connects the page to the native features.
- `Info.plist`: the `.stamped` file type and the Files-app folder.
- `Web/licenses/`: font licences (SIL OFL and Apache), required when bundling the fonts.
