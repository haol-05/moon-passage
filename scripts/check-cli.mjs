import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmdirSync, unlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const entry = process.argv[2] ?? join(root, "_build/js/debug/build/cmd/scan/scan.js");
const references = join(root, "examples/references.jsonl");
const queries = join(root, "examples/queries.jsonl");

function run(paths, options = [], status = 0) {
  const result = spawnSync(process.execPath, [entry, ...paths, ...options], {
    encoding: "utf8",
    maxBuffer: 4 * 1024 * 1024,
  });
  if (result.error) throw result.error;
  assert.equal(result.status, status, result.stderr || result.stdout);
  const rows = result.stdout.trim().split("\n").filter(Boolean).map(JSON.parse);
  return { rows, stderr: result.stderr };
}

const { rows: [report, miss] } = run([references, queries]);
assert.equal(report.schema_version, 1);
assert.equal(report.query_id, "Q");
assert.equal(report.complete, true);
assert.deepEqual(
  report.matches.map(hit => [hit.query.units.start, hit.reference_id, hit.reference.units.start]),
  [[0, "A", 7], [0, "A", 14], [0, "B", 1], [7, "A", 0]],
);
assert.equal(report.coverage.raw_covered_units, 12);
assert.equal(report.coverage.fraction, 0.75);
assert.equal(miss.coverage.fraction, 0);

const partial = run([references, queries], ["--max-matches", "1"], 3).rows[0];
assert.equal(partial.complete, false);
assert.equal(partial.stop_reason, "match_limit");
assert.equal(partial.coverage.fraction, null);
assert.equal(partial.coverage.uncovered, null);
assert.equal(partial.coverage.covered_units, 0);
assert.equal(partial.coverage.raw_covered_units, 6);
assert.match(run([references, queries], ["--min", "0"], 2).stderr, /require/);
assert.match(run([references, queries], ["--seed", "oops"], 2).stderr, /expected a non-negative integer/);
assert.match(run([references, queries], ["--wat"], 2).stderr, /unknown option/);

const temporary = mkdtempSync(join(tmpdir(), "moon-passage-cli-"));
const file = join(temporary, "checks.jsonl");
const foldRef = join(temporary, "fold-ref.jsonl");
const foldQuery = join(temporary, "fold-query.jsonl");
try {
  writeFileSync(file, Buffer.from([0xff, 0xfe, 0xff]));
  assert.match(run([references, file], [], 2).stderr, /utf-8/i);

  writeFileSync(file, '{"id":"a","text":"one"}\r\n{"id":"a","text":"two"}\r\n', "utf8");
  assert.match(run([references, file], [], 2).stderr, /line 2: duplicate query ID/);

  writeFileSync(file, '{"id":"bad","text":"😀","exclude_utf16":[[0,1]]}\n{"id":"after","text":"支持离线导出"}\n', "utf8");
  const mixed = run([references, file], [], 2).rows;
  assert.match(mixed[0].error, /InvalidExclusion/);
  assert.equal(mixed[1].matches.length, 3);

  writeFileSync(file, '\uFEFF{"id":"q","text":"支持离线导出"}\r\n\r\n', "utf8");
  assert.equal(run([references, file]).rows[0].matches.length, 3);

  writeFileSync(file, '{"id":"Q","text":"支持离线导出。"}\n', "utf8");
  assert.equal(run([references, file], ["--min", "4", "--seed", "3"]).rows[0].matches.length, 3);

  writeFileSync(foldRef, '{"id":"R","text":"Header\\r\\n  BODY"}\n', "utf8");
  writeFileSync(foldQuery, '{"id":"Q","text":"header body"}\n', "utf8");
  assert.equal(run([foldRef, foldQuery]).rows[0].matches.length, 0);
  const caseOnly = run([foldRef, foldQuery], ["--fold-case"]).rows[0];
  assert.equal(caseOnly.complete, true);
  assert.equal(caseOnly.matches.length, 1);
  assert.deepEqual(caseOnly.matches[0].query.units, { start: 0, end: 6 });
  const combined = run(
    [foldRef, foldQuery],
    ["--fold-case", "--fold-whitespace"],
  ).rows[0];
  assert.equal(combined.complete, true);
  assert.equal(combined.matches.length, 1);
  assert.equal(combined.matches[0].query.units.end, 11);
  assert.equal(combined.matches[0].reference.units.end, 11);
  assert.equal(combined.coverage.covered_units, 11);
  assert.equal(combined.coverage.fraction, 1);
} finally {
  unlinkSync(file);
  unlinkSync(foldRef);
  unlinkSync(foldQuery);
  rmdirSync(temporary);
}

console.log("CLI integration passed: occurrence order, coverage, limits, folding, UTF-8, JSONL and errors.");
