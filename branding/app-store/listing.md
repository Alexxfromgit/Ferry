# App Store listing (iPhone)

Apple's limits are in brackets. Don't mention other mobile platforms (App Review guideline
2.3.10); the desktop apps are fine.

## Name (max 30)

Ferry: Private File Transfer

## Subtitle (max 30)

Encrypted, no account or cloud

## Promotional text (max 170, can change without a new version)

Send photos, videos and whole folders straight from your iPhone to any device running Ferry. End-to-end encrypted, with no account and no cloud upload.

## Description (max 4000)

Ferry sends files and folders straight from one device to another, even across the internet. No account and no cloud upload.

HOW IT WORKS
• Choose photos, videos or files, or share them to Ferry from any app with the Share button.
• Ferry makes a ticket: a link and a QR code.
• Send the link however you like, or let someone scan the code. The recipient opens it in Ferry, previews what's inside, and downloads directly from your iPhone.
• Watch each person's progress on the ticket, and the transfer in the Dynamic Island and on the Lock Screen.
• Turn sharing off whenever you want to stop access.

RECEIVING
• Scan the QR code on the sender's screen, paste a link, or open a .ferry ticket file.
• See the file names and sizes before you download.
• Received files are saved in the Files app, under On My iPhone › Ferry.
• Downloads can carry on in the background, and interrupted ones resume where they stopped.

PRIVATE BY DESIGN
• Transfers are end-to-end encrypted between the two devices.
• Every byte is checked against a BLAKE3 hash, so what arrives is exactly what was sent.
• Ferry connects directly when it can. When a network blocks that, an encrypted relay passes the data along, and the relay can't read your files.
• Lock a share with a password. Your iPhone checks it before anyone can download.
• Links name your device and the share, not your IP address (unless relays are turned off). Turn on Hide my IP address, and devices on other networks reach you only through the relay.
• No account, no sign-up, no ads, no analytics.

WORKS WITH YOUR COMPUTER
Ferry is also available for Windows, macOS and Linux. Send from your iPhone to your laptop, from your PC to a friend's iPhone, or between any two devices running Ferry.

GOOD TO KNOW
• iOS pauses apps soon after they leave the screen, so keep Ferry open while someone downloads from your iPhone. The Live Activity shows how long it can keep sharing in the background, and shares come back on as soon as you open Ferry again.
• Treat a link like a key: anyone who has it can download while the share is active, unless the share has a password.

Ferry is free and open source under the GPL-3.0 license, made by Oleksandr Rubtsov.

## Keywords (max 100, comma-separated, no spaces; words in the name and subtitle count already)

send,share,secure,large,video,photos,folder,qr,link,p2p,wifi,relay,desktop,pc,laptop,direct

## What's New (first release)

The first version of Ferry for iPhone.

## Category

Primary: Utilities. Secondary: Productivity.

## URLs

- Support URL: https://ferry.xenvaultinteractive.com/support
- Marketing URL: https://ferry.xenvaultinteractive.com
- Privacy policy URL: https://ferry.xenvaultinteractive.com/privacy

## App Privacy

Answers for App Store Connect → App Privacy. Files never reach a server (they go device to
device, end-to-end encrypted), and Ferry has no account, ads or analytics. What is collected
comes from short links, which are on by default (Settings → Connections), and from discovery:

- **Identifiers → Device ID**: Ferry's device ID, a public key made when Ferry first starts. Our
  short-link service stores it with each short link, and n0's discovery service publishes it
  with the home relay.
- **Other Data**: with each short link, the share's token, the home relay's address, the link's
  expiry and the device's signature over them.

For both: used for **App Functionality** only, **linked to the user** (Apple counts data tied
to a device as linked), and **not used for tracking**. We don't collect IP addresses: the
short-link service's rate limits and Cloudflare see them only to answer the request, and
request logs are off. n0's relays see them to pass the encrypted data along, under n0's own
policies. The privacy policy describes all of this, and how long each item is kept.

## Age rating

**16+.** Ferry isn't made for children. People can receive files of any kind from whoever
sends them a link, and Ferry doesn't filter them. Google Play (IARC) rates it 12+ and the
Microsoft Store 12+ to 14+ by region; 16+ is Apple's nearest tier above those. The
questionnaire alone gives a lower rating, so after answering it, choose the higher age rating
(16+) in App Information → Age Rating. The store then shows 16+, and the content descriptions
still follow the answers.

The questionnaire's answers (check them against its current wording):

- Every content description (violence, mature themes, medical, alcohol and drugs, gambling and
  so on): None. Ferry has no content of its own.
- Unrestricted web access: No. It opens only Ferry links; files open in other apps.
- User-generated content: No. Files go privately from one device to another, chosen by the
  two people; nothing is public, listed or discoverable.
- Messaging and chat: No. Advertising: No. Contests: No. Gambling: No.
- Parental controls and age assurance: No.

## Screenshots

Under **App Previews and Screenshots**, upload each numbered JPEG gallery to its display size.

- [1206 × 2622](screenshots/1206x2622) for iPhone with Dynamic Island (medium display).
- [1320 × 2868](screenshots/1320x2868) for iPhone with Dynamic Island (large display).

The English gallery starts with Send, QR tickets, and Receive Preview, followed by Downloads,
Dynamic Island, the Photos share sheet, and connection settings. The artwork uses native
simulator captures from `scripts/ios-store-screenshots.sh`. See [the release guide](../../docs/RELEASING.md)
for recapture and [Apple’s screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
for accepted sizes.

## Header and search results

In App Store Connect, use **Product Page Information → Header and Search Results** for these files.

- [Product page header](creative-assets/product-page-header-3840x1646.png), 3840 × 1646 PNG.
- [Search results](creative-assets/search-results-3840x2560.jpg), 3840 × 2560 JPEG.

These creative placements appear on iOS and iPadOS 27 or later. Use App Store Connect’s
preview to check both placements before submission. See [Apple’s creative asset specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications).
