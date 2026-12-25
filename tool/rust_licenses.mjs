// Collects the licences of the Rust packages inside zentro_engine into
// licenses/rust-crates.txt, which the licence page of the app shows.
// Run after a change of rust/Cargo.lock:  node tool/rust_licenses.mjs
import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const cargo = (...args) => execFileSync("cargo", args, { cwd: join(root, "rust"), encoding: "utf8", maxBuffer: 64 << 20 });
const targets = ["x86_64-pc-windows-msvc", "aarch64-linux-android", "armv7-linux-androideabi", "x86_64-linux-android"];
const used = new Set();
for (const target of targets) {
  for (const line of cargo("tree", "--locked", "-p", "zentro_engine", "-e", "normal", "--target", target, "--prefix", "none", "--format", "{p}").split("\n")) {
    const [name, version] = line.split(" ");
    if (name && !name.startsWith("zentro_")) used.add(`${name} ${version.slice(1)}`);
  }
}
// What may be part of a program under GPL-3.0.
const allowed = new Set(["MIT", "Apache-2.0", "ISC", "BSD-3-Clause", "Zlib", "0BSD", "Unlicense", "Unicode-3.0"]);
const texts = new Map();
for (const p of JSON.parse(cargo("metadata", "--locked", "--format-version", "1")).packages) {
  const name = `${p.name} ${p.version}`;
  if (!used.delete(name)) continue;
  const names = (p.license ?? "").replaceAll("/", " OR ").split(/[ ()]+|\bAND\b|\bOR\b/).filter(Boolean);
  if (names.length === 0 || !names.every((n) => allowed.has(n))) throw new Error(`${name}: licence ${p.license} is not in the list`);
  const folder = dirname(p.manifest_path);
  const files = readdirSync(folder).filter((f) => /^(licen[cs]e|copying|unlicense)/i.test(f) && !/\.(html|spdx)$/i.test(f));
  // Where there is a choice Zentro takes MIT; where all of them apply, all.
  const mit = files.filter((f) => /mit/i.test(f));
  const taken = !p.license.includes(" AND ") && mit.length ? mit : files;
  if (!taken.length) throw new Error(`${name}: no licence text in the package`);
  for (const f of taken) {
    const text = readFileSync(join(folder, f), "utf8").replaceAll("\r\n", "\n").trim();
    texts.set(text, [...(texts.get(text) ?? []), `${name} (${p.license})`]);
  }
}
if (used.size) throw new Error(`not found: ${[...used]}`);
const parts = [...texts].map(([text, names]) => `${[...new Set(names)].join("\n")}\n\n${text}`).sort();
writeFileSync(join(root, "licenses", "rust-crates.txt"), parts.join(`\n\n${"-".repeat(72)}\n\n`) + "\n");
console.log(`${parts.length} texts`);
