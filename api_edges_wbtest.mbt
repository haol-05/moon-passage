///|
test "match_context treats any whole-document hit as fully matched at every radius" {
  let index = build_index([{ id: "R", text: "hello", }], seed_length=3)
  let report = locate(index, { id: "Q", text: "hello", })
  assert_eq(report.matches().length(), 1)
  let hit = report.matches()[0]
  for radius in [0, 1, 100] {
    let context = match_context(index, report, hit, context_units=radius)
    assert_eq(context.query, {
      before: "",
      matched: "hello",
      after: "",
      line: 1,
      column_utf16: 1,
    })
    assert_eq(context.reference, {
      before: "",
      matched: "hello",
      after: "",
      line: 1,
      column_utf16: 1,
    })
  }
}

///|
test "reference_reuse reports empty evidence when nothing matched" {
  let index = build_index([{ id: "R", text: "alpha", }], seed_length=3)
  let report = locate(index, { id: "Q", text: "omega", })
  assert_true(report.is_complete())
  assert_true(report.matches().is_empty())
  assert_eq(reference_reuse(index, report).length(), 0)
  assert_eq(
    reference_reuse(index, locate(index, { id: "Q", text: "", })).length(),
    0,
  )
  let empty = build_index([])
  assert_eq(
    reference_reuse(empty, locate(empty, { id: "Q", text: "alpha", })).length(),
    0,
  )
}

///|
test "reference_reuse includes a self-hit only when locate was asked to include it" {
  let index = build_index([{ id: "A", text: "same text", }], seed_length=4)
  let query = { id: "A", text: "same text", }
  let skipped = locate(index, query)
  assert_eq(reference_reuse(index, skipped).length(), 0)
  let included = locate(index, query, include_self=true)
  assert_eq(reference_reuse(index, included), [
    {
      reference_id: "A",
      occurrences: 1,
      covered_units: 9,
      reference_units: 9,
      fraction: Some(1.0),
      complete: true,
    },
  ])
}

///|
test "audit_corpus returns no edges for an empty corpus or zero match budget" {
  let empty = build_index([])
  assert_eq(audit_corpus(empty).length(), 0)
  let index = build_index(
    [{ id: "A", text: "SAME", }, { id: "B", text: "SAME", }],
    seed_length=4,
  )
  assert_eq(audit_corpus(index, minimum_length=4).length(), 2)
  let zero_budget = audit_corpus(index, budget={
    max_candidates: 100,
    max_comparisons: 100,
    max_matches: 0,
  })
  assert_eq(zero_budget.length(), 0)
  let zero_candidates = audit_corpus(index, budget={
    max_candidates: 0,
    max_comparisons: 100,
    max_matches: 100,
  })
  assert_eq(zero_candidates.length(), 0)
}

///|
test "incremental short batches rebuild the same audit edges and references" {
  let documents : Array[Document] = [
    { id: "A", text: "shared token one", },
    { id: "B", text: "shared token two", },
    { id: "C", text: "unrelated ending", },
  ]
  let fresh = build_index(documents[:], seed_length=4)
  let incremental = build_index(documents[:1], seed_length=4)
  incremental.add_documents(documents[1:2])
  incremental.add_documents(documents[2:])
  let fresh_edges = audit_corpus(fresh)
  let incremental_edges = audit_corpus(incremental)
  assert_eq(incremental_edges, fresh_edges)
  assert_eq(incremental_edges.length(), 2)
  let report = locate(
    incremental,
    { id: "Q", text: "xx shared token yy", },
    minimum_length=4,
  )
  let rebuilt_report = locate(
    fresh,
    { id: "Q", text: "xx shared token yy", },
    minimum_length=4,
  )
  assert_eq(report.matches(), rebuilt_report.matches())
  assert_eq(
    reference_reuse(incremental, report),
    reference_reuse(fresh, rebuilt_report),
  )
}

///|
test "audit JSON preserves rows for different folding modes" {
  let exact = build_index(
    [{ id: "A", text: "HELLO", }, { id: "B", text: "hello", }],
    seed_length=5,
  )
  let folded = build_index(
    [{ id: "A", text: "HELLO", }, { id: "B", text: "hello", }],
    seed_length=5,
    mode=FoldAsciiCase,
  )
  let exact_rows = audit_corpus(exact)
  let folded_rows = audit_corpus(folded)
  assert_eq(exact_rows.length(), 0)
  assert_eq(folded_rows.length(), 2)
  guard Json(folded_rows[0]) is Object(fields) else {
    fail("expected audit object")
  }
  assert_eq(fields.get("covered_units"), Some(Json::number(5.0)))
  assert_eq(fields.get("fraction"), Some(Json::number(1.0)))
}
