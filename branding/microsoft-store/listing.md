# Microsoft Store submission

Product **Ferry: Private File Transfer**, Store ID `9NJCVQ2RPHTT`. Partner Center → the app →
the submission's sections, in order. Packages come from a release's `msix-store` artifact; see
docs/RELEASING.md.

## Pricing and availability

- **Markets:** all markets.
- **Visibility:** Public audience; discoverable in the Store.
- **Pricing:** Free. No free trial, no sale pricing.
- **Publish date:** "As soon as possible" (or "Manually" to choose the moment after certification).

## Properties

- **Category:** Utilities & tools. **Subcategory:** File managers (if offered; otherwise none).
- **Privacy policy URL:** the same page as on Google Play (required: Ferry uses the network).
- **Website:** https://github.com/Alexxfromgit/Ferry
- **Support contact info:** https://github.com/Alexxfromgit/Ferry/issues
- **Product declarations:** leave all unchecked except "This app has been tested to meet
  accessibility guidelines" only if it has been. Leave "Customers can install this app to
  alternate drives or removable storage" checked (the default).
- **System requirements:** Minimum: nothing extra. Recommended: nothing extra.

## Age ratings (IARC questionnaire)

Or reuse the IARC certificate ID from Google Play (Play Console → Policy → App content →
Content rating). Answering here:

- **App type:** All Other App Types.
- **Ratings-relevant content in the app package:** No.
- **Users interact or exchange content (text, images, audio):** **Yes**: people send each other
  files of any kind.
- **Shared, user-generated content is the primary source of content:** **Yes**.
- **Public sharing of nudity / of real-world graphic violence:** No: shares are private, person
  to person.
- **Block users, report users, chat moderation:** No (Ferry has none, and no chat).
- **Interactions limited to invited friends only:** **Yes**: only people given a share's link,
  QR code or `.ferry` file (and its password, if set) can open it; there's no public feed.
- **Online content not part of the download:** No.
- **Promotes or sells age-restricted products:** No.
- **Shares precise location, digital purchases, cash rewards or NFTs, web browser or search
  engine, news or educational:** No.
- **Ratings from a ratings board, or physical media:** No.

IARC rates Ferry 12+ to 14+ depending on the region's board (12+ on Google Play), with the
descriptor "Users Interact". Ferry isn't made for children.

## Packages

- Upload `Ferry-<version>-windows.msixupload` (x64 and ARM64 in one bundle). Partner Center
  shows its Store version, one major version above Ferry's (Ferry 0.4.0 is 1.4.0.0).
- **Device families:** Windows 10/11 Desktop only (uncheck Xbox, HoloLens, Team and the rest).
- Let Microsoft decide whether to make the app available to future device families: unchecked.

## Store listing (English (United States))

### Product name

Ferry: Private File Transfer

### Description (max 10000)

Ferry sends files and folders straight from your computer to another device, even across the internet. No account and no cloud upload.

HOW IT WORKS
• Drop files or a folder onto Ferry, or pick them.
• Ferry makes a ticket: a link, a QR code and a .ferry file.
• Send the link however you like, or let someone scan the code with their phone. The recipient opens it in Ferry, previews what's inside, and downloads directly from your PC.
• Turn sharing off whenever you want to stop access.

RECEIVING
• Open a Ferry link, paste it, or double-click a .ferry ticket file.
• See the file names and sizes before you download.
• Interrupted downloads resume where they stopped.

ALWAYS AT HAND
• Ferry lives in the notification area: open its compact panel from the taskbar to share or check transfers without opening a full window.

PRIVATE BY DESIGN
• Transfers are end-to-end encrypted between the two devices.
• Every byte is checked against a BLAKE3 hash, so what arrives is exactly what was sent.
• Ferry connects directly when it can. When a network blocks that, an encrypted relay passes the data along, and the relay can't read your files.
• Lock a share with a password. Your PC checks it before anyone can download.
• Links name your device and the share, not your IP address (unless relays are turned off). Turn on Hide my IP address, and devices on other networks reach you only through the relay.
• No account, no sign-up, no ads, no analytics.

WORKS WITH YOUR PHONE
Ferry is also available for Android, macOS and Linux, and is coming to iPhone. Send from your PC to a friend's phone, from your phone to your laptop, or between any two devices running Ferry.

GOOD TO KNOW
• The sender's device has to be online with sharing on until the download finishes.
• Treat a link like a key: anyone who has it can download while the share is active, unless the share has a password.

Ferry is free and open source under the GPL-3.0 license, made by Oleksandr Rubtsov.

### What's new in this version

Replace it with every submission: a draft from CI copies the last published submission, this
text included. Say what changed on Windows; CHANGELOG.md lists everything.

- 1.5.0.0 (Ferry 0.5.0): First release in the Microsoft Store. Updates now arrive through the Store.

### Product features (up to 20, max 200 each)

- Send files and folders directly to another device, across the internet
- End-to-end encrypted transfers, verified with BLAKE3
- Share by link, QR code or .ferry ticket file
- Preview file names and sizes before downloading
- Password-protect a share
- Resumable downloads
- Hide your IP address behind an encrypted relay
- Works with Ferry on Android, macOS and Linux
- No account, no cloud, no ads, no analytics
- Free and open source (GPL-3.0)

### Short description (optional, max 1000)

Send files straight from your PC, end-to-end encrypted. No account, no cloud.

### Search terms (up to 7, 30 characters together at most per term)

file transfer, send files, share files, peer to peer, encrypted, airdrop alternative, qr code

### Screenshots (Desktop; at least one, 1366×768 or larger, PNG)

- `branding/screenshots/desktop.png` (2360×1664). Caption: "Share files and folders with a link or QR code".
- More from the running Windows app: receiving with the preview, Settings with Hide my IP
  address. `branding/screenshots/tray-panel.png` (840×1360) is too small: the Store wants 1366
  pixels on the long side, so capture the panel larger or place it on a 1366×768 canvas.

### Store logos (optional)

- 1:1 box art 300×300 or larger: `branding/play-store/icon-512.png`.
- Without these, the Store uses the package's logos.

### Copyright and trademark info

Copyright © 2026 Oleksandr Rubtsov

### Additional license terms

Ferry is free software under the GNU General Public License v3.0 with additional terms under section 7. Source and full terms: https://github.com/Alexxfromgit/Ferry/blob/main/NOTICE.md

### Developed by

Oleksandr Rubtsov

## Submission options

### Restricted capabilities (runFullTrust)

A desktop app built with Tauri (Rust and WebView2). It needs full trust to run its own peer-to-peer networking (QUIC over UDP) to send and receive files directly between devices, to read the files the user chooses to share and write the files they receive, and to show its icon in the notification area.

### Notes for certification

Ferry needs no account. To try receiving, a sender must be online: open this link (or paste it into Ferry → Receive), which a test device keeps sharing during review: <paste a live ferry share link here>. To try sending, drop any file onto the Ferry window; Ferry shows a link and QR code that another device running Ferry (Windows, macOS, Linux, Android or iPhone) can open. Ferry keeps running in the notification area when its window or panel closes; right-click its icon and choose Quit Ferry to exit.
