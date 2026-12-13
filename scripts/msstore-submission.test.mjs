// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// node --test "scripts/*.test.mjs"
import assert from "node:assert/strict";
import test from "node:test";
import {
  FALLBACK_NOTES,
  RELEASE_NOTES_LIMIT,
  bundleName,
  parseSubmission,
  prepareSubmission,
  releaseNotes,
} from "./msstore-submission.mjs";

const link = (n) => `([#${n}](https://github.com/Alexxfromgit/Ferry/issues/${n})) ([abc${n}](https://github.com/Alexxfromgit/Ferry/commit/abc${n}))`;
const CHANGELOG = `# Changelog

## [0.6.2](https://github.com/Alexxfromgit/Ferry/compare/v0.6.1...v0.6.2) (2026-12-13)


### Bug Fixes

* **release:** pass --noCommit to msstore as one argument ${link(98)}

## [0.6.0](https://github.com/Alexxfromgit/Ferry/compare/v0.5.0...v0.6.0) (2026-12-13)


### Features

* **ios:** add privacy manifests to the app and its extensions ${link(72)}
* open Ferry as a tray panel on **Windows** ${link(29)}


### Bug Fixes

* keep the Play service account's email out of CI logs ${link(78)}
* **windows:** receive a share again after its saved files are deleted ${link(73)}


### Dependencies

* bump anyhow from 1.0.104 to 1.0.105 ${link(32)}

## [0.5.0](https://github.com/Alexxfromgit/Ferry/compare/v0.4.0...v0.5.0) (2026-12-04)


### Documentation

* relicense Ferry under GPL-3.0-only ${link(42)}

## 0.1.0

* First release.
`;

test("What's new keeps this version's user-facing entries as plain text", () => {
  assert.equal(
    releaseNotes(CHANGELOG, "0.6.0"),
    [
      "Features",
      "• Open Ferry as a tray panel on Windows",
      "",
      "Bug Fixes",
      "• Keep the Play service account's email out of CI logs",
      "• Receive a share again after its saved files are deleted",
    ].join("\n"),
  );
});

test("What's new falls back when only internal changes remain", () => {
  assert.equal(releaseNotes(CHANGELOG, "0.6.2"), FALLBACK_NOTES);
  assert.equal(releaseNotes(CHANGELOG, "0.5.0"), FALLBACK_NOTES);
  assert.equal(releaseNotes(CHANGELOG.replace(/\n/g, "\r\n"), "0.6.2"), FALLBACK_NOTES);
});

test("What's new needs this version's section, never another one's", () => {
  assert.throws(() => releaseNotes(CHANGELOG, "0.6.3"), /no section for 0\.6\.3/);
  assert.throws(() => releaseNotes(CHANGELOG, "0.6"), /no section/);
});

test("What's new fits Partner Center's limit", () => {
  const entries = Array.from({ length: 60 }, (_, i) => `* fix number ${i} with a long enough description to add up ${link(i)}`);
  const notes = releaseNotes(`## [1.0.0](x) (2027-01-01)\n\n### Bug Fixes\n\n${entries.join("\n")}\n`, "1.0.0");
  assert.ok(notes.length <= RELEASE_NOTES_LIMIT, `${notes.length} characters`);
  assert.match(notes, /^Bug Fixes\n• Fix number 0 /);
  assert.doesNotMatch(notes, /number 59/);
});

test("bundle names come from x.y.z versions only", () => {
  assert.equal(bundleName("0.6.3"), "Ferry-0.6.3-windows.msixupload");
  assert.throws(() => bundleName("v0.6.3"));
  assert.throws(() => bundleName(undefined));
});

const NOTES = "Bug Fixes\n• Something";
const OURS = "Ferry-0.6.3-windows.msixupload";
const OLD = "Ferry-0.5.0-windows.msixupload";
function submission(packages) {
  return {
    Id: "1152921505700000000",
    TargetPublishMode: "Manual",
    ApplicationPackages: packages.map(([FileName, FileStatus]) => ({ FileName, FileStatus, Version: "x" })),
    Listings: {
      "en-us": { BaseListing: { Title: "Ferry: Private File Transfer", ReleaseNotes: "Old notes" }, Platforms: {} },
      de: { BaseListing: { Title: "Ferry" } },
    },
  };
}

test("a draft with only this release's bundle gets its notes and publishes on certification", () => {
  const input = submission([[OURS, "PendingUpload"]]);
  const out = prepareSubmission(input, { fileName: OURS, notes: NOTES });
  assert.equal(out.TargetPublishMode, "Immediate");
  assert.equal(out.Listings["en-us"].BaseListing.ReleaseNotes, NOTES);
  assert.equal(out.Listings.de.BaseListing.ReleaseNotes, NOTES);
  assert.equal(out.Listings["en-us"].BaseListing.Title, "Ferry: Private File Transfer");
  assert.equal(input.Listings["en-us"].BaseListing.ReleaseNotes, "Old notes", "the input is left as it was");
});

test("an old package marked for deletion is fine", () => {
  const out = prepareSubmission(submission([[OLD, "PendingDelete"], [OURS, "Uploaded"]]), { fileName: OURS, notes: NOTES });
  assert.equal(out.ApplicationPackages.length, 2);
});

test("a draft that would keep 0.5.0 is refused", () => {
  assert.throws(
    () => prepareSubmission(submission([[OLD, "Uploaded"], [OURS, "PendingUpload"]]), { fileName: OURS, notes: NOTES }),
    /would keep other packages: Ferry-0\.5\.0-windows\.msixupload \(Uploaded\)/,
  );
  assert.throws(
    () => prepareSubmission(submission([[OLD, "None"], [OURS, "PendingUpload"]]), { fileName: OURS, notes: NOTES }),
    /would keep other packages/,
  );
});

test("a draft without this release's bundle is refused", () => {
  assert.throws(() => prepareSubmission(submission([[OLD, "Uploaded"]]), { fileName: OURS, notes: NOTES }), /holds it 0 time/);
  assert.throws(() => prepareSubmission(submission([]), { fileName: OURS, notes: NOTES }), /holds it 0 time/);
  assert.throws(
    () => prepareSubmission(submission([[OURS, "Uploaded"], [OURS, "PendingUpload"]]), { fileName: OURS, notes: NOTES }),
    /holds it 2 time/,
  );
  // Already live from an earlier submission, not uploaded by this one.
  assert.throws(() => prepareSubmission(submission([[OURS, "None"]]), { fileName: OURS, notes: NOTES }), /is None in the draft/);
});

test("an unexpected submission shape is refused", () => {
  assert.throws(() => prepareSubmission({ Listings: {} }, { fileName: OURS, notes: NOTES }), /no applicationPackages/);
  assert.throws(
    () => prepareSubmission({ ApplicationPackages: [{ name: OURS }] }, { fileName: OURS, notes: NOTES }),
    /no fileName or fileStatus/,
  );
  assert.throws(
    () => prepareSubmission({ ApplicationPackages: [{ FileName: OURS, FileStatus: "PendingUpload" }] }, { fileName: OURS, notes: NOTES }),
    /no listings/,
  );
  assert.throws(() => prepareSubmission(null, { fileName: OURS, notes: NOTES }), /isn't a JSON object/);
  assert.throws(() => prepareSubmission(submission([[OURS, "PendingUpload"]]), { fileName: OURS, notes: "" }), /No release notes/);
});

test("camelCase submissions keep their case", () => {
  const input = {
    applicationPackages: [{ fileName: OURS, fileStatus: "PendingUpload" }],
    listings: { "en-us": { baseListing: { title: "Ferry" } } },
  };
  const out = prepareSubmission(input, { fileName: OURS, notes: NOTES });
  assert.equal(out.targetPublishMode, "Immediate");
  assert.equal(out.listings["en-us"].baseListing.releaseNotes, NOTES);
  assert.equal(out.TargetPublishMode, undefined);
});

test("msstore output is parsed past anything printed before the JSON", () => {
  assert.deepEqual(parseSubmission('﻿Retrieving submission...\n{"Id":"1","A":{"B":2}}\n'), { Id: "1", A: { B: 2 } });
  assert.throws(() => parseSubmission("Really failed to auth."), /no submission JSON/);
});
