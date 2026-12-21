import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, rmdirSync, unlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const entry = process.argv[2] ?? join(root, "_build/js/debug/build/cmd/audit/audit.js");

function run(args, status = 0) {
  const result = spawnSync(process.execPath, [entry, ...args], {
    encoding: "utf8",
    maxBuffer: 4 * 1024 * 1024,
  });
  if (result.error) throw result.error;
  assert.equal(result.status, status, result.stderr || result.stdout);
  return { stdout: result.stdout, stderr: result.stderr };
}

function audit(path, flags = [], status = 0) {
  return JSON.parse(run([path, ...flags], status).stdout);
}

const usage = run([], 0).stdout;
assert.match(usage, /Usage: audit REFERENCE\.jsonl/);
assert.equal(run(["--help"], 0).stdout, usage);

const temporary = mkdtempSync(join(tmpdir(), "moon-passage-audit-cli-"));
const corpus = join(temporary, "corpus.jsonl");
const cased = join(temporary, "cased.jsonl");
const folded = join(temporary, "folded.jsonl");
const repeated = join(temporary, "repeated.jsonl");
const invalid = join(temporary, "invalid.jsonl");
try {
  writeFileSync(
    corpus,
    [
      '{"id":"C","text":"C::unique::3"}',
      '{"id":"A","text":"A::shared::1"}',
      '{"id":"B","text":"B::shared::2"}',
    ].join("\n") + "\n",
    "utf8",
  );
  const report = audit(corpus);
  assert.equal(report.schema_version, 1);
  assert.equal(report.index.documents, 3);
  assert.equal(report.edge_count, 2);
  assert.deepEqual(report.edges.map(edge => [edge.query_id, edge.reference_id]), [["A", "B"], ["B", "A"]]);
  for (const edge of report.edges) {
    assert.equal(edge.occurrences, 1);
    assert.equal(edge.covered_units, 10);
    assert.equal(edge.query_units, 12);
    assert.ok(Math.abs(edge.fraction - 10 / 12) < 1e-12);
    assert.equal(edge.complete, true);
  }

  writeFileSync(cased, '{"id":"D","text":"HELLO!"}\n{"id":"E","text":"hello!"}\n', "utf8");
  assert.equal(audit(cased).edges.length, 0);
  for (const edge of audit(cased, ["--fold-case"]).edges) {
    assert.equal(edge.covered_units, 6);
    assert.equal(edge.fraction, 1);
    assert.equal(edge.complete, true);
  }
  assert.equal(audit(cased, ["--fold-case"]).edge_count, 2);

  writeFileSync(
    folded,
    '{"id":"D","text":"Header\\r\\n  BODY"}\n{"id":"E","text":"header body"}\n',
    "utf8",
  );
  assert.equal(audit(folded).edges.length, 0);
  const combined = audit(folded, ["--fold-case", "--fold-whitespace"]);
  assert.equal(combined.edge_count, 2);
  for (const edge of combined.edges) {
    assert.equal(edge.covered_units, 11);
    assert.equal(edge.query_units, 11);
    assert.equal(edge.fraction, 1);
  }
  assert.deepEqual(audit(folded, ["--fold-whitespace", "--fold-case"]), combined);

  writeFileSync(
    repeated,
    '{"id":"Q","text":"shared"}\n{"id":"R1","text":"shared"}\n{"id":"R2","text":"shared"}\n',
    "utf8",
  );
  const partial = audit(repeated, ["--max-matches", "1"], 3);
  assert.equal(partial.edge_count, 3);
  for (const edge of partial.edges) {
    assert.equal(edge.complete, false);
    assert.equal(edge.fraction, null);
    assert.equal(edge.covered_units, 6);
  }

  assert.match(run([corpus, "--min", "0"], 2).stderr, /require/);
  assert.match(run([corpus, "--max-matches", "oops"], 2).stderr, /expected a non-negative integer/);
  assert.match(run([corpus, "--wat"], 2).stderr, /unknown option/);
  assert.match(run([corpus, "--fold-case", "--fold-case"], 2).stderr, /duplicate option/);

  writeFileSync(invalid, Buffer.from([0xff, 0xfe, 0xff]));
  assert.match(run([invalid], 2).stderr, /utf-8/i);
  writeFileSync(invalid, '{"id":"A","text":"one"}\n{"id":"A","text":"two"}\n', "utf8");
  assert.match(run([invalid], 2).stderr, /DuplicateDocumentId/);
  writeFileSync(invalid, '{"id":"A","text":"one","typo":1}\n', "utf8");
  assert.match(run([invalid], 2).stderr, /line 1/);
} finally {
  for (const path of [corpus, cased, folded, repeated, invalid]) {
    if (existsSync(path)) unlinkSync(path);
  }
  rmdirSync(temporary);
}

console.log("Audit CLI integration passed: directed edges, folding, truncation, schema and errors.");
