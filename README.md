# OwnPass for iOS

The OwnPass iOS application: your vault on your iPhone, for your own OwnPass server.

Status: a preview. The tests of the core pass, but the app has not been tried on an iPhone yet.

## Features

- Log in to your own server, approve the phone with the e-mailed code, two-step verification.
- Search and filter the vault; view, add, edit and delete items of every type, including one-time codes and loyalty
  card barcodes. Everything is encrypted and decrypted on the phone.
- Share items with other accounts after checking their key fingerprint.
- Password, word and sentence generator.
- Locks with the phone and after one minute away. Copied secrets leave the clipboard by themselves.
- Unlock with Face ID or Touch ID.
- AutoFill in Safari and other apps.

Not yet: scanning a setup QR code, offline access in the app, saving a new login from AutoFill, suggestions above the
keyboard. Account recovery, the master password and devices are managed in the web control panel.

## AutoFill

Turn it on in the iPhone settings (the app's Settings screen has a button). iOS runs AutoFill apart from the app, so it
has no session with the server. The app keeps a copy of the vault for it, encrypted as the server stores it, and
AutoFill opens that with Face ID or the master password. It is as old as the last sync. Logging out removes it, and so
does the app when the server ends the session. A phone that is not opened after its session was ended keeps the copy.

## Server setup

The server knows the app by the client id `ios-app`, which needs an OwnPass server newer than 0.2.0. It must use HTTPS
with a certificate that the phone trusts.

## Build

Only the part without a user interface, `Core/`, builds on Linux. Its tests read the shared crypto test vectors from the
[`ownpass/spec`](https://github.com/ownpass/spec) repository, checked out next to this one under the name `docs`.

    ./test.sh

The app needs a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

    xcodegen && open OwnPass.xcodeproj

GitHub Actions tests and builds every push to `master`, starts the app in a simulator, and attaches a screenshot of it
and `ownpass.ipa` to the run:

    gh run download --name ownpass-ipa

## Install

The IPA has no signature of an Apple developer, so an iPhone only takes it after it is signed again.

- [Sideloadly](https://sideloadly.io) or [AltStore](https://altstore.io) on a computer, with a free Apple ID. The app
  stops working after 7 days until it is installed again. Apple does not give free accounts the AutoFill entitlement,
  so expect to test without AutoFill.
- With the paid Apple Developer Program, AutoFill works, and the app can be handed out through TestFlight. The workflow
  does not do that yet.

## Requirements

iOS 17 or newer.

## Credits

The Red Hat fonts and Source Code Pro are licensed under the SIL Open Font License:
[Red Hat](licenses/LICENSE-RedHat.txt), [Source Code Pro](licenses/LICENSE-SourceCodePro.md).
