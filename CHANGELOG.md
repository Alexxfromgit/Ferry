# Changelog

## [0.6.3](https://github.com/Alexxfromgit/Ferry/compare/v0.6.2...v0.6.3) (2026-12-13)


### Bug Fixes

* **release:** commit Store submissions with this release's package and notes ([#100](https://github.com/Alexxfromgit/Ferry/issues/100)) ([b7ade3e](https://github.com/Alexxfromgit/Ferry/commit/b7ade3e033368429f85b6e5e5a47b4fb4b8327e4))

## [0.6.2](https://github.com/Alexxfromgit/Ferry/compare/v0.6.1...v0.6.2) (2026-12-13)


### Bug Fixes

* **release:** pass --noCommit to msstore as one argument ([#98](https://github.com/Alexxfromgit/Ferry/issues/98)) ([946dfb6](https://github.com/Alexxfromgit/Ferry/commit/946dfb64b6c3cad0f5d3e4d0703d37cb8ddfe7ef))

## [0.6.1](https://github.com/Alexxfromgit/Ferry/compare/v0.6.0...v0.6.1) (2026-12-13)


### Bug Fixes

* **release:** stage only Ferry's installers, not Tauri's AppImage tools ([#96](https://github.com/Alexxfromgit/Ferry/issues/96)) ([0eef04a](https://github.com/Alexxfromgit/Ferry/commit/0eef04a7a1e255032c575dd460cb72d1e39a5d90))

## [0.6.0](https://github.com/Alexxfromgit/Ferry/compare/v0.5.0...v0.6.0) (2026-12-13)


### Features

* **ios:** add privacy manifests to the app and its extensions ([#72](https://github.com/Alexxfromgit/Ferry/issues/72)) ([58cd83f](https://github.com/Alexxfromgit/Ferry/commit/58cd83f99310faed604a797c380cec52381a3f55))
* **ios:** open share links in Ferry as universal links ([#71](https://github.com/Alexxfromgit/Ferry/issues/71)) ([4bba379](https://github.com/Alexxfromgit/Ferry/commit/4bba37937e7b44b31112d8c0cc637148ee67a9f0))


### Bug Fixes

* keep the Play service account's email out of CI logs ([#78](https://github.com/Alexxfromgit/Ferry/issues/78)) ([d3039e3](https://github.com/Alexxfromgit/Ferry/commit/d3039e3aedd99b7af28afde9c47ca71c264e23c0))
* receive a share again after its saved files are deleted ([#73](https://github.com/Alexxfromgit/Ferry/issues/73)) ([0583f31](https://github.com/Alexxfromgit/Ferry/commit/0583f31ed0d504ad13600e4f1b6751ce1f5f0cc8))


### Dependencies

* bump cookie from 0.18.2 to 0.18.3 ([#47](https://github.com/Alexxfromgit/Ferry/issues/47)) ([f2078bf](https://github.com/Alexxfromgit/Ferry/commit/f2078bf87c1adc7c45573b1516192c46c0f465c0))
* bump dirs from 6.0.0 to 7.0.0 ([#4](https://github.com/Alexxfromgit/Ferry/issues/4)) ([b2a9c2f](https://github.com/Alexxfromgit/Ferry/commit/b2a9c2fbdab0d99934aa101c112fcb5d8ad02e90))
* bump getrandom from 0.3.4 to 0.4.3 ([#59](https://github.com/Alexxfromgit/Ferry/issues/59)) ([e3e4069](https://github.com/Alexxfromgit/Ferry/commit/e3e4069da74c3b8de3f1bbe7b4087c72a7053603))
* bump iroh to 1.7, iroh-blobs to 0.105, irpc to 1.0 and netwatch to 0.20 ([#86](https://github.com/Alexxfromgit/Ferry/issues/86)) ([5f5b181](https://github.com/Alexxfromgit/Ferry/commit/5f5b181039ba70664abbf70a0f3bcce23994d87a))
* bump rustls from 0.23.46 to 0.23.48 ([#82](https://github.com/Alexxfromgit/Ferry/issues/82)) ([6ded032](https://github.com/Alexxfromgit/Ferry/commit/6ded032f4ab85410de4440c74ed90275a25358fc))
* bump Tauri to 2.13 across npm and Cargo ([#87](https://github.com/Alexxfromgit/Ferry/issues/87)) ([6e76178](https://github.com/Alexxfromgit/Ferry/commit/6e761789366bd4fc0471ce1cc6bc7c2f9affbfa5))
* bump walkdir from 2.5.0 to 2.5.1 ([#58](https://github.com/Alexxfromgit/Ferry/issues/58)) ([cad896f](https://github.com/Alexxfromgit/Ferry/commit/cad896f698ac3ee795edd61ff107c59f92071381))

## [0.5.0](https://github.com/Alexxfromgit/Ferry/compare/v0.4.0...v0.5.0) (2026-12-04)


### Features

* **android:** give the Android app a Material 3 look ([#49](https://github.com/Alexxfromgit/Ferry/issues/49)) ([d569dd9](https://github.com/Alexxfromgit/Ferry/commit/d569dd95806e48358414678cf18c50b14633af3c))
* **ios:** give the iPhone app an iOS 26 look with a Liquid Glass tab bar ([#51](https://github.com/Alexxfromgit/Ferry/issues/51)) ([81277b6](https://github.com/Alexxfromgit/Ferry/commit/81277b63d72f171f8e45bc3d45273e428ed93c96))
* publish the Windows app to the Microsoft Store ([#50](https://github.com/Alexxfromgit/Ferry/issues/50)) ([d2206d2](https://github.com/Alexxfromgit/Ferry/commit/d2206d2119c7796d3017c4dd0081e78a55494d2f))
* tidy Settings and tickets, add developer options and a relay guide ([#48](https://github.com/Alexxfromgit/Ferry/issues/48)) ([4114be9](https://github.com/Alexxfromgit/Ferry/commit/4114be9b49c52d66176de91be01d1b5a227b3613))


### Bug Fixes

* **android:** don't crash when a transfer ends as it starts ([#60](https://github.com/Alexxfromgit/Ferry/issues/60)) ([2324951](https://github.com/Alexxfromgit/Ferry/commit/2324951ceef8d17190d4b2af88bdda071807cf14))
* read out every toast to screen readers ([#53](https://github.com/Alexxfromgit/Ferry/issues/53)) ([6ee81b7](https://github.com/Alexxfromgit/Ferry/commit/6ee81b7cf31b3496dfc280f8cf80d1f72a624625))
* **release:** fix the Mac and iPhone release builds ([#43](https://github.com/Alexxfromgit/Ferry/issues/43)) ([85e9190](https://github.com/Alexxfromgit/Ferry/commit/85e9190bad7c14087f3672416db073521303b941))

## [0.4.0](https://github.com/Alexxfromgit/Ferry/compare/v0.3.0...v0.4.0) (2026-11-30)


### ⚠ BREAKING CHANGES

* Ferry is now licensed under GPL-3.0-only with additional terms (NOTICE.md); versions up to and including 0.3.0 remain available under MIT.

### Features

* add a branded startup splash on Android and desktop ([#26](https://github.com/Alexxfromgit/Ferry/issues/26)) ([abbe61b](https://github.com/Alexxfromgit/Ferry/commit/abbe61bcc785d7426e998b254550481e276222af))
* add the iPhone app ([#41](https://github.com/Alexxfromgit/Ferry/issues/41)) ([c3f82c7](https://github.com/Alexxfromgit/Ferry/commit/c3f82c711e60eb9e8c51d3146fa5c47c443481a1))
* hide my IP address ([#30](https://github.com/Alexxfromgit/Ferry/issues/30)) ([4ea86a2](https://github.com/Alexxfromgit/Ferry/commit/4ea86a26f45537e50626697633ca1b1f22f1bb07))
* hide the mascot artwork by default ([#24](https://github.com/Alexxfromgit/Ferry/issues/24)) ([f750c70](https://github.com/Alexxfromgit/Ferry/commit/f750c7063db79541486a4738295ec6ad67f29915))
* lock shares with passwords and keep IP addresses out of links ([#25](https://github.com/Alexxfromgit/Ferry/issues/25)) ([0857b01](https://github.com/Alexxfromgit/Ferry/commit/0857b01154645ad4055be1fea0a49898e1099207))
* open Ferry as a tray panel on Windows ([#29](https://github.com/Alexxfromgit/Ferry/issues/29)) ([435fc7b](https://github.com/Alexxfromgit/Ferry/commit/435fc7b74f9b76fbc1db220b692c81bc3525b988))
* short share links through Ferry's link service ([#28](https://github.com/Alexxfromgit/Ferry/issues/28)) ([ab3085c](https://github.com/Alexxfromgit/Ferry/commit/ab3085c55b2079a355187e828642aa10fc78e8d2))


### Bug Fixes

* **android:** don't require a camera, so Play offers Ferry without one ([#39](https://github.com/Alexxfromgit/Ferry/issues/39)) ([9db0b58](https://github.com/Alexxfromgit/Ferry/commit/9db0b58b381f1db70ab2ff7c284349869c347c24))


### Dependencies

* bump anyhow from 1.0.104 to 1.0.105 ([#32](https://github.com/Alexxfromgit/Ferry/issues/32)) ([5ae2af0](https://github.com/Alexxfromgit/Ferry/commit/5ae2af0e2b81fd1d4c91d13a49a69f589e14e38e))
* bump clap from 4.6.7 to 4.6.9 ([#36](https://github.com/Alexxfromgit/Ferry/issues/36)) ([28854bc](https://github.com/Alexxfromgit/Ferry/commit/28854bcf42005b0081842388b5cd7267e7b4ac8e))


### Documentation

* relicense Ferry under GPL-3.0-only ([#42](https://github.com/Alexxfromgit/Ferry/issues/42)) ([b06cd17](https://github.com/Alexxfromgit/Ferry/commit/b06cd177277ec5c9921dbdbbe0174384e0e098d7))

## [0.3.0](https://github.com/Alexxfromgit/Ferry/compare/v0.2.0...v0.3.0) (2026-11-15)


### Features

* add the Android app for receiving shares ([#16](https://github.com/Alexxfromgit/Ferry/issues/16)) ([2d22503](https://github.com/Alexxfromgit/Ferry/commit/2d2250381098476d1dc7d9549dc2701c5798c4e6))
* send files from Android phones ([#18](https://github.com/Alexxfromgit/Ferry/issues/18)) ([c363480](https://github.com/Alexxfromgit/Ferry/commit/c3634800f32ce5c59c321d26ca10c46a8cb2e4e8))
* share https links and move to the com.xenvaultinteractive.ferry identifier ([#15](https://github.com/Alexxfromgit/Ferry/issues/15)) ([50282c1](https://github.com/Alexxfromgit/Ferry/commit/50282c187e165812494d3bbdf1ef818533c084fc))

## [0.2.0](https://github.com/Alexxfromgit/Ferry/compare/v0.1.0...v0.2.0) (2026-11-13)


### Features

* add a macOS .pkg installer and sign the app ad hoc ([#9](https://github.com/Alexxfromgit/Ferry/issues/9)) ([41542fb](https://github.com/Alexxfromgit/Ferry/commit/41542fba5a473f2717a5e468b494ba5c440b690e))
* add optional password protection for ticket files ([#5](https://github.com/Alexxfromgit/Ferry/issues/5)) ([9db8823](https://github.com/Alexxfromgit/Ferry/commit/9db8823795c2e7f70a2c6b46f4147ed743fcb570))
* add signed desktop updates ([#11](https://github.com/Alexxfromgit/Ferry/issues/11)) ([96b3d74](https://github.com/Alexxfromgit/Ferry/commit/96b3d74eba2c70c115e169f58335951ad45bd0f5))
* add the mascot artwork to the app and installers ([#12](https://github.com/Alexxfromgit/Ferry/issues/12)) ([6631dac](https://github.com/Alexxfromgit/Ferry/commit/6631dacab0019fe3072a7f8d5a851ca9cd693423))
* introduce Ferry ([3965819](https://github.com/Alexxfromgit/Ferry/commit/396581990cd6ffb9a43523175d8f35c38f40cdea))
* show live transfer stats, add on/off sharing and a compact ticket view ([#13](https://github.com/Alexxfromgit/Ferry/issues/13)) ([2a32a6e](https://github.com/Alexxfromgit/Ferry/commit/2a32a6efa528649aef4ea178e0f7c94b0ef5a8f3))


### Bug Fixes

* show the ticket icon for .ferry files on macOS ([#8](https://github.com/Alexxfromgit/Ferry/issues/8)) ([c1de20c](https://github.com/Alexxfromgit/Ferry/commit/c1de20ce5122f4fc9c6db2030544d1942c193858))
* space and shorten the tab count badges ([#10](https://github.com/Alexxfromgit/Ferry/issues/10)) ([6dc36ae](https://github.com/Alexxfromgit/Ferry/commit/6dc36aefc9bc73c4a88e2e1dc0cdbbc08be50203))

## 0.1.0

- Share files and folders using a Ferry link, a `.ferry` ticket file, or a QR code.
- Preview a share before downloading. Verify file contents and resume interrupted transfers.
- Transfer directly when possible and use an encrypted relay when needed.
- Send and receive from the desktop app or the command line.
