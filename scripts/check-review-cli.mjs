import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, rmdirSync, unlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const entry = process.argv[2] ?? join(root, "_build/js/debug/build/cmd/review/review.js");
const references = join(root, "examples/references.jsonl");
const queries = join(root, "examples/queries.jsonl");

function run(paths, options = [], status = 0) {
  const result = spawnSync(process.execPath, [entry, ...paths, ...options], {
    encoding: "utf8",
    maxBuffer: 8 * 1024 * 1024,
  });
  if (result.error) throw result.error;
  assert.equal(result.status, status, result.stderr || result.stdout);
  const raw = result.stdout.trim();
  const rows = raw.startsWith("{") ? raw.split("\n").filter(Boolean).map(JSON.parse) : [];
  return { rows, stdout: result.stdout, stderr: result.stderr };
}

const usage = run(["--help"], [], 0).stdout;
assert.match(usage, /Usage: review REFERENCE\.jsonl QUERY\.jsonl/);
const { rows: [report, miss] } = run([references, queries], ["--context", "3"]);
assert.equal(report.schema_version, 1);
assert.equal(report.query_id, "Q");
assert.equal(report.complete, true);
assert.equal(report.stop_reason, null);
assert.equal(report.groups.length, 2);
assert.equal(report.coverage.fraction, 0.75);
assert.deepEqual(
  report.groups[0].occurrences.map(item => [item.reference_id, item.reference.units.start]),
  [["A", 7], ["A", 14], ["B", 1]],
);
assert.equal(report.groups[0].reference_count, 2);
assert.deepEqual(report.groups[0].query.units, { start: 0, end: 6 });
assert.deepEqual(report.groups[0].occurrences[0].context.query, {
  before: "",
  matched: "支持离线导出",
  after: "；保留",
  line: 1,
  column_utf16: 1,
});
assert.deepEqual(report.groups[0].occurrences[0].context.reference, {
  before: "记录，",
  matched: "支持离线导出",
  after: "！支持",
  line: 1,
  column_utf16: 8,
});
assert.equal(report.groups[1].occurrences.length, 1);
assert.equal(report.groups[1].occurrences[0].reference_id, "A");
assert.deepEqual(report.references.map(row => [row.reference_id, row.occurrences, row.covered_units, row.reference_units, row.complete]), [
  ["A", 3, 18, 20, true],
  ["B", 1, 6, 7, true],
]);
assert.equal(report.references[0].fraction, 0.9);
assert.ok(Math.abs(report.references[1].fraction - 6 / 7) < 1e-12);
assert.equal(miss.groups.length, 0);
assert.deepEqual(miss.references, []);

const tight = run([references, queries], ["--context", "0"]).rows[0];
assert.equal(tight.groups[0].occurrences[0].context.query.before, "");
assert.equal(tight.groups[0].occurrences[0].context.query.after, "");
assert.equal(tight.groups[0].occurrences[0].context.reference.before, "");
assert.equal(tight.groups[0].occurrences[0].context.reference.after, "");
assert.equal(tight.groups[0].occurrences[0].context.reference.line, 1);

const partialResult = run([references, queries], ["--max-matches", "1"], 3);
const partial = partialResult.rows[0];
assert.equal(partial.complete, false);
assert.equal(partial.stop_reason, "match_limit");
assert.equal(partial.groups.length, 1);
assert.equal(partial.groups[0].occurrences.length, 1);
assert.equal(partial.coverage.fraction, null);
assert.deepEqual(partial.references, [
  {
    reference_id: "A",
    occurrences: 1,
    covered_units: 6,
    reference_units: 20,
    fraction: null,
    complete: false,
  },
]);
assert.equal(partialResult.rows[1].complete, true);

const temporary = mkdtempSync(join(tmpdir(), "moon-passage-review-cli-"));
const refFile = join(temporary, "refs.jsonl");
const queryFile = join(temporary, "queries.jsonl");
try {
  writeFileSync(refFile, '{"id":"R","text":"Header\\r\\n  BODY"}\n', "utf8");
  writeFileSync(queryFile, '{"id":"Q","text":"header body"}\n', "utf8");
  assert.equal(run([refFile, queryFile]).rows[0].groups.length, 0);
  const folded = run([refFile, queryFile], ["--fold-case", "--fold-whitespace", "--context", "2"]).rows[0];
  assert.equal(folded.complete, true);
  assert.equal(folded.groups.length, 1);
  const occurrence = folded.groups[0].occurrences[0];
  assert.equal(occurrence.reference_id, "R");
  assert.equal(occurrence.context.reference.matched, "Header\r\n  BODY");
  assert.equal(occurrence.context.query.matched, "header body");
  assert.equal(folded.references[0].covered_units, 11);
  assert.equal(folded.references[0].reference_units, 11);
  assert.equal(folded.references[0].fraction, 1);

  writeFileSync(queryFile, '{"id":"R","text":"Header body"}\n', "utf8");
  assert.equal(run([refFile, queryFile], ["--fold-case"]).rows[0].groups.length, 0);
  assert.equal(run([refFile, queryFile], ["--fold-case", "--include-self"]).rows[0].groups.length, 1);

  assert.match(run([refFile, queryFile], ["--min", "0"], 2).stderr, /require/);
  assert.match(run([refFile, queryFile], ["--context", "-1"], 2).stderr, /expected a non-negative integer/);
  assert.match(run([refFile, queryFile], ["--max-matches", "oops"], 2).stderr, /expected a non-negative integer/);
  assert.match(run([refFile, queryFile], ["--wat"], 2).stderr, /unknown option/);
  assert.match(run([refFile, queryFile], ["--fold-case", "--fold-case"], 2).stderr, /duplicate option/);
  writeFileSync(queryFile, '{"id":"bad","text":"😀Header body","exclude_utf16":[[1,2]]}\n{"id":"ok","text":"Header body"}\n', "utf8");
  const mixed = run([refFile, queryFile], ["--fold-case"], 2).rows;
  assert.match(mixed[0].error, /InvalidExclusion/);
  assert.equal(mixed[1].groups.length, 1);
} finally {
  for (const path of [refFile, queryFile]) {
    if (existsSync(path)) unlinkSync(path);
  }
  rmdirSync(temporary);
}

console.log("Review CLI integration passed: grouping, contexts, reverse reuse, truncation, folding and errors.");
