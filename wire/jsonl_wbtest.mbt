///|
test "JSONL treats CRLF and blank lines as structural and preserves record text" {
  let refs = decode_references(
    "{\"id\":\"a\",\"text\":\"emoji 😀\\r\\n\"}\r\n\t\r\n",
  )
  assert_eq(refs, [{ id: "a", text: "emoji 😀\r\n", }])
  let queries = decode_queries(
    "{\"id\":\"b\",\"text\":\"emoji 😀\",\"exclude_utf16\":[[0,6]]}\r\n",
  )
  assert_eq(queries[0].document, { id: "b", text: "emoji 😀", })
  assert_eq(queries[0].exclude_utf16, [{ start: 0, end: 6, }])
}

///|
test "JSONL rejects malformed input, unknown fields and repeated keys or query IDs" {
  for
    source in [
      "{}", "null", "{\"id\":\"a\",\"text\":17}", "{\"id\":\"a\",\"text\":\"x\",\"typo\":[]}",
      "{\"id\":\"a\",\"id\":\"b\",\"text\":\"x\"}", "{\"id\":\"a\",\"text\":\"x\",\"exclude_utf16\":[[0,1.5]]}",
      "{\"id\":\"a\",\"text\":\"x\",\"exclude_utf16\":[[1,0]]}", "{\"id\":\"a\",\"text\":\"x\",\"exclude_utf16\":null}",
    ] {
    assert_true(
      try {
        ignore(decode_queries(source))
        false
      } catch {
        InvalidRecord(1, _) => true
        _ => false
      },
    )
  }
  let repeated = "{\"id\":\"a\",\"text\":\"first\"}\n\n{\"id\":\"a\",\"text\":\"second\"}"
  assert_true(
    try {
      ignore(decode_queries(repeated))
      false
    } catch {
      InvalidRecord(3, _) => true
      _ => false
    },
  )
}

///|
test "wire format exposes partial state as booleans, nulls and stop reason" {
  let index = @passage.build_index(
    [{ id: "ref", text: "ABCD", }],
    seed_length=2,
  )
  let report = @passage.locate(index, { id: "q", text: "ABCD", }, budget={
    ..@passage.default_query_budget(),
    max_matches: 0,
  })
  let json = encode_report(report, @passage.coverage(report))
  guard json is Object(fields) else { fail("expected object") }
  assert_eq(fields.get("complete"), Some(Json::boolean(false)))
  assert_eq(fields.get("stop_reason"), Some(Json::string("match_limit")))
  guard fields.get("coverage") is Some(Object(metrics)) else {
    fail("expected coverage")
  }
  assert_eq(metrics.get("fraction"), Some(Json::null()))
  assert_eq(metrics.get("uncovered"), Some(Json::null()))
}

///|
test "audit JSON encoder preserves index stats and per-edge truncation" {
  let index = @passage.build_index(
    [
      { id: "A", text: "SAME", },
      { id: "B", text: "SAME", },
      { id: "C", text: "SAME", },
    ],
    seed_length=4,
  )
  let json = encode_audit(@passage.audit_corpus(index), index.stats())
  guard json is Object(fields) else { fail("expected object") }
  assert_eq(fields.get("schema_version"), Some(Json::number(1.0)))
  assert_eq(fields.get("edge_count"), Some(Json::number(6.0)))
  guard fields.get("index") is Some(Object(index_fields)) else {
    fail("expected index stats")
  }
  assert_eq(index_fields.get("documents"), Some(Json::number(3.0)))
  guard fields.get("edges") is Some(Array([first, ..])) else {
    fail("expected audit edges")
  }
  guard first is Object(edge) else { fail("expected edge object") }
  assert_eq(edge.get("query_id"), Some(Json::string("A")))
  assert_eq(edge.get("reference_id"), Some(Json::string("B")))
  assert_eq(edge.get("occurrences"), Some(Json::number(1.0)))
  assert_eq(edge.get("fraction"), Some(Json::number(1.0)))
  assert_eq(edge.get("complete"), Some(Json::boolean(true)))
  let partial = encode_audit(
    @passage.audit_corpus(index, budget={
      max_candidates: 100,
      max_comparisons: 100,
      max_matches: 1,
    }),
    index.stats(),
  )
  guard partial is Object(partial_fields) else {
    fail("expected partial object")
  }
  guard partial_fields.get("edges") is Some(Array([first_partial, ..])) else {
    fail("expected partial edge")
  }
  guard first_partial is Object(partial_edge) else {
    fail("expected partial edge object")
  }
  assert_eq(partial_edge.get("complete"), Some(Json::boolean(false)))
  assert_eq(partial_edge.get("fraction"), Some(Json::null()))
}

///|
test "reference reuse rows serialize complete numbers and explicit null fractions" {
  let index = @passage.build_index(
    [{ id: "A", text: "alpha shared", }, { id: "B", text: "beta shared", }],
    seed_length=4,
  )
  let report = @passage.locate(
    index,
    { id: "Q", text: "xx shared yy", },
    minimum_length=4,
  )
  let rows = @passage.reference_reuse(index, report)
  assert_eq(rows.length(), 2)
  let encoded = rows.map(fn(row) { Json(row) })
  assert_eq(encoded.length(), 2)
  guard encoded[0] is Object(fields) else {
    fail("expected first reuse object")
  }
  assert_eq(fields.get("reference_id"), Some(Json::string("A")))
  assert_eq(fields.get("occurrences"), Some(Json::number(1.0)))
  assert_eq(fields.get("covered_units"), Some(Json::number(7.0)))
  assert_eq(fields.get("reference_units"), Some(Json::number(12.0)))
  assert_eq(fields.get("complete"), Some(Json::boolean(true)))
  guard fields.get("fraction") is Some(Number(value, ..)) else {
    fail("expected complete fraction number")
  }
  assert_true(value > 0.58 && value < 0.59)
  let partial = @passage.locate(
    index,
    { id: "Q", text: "xx shared yy", },
    minimum_length=4,
    budget={ max_candidates: 100, max_comparisons: 100, max_matches: 1, },
  )
  let partial_rows = @passage.reference_reuse(index, partial)
  assert_eq(partial_rows.length(), 1)
  guard Json(partial_rows[0]) is Object(partial_fields) else {
    fail("expected partial reuse object")
  }
  assert_eq(partial_fields.get("reference_id"), Some(Json::string("A")))
  assert_eq(partial_fields.get("complete"), Some(Json::boolean(false)))
  assert_eq(partial_fields.get("fraction"), Some(Json::null()))
}
