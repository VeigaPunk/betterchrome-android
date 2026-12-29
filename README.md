# BetterChrome for Android

A small Android web browser: 0.7 MB, no account, no analytics, no Google Play services.
It is an independent project and is not made by or connected to Google or Chrome.

**[Download BetterChrome 1.0.1](https://github.com/VeigaPunk/betterchrome-android/raw/main/download/betterchrome-browser-1.0.1.apk)** (Android 10 or newer, [checksum](download/betterchrome-browser-1.0.1.apk.sha256))

<img src="screenshots/page.png" width="230" alt="A web page with the address bar at the bottom"> <img src="screenshots/reader.png" width="230" alt="The reader"> <img src="screenshots/color.png" width="230" alt="A picked color in many notations">

## What it does

- **Tracker shield.** Blocks 91,974 known ad and tracker hosts before a request leaves, and counts them per page.
- **Burner tabs.** Each one has its own cookies and storage, erased when it closes.
- **Clean links.** Removes click and campaign identifiers from addresses you open, copy or share.
- **HTTPS first.** Asks before opening a page without encryption.
- **Reader, find, desktop site, print, home screen shortcuts, and bookmarks.**
- **Background sound** when you leave the app or lock the phone.
- **Color picker and font inspector** for any page.
- **Gamepad control**, and an optional switch that lets a computer control the browser over USB debugging. It is off by default.

## Install

1. Download the APK on your phone and open it.
2. Allow installs from your browser or file manager when Android asks.
3. Open BetterChrome. Settings has "Make default browser".

Keep **Android System WebView** up to date in the Play Store. It is the web engine, and burner tabs and the color and font tools need a recent one.

## Check the download

`sha256sum -c betterchrome-browser-1.0.1.apk.sha256` checks the file. Every version is signed with the same certificate, whose SHA-256 is:

```
d9b018a23ea3e9555294030deb70c6bdc00fac460276b70ff4d21e0d029a603f
```

`apksigner verify --print-certs FILE.apk` shows it.

## iPhone and iPad

The code of the iPhone app, how to build it and what differs from Android are in [`ios/`](ios).

## Limits

- No extensions, VPN, passkeys or web push.
- Ads served from a site's own host, such as YouTube's, are not blocked.
- Some sign-in pages, Google's included, may refuse browsers built on WebView.
- WebView tells sites the app's package name, `dev.betterchrome.browser`. Apps can no longer turn that off.
- Burner tabs separate cookies and storage. They do not hide your IP address.
- Tested on Android 10 and Android 17 emulators, not yet on a range of physical phones.

## License

[MIT](LICENSE). Third-party parts and their licenses are in [`licenses/`](licenses) and in the app under Settings, Licenses.
