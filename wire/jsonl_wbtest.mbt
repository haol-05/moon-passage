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
