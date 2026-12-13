// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Prepares the Microsoft Store submission that `msstore publish --noCommit` leaves as a draft.
//
//   node scripts/msstore-submission.mjs prepare --version x.y.z --changelog CHANGELOG.md
//       --in <submission.json> --out <submission-out.json>
//       Release: checks that the draft holds this release's bundle and no other package that would
//       stay published, sets What's new in every listing from this version's CHANGELOG.md section
//       and asks for publishing as soon as certification passes. Any check that fails stops here,
//       before the submission is committed.
//
// <submission.json> is what `msstore submission get <productId>` prints; field names are matched
// whatever their case, and written back in the case they came in.
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

// Partner Center's limit for What's new.
export const RELEASE_NOTES_LIMIT = 1500;
export const FALLBACK_NOTES = "Bug fixes and improvements.";
const ARGUMENT_LIMIT = 24000;
// Changelog sections Store customers care about, in the order they are shown.
const SECTIONS = ["Features", "Bug Fixes", "Performance"];
// Entries for other platforms or for Ferry's own release machinery mean nothing on Windows.
const HIDDEN_SCOPES = new Set(["release", "ci", "build", "deps", "android", "ios", "macos", "linux"]);
// A package is in this submission's upload when it is one of these; old ones must be deleted.
const UPLOAD_STATES = new Set(["pendingupload", "uploaded"]);
const DELETED_STATE = "pendingdelete";

function fail(message) {
  throw new Error(message);
}

export function bundleName(version) {
  if (!/^\d+\.\d+\.\d+$/.test(version ?? "")) fail(`Version ${version} isn't x.y.z`);
  return `Ferry-${version}-windows.msixupload`;
}

// One changelog entry as plain text: no scope, no links to issues and commits, no Markdown.
function plainEntry(text) {
  return text
    .replace(/\s*\(\[[^\]]*\]\([^)]*\)\)/g, "") // ([#98](…)) and ([946dfb6](…))
    .replace(/\[([^\]]*)\]\([^)]*\)/g, "$1") // any other link keeps its text
    .replace(/\*\*|__|`/g, "")
    .trim()
    .replace(/^./, (c) => c.toUpperCase());
}

// The What's new text for `version`, from Release Please's CHANGELOG.md.
export function releaseNotes(changelog, version) {
  const lines = changelog.replace(/\r\n?/g, "\n").split("\n");
  const heading = (line) => line.match(/^## \[?(\d+\.\d+\.\d+)\]?/)?.[1];
  const start = lines.findIndex((line) => heading(line) === version);
  if (start < 0) fail(`CHANGELOG.md has no section for ${version}`);
  const end = lines.findIndex((line, i) => i > start && line.startsWith("## "));
  const entries = new Map(SECTIONS.map((name) => [name, []]));
  let section;
  for (const line of lines.slice(start + 1, end < 0 ? undefined : end)) {
    const title = line.match(/^### (.+)/)?.[1].trim();
    if (title) {
      section = entries.get(title);
      continue;
    }
    const entry = line.match(/^[*-] (.+)/)?.[1];
    if (!section || !entry) continue;
    const scope = entry.match(/^\*\*([^*:]+):\*\*\s*(.*)$/);
    if (scope && HIDDEN_SCOPES.has(scope[1].trim().toLowerCase())) continue;
    section.push(`• ${plainEntry(scope ? scope[2] : entry)}`);
  }
  const blocks = SECTIONS.filter((name) => entries.get(name).length).map((name) => [name, ...entries.get(name)]);
  // Drop whole entries from the end until the text fits.
  for (;;) {
    const text = blocks.map((block) => block.join("\n")).join("\n\n");
    if (!text) return FALLBACK_NOTES;
    if (text.length <= RELEASE_NOTES_LIMIT) return text;
    const last = blocks.at(-1);
    last.pop();
    if (last.length === 1) blocks.pop();
  }
}

// The key of `object` that is `name` whatever its case, or undefined.
function keyOf(object, name) {
  if (!object || typeof object !== "object" || Array.isArray(object)) return undefined;
  return Object.keys(object).find((key) => key.toLowerCase() === name.toLowerCase());
}

// `name` in the case `object` uses: PascalCase if its keys start upper case, camelCase otherwise.
function keyFor(object, name) {
  const existing = keyOf(object, name);
  if (existing) return existing;
  const pascal = Object.keys(object).some((key) => /^[A-Z]/.test(key));
  return pascal ? name[0].toUpperCase() + name.slice(1) : name[0].toLowerCase() + name.slice(1);
}

// The submission's packages as { fileName, status }.
export function packagesOf(submission) {
  const list = submission[keyOf(submission, "applicationPackages")];
  if (!Array.isArray(list)) fail("The submission has no applicationPackages list; its format isn't the expected one");
  return list.map((entry) => {
    const fileName = entry?.[keyOf(entry, "fileName")];
    const status = entry?.[keyOf(entry, "fileStatus")];
    if (typeof fileName !== "string" || typeof status !== "string") {
      fail("A package in the submission has no fileName or fileStatus; its format isn't the expected one");
    }
    return { fileName, status };
  });
}

// Checks that `submission` publishes only `fileName`, then sets What's new and the publish mode.
// Returns a new object; `submission` is left as it was.
export function prepareSubmission(submission, { fileName, notes }) {
  if (!submission || typeof submission !== "object") fail("The submission isn't a JSON object");
  if (!notes) fail("No release notes to set");
  const packages = packagesOf(submission);
  const ours = packages.filter((p) => p.fileName.toLowerCase() === fileName.toLowerCase());
  if (ours.length !== 1) {
    fail(`The draft should hold ${fileName} once, but holds it ${ours.length} time(s): the upload didn't reach the submission`);
  }
  if (!UPLOAD_STATES.has(ours[0].status.toLowerCase())) {
    fail(`${fileName} is ${ours[0].status} in the draft, not uploaded for this submission`);
  }
  const kept = packages.filter((p) => p !== ours[0] && p.status.toLowerCase() !== DELETED_STATE);
  if (kept.length) {
    fail(`The draft would keep other packages: ${kept.map((p) => `${p.fileName} (${p.status})`).join(", ")}`);
  }

  const result = structuredClone(submission);
  const listings = result[keyOf(result, "listings")];
  const languages = listings && typeof listings === "object" ? Object.keys(listings) : [];
  if (!languages.length) fail("The submission has no listings to set What's new in");
  for (const language of languages) {
    const base = listings[language]?.[keyOf(listings[language], "baseListing")];
    if (!base || typeof base !== "object") fail(`The ${language} listing has no baseListing`);
    base[keyFor(base, "releaseNotes")] = notes;
  }
  result[keyFor(result, "targetPublishMode")] = "Immediate";
  return result;
}

// `msstore submission get` output: the JSON object, after anything the CLI printed before it.
export function parseSubmission(text) {
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start < 0 || end < start) fail("msstore printed no submission JSON");
  return JSON.parse(text.slice(start, end + 1));
}

function options(args) {
  const named = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!args[i].startsWith("--") || args[i + 1] === undefined) fail(`Unexpected argument ${args[i]}`);
    named[args[i].slice(2)] = args[i + 1];
  }
  return named;
}

function prepare({ version, changelog, in: input, out }) {
  if (!changelog || !input || !out) fail("prepare needs --version, --changelog, --in and --out");
  const fileName = bundleName(version);
  const notes = releaseNotes(readFileSync(changelog, "utf8"), version);
  const submission = parseSubmission(readFileSync(input, "utf8"));
  console.log("Packages in the draft:");
  for (const p of packagesOf(submission)) console.log(`  ${p.fileName}: ${p.status}`);
  const prepared = prepareSubmission(submission, { fileName, notes });
  console.log(`What's new (${notes.length} characters):\n${notes}`);
  const json = JSON.stringify(prepared);
  // `msstore submission update` takes the JSON as one argument, and a Windows command line holds
  // at most 32767 characters (quotes are escaped on the way, so leave room).
  if (json.length > ARGUMENT_LIMIT) fail(`The submission JSON is ${json.length} characters, too long to pass to msstore`);
  writeFileSync(out, json);
}

function main([command, ...rest]) {
  if (command === "prepare") return prepare(options(rest));
  fail("Usage: msstore-submission.mjs prepare --version x.y.z --changelog <CHANGELOG.md> --in <submission.json> --out <file>");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    main(process.argv.slice(2));
  } catch (err) {
    console.error(`error: ${err.message}`);
    process.exit(1);
  }
}
