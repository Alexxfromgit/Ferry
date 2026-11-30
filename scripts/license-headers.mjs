// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//
// Checks that every tracked source file starts with Ferry's license header, as GPL-3.0 section 7
// asks for files with additional terms: `node scripts/license-headers.mjs` from the repo root.
// `--fix` adds the header to files that lack it (after a shebang or swift-tools-version line).
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { extname } from "node:path";

const SPDX = "SPDX-License-Identifier: GPL-3.0-only";
const COPYRIGHT =
  "Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.";

const slash = (line) => `// ${line}`;
const hash = (line) => `# ${line}`;
const html = (line) => `<!-- ${line} -->`;
const STYLES = {
  ".rs": slash, ".ts": slash, ".js": slash, ".mjs": slash, ".kt": slash, ".kts": slash,
  ".swift": slash,
  ".sh": hash, ".py": hash, ".ps1": hash,
  ".svelte": html,
};

const files = execFileSync("git", ["ls-files", "-z"], { encoding: "utf8" })
  .split("\0")
  .filter((file) => file && STYLES[extname(file)] && !file.endsWith(".d.ts"));

const fix = process.argv.includes("--fix");
const missing = [];
for (const file of files) {
  const text = readFileSync(file, "utf8");
  if (text.split(/\r?\n/, 4).some((line) => line.includes(SPDX))) continue;
  missing.push(file);
  if (!fix) continue;
  const eol = text.includes("\r\n") ? "\r\n" : "\n";
  const header = [SPDX, COPYRIGHT].map(STYLES[extname(file)]).join(eol) + eol;
  // A shebang, or Swift's tools version (which SwiftPM reads from the first line), stays first.
  const first = text.startsWith("#!") || text.startsWith("// swift-tools-version");
  const shebang = first ? text.slice(0, text.indexOf("\n") + 1) : "";
  writeFileSync(file, shebang + header + text.slice(shebang.length));
}

if (missing.length === 0) {
  console.log(`license headers: all ${files.length} source files have one`);
} else if (fix) {
  console.log(`license headers: added to ${missing.length} files`);
} else {
  console.error(`license headers missing in:\n  ${missing.join("\n  ")}`);
  console.error("Run `node scripts/license-headers.mjs --fix` to add them.");
  process.exit(1);
}
