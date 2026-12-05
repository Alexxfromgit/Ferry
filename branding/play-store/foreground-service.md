# Google Play foreground service declaration

Play Console → App content → Foreground service permissions. Ferry's Android app declares
`FOREGROUND_SERVICE_DATA_SYNC` for `TransferService`
(`app/src-tauri/plugins/ferry-mobile/android/src/main/AndroidManifest.xml`).

## Task type

Data sync → **Network processing → Other**. Leave the other boxes unticked.

## Description

Ferry transfers files directly between the user's devices over the network. A user starts a transfer, or turns on sharing so another device can download files from the phone. The foreground service keeps the network connection alive until the transfer finishes or the user turns sharing off, including when the screen is off or the user switches apps. A persistent notification shows what is being transferred, with a button to stop sharing. The service stops as soon as no transfer or share is active.

## Video

Unlisted on YouTube: https://www.youtube.com/watch?v=Jo_k_HDZojY (uploaded as a Short:
https://youtube.com/shorts/Jo_k_HDZojY). Give Play the `watch` link, which opens the normal
player with a seek bar.

Recorded on a Galaxy S22 Ultra (Android 16), with a second phone downloading. About 1:40, with captions burned in.

1. **Receiving.** Open a Ferry link and start a 1.8 GB download, then press Home. The notification shows "Receiving Holiday trip.mp4 · 187 MB of 1.8 GB". Lock the screen, then wake it: the transfer kept going. When it ends, "Download complete" replaces the foreground notification.
2. **Sharing.** Share a file and press Home. The notification shows "Sharing Beach day.mp4 · Waiting for someone to open the link", with **Stop sharing**. Another device downloads from the ticket: "Sending to 1 device · 9.9 MB/s". Tap **Stop sharing**: the notification goes away and the share shows Off.

To record it again: use a file of at least 1.5 GB so the transfer runs long enough to lock the screen. The receiving phone mustn't already have that file: Ferry finds files by their hash and completes such a download at once, without any transfer.

## YouTube details

- **Title:** Ferry for Android – foreground service (dataSync) demo
- **Visibility:** Unlisted (Play's reviewers can't open Private videos)
- **Audience:** Not made for kids
- **Altered content:** No
- **Category:** Science & Technology
- **Comments:** Off

Description:

```
Ferry is an app for sending files directly from one device to another. This video shows how Ferry for Android uses a foreground service of type dataSync (FOREGROUND_SERVICE_DATA_SYNC). It was recorded for the Google Play foreground service declaration.

Part 1 – Receiving a file
• The user opens a Ferry link and starts downloading a 1.8 GB file.
• The user leaves the app. A foreground service keeps the network transfer going and shows its progress in a notification.
• The user locks the screen. The transfer keeps going.
• When the download finishes, the service stops and the notification changes to "Download complete".

Part 2 – Sharing a file
• The user shares a file. While sharing is on, a notification shows it and offers a "Stop sharing" button.
• Another device downloads the file from this phone while Ferry is in the background. The notification shows the transfer and its speed.
• The user taps "Stop sharing". The service stops at once and the notification goes away.

Ferry runs the foreground service only while the user is transferring or sharing files. Both are started by the user, shown in a notification the whole time, and can be stopped at any time.
```

## Good to know

From Android 15, a `dataSync` service may run for about six hours a day. After that, Android stops it, and Ferry turns its shares off and posts a "Ferry stopped sharing" notification (`TransferService.onTimeout`).
