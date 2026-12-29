# BetterChrome for iPhone and iPad

BetterChrome for Android, rebuilt for iOS 17 and later, as an IPA that is sideloaded with SideStore, AltStore or
Sideloadly. A free Apple ID signs it for seven days at a time.

The same: 85,000 blocked hosts with a count per page, burner tabs, clean links, HTTPS first, reader, color picker, font
inspector, `!g cats`, bookmarks and history on the phone only, background sound.

## What differs

- **Engine: WebKit.** iOS has no other for a sideloaded app.
- **The block list is compiled by WebKit** the first time the app opens, and pages wait for it. The list is kept as names
  (`App/Resources/hosts.z`), because WebKit's rules need them; `tools/refresh-hosts.sh` renews it.
- **The count** comes through a WebKit call that Apple's public headers leave out. If an iOS version drops it, blocking
  goes on and the count stays at zero.
- **Third-party cookies** have no switch: WebKit always blocks them.
- **Global Privacy Control:** scripts see it on every page. The header goes only with addresses opened from the app itself,
  not with links in a page.
- **Not there:** darkening light pages, gamepad control, agent access over USB, home screen shortcuts, and the choice as
  default browser, which Apple grants only to apps it signs.

## Build

On a Mac with Xcode 26 and XcodeGen: `xcodegen generate`, then as in `.github/workflows/ios.yml`,
which also uses the app in a simulator. `swift test --package-path ShieldCore` checks the address and list rules, on Linux too.
