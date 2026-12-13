// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Regenerate THIRD_PARTY_NOTICES.md: `node scripts/third-party-notices.mjs` from the repo root.
// Lists every Rust crate in the lock file, every npm package bundled into the app and every
// Android library in the Android app, by license.
//
// The Android list comes from Gradle, so it needs the Android project (app/src-tauri/gen/android)
// and a JDK Gradle accepts (JAVA_HOME). Without them, the Android list already in
// THIRD_PARTY_NOTICES.md is kept.
//
// Release builds run it with --skip-android, and the Third-party notices workflow runs it in
// full on main (see docs/RELEASING.md). With --check, nothing is written: it fails if the file
// differs from what it would write, naming the entries that differ, and if Gradle can't list the
// Android libraries. --skip-android doesn't run Gradle and keeps the Android list already in the
// file.
import { execFileSync, execSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const check = process.argv.includes("--check");
const skipAndroid = process.argv.includes("--skip-android");
// Windows checkouts may have CRLF line endings (.gitattributes has text=auto).
const readNotices = () =>
  existsSync("THIRD_PARTY_NOTICES.md") ? readFileSync("THIRD_PARTY_NOTICES.md", "utf8").replace(/\r\n/g, "\n") : "";

const meta = JSON.parse(
  execSync("cargo metadata --format-version 1 --locked", { maxBuffer: 1 << 28 }).toString(),
);
const ours = new Set(meta.workspace_members);
const byLicense = new Map();
const add = (license, name) => {
  const key = license || "unknown (see the package)";
  if (!byLicense.has(key)) byLicense.set(key, new Set());
  byLicense.get(key).add(name);
};
for (const p of meta.packages) {
  if (!ours.has(p.id)) add(p.license, `${p.name} ${p.version}`);
}

const app = JSON.parse(readFileSync("app/package.json", "utf8"));
for (const name of Object.keys(app.dependencies ?? {})) {
  const pkg = JSON.parse(readFileSync(`app/node_modules/${name}/package.json`, "utf8"));
  add(typeof pkg.license === "string" ? pkg.license : JSON.stringify(pkg.license), `${name} ${pkg.version} (npm)`);
}

const sectionsOf = (groups) =>
  [...groups.entries()]
    .sort((a, b) => b[1].size - a[1].size)
    .map(([license, names]) => `### ${license} (${names.size})\n\n${[...names].sort().join(", ")}\n`)
    .join("\n");
const sections = sectionsOf(byLicense);

// ------------------------------------------------------------------- Android

const ANDROID_HEADING = "## Android libraries";
const androidProject = "app/src-tauri/gen/android";
const gradleCache = join(process.env.GRADLE_USER_HOME ?? join(homedir(), ".gradle"), "caches/modules-2/files-2.1");

/** group:artifact:version of every library in the Play build (a superset of the Direct build). */
function androidLibraries() {
  const cwd = join(process.cwd(), androidProject);
  const args = ["-q", ":app:dependencies", "--configuration", "universalReleaseRuntimeClasspath"];
  // Windows runs the .bat wrapper through cmd.exe; elsewhere the shell script runs directly.
  const [command, commandArgs] =
    process.platform === "win32"
      ? ["cmd.exe", ["/d", "/c", join(cwd, "gradlew.bat"), ...args]]
      : [join(cwd, "gradlew"), args];
  const out = execFileSync(command, commandArgs, {
    cwd,
    env: { ...process.env, ORG_GRADLE_PROJECT_ferryDist: "play" },
    maxBuffer: 1 << 26,
    stdio: ["ignore", "pipe", "pipe"],
  }).toString();
  const found = new Set();
  for (const line of out.split("\n")) {
    const m = line.match(/[+\\]--- ([\w.-]+):([\w.-]+):(\S+)(?: -> (\S+))?/);
    if (!m) continue;
    const version = (m[4] ?? m[3]).replace(/[{}]/g, "").replace(/^strictly /, "");
    found.add(`${m[1]}:${m[2]}:${version}`);
  }
  if (found.size === 0) throw new Error("Gradle listed no Android libraries");
  return [...found];
}

function pomOf(group, artifact, version) {
  const dir = join(gradleCache, group, artifact, version);
  if (!existsSync(dir)) return null;
  for (const hash of readdirSync(dir)) {
    const pom = join(dir, hash, `${artifact}-${version}.pom`);
    if (existsSync(pom)) return readFileSync(pom, "utf8");
  }
  return null;
}

/** License names from a POM, following parent POMs that declare them instead. */
function pomLicenses(group, artifact, version, depth = 0) {
  const pom = group && artifact && version ? pomOf(group, artifact, version) : null;
  if (!pom) return [];
  const names = [...pom.matchAll(/<license>\s*<name>([^<]+)<\/name>/g)].map((m) => m[1].trim());
  if (names.length || depth > 4) return names;
  const parent = pom.match(/<parent>([\s\S]*?)<\/parent>/)?.[1];
  const tag = (name) => parent?.match(new RegExp(`<${name}>([^<]+)</${name}>`))?.[1].trim();
  return parent ? pomLicenses(tag("groupId"), tag("artifactId"), tag("version"), depth + 1) : [];
}

const LICENSE_NAMES = [
  [/apache.*2/i, "Apache-2.0"],
  [/^(the )?mit( license)?$/i, "MIT"],
  [/bsd.*3|new bsd/i, "BSD-3-Clause"],
];
const normalize = (name) => LICENSE_NAMES.find(([re]) => re.test(name))?.[1] ?? name;

function androidSection() {
  const groups = new Map();
  for (const coords of androidLibraries()) {
    const [group, artifact, version] = coords.split(":");
    const licenses = [...new Set(pomLicenses(group, artifact, version).map(normalize))];
    const key = licenses.length ? licenses.join(" AND ") : "unknown (see the library)";
    if (!groups.has(key)) groups.set(key, new Set());
    groups.get(key).add(`${group}:${artifact} ${version}`);
  }
  return `${ANDROID_HEADING}

The Android app also ships these Java and Kotlin libraries from Maven. The list is for the Google
Play build; the Direct build (GitHub and ferry.xenvaultinteractive.com) has the same ones except
Google Play's in-app updates. Google Play services, ML Kit (the QR code scanner, which runs on
the phone) and Google Play's in-app updates are under Google's own terms, named below. Generated
from Gradle's resolved dependencies and the license each library publishes.

${sectionsOf(groups)}`;
}

/** The Android list already in THIRD_PARTY_NOTICES.md. */
function previousAndroidSection() {
  const previous = readNotices();
  const at = previous.indexOf(ANDROID_HEADING);
  return at >= 0 ? `${previous.slice(at).trimEnd()}\n` : "";
}

let android;
if (skipAndroid) {
  android = previousAndroidSection();
} else {
  try {
    android = androidSection();
  } catch (err) {
    // A check that kept the old Android list would pass without having looked at it.
    if (check) {
      console.error(`can't check the Android libraries: Gradle didn't run (${String(err.message).split("\n")[0]})`);
      process.exit(1);
    }
    android = previousAndroidSection();
    console.warn(`kept the previous Android list (Gradle didn't run: ${String(err.message).split("\n")[0]})`);
  }
}

const notices = `# Third-party notices

Ferry is licensed under the GPL-3.0 (see NOTICE.md). It is built from the open-source
components below, each under its own license. The full license texts are in each package's source
(crates.io / npm / Maven).

## Bundled font

The app ships the **Recursive** typeface (\`@fontsource-variable/recursive\`), © The Recursive
Project Authors, licensed under the **SIL Open Font License 1.1**
(https://openfontlicense.org). The font may be bundled and redistributed with software; it may
not be sold on its own.

## Bundled icons

The Android app draws icons from **Material Symbols** (Rounded), © Google LLC, licensed under
the **Apache License 2.0** (https://www.apache.org/licenses/LICENSE-2.0). Only the paths it
uses are copied into \`app/src/lib/m3/icons.generated.ts\` (by \`app/scripts/gen-m3.ts\`, from the
\`@material-symbols/svg-400\` package).

The iPhone app draws icons inside its pages from **Lucide**, © Lucide Icons and Contributors,
licensed under the **ISC License**. Only the shapes it uses are copied into
\`app/src/lib/ios/icons.generated.ts\` (by \`app/scripts/gen-ios-icons.ts\`, from the
\`lucide-static\` package). The license reads:

> Permission to use, copy, modify, and/or distribute this software for any purpose with or
> without fee is hereby granted, provided that the above copyright notice and this permission
> notice appear in all copies.
>
> THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS
> SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE
> AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
> WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT,
> NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
> PERFORMANCE OF THIS SOFTWARE.

Three of them (download, link, lock) come from **Feather**, which Lucide is derived from:
Copyright (c) 2013-present Cole Bemis, licensed under the **MIT License**:

> Permission is hereby granted, free of charge, to any person obtaining a copy of this software
> and associated documentation files (the "Software"), to deal in the Software without
> restriction, including without limitation the rights to use, copy, modify, merge, publish,
> distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
> Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or
> substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
> BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
> NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
> DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

The iPhone's tab bar draws Apple's SF Symbols through iOS itself; none are bundled.

## Artwork

The app icon (\`app/src-tauri/icons/source.png\`), the .ferry file icon
(\`app/src-tauri/icons/ferry-file-source.png\`) and everything under \`branding/\` (the mascot
scenes, the README banner, and the Google Play graphics and screenshots), along with the app,
installer and website images made from them, are supplied by the project author. They are not
covered by Ferry's GPL-3.0 license or the licenses below (see TRADEMARKS.md).

## Libraries by license

Generated by \`scripts/third-party-notices.mjs\` from \`Cargo.lock\` and the app's runtime npm
dependencies (build-only tools are not shipped). An entry like "MIT OR Apache-2.0" means either
license may be chosen.

${sections}${android ? `\n${android}` : ""}`;

/** Every listed library, with the license it's listed under. */
function entries(text) {
  const found = new Map();
  let license;
  for (const line of text.split("\n")) {
    if (line.startsWith("### ")) {
      license = line.slice(4).replace(/ \(\d+\)$/, "");
    } else if (license && line.trim()) {
      for (const name of line.split(", ")) found.set(name, license);
      license = undefined;
    }
  }
  return found;
}

if (!check) {
  writeFileSync("THIRD_PARTY_NOTICES.md", notices);
  console.log(`wrote THIRD_PARTY_NOTICES.md (${byLicense.size} license groups${android ? ", Android libraries included" : ""})`);
} else {
  const current = readNotices();
  if (current === notices) {
    console.log(`THIRD_PARTY_NOTICES.md is up to date${skipAndroid ? " (the Android list wasn't checked)" : ""}`);
  } else {
    const want = entries(notices);
    const have = entries(current);
    const changes = [];
    for (const [name, license] of want) {
      if (!have.has(name)) changes.push(`  missing: ${name} (${license})`);
      else if (have.get(name) !== license) changes.push(`  license changed: ${name}: ${have.get(name)} -> ${license}`);
    }
    for (const name of have.keys()) if (!want.has(name)) changes.push(`  no longer used: ${name}`);
    // In GitHub Actions, the first line also shows as an annotation on the run.
    const annotation = process.env.GITHUB_ACTIONS ? "::error file=THIRD_PARTY_NOTICES.md::" : "";
    console.error(
      `${annotation}THIRD_PARTY_NOTICES.md is out of date: run \`node scripts/third-party-notices.mjs\` and commit the result.\n` +
        (changes.length ? changes.join("\n") : "  The lists match; the text around them differs."),
    );
    process.exitCode = 1;
  }
}
