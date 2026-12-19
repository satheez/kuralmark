// Checks the files in shared/ and runs a reference version of the rules both apps follow
// against shared/tests/*.json. The Mac and Windows tests run the same cases.
//   node scripts/check-shared.mjs
//   node scripts/check-shared.mjs --print chunks "some text"   (shows how text is split)
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const load = (p) => JSON.parse(readFileSync(join(root, p), "utf8"));
let failures = 0;
let passed = 0;
const check = (ok, what) => { if (ok) passed++; else { failures++; console.error("✗ " + what); } };
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

const rules = load("shared/text.json");
const engine = load("shared/engine.json");
const en = load("shared/strings/en.json"), ta = load("shared/strings/ta.json");

// ---- Text rules -------------------------------------------------------------

const isMark = (c) => /\p{M}/u.test(c);
const isWordChar = (c) => /[\p{L}\p{N}]/u.test(c);
const STRENGTH = { sentence: 0, line: 1, paragraph: 2, end: 3 };

// Line endings become \n, every other kind of space becomes " ", invisible characters go,
// runs of spaces shrink to one and each line is trimmed.
export function normalize(text) {
  let s = text.replace(/\r\n?/g, "\n").replace(/[\uFEFF\u200B]/g, "");
  s = s.replace(/[\t\u000B\u000C\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]/g, " ");
  return s.split("\n").map((l) => l.replace(/ {2,}/g, " ").trim()).join("\n");
}

function stripBullet(line) {
  const cps = [...line];
  let i = 0;
  for (;;) {
    let j = i;
    while (j < cps.length && rules.bullets.includes(cps[j])) j++;
    if (j === i || j >= cps.length || cps[j] !== " ") break;
    i = j + 1;
  }
  return cps.slice(i).join("");
}

function sentences(line) {
  const cps = [...line];
  const out = [];
  let start = 0;
  for (let i = 0; i < cps.length; i++) {
    if (!rules.terminators.includes(cps[i])) continue;
    let j = i + 1;
    while (j < cps.length && (rules.terminators.includes(cps[j]) || rules.closers.includes(cps[j]))) j++;
    if (j === cps.length || cps[j] === " ") {
      out.push(cps.slice(start, j).join("").trim());
      start = j;
      i = j - 1;
    }
  }
  const rest = cps.slice(start).join("").trim();
  if (rest) out.push(rest);
  return out.filter((s) => s.length > 0);
}

// Cuts a piece longer than maxChunk: after the last , ; or : if there is one, else at the
// last space, else just before maxChunk without separating a vowel sign from its letter.
function splitLong(text) {
  const pieces = [];
  let cps = [...text];
  while (cps.length > rules.maxChunk) {
    const head = cps.slice(0, rules.maxChunk);
    let cut = -1;
    for (let i = head.length - 1; i > 0; i--) if (rules.softBreaks.includes(head[i])) { cut = i + 1; break; }
    if (cut < 0) for (let i = head.length - 1; i > 0; i--) if (head[i] === " ") { cut = i; break; }
    if (cut < 0) { cut = rules.maxChunk; while (cut > 1 && isMark(cps[cut])) cut--; }
    pieces.push(cps.slice(0, cut).join("").trim());
    cps = [...cps.slice(cut).join("").trim()];
  }
  if (cps.length) pieces.push(cps.join(""));
  return pieces;
}

export function chunks(text) {
  const units = [];
  const paragraphs = [];
  let current = [];
  for (const line of normalize(text).split("\n")) {
    if (line === "") { if (current.length) paragraphs.push(current); current = []; }
    else current.push(line);
  }
  if (current.length) paragraphs.push(current);
  paragraphs.forEach((lines, p) => {
    lines.forEach((line, l) => {
      const ss = sentences(stripBullet(line));
      ss.forEach((sentence, s) => {
        const lastSentence = s === ss.length - 1;
        const kind = !lastSentence ? "sentence" : l < lines.length - 1 ? "line" : "paragraph";
        const pieces = splitLong(sentence);
        pieces.forEach((piece, k) => units.push({ text: piece, kind: k === pieces.length - 1 ? kind : "sentence" }));
      });
    });
  });
  const kept = [];
  for (const u of units) {
    if ([...u.text].some(isWordChar)) kept.push({ ...u });
    else if (kept.length && STRENGTH[u.kind] > STRENGTH[kept[kept.length - 1].kind]) kept[kept.length - 1].kind = u.kind;
  }
  const out = [];
  for (const u of kept) {
    const last = out[out.length - 1];
    if (last && last.kind === "sentence") {
      const a = [...last.text].length, b = [...u.text].length;
      if (a < rules.minChunk && a + 1 + b <= rules.maxChunk) {
        last.text += " " + u.text;
        last.kind = u.kind;
        continue;
      }
    }
    out.push({ ...u });
  }
  if (out.length) out[out.length - 1].kind = "end";
  return out.map((c) => ({ text: c.text, pause: rules.pauses[c.kind] }));
}

export function clampSpeed(x) {
  const { min, max, step } = rules.speed;
  if (!Number.isFinite(x)) return rules.speed.default;
  const c = Math.min(max, Math.max(min, x));
  return Math.round(Math.round(c / step) * step * 100) / 100;
}

export function speedLabel(x) {
  return String(clampSpeed(x)) + "×";
}

// Seconds of speech, counting letters, digits and signs but not spaces or punctuation.
export function estimateSeconds(text, speed) {
  const n = [...text].filter((c) => isWordChar(c) || isMark(c)).length;
  if (n === 0) return 0;
  return Math.ceil(n / rules.charsPerSecond / clampSpeed(speed));
}

export function suggestFileName(text) {
  const first = normalize(text).split("\n").map(stripBullet).find((l) => [...l].some(isWordChar)) ?? "";
  const cleaned = [...first].map((c) => (isWordChar(c) || isMark(c) || c === "-" ? c : " ")).join("")
    .replace(/ {2,}/g, " ").trim().replace(/^-+|-+$/g, "").trim();
  let out = "";
  for (const word of cleaned.split(" ").filter(Boolean)) {
    const candidate = out ? out + " " + word : word;
    if ([...candidate].length <= rules.fileName.maxLength) { out = candidate; continue; }
    if (!out) {
      let cut = rules.fileName.maxLength;
      const cps = [...word];
      while (cut > 1 && isMark(cps[cut])) cut--;
      out = cps.slice(0, cut).join("");
    }
    break;
  }
  return out || rules.fileName.fallback;
}

// ---- Voice files ------------------------------------------------------------

// tokens.txt for sherpa-onnx from a Piper voice's .onnx.json: "symbol id" per line, by id.
export function tokensFile(config) {
  const rows = Object.entries(config.phoneme_id_map)
    .filter(([sym, ids]) => Array.isArray(ids) && ids.length > 0 && !/[\r\n]/.test(sym))
    .map(([sym, ids]) => [sym, ids[0]]);
  const cmp = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
  rows.sort((a, b) => a[1] - b[1] || cmp([...a[0]].map((c) => c.codePointAt(0).toString(16).padStart(6, "0")).join(),
    [...b[0]].map((c) => c.codePointAt(0).toString(16).padStart(6, "0")).join()));
  return rows.map(([sym, id]) => `${sym} ${id}\n`).join("");
}

// The model information sherpa-onnx reads to treat a Piper voice as one.
export function voiceMetadata(config) {
  return [
    ["model_type", "vits"],
    ["comment", "piper"],
    ["language", config.language?.name_english ?? "Tamil"],
    ["voice", config.espeak?.voice ?? "ta"],
    ["has_espeak", "1"],
    ["n_speakers", String(config.num_speakers ?? 1)],
    ["sample_rate", String(config.audio?.sample_rate ?? 22050)],
  ];
}

function varint(n) {
  const out = [];
  while (n >= 0x80) { out.push((n & 0x7f) | 0x80); n = Math.floor(n / 128); }
  out.push(n);
  return out;
}

// Bytes to append to an .onnx file so it carries metadata_props (field 14 of ModelProto).
export function metadataBytes(pairs) {
  const out = [];
  for (const [k, v] of pairs) {
    const kb = [...Buffer.from(k, "utf8")], vb = [...Buffer.from(v, "utf8")];
    const entry = [0x0a, ...varint(kb.length), ...kb, 0x12, ...varint(vb.length), ...vb];
    out.push(0x72, ...varint(entry.length), ...entry);
  }
  return Buffer.from(out);
}

// ---- Audio ------------------------------------------------------------------

export function toPcm16(x) {
  const c = Math.min(1, Math.max(-1, x)) * 32767;
  return Math.trunc(c + (c >= 0 ? 0.5 : -0.5));
}

export function silenceSamples(sampleRate, ms) {
  return Math.floor((sampleRate * ms) / 1000);
}

export function upsample2x(x) {
  const out = new Array(x.length * 2);
  for (let i = 0; i < x.length; i++) {
    out[2 * i] = x[i];
    out[2 * i + 1] = i + 1 < x.length ? (x[i] + x[i + 1]) / 2 : x[i];
  }
  return out;
}

export function wavHeader(sampleRate, sampleCount) {
  const b = Buffer.alloc(44);
  const data = sampleCount * 2;
  b.write("RIFF", 0, "ascii"); b.writeUInt32LE(36 + data, 4); b.write("WAVE", 8, "ascii");
  b.write("fmt ", 12, "ascii"); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(sampleRate, 24); b.writeUInt32LE(sampleRate * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write("data", 36, "ascii"); b.writeUInt32LE(data, 40);
  return b;
}

// ---- Download checks ----------------------------------------------------------

export function gitBlobSha1(buf) {
  return createHash("sha1").update(Buffer.concat([Buffer.from(`blob ${buf.length}\0`), buf])).digest("hex");
}

// What a file from the Hugging Face tree listing must hash to.
export function hubExpected(entry) {
  if (entry.lfs && typeof entry.lfs.oid === "string" && entry.lfs.oid.length === 64) return { algorithm: "sha256", value: entry.lfs.oid };
  return { algorithm: "git-sha1", value: entry.oid };
}

// ---- Text read from pictures and PDFs ------------------------------------------

// Tesseract puts U+200C after every Tamil pulli (U+0BCD); it goes. Lines of a paragraph join with a space,
// blank lines (and page breaks) keep paragraphs apart, and spaces, tabs and no-break spaces shrink to one.
export function cleanRecognized(raw) {
  const s = raw.replace(/\r\n?/g, "\n").replace(/\f/g, "\n\n").replace(/\u0BCD\u200C/g, "\u0BCD");
  const paragraphs = [];
  let current = [];
  for (const line of s.split("\n")) {
    const tidy = line.replace(/[ \t\u00A0]+/g, " ").trim();
    if (tidy === "") { if (current.length) paragraphs.push(current.join(" ")); current = []; }
    else current.push(tidy);
  }
  if (current.length) paragraphs.push(current.join(" "));
  return paragraphs.join("\n\n");
}

export function joinPages(pages) {
  return pages.map(cleanRecognized).filter((p) => p !== "").join("\n\n");
}

// Sinhala letters and no Tamil ones: Kuralmark shows such text but can't read it aloud.
export function sinhalaOnly(text) {
  return /[\u0D80-\u0DFF]/u.test(text) && !/[\u0B80-\u0BFF]/u.test(text);
}

// ---- Run --------------------------------------------------------------------

const isMain = process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) run();

function run() {
if (process.argv[2] === "--print") {
  const what = process.argv[3], arg = process.argv.slice(4).join(" ");
  const fns = { chunks, filename: suggestFileName, estimate: (t) => estimateSeconds(t, 1), clean: cleanRecognized };
  console.log(JSON.stringify(fns[what](arg), null, 2));
  process.exit(0);
}

// Strings: both languages have the same keys, and every {placeholder} matches.
for (const k of Object.keys(en)) {
  check(k in ta, `ta.json is missing "${k}"`);
  const ph = (s) => (s.match(/\{[a-z]+\}/g) || []).sort().join();
  if (k in ta) check(ph(en[k]) === ph(ta[k]), `"${k}" has different placeholders in en and ta`);
}
for (const k of Object.keys(ta)) check(k in en, `en.json has no "${k}"`);

// engine.json
check(/^\d+\.\d+\.\d+$/.test(engine.engine.version), "engine version looks like x.y.z");
for (const [id, p] of Object.entries(engine.engine.platforms)) {
  check(p.url.startsWith("https://files.pythonhosted.org/") && p.url.includes(engine.engine.version), `${id} engine comes from PyPI at the pinned version`);
  check(/^[0-9a-f]{64}$/.test(p.sha256), `${id} engine has a SHA-256`);
  check(p.files.some((f) => f.endsWith("/" + engine.engine.library)), `${id} engine includes ${engine.engine.library}`);
}
for (const [id, f] of Object.entries(engine.ffmpeg)) check(f.url.startsWith("https://") && f.sums.startsWith("https://"), `${id} ffmpeg has a link and a checksum link`);
check(/^[0-9a-f]{40}$/.test(engine.espeak.revision) && engine.espeak.files.includes("ta_dict"), "espeak data is pinned and includes ta_dict");
check(engine.voices.filter((v) => v.default).length === 1, "exactly one default voice");
for (const v of engine.voices) {
  check(v.label in en && v.detail in en, `voice ${v.id} has its strings`);
  check(/^[0-9a-f]{40}$/.test(v.revision), `voice ${v.id} is pinned to a revision`);
  check(v.config === v.model + ".json", `voice ${v.id} config sits next to its model`);
}
const ocr = engine.ocr;
check(ocr.data.startsWith("https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/") && ocr.data.includes("{file}"), "text-reading data comes from tessdata_fast");
check(!/\/(main|master)\//.test(ocr.data), "text-reading data is pinned to a tag");
for (const f of ocr.files) {
  check(/^[0-9a-f]{64}$/.test(f.sha256) && f.size > 0, `${f.file} has a SHA-256 and a size`);
  check(f.file === f.language + ".traineddata", `${f.file} is named after its language`);
}
check(ocr.choices.filter((c) => c.default).length === 1, "exactly one default text-reading language");
for (const c of ocr.choices) {
  check(c.label in en, `text-reading choice ${c.id} has its string`);
  for (const lang of c.id.split("+")) check(ocr.files.some((f) => f.language === lang), `text-reading choice ${c.id} has ${lang} data`);
}
check(ocr.dpi >= 150 && ocr.maxSide >= 2000, "text-reading resolution and size limit are set");
check(engine.hub.api.includes("{repo}") && engine.hub.file.includes("{revision}"), "hub links have placeholders");

// Cases
for (const c of load("shared/tests/chunks.json")) {
  const got = chunks(c.text);
  check(same(got, c.chunks), `chunks: ${c.name}\n   got ${JSON.stringify(got)}`);
}
for (const c of load("shared/tests/filenames.json")) {
  const got = suggestFileName(c.text);
  check(got === c.name, `file name for ${JSON.stringify(c.text)}: got ${JSON.stringify(got)}, want ${JSON.stringify(c.name)}`);
}
const sp = load("shared/tests/speed.json");
for (const c of sp.clamp) check(clampSpeed(c[0]) === c[1], `clampSpeed(${c[0]}) = ${clampSpeed(c[0])}, want ${c[1]}`);
for (const c of sp.labels) check(speedLabel(c[0]) === c[1], `speedLabel(${c[0]}) = ${speedLabel(c[0])}`);
for (const c of sp.estimate) check(estimateSeconds(c.text, c.speed) === c.seconds, `estimateSeconds(${JSON.stringify(c.text)}, ${c.speed}) = ${estimateSeconds(c.text, c.speed)}, want ${c.seconds}`);
const voice = load("shared/tests/voice.json");
check(tokensFile(voice.config) === voice.tokens, `tokens file\n   got ${JSON.stringify(tokensFile(voice.config))}`);
check(same(voiceMetadata(voice.config), voice.metadata), `voice metadata: got ${JSON.stringify(voiceMetadata(voice.config))}`);
check(metadataBytes(voice.metadata).toString("hex") === voice.metadataHex, `metadata bytes: got ${metadataBytes(voice.metadata).toString("hex")}`);
const audio = load("shared/tests/audio.json");
for (const c of audio.pcm16) check(toPcm16(c[0]) === c[1], `toPcm16(${c[0]}) = ${toPcm16(c[0])}, want ${c[1]}`);
for (const c of audio.silence) check(silenceSamples(c[0], c[1]) === c[2], `silenceSamples(${c[0]}, ${c[1]})`);
for (const c of audio.upsample) check(same(upsample2x(c.in), c.out), `upsample2x(${JSON.stringify(c.in)}) = ${JSON.stringify(upsample2x(c.in))}`);
for (const c of audio.header) check(wavHeader(c.sampleRate, c.samples).toString("hex") === c.hex, `wav header ${c.sampleRate} ${c.samples}: ${wavHeader(c.sampleRate, c.samples).toString("hex")}`);
const hub = load("shared/tests/hub.json");
for (const c of hub.blobs) check(gitBlobSha1(Buffer.from(c.text, "utf8")) === c.sha1, `git blob sha1 of ${JSON.stringify(c.text)} = ${gitBlobSha1(Buffer.from(c.text, "utf8"))}`);
for (const c of hub.entries) check(same(hubExpected(c.entry), c.expected), `hub entry ${c.entry.path}: ${JSON.stringify(hubExpected(c.entry))}`);

const ocrCases = load("shared/tests/ocr.json");
for (const c of ocrCases.clean) check(cleanRecognized(c.raw) === c.text, `cleanRecognized: ${c.name}\n   got ${JSON.stringify(cleanRecognized(c.raw))}`);
for (const c of ocrCases.pages) check(joinPages(c.pages) === c.text, `joinPages: ${c.name}\n   got ${JSON.stringify(joinPages(c.pages))}`);
for (const c of ocrCases.sinhalaOnly) check(sinhalaOnly(c[0]) === c[1], `sinhalaOnly(${JSON.stringify(c[0])}) = ${sinhalaOnly(c[0])}`);
const samplePages = load("shared/tests/ocr/pages.json").pages;
check(samplePages.length === 2 && samplePages.every((p) => /[\u0B80-\u0BFF]/u.test(p)), "the sample pages hold Tamil text");

if (failures) { console.error(`\n${failures} failed, ${passed} passed`); process.exit(1); }
console.log(`shared files OK (${passed} checks)`);
}
