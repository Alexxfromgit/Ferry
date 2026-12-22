# Releasing Ferry

Ferry uses Release Please and GitHub Actions. Feature and fix PRs are squash-merged
with Conventional Commit titles. Release Please opens a PR that updates the changelog,
Cargo workspace and lockfile, npm metadata and lockfile, and Tauri version. Merging it
creates a version tag and draft GitHub release.

The Release workflow builds installers for Windows (x64 and ARM64), Apple silicon and Intel
Macs, and Linux (x64 and ARM64: AppImage, .deb and .rpm), each natively on a GitHub runner of
that architecture. The .deb and .rpm update through the package manager, not in the app. It
runs CI against the tagged source and publishes the draft when all checks and builds pass.
It uploads SHA-256 checksums, GitHub build attestations, and a Tauri update feed with signed
packages for Windows MSI and NSIS and Linux AppImage (x64 and ARM64 each), and both Macs.
Once the [Android setup](#android) is done, the same run also publishes the Android app; once
the [Apple setup](#apple-iphone-and-mac) is done, it signs and notarizes the Mac installers and
uploads the iPhone app to TestFlight. The Windows builds are also packed for the
[Microsoft Store](#microsoft-store-windows).

## Configure automation

Add `RELEASE_TOKEN` as a repository Actions secret. Use a GitHub App installation token
or a repository-scoped fine-grained personal access token with **Contents** and
**Pull requests** read/write permissions. Using a token distinct from `GITHUB_TOKEN`
lets the generated release PR trigger its CI checks. Run **Release** on `main` after adding
the secret to start Release Please.
[Release Please Action](https://github.com/googleapis/release-please-action)

### Third-party notices

`THIRD_PARTY_NOTICES.md` lists every Rust crate, bundled npm package and Android library. The
apps ship it, so what matters is the copy in each release. Nothing checks it on pull requests,
and nobody needs to regenerate it by hand:

- **Releases:** the release builds regenerate the Rust and npm lists before building (`build.sh
  --bundle`, `build.ps1 -Bundle`, and the iOS and Android jobs in `release.yml`). Every installer
  and app lists exactly the dependencies it was built from. The Android list needs Gradle, so
  release builds take it from `main`.
- **`main`:** the **Third-party notices** workflow runs after every push to `main` that changes
  `Cargo.lock`, `app/package.json`, `app/package-lock.json` or a Gradle file, and every Monday.
  It builds the Play app, regenerates the whole file (Android included), and if anything changed,
  opens a `chore: update the third-party notices` pull request from `chore/third-party-notices`
  (or updates the one already open) for you to review and merge. Nothing is merged
  automatically. It uses `RELEASE_TOKEN`; without it, the workflow only warns. Run it by hand
  from the Actions tab at any time.

To regenerate the file locally, run `node scripts/third-party-notices.mjs` (see
CONTRIBUTING.md).

Generate a dedicated Tauri updater key from the repository root after installing
the app dependencies. Use a path outside the repository and keep a secure backup of
the private key and its password.

```sh
npm --prefix app run tauri -- signer generate -w "$HOME/ferry-updater.key"
```

In the repository's **Settings → Secrets and variables → Actions**, set these values.

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `FERRY_UPDATER_PUBLIC_KEY` | Contents of `ferry-updater.key.pub` |
| Secret | `TAURI_SIGNING_PRIVATE_KEY` | Contents of `ferry-updater.key` |
| Secret | `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` | The password chosen when generating the key, if any |

Keep the same signing key for subsequent releases so installed copies can verify updates.
The release workflow embeds the public key in each build and checks that the generated
signatures identify that key and cover the tagged version before publishing `latest.json`.
Local builds can exercise signing by supplying the same environment variables with a test
key. Tauri updater signing is independent of OS code signing.
[Tauri updater](https://v2.tauri.app/plugin/updater/)

## Build a draft release

To ship the initial version from the current source or retry a draft, create or verify
a `vX.Y.Z` tag that matches the version in the source. Create a draft GitHub release for
that existing tag. From **Actions → Release → Run workflow**, keep `main` in the ref
selector and enter the tag in the **tag** field, or run
`gh workflow run release.yml --ref main -f tag=vX.Y.Z`. The workflow from `main` builds
the tagged source and publishes the draft after the checks pass. Run it again with the
same tag if a build fails while the release is still a draft.

For local packaging, run `./build.sh --bundle` or `./build.ps1 -Bundle`.
Use the [macOS smoke test](../CONTRIBUTING.md#macos-smoke-test) to check file
associations, links, the menu bar item, and transfers on a real Mac.

## Verifying downloads

Compare your installer hash with the matching entry in `SHA256SUMS.txt`.

```powershell
Get-FileHash -Algorithm SHA256 ./Ferry-0.1.0-windows-x64.exe
```

```sh
shasum -a 256 Ferry-0.1.0-macos-arm64.dmg
gh attestation verify Ferry-0.1.0-macos-arm64.dmg --repo Alexxfromgit/Ferry
```

The Android APK isn't on the GitHub release; its SHA-256 is in
`https://downloads.xenvaultinteractive.com/ferry/android/latest.json`, and the attestation
check works the same way. To check who signed it, compare the SHA-256 digest that
`apksigner verify --print-certs Ferry-0.3.0-android.apk` prints with the Direct certificate
fingerprint published on ferry.xenvaultinteractive.com.

```sh
gh attestation verify Ferry-0.3.0-android.apk --repo Alexxfromgit/Ferry
```

## Android

The Android app ships in two channels built from the same project (see
[CONTRIBUTING](../CONTRIBUTING.md#android)). Neither goes on the GitHub release.

| | Direct | Google Play |
| --- | --- | --- |
| Package | `com.xenvaultinteractive.ferry.direct` | `com.xenvaultinteractive.ferry` |
| Published as | APK on `downloads.xenvaultinteractive.com` (Cloudflare R2) | Bundle on the closed testing track |
| Signed with | The Direct key, which you keep | Your upload key; Google re-signs with the app signing key |
| Updates | Installed copies read `ferry/android/latest.json` | Google Play |

The Release workflow's Android jobs run only when the variable `FERRY_DIRECT_CERT_SHA256` is
set. Until then, releases ship the desktop app alone. With it set:

1. **Android** picks the build number, then builds the Direct APK (arm64 and armv7) and the Play
   bundle (arm64, armv7 and x86_64) from the tag. It checks the APK's package, version, build
   number, signer and that it isn't debuggable.
2. After the GitHub release is published, **Publish Android (Direct)** uploads the APK to
   `ferry/android/releases/<build>/Ferry-X.Y.Z-android.apk`. It checks the APK downloads
   intact from the public host and attests it, and only then replaces `ferry/android/latest.json`.
   It never replaces the feed with an older build, and does nothing if this build is already
   live.
3. **Publish Android (Google Play)** uploads the bundle and its R8 mapping file to the closed
   testing track (`alpha` in the API), named like `0.3.0 (4)`. Testers come from the track's
   email lists or Google Groups in Play Console. Promote it to open testing or production there.

**Build numbers.** Android's `versionCode` is a plain counter that both channels share: each
release builds with one more than the highest build already released on Google Play (any
track, drafts included) or in the Direct feed. Every release adds one, whether the version
went from 0.3.0 to 0.3.1 or a release was rebuilt without a version change. Ferry's first
Google Play upload was build 2000 (Tauri's number for 0.2.0) and Google Play never goes back,
so Ferry's releases count on from 2001, even when Google Play's history can't be read. Numbers
Google Play took for uploads that were never released are skipped, since it never accepts one
twice. Without `PLAY_SERVICE_ACCOUNT_JSON` a release sees only the Direct feed: if you upload a
build to Google Play by hand that the feed doesn't have, set the `ANDROID_VERSION_CODE_FLOOR`
variable to the highest build in Play Console, and releases count on from there. Users see the
version, such as 0.3.1, except in Google Play's update prompt in the app, which only knows the
build; Play Console shows both. `scripts/android-version-code.mjs` picks the number.

### Create the keys and accounts

Keep the keys in a folder outside the repository. Create every password in your password manager
and save it there straight away. The commands are for PowerShell 7. They use full paths because
.NET methods such as `[IO.File]::ReadAllBytes` don't follow `cd`. `keytool` comes with the JDK
but often isn't on `PATH`, so they call it from `JAVA_HOME`; any JDK works for this.

```powershell
$keys = "$HOME\keys\ferry"
New-Item -ItemType Directory -Force $keys | Out-Null
$keytool = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
```

**Direct signing key.** Create it, then note the `SHA256:` fingerprint the second command prints.

```powershell
& $keytool -genkeypair -v -storetype PKCS12 -keystore "$keys\ferry-direct.p12" -alias ferry-direct -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Ferry, O=Xenvault Interactive"
& $keytool -list -v -keystore "$keys\ferry-direct.p12" -alias ferry-direct | Select-String 'Alias name|SHA256:'
```

PKCS12 keystores use one password for the store and the key. The `-dname` text is public: it's
inside every APK. Back up `ferry-direct.p12` and its password offline as well. **Nothing can
replace this key**: without it Direct users can't update, and have to uninstall and reinstall.

**Play upload key.** Repeat with `-keystore "$keys\ferry-upload.p12" -alias upload`. Play
support can reset a lost or leaked upload key.

**Google Play Console.**

1. Create the app: name Ferry, App, Free.
2. Build the first bundle locally (below) and upload it under **Testing → Internal testing →
   Create release**, keeping the Google-generated app signing key. This first upload sets the
   package name.
3. Under **Test and release → App integrity → App signing**, copy the app signing key's
   SHA-256. The website's `assetlinks.json` needs it along with the Direct fingerprint.
4. Under Android developer verification, register `com.xenvaultinteractive.ferry.direct` with
   the Direct fingerprint, so the APK keeps installing on certified devices.

**Play service account**, for the workflow's uploads.

1. In the Google Cloud console, create a project and enable the **Google Play Android
   Developer API**.
2. **IAM & Admin → Service accounts → Create** an account with no Cloud roles. Under **Keys →
   Add key**, download a JSON key.
3. In Play Console, **Users and permissions → Invite new users**: add the service account's
   email with access to Ferry and the **Release apps to testing tracks** and **View app
   information** permissions. It can take a day to start working.

**Cloudflare R2.**

1. Create a bucket, for example `xenvault-downloads`.
2. Under the bucket's **Settings → Custom Domains**, connect `downloads.xenvaultinteractive.com`.
   Leave the public `r2.dev` URL disabled.
3. Add a CORS policy allowing `GET` and `HEAD` from `https://ferry.xenvaultinteractive.com`,
   for the website's download page.
4. Under **R2 → Manage API tokens**, create an account API token with **Object Read & Write**
   for that bucket only. Copy the access key ID and secret access key.

### Configure GitHub

Create an environment named `android-release` under **Settings → Environments**, and limit its
deployment branches to `main`. The values below go in that environment, so only the Android
release jobs receive them.

Set them with the GitHub CLI. Without `--body`, `gh secret set` prompts for the value, which
keeps passwords out of your shell history.

```powershell
$repo = 'Alexxfromgit/Ferry'
$direct = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$keys\ferry-direct.p12"))
gh secret set ANDROID_DIRECT_KEYSTORE_B64 --env android-release --repo $repo --body $direct
$upload = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$keys\ferry-upload.p12"))
gh secret set ANDROID_UPLOAD_KEYSTORE_B64 --env android-release --repo $repo --body $upload
gh secret set ANDROID_DIRECT_KEYSTORE_PASSWORD --env android-release --repo $repo
gh secret set PLAY_SERVICE_ACCOUNT_JSON --env android-release --repo $repo --body (Get-Content "$keys\play-service-account.json" -Raw)
gh variable set FERRY_DIRECT_CERT_SHA256 --env android-release --repo $repo --body 'AB:CD:…'
```

| Kind | Name | Value |
| --- | --- | --- |
| Secret | `ANDROID_DIRECT_KEYSTORE_B64` | The Direct keystore, base64 |
| Secret | `ANDROID_DIRECT_KEYSTORE_PASSWORD` | Its password |
| Secret | `ANDROID_UPLOAD_KEYSTORE_B64` | The upload keystore, base64 |
| Secret | `ANDROID_UPLOAD_KEYSTORE_PASSWORD` | Its password |
| Secret | `PLAY_SERVICE_ACCOUNT_JSON` | The service account's JSON key |
| Secret | `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | The R2 API token's keys |
| Variable | `R2_ACCOUNT_ID` | Your Cloudflare account ID: 32 hex characters, also the first part of the bucket's S3 API URL |
| Variable | `R2_BUCKET` | The bucket name |
| Variable | `FERRY_DIRECT_CERT_SHA256` | The Direct fingerprint; setting it turns the Android jobs on |
| Variable | `ANDROID_VERSION_CODE_FLOOR` | Optional. The highest build in Play Console when the Direct feed is behind it and releases can't read Google Play (no `PLAY_SERVICE_ACCOUNT_JSON`); see "Build numbers" |
| Variable | `PLAY_RELEASE_STATUS` | Optional. `completed` once the app's first review has passed, so closed testers get each build once Google Play has reviewed it. Until then Google Play only accepts `draft` releases, the default |

`ANDROID_DIRECT_KEY_ALIAS` and `ANDROID_UPLOAD_KEY_ALIAS` variables override the default key
aliases, `ferry-direct` and `upload`. Without `PLAY_SERVICE_ACCOUNT_JSON`, the Play job leaves
the bundle in the run's `android-play` artifact for a manual upload. Keep the keystores and the
JSON key backed up in your password manager.

### Check the setup

After setting or changing any of these values, run **Actions → Android release check → Run
workflow** on `main`, or `gh workflow run android-release-check.yml --ref main`. It builds and
publishes nothing. It checks that:

- each keystore opens with its password and alias;
- the Direct key matches `FERRY_DIRECT_CERT_SHA256`;
- R2 accepts a test file and `downloads.xenvaultinteractive.com` serves it (it deletes the file
  afterwards) and allows the website's origin;
- the service account can open an edit on the Play app and read its closed testing track.

A failing step names the value to fix.

### Build a signed bundle or APK locally

The Gradle build reads signing keys from environment variables, or from
`app/src-tauri/gen/android/keystore.properties` (gitignored) with keys such as
`uploadStoreFile`, `uploadStorePassword`, `uploadKeyAlias` and `uploadKeyPassword`. For the
first Play upload, in PowerShell 7 from the repository root, with the JDK 21 and NDK the
[Android build](../CONTRIBUTING.md#android) uses (adjust both paths to your installs):

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-21.0.12'
$env:NDK_HOME = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\ndk" | Sort-Object Name | Select-Object -Last 1 -ExpandProperty FullName
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
$env:ORG_GRADLE_PROJECT_ferryDist = 'play'
$env:ORG_GRADLE_PROJECT_ferryVersionCode = '2001'   # one more than the highest build in Play Console; see "Build numbers" above
$env:ANDROID_UPLOAD_KEYSTORE = "$HOME\keys\ferry\ferry-upload.p12"
$env:ANDROID_UPLOAD_KEY_ALIAS = 'upload'
$env:ANDROID_UPLOAD_KEYSTORE_PASSWORD = Read-Host -MaskInput 'Upload key password'
$env:ANDROID_UPLOAD_KEY_PASSWORD = $env:ANDROID_UPLOAD_KEYSTORE_PASSWORD
npm.cmd --prefix app run tauri android build -- --aab --target aarch64 armv7 x86_64
```

The variables last until you close the PowerShell window.

The bundle is `app/src-tauri/gen/android/app/build/outputs/bundle/universalRelease/app-universal-release.aab`.
For a Direct APK, use `ferryDist = 'direct'`, the `ANDROID_DIRECT_*` variables and
`--apk --target aarch64 armv7`.

## Apple (iPhone and Mac)

| | iPhone | Mac |
| --- | --- | --- |
| Ships through | TestFlight, then the App Store | The GitHub release (DMG and PKG), as before |
| Signed with | Apple Distribution, managed by Apple through the API key | Developer ID Application (app, DMG) and Developer ID Installer (PKG) |
| Apple's check | App Review | Notarization (automatic, minutes) |
| Updates | The App Store | Ferry's own updater |

Both use the team in `tauri.conf.json` (`bundle > iOS > developmentTeam`) and one App Store
Connect API key. Without the Developer ID certificates, Mac installers are still built,
signed ad hoc as before; without the key, the iPhone job does nothing.

### Set up the Apple account

At [developer.apple.com/account](https://developer.apple.com/account):

1. **Identifiers** (iPhone only): the App Group `group.com.xenvaultinteractive.ferry`, then
   the App IDs `com.xenvaultinteractive.ferry.app` (Associated Domains and App Groups),
   `com.xenvaultinteractive.ferry.app.ShareExtension` (App Groups) and
   `com.xenvaultinteractive.ferry.app.LiveActivity` (App Groups). The iPhone app's bundle ID
   ends in `.app` (`tauri.ios.conf.json`); Android and the desktop apps keep
   `com.xenvaultinteractive.ferry`. Xcode's automatic signing
   creates missing ones for development builds; set them up here for releases.
2. **Developer ID certificates** (Mac; only the Account Holder can make them). In Keychain
   Access choose **Certificate Assistant → Request a Certificate From a Certificate
   Authority…** and save the request to disk. Under **Certificates → +** create a **Developer
   ID Application** certificate and a **Developer ID Installer** certificate from it, download
   both and open them. Then in Keychain Access → **My Certificates** select both, choose
   **Export 2 items…** and save `ferry-developer-id.p12` with a strong password. Keep that file
   and its password out of the repository; there is a limit on how many Developer ID
   certificates an account can have.
3. **App Store Connect app record** (iPhone): **Apps → + → New App**, platform iOS, bundle ID
   `com.xenvaultinteractive.ferry.app`, SKU `ferry-ios`.
4. **API key** (both): **Users and Access → Integrations → App Store Connect API → Team Keys**,
   role **Admin** (Xcode's cloud signing creates the distribution certificate with it), and
   download the `.p8` file; Apple offers it once. Note the **Key ID** and **Issuer ID**. The same
   key notarizes the Mac installers and uploads the iPhone app.

### Configure GitHub

Create an environment named `apple-release` under **Settings → Environments**, limited to
`main`. In PowerShell, with the files from above:

```powershell
$repo = 'Alexxfromgit/Ferry'
$keys = "$HOME\keys\ferry"
$p12 = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$keys\ferry-developer-id.p12"))
$p8 = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$keys\AuthKey_<KEY ID>.p8"))
gh secret set APPLE_CERTIFICATE_P12_B64 --env apple-release --repo $repo --body $p12
gh secret set APPLE_CERTIFICATE_PASSWORD --env apple-release --repo $repo
gh secret set APPLE_SIGNING_IDENTITY --env apple-release --repo $repo --body 'Developer ID Application: <Name> (<TEAM ID>)'
gh secret set APPLE_INSTALLER_SIGNING_IDENTITY --env apple-release --repo $repo --body 'Developer ID Installer: <Name> (<TEAM ID>)'
gh secret set ASC_API_KEY_P8_B64 --env apple-release --repo $repo --body $p8
gh secret set ASC_KEY_ID --env apple-release --repo $repo --body '<KEY ID>'
gh secret set ASC_ISSUER_ID --env apple-release --repo $repo --body '<ISSUER ID>'
```

`security find-identity -v -p codesigning` and `security find-identity -v -p basic` on the Mac
that made the certificates print the two identity names.

| Kind | Name | Used for |
| --- | --- | --- |
| Secret | `APPLE_CERTIFICATE_P12_B64` | Both Developer ID certificates with their keys, base64 |
| Secret | `APPLE_CERTIFICATE_PASSWORD` | The `.p12` password |
| Secret | `APPLE_SIGNING_IDENTITY` | `Developer ID Application: …`, signs the app and the DMG |
| Secret | `APPLE_INSTALLER_SIGNING_IDENTITY` | `Developer ID Installer: …`, signs the PKG |
| Secret | `ASC_API_KEY_P8_B64` | The App Store Connect API key, base64 |
| Secret | `ASC_KEY_ID`, `ASC_ISSUER_ID` | Its Key ID and Issuer ID |

### Check the setup

After setting or changing any of these secrets, run **Actions → Apple release check → Run
workflow** on `main`, or `gh workflow run apple-release-check.yml --ref main`. It releases
nothing. It checks that the `.p12` opens with its password and holds both Developer ID
identities with their keys under the names in the secrets, signs a small test program and
package with them, has Apple notarize that program with the App Store Connect key, and uses the
key to find the iPhone app and its three bundle IDs (with App Groups) in App Store Connect.
Each failure says which secret or setting to fix.

### What a release does

- **Mac** (the `Installers (macos-…)` jobs): the certificates go into a temporary keychain,
  Tauri signs the app with the hardened runtime and notarizes it, `scripts/macos-pkg.sh`
  signs the package, and the job signs the disk image, notarizes the DMG and the PKG, staples
  the tickets and checks both with `spctl`. The updater archive comes from the notarized app.
- **iPhone** (`iOS (TestFlight)`): Xcode signs automatically with the API key, and the app goes
  to TestFlight with a build number made from the run number and attempt
  (`0.3.0.<run × 100 + attempt>`, so run 57 is `0.3.0.5701` and re-running it gives
  `0.3.0.5702`; both extensions get the same). In App Store Connect add the build to a
  TestFlight group, then submit it for review.

To try Mac signing on your own Mac first, export the same values and build:

```sh
export APPLE_SIGNING_IDENTITY='Developer ID Application: <Name> (<TEAM ID>)'
export APPLE_INSTALLER_SIGNING_IDENTITY='Developer ID Installer: <Name> (<TEAM ID>)'
export APPLE_API_KEY=<KEY ID> APPLE_API_ISSUER=<ISSUER ID> APPLE_API_KEY_PATH=~/keys/AuthKey_<KEY ID>.p8
./build.sh --bundle
spctl -a -vv target/release/bundle/macos/Ferry.app   # source=Notarized Developer ID
```

### Before the first App Store release

- **Universal links.** The website serves
  `https://ferry.xenvaultinteractive.com/.well-known/apple-app-site-association` for
  `LHVCC36XR3.com.xenvaultinteractive.ferry.app`, paths `/s` and `/s/*` (as `application/json`,
  without redirects; `lib/ferry.ts` in the website's repository), and the app's entitlements
  (`project.yml`) declare `applinks:ferry.xenvaultinteractive.com`; the App ID needs Associated
  Domains (step 1 above). Once the website is deployed, Apple's CDN serves the file at
  `https://app-site-association.cdn-apple.com/a/v1/ferry.xenvaultinteractive.com` (it can take
  a day to refresh). Check on an iPhone with a TestFlight build: a share link tapped in Notes or
  Messages opens Ferry at its preview. iOS fetches the file when Ferry is installed or updated,
  so install the build after the website is live. Links typed in Safari's address bar, or tapped
  on the website itself, stay in Safari, as do links after "Open in Safari" (long press → "Open
  in Ferry" turns them back on). Without Ferry, links open the web page, which offers the app.
- **Listing artwork.** [The App Store listing](../branding/app-store/listing.md) gives the upload
  order for the finished 1206×2622 and 1320×2868 iPhone galleries, product page header, and
  search artwork. Run `scripts/ios-store-screenshots.sh` (needs ffmpeg and jq) to recapture the source frames on
  iPhone 17 and iPhone 17 Pro Max simulators with real sample transfers and a 9:41 status bar.
  Use the script’s output as input for the artwork and export the finished galleries as opaque
  JPEGs at the original dimensions.
- **Export compliance.** Ferry brings its own standard encryption (TLS over QUIC through
  rustls), and isn't offered on the App Store in France, which would need an ANSSI declaration.
  So no documentation is required, and `ITSAppUsesNonExemptEncryption` is `NO` in
  `gen/apple/project.yml`; App Store Connect stops asking for each build. In **Pricing and
  Availability**, leave France out. Adding France later means uploading that declaration,
  then setting the key to `YES` with the `ITSEncryptionExportComplianceCode` Apple gives back.
- **App privacy and review.** App Store Connect needs a privacy policy URL and the app privacy
  answers, both in [the listing](../branding/app-store/listing.md#app-privacy). Reviewers can only try receiving with a sender online: keep a share running during
  review and put its link in the review notes.
- **Privacy manifests.** The app and both extensions carry a `PrivacyInfo.xcprivacy` (in their
  folders under `gen/apple`). They give Apple's reasons for the file-date and free-space APIs
  Ferry uses, and the app's lists the data short links send (Device ID and Other Data, for App
  Functionality, linked, no tracking). Keep it in step with the App Privacy answers, and add a
  reason when Ferry starts using another API from Apple's required-reason list.

## Microsoft Store (Windows)

| | Microsoft Store | GitHub release |
| --- | --- | --- |
| Ships as | One `.msixbundle` (x64 and ARM64), sent as an `.msixupload` | MSI and NSIS installers |
| Signed by | Microsoft, when the Store accepts the package | Not signed |
| Updates | The Microsoft Store | Ferry's own updater |

Tauri doesn't build MSIX, so `scripts/msix.ps1` packs the same app the installers hold
(`target/release/ferry-desktop.exe`, as `Ferry.exe`) with
`app/src-tauri/windows/msix/AppxManifest.xml`: the Partner Center identity (product
**Ferry: Private File Transfer**, Store ID `9NJCVQ2RPHTT`), `ferry://` links and `.ferry` files
(which the installers put in the registry; a packaged app's registry writes stay private to
it) and an inbound UDP firewall rule for direct transfers. In the package, Ferry finds its
package identity (`src/msix.rs`): Settings says the Store keeps it up to date, and it doesn't
register links itself. Its data folders are redirected into the package's own storage, kept
apart from an installer copy's, and removed when the app is uninstalled.

### Configure Partner Center and GitHub

1. In Partner Center, **Apps and games → New product → MSIX or PWA app** reserves the name;
   **Product management → Product identity** gives the identity, publisher and publisher
   display name in the manifest. Change the manifest if they ever change.
2. For uploads from CI: **Account settings → Tenants** needs a Microsoft Entra tenant (a
   personal Microsoft account can't be associated: create a user with the **Global
   Administrator** role in the tenant and associate the tenant as that user). Then, under
   **User management → Microsoft Entra applications**, create an application with the
   **Manager** role (any HTTPS reply URL) and add a key. The key lasts at most two years:
   replace `MSSTORE_CLIENT_SECRET` before it expires. The current key was added on
   2026-12-02, so it expires by 2028-12-02 at the latest (Partner Center shows the exact date).
3. Create an environment named `microsoft-store` under **Settings → Environments**:

| Kind | Name | Value |
| --- | --- | --- |
| Secret | `MSSTORE_TENANT_ID` | The application's tenant ID |
| Secret | `MSSTORE_CLIENT_ID` | Its client ID |
| Secret | `MSSTORE_CLIENT_SECRET` | Its key |
| Secret | `MSSTORE_SELLER_ID` | **Account settings → Legal info → Developer → Seller ID** |
| Variable | `MSSTORE_PRODUCT_ID` | The Store ID, `9NJCVQ2RPHTT` |
| Variable | `MSSTORE_SUBMISSION` | Unset or `submit`; see below |

### What a release does

Each `Installers (windows-…)` job also packs its app as `Ferry-<version>-windows-<arch>.msix`. **Publish Windows (Microsoft Store)** bundles both into
`Ferry-<version>-windows.msixupload`, checks that the bundle is this release's (Store version
`(x+1).y.z.0`, holding `Ferry-<version>-windows-x64.msix` and `-arm64.msix`), keeps it as the
run's `msix-store` artifact and, depending on `MSSTORE_SUBMISSION`:

- **unset**: does nothing more; upload the artifact by hand in Partner Center;
- **`submit`**: sends it to the Store with no step left for you. It follows
  [Microsoft's sequence for an update with release notes](https://learn.microsoft.com/windows/apps/publish/msstore-dev-cli/commands#example-publish-an-update-and-roll-it-out-gradually):
  1. `msstore publish --noCommit --replacePackages` replaces any pending submission with a copy
     of the live one, uploads this bundle and marks every other package for deletion;
  2. `scripts/msstore-submission.mjs` reads that draft back and refuses it unless it holds this
     bundle, uploaded by this run, and every other package is marked for deletion. It sets
     **What's new** in every listing language and asks for publishing as soon as
     certification passes;
  3. `msstore submission update`, then `msstore submission publish` commits it: Partner Center
     applies the package and starts certification.

  If any step fails, nothing is committed. A draft may be left in Partner Center; the next
  release replaces it, or delete it there.

`--noCommit` alone isn't a way to review a release first: Partner Center applies an uploaded
package only when the submission is committed, and committing also sends it for certification.
Drafts left by `--noCommit` keep the live submission's package.

**What's new** comes from this version's section of `CHANGELOG.md`, as plain text of at most
1500 characters: its Features, Bug Fixes and Performance entries, without the ones scoped to
other platforms or to Ferry's own build and release (`android`, `ios`, `macos`, `linux`,
`release`, `ci`, `build`, `deps`). A release with none of those says *Bug fixes and
improvements.* Write commit titles for user-facing changes with that in mind.

The Store version of Ferry `x.y.z` is `(x+1).y.z.0`: Ferry 0.4.0 is 1.4.0.0 there (Windows
shows it under **Installed apps**), and 1.0.0 will be 2.0.0.0. MSIX takes four parts, and the
Store needs the first above 0 and the last at 0. The mapping keeps every release newer than the
last; keep it, as the Store won't take a lower version once one is published. CI can only
update an app that has a published submission. The first one, Ferry 0.5.0 (Store 1.5.0.0), went
through in December 2026. Ferry 0.6.0 to 0.6.2 never reached the Store: their drafts kept the
0.5.0 package. Since then `MSSTORE_SUBMISSION` is `submit`.

### The first submission

Make it by hand from a release's `msix-store` artifact (or a local bundle, below): pricing
(free), markets, properties, age ratings, the listing (description, at least one screenshot,
1366×768 or larger, and a privacy policy URL) and, under **Packages**, the `.msixupload`.
Partner Center asks why the app needs `runFullTrust`, a restricted capability; for example: *"A
desktop app built with Tauri. It runs its own networking to send and receive files directly
between devices, and reads and writes the files the user chooses."* In **Notes for
certification**, say that receiving needs a sender online and give the link of a running share.

### Try the package locally

With Developer Mode on (**Settings → System → For developers**) and the Windows SDK installed
(`winget install Microsoft.WindowsSDK.10.0.26100`):

```powershell
./build.ps1                      # target/release/ferry-desktop.exe
pwsh scripts/msix.ps1 -Install   # target/msix/packages/Ferry-<version>-windows-x64.msix, then registers it
pwsh scripts/msix.ps1 -Bundle    # target/msix/Ferry-<version>-windows.msixupload
```

`-Install` registers the unpacked layout for your user, unsigned, as the Store-installed app
would run: Ferry appears in the Start menu, opens `ferry://` links and `.ferry` files, and its
Settings say the Store keeps it up to date. Remove it under **Settings → Apps**. An
installer copy of Ferry and the packaged one share the single-instance lock, so quit one before
starting the other.
