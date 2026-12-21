///|
test "ASCII case folding is independent and leaves non-ASCII case alone" {
  let reference = [{ id: "ref", text: "HTTP", }]
  let case_index = build_index(reference[:], seed_length=4, mode=FoldAsciiCase)
  let report = locate(case_index, { id: "q", text: "http", })
  assert_true(report.is_complete())
  assert_eq(report.matches().length(), 1)
  assert_eq(verify_match(case_index, report, report.matches()[0]), {
    query: "http",
    reference: "HTTP",
  })
  let whitespace_index = build_index(
    reference[:],
    seed_length=4,
    mode=FoldAsciiWhitespace,
  )
  assert_true(
    locate(whitespace_index, { id: "q", text: "http", }).matches().is_empty(),
  )
  let non_ascii = build_index(
    [{ id: "ref", text: "ÄBC", }],
    seed_length=3,
    mode=FoldAsciiCase,
  )
  assert_true(
    locate(non_ascii, { id: "q", text: "äBC", }).matches().is_empty(),
  )
  let mixed = build_index(
    [{ id: "ref", text: "Äbc", }],
    seed_length=3,
    mode=FoldAsciiCase,
  )
  let equal = locate(mixed, { id: "q", text: "ÄBC", })
  assert_eq(equal.matches().length(), 1)
  assert_eq(verify_match(mixed, equal, equal.matches()[0]), {
    query: "ÄBC",
    reference: "Äbc",
  })
}

///|
test "combined folding aligns ASCII whitespace and case with original spans" {
  let index = build_index(
    [{ id: "R", text: "Header\r\n  BODY value", }],
    seed_length=5,
    mode=FoldAsciiCaseWhitespace,
  )
  let report = locate(index, { id: "Q", text: "header body VALUE", })
  assert_true(report.is_complete())
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let hit = hits[0]
  assert_eq(hit.query, {
    units: { start: 0, end: 17, },
    scalars: { start: 0, end: 17, },
    utf8: { start: 0, end: 17, },
    utf16: { start: 0, end: 17, },
  })
  assert_eq(hit.reference, {
    units: { start: 0, end: 17, },
    scalars: { start: 0, end: 20, },
    utf8: { start: 0, end: 20, },
    utf16: { start: 0, end: 20, },
  })
  assert_eq(verify_match(index, report, hit), {
    query: "header body VALUE",
    reference: "Header\r\n  BODY value",
  })
  let metrics = coverage(report, exclusions=[{ start: 0, end: 6, }])
  assert_eq(
    (metrics.covered_units, metrics.eligible_units, metrics.fraction),
    (11, 11, Some(1.0)),
  )
  let case_only = build_index(
    [{ id: "R", text: "Header  BODY", }],
    seed_length=5,
    mode=FoldAsciiCase,
  )
  assert_true(
    locate(case_only, { id: "Q", text: "header body", }, minimum_length=10)
    .matches()
    .is_empty(),
  )
  let whitespace_only = build_index(
    [{ id: "R", text: "Header", }],
    seed_length=6,
    mode=FoldAsciiWhitespace,
  )
  assert_true(
    locate(whitespace_only, { id: "Q", text: "header", }).matches().is_empty(),
  )
}

///|
test "corpus audit returns sorted directed overlaps and respects folding" {
  let documents : Array[Document] = [
    { id: "A", text: "A::shared::1", },
    { id: "B", text: "B::shared::2", },
    { id: "C", text: "C::unique::3", },
  ]
  let rows = audit_corpus(build_index(documents[:]))
  assert_eq(
    rows.map(fn(row) {
      (
        row.query_id,
        row.reference_id,
        row.occurrences,
        row.covered_units,
        row.query_units,
        row.complete,
      )
    }),
    [("A", "B", 1, 10, 12, true), ("B", "A", 1, 10, 12, true)],
  )
  for row in rows {
    assert_eq(row.fraction, Some(10.0 / 12.0))
  }
  let folded = audit_corpus(
    build_index(
      [{ id: "D", text: "HELLO", }, { id: "E", text: "hello", }],
      seed_length=5,
      mode=FoldAsciiCase,
    ),
  )
  assert_eq(
    folded.map(fn(row) {
      (row.query_id, row.reference_id, row.covered_units, row.fraction)
    }),
    [("D", "E", 5, Some(1.0)), ("E", "D", 5, Some(1.0))],
  )
}

///|
test "corpus audit reports per-query truncation as lower bounds" {
  let documents : Array[Document] = [
    { id: "Q", text: "shared", },
    { id: "R1", text: "shared", },
    { id: "R2", text: "shared", },
  ]
  let rows = audit_corpus(build_index(documents[:]), budget={
    max_candidates: 100,
    max_comparisons: 100,
    max_matches: 1,
  })
  assert_eq(rows.map(fn(row) { (row.query_id, row.reference_id) }), [
    ("Q", "R1"),
    ("R1", "Q"),
    ("R2", "Q"),
  ])
  for row in rows {
    assert_false(row.complete)
    assert_eq(row.fraction, None)
    assert_eq((row.occurrences, row.covered_units, row.query_units), (1, 6, 6))
  }
}

///|
test "corpus audit validates parameters even on an empty index" {
  let empty = build_index([])
  assert_eq(audit_corpus(empty).length(), 0)
  assert_true(
    try {
      ignore(audit_corpus(empty, minimum_length=0))
      false
    } catch {
      InvalidMinimumLength(0, 6) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        audit_corpus(empty, budget={
          ..default_query_budget(),
          max_matches: -1,
        }),
      )
      false
    } catch {
      InvalidBudget => true
      _ => false
    },
  )
}
