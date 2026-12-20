///|
fn product_references() -> Array[Document] {
  [
    { id: "B", text: "可支持离线导出", },
    {
      id: "A",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ]
}

///|
test "plan example: reordered text with four occurrences across two sources" {
  let index = build_index(product_references()[:])
  let query = { id: "Q", text: "支持离线导出；保留修改记录。", }
  let report = locate(index, query)
  assert_true(report.is_complete())
  assert_eq(report.query_id(), "Q")
  let hits = report.matches()
  let coordinates = hits.map(fn(hit) {
    (
      hit.query.units.start,
      hit.query.units.end,
      hit.reference_id,
      hit.reference.units.start,
    )
  })
  assert_eq(coordinates, [
    (0, 6, "A", 7),
    (0, 6, "A", 14),
    (0, 6, "B", 1),
    (7, 13, "A", 0),
  ])
  for hit in hits {
    let evidence = verify_match(index, report, hit)
    assert_eq(evidence.query, evidence.reference)
  }
  let raw = coverage(report)
  assert_eq((raw.raw_covered_units, raw.eligible_units), (12, 14))
  let net = coverage(report, exclusions=[{ start: 0, end: 6, }])
  assert_eq(
    (net.covered_units, net.eligible_units, net.fraction),
    (6, 8, Some(0.75)),
  )
  assert_eq(
    net.by_reference.map(fn(x) {
      (x.reference_id, x.occurrences, x.covered_units)
    }),
    [("A", 3, 6), ("B", 1, 0)],
  )
  assert_eq(
    coverage(report, exclusions=[{ start: 0, end: 14, }]).fraction,
    None,
  )
}

///|
test "ordering is stable under corpus permutations even with budget truncation" {
  let refs = product_references()
  refs.push({ id: "C", text: "支持离线导出；", })
  let query = { id: "Q", text: "支持离线导出；保留修改记录。", }
  for shift in 0..<refs.length() {
    let rotated = Array::makei(refs.length(), fn(i) {
      refs[(shift + i) % refs.length()]
    })
    let first = build_index(refs[:])
    let second = build_index(rotated[:])
    assert_eq(locate(first, query).matches(), locate(second, query).matches())
    let budget = { ..default_query_budget(), max_candidates: 2, }
    let a = locate(first, query, budget~)
    let b = locate(second, query, budget~)
    assert_eq(a.stop_reason(), Some(CandidateLimit))
    assert_eq(a.matches(), b.matches())
    assert_eq(a.stats(), b.stats())
  }
}

///|
test "longer thresholds reuse the same index and never join documents" {
  let refs : Array[Document] = [
    { id: "first", text: "XYA", },
    { id: "second", text: "BCZ", },
  ]
  let index = build_index(refs[:], seed_length=1)
  let query = { id: "query", text: "ABC", }
  assert_eq(locate(index, query, minimum_length=1).matches().length(), 2)
  assert_eq(locate(index, query, minimum_length=2).matches().length(), 1)
  assert_true(locate(index, query, minimum_length=3).matches().is_empty())
  assert_eq(index.stats().postings, 6)
}

///|
test "self exclusion is by ID and short and empty queries complete" {
  let index = build_index([
    { id: "same", text: "abcdef", },
    { id: "same_content", text: "abcdef", },
  ])
  let query = { id: "same", text: "abcdef", }
  assert_eq(locate(index, query).matches().map(fn(x) { x.reference_id }), [
    "same_content",
  ])
  assert_eq(locate(index, query, include_self=true).matches().length(), 2)
  let empty = coverage(locate(index, { id: "empty", text: "", }))
  assert_true(empty.complete)
  assert_eq(empty.fraction, None)
  assert_true(locate(index, { id: "short", text: "abc", }).matches().is_empty())
  let no_refs = coverage(locate(build_index([]), query))
  assert_eq((no_refs.raw_covered_units, no_refs.fraction), (0, Some(0.0)))
}

///|
test "folded text maps back through CRLF, tabs, CJK, emoji and combining marks" {
  let original = "前😀\r\n \t中e\u{0301}后"
  let reference = "A😀 中e\u{0301}B"
  let index = build_index(
    [{ id: "ref", text: reference, }],
    seed_length=3,
    mode=FoldAsciiWhitespace,
  )
  let report = locate(index, { id: "query", text: original, })
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let hit = hits[0]
  assert_eq(hit.query, {
    units: { start: 1, end: 6, },
    scalars: { start: 1, end: 9, },
    utf8: { start: 3, end: 17, },
    utf16: { start: 1, end: 10, },
  })
  assert_eq(hit.reference, {
    units: { start: 1, end: 6, },
    scalars: { start: 1, end: 6, },
    utf8: { start: 1, end: 12, },
    utf16: { start: 1, end: 7, },
  })
  assert_eq(verify_match(index, report, hit), {
    query: "😀\r\n \t中e\u{0301}",
    reference: "😀 中e\u{0301}",
  })
  let net = coverage(report, exclusions=[{ start: 3, end: 7, }])
  assert_eq((net.total_units, net.excluded_units, net.covered_units), (7, 1, 4))
  assert_eq(net.covered.map(fn(x) { x.utf16 }), [
    { start: 1, end: 3, },
    { start: 7, end: 10, },
  ])
  assert_true(
    try {
      ignore(coverage(report, exclusions=[{ start: 4, end: 7, }]))
      false
    } catch {
      InvalidExclusion(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(coverage(report, exclusions=[{ start: 2, end: 3, }]))
      false
    } catch {
      InvalidExclusion(_) => true
      _ => false
    },
  )
}

///|
test "exact mode preserves Unicode distinctions and BOM within document text" {
  let source = "\u{FEFF}中😀café"
  let index = build_index([{ id: "A", text: source, }], seed_length=1)
  let query = { id: "B", text: "\u{FEFF}中😀cafe\u{0301}", }
  let result = locate(index, query, minimum_length=5)
  assert_eq(result.matches().length(), 1)
  let hit = result.matches()[0]
  assert_eq(hit.query.utf8, { start: 0, end: 13, })
  assert_eq(verify_match(index, result, hit).query, "\u{FEFF}中😀caf")
}

///|
test "a partial report retains verified lower bounds and omits uncovered intervals" {
  let index = build_index(product_references()[:])
  let query = { id: "Q", text: "支持离线导出；保留修改记录。", }
  let budget = { ..default_query_budget(), max_matches: 1, }
  let report = locate(index, query, budget~)
  assert_eq(report.stop_reason(), Some(MatchLimit))
  assert_eq(report.matches().length(), 1)
  assert_eq(
    verify_match(index, report, report.matches()[0]).query,
    "支持离线导出",
  )
  let metrics = coverage(report)
  assert_false(metrics.complete)
  assert_eq(metrics.fraction, None)
  assert_eq(metrics.uncovered, None)
  assert_eq(metrics.covered_units, 6)
}

///|
test "budget exhaustion is explicit, including at zero and exact limits" {
  let index = build_index([{ id: "A", text: "abcd", }], seed_length=4)
  let query = { id: "Q", text: "abcd", }
  let exactly = { max_candidates: 1, max_comparisons: 4, max_matches: 1, }
  let report = locate(index, query, budget=exactly)
  assert_true(report.is_complete())
  assert_eq(report.stats(), { candidates_visited: 1, units_compared: 4, })
  assert_eq(
    locate(index, query, budget={ ..exactly, max_candidates: 0, }).stop_reason(),
    Some(CandidateLimit),
  )
  assert_eq(
    locate(index, query, budget={ ..exactly, max_comparisons: 3, }).stop_reason(),
    Some(ComparisonLimit),
  )
  assert_eq(
    locate(index, query, budget={ ..exactly, max_matches: 0, }).stop_reason(),
    Some(MatchLimit),
  )
  assert_true(
    locate(index, { id: "no", text: "xxxx", }, budget={
      max_candidates: 0,
      max_comparisons: 0,
      max_matches: 0,
    }).is_complete(),
  )
}

///|
test "a mismatched seed bucket cannot prove a false match" {
  let index = build_index([{ id: "ref", text: "cats", }], seed_length=4)
  let query = { id: "Q", text: "dogs", }
  // Force a collision in the non-cryptographic index to exercise equality.
  let cat_hash = initial_seed(
    prepare({ id: "ref", text: "cats", }, Exact).units,
    4,
  )
  let dog_hash = initial_seed(prepare(query, Exact).units, 4)
  index.postings[dog_hash] = index.postings[cat_hash]
  let report = locate(index, query)
  assert_true(report.is_complete())
  assert_eq(report.stats().candidates_visited, 1)
  assert_true(report.matches().is_empty())
}

///|
test "a caller cannot corrupt a report by mutating its returned matches" {
  let index = build_index(product_references()[:])
  let report = locate(index, {
    id: "Q",
    text: "支持离线导出；保留修改记录。",
  })
  let hits = report.matches()
  let bad = { ..hits[0], reference_id: "missing", }
  hits[0] = bad
  assert_true(
    try {
      ignore(verify_match(index, report, bad))
      false
    } catch {
      InvalidMatch => true
      _ => false
    },
  )
  let original = report.matches()[0]
  let mismatched = {
    ..original,
    query: { ..original.query, utf8: { start: 0, end: 1, }, },
  }
  assert_true(
    try {
      ignore(verify_match(index, report, mismatched))
      false
    } catch {
      InvalidMatch => true
      _ => false
    },
  )
  assert_eq(verify_match(index, report, original).query, "支持离线导出")
}

///|
test "invalid thresholds, IDs, budgets and resource limits are reported" {
  let index = build_index([])
  let query = { id: "Q", text: "abc", }
  assert_true(
    try {
      ignore(locate(index, query, minimum_length=0))
      false
    } catch {
      InvalidMinimumLength(0, 6) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        locate(index, query, budget={
          ..default_query_budget(),
          max_candidates: -1,
        }),
      )
      false
    } catch {
      InvalidBudget => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(build_index([query, query]))
      false
    } catch {
      DuplicateDocumentId("Q") => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(build_index([{ ..query, id: "", }]))
      false
    } catch {
      EmptyDocumentId => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(build_index([], seed_length=257))
      false
    } catch {
      InvalidSeedLength(257) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        build_index([], limits={
          ..default_index_limits(),
          max_document_utf16: 0,
        }),
      )
      false
    } catch {
      InvalidLimits => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        build_index([query], limits={
          ..default_index_limits(),
          max_document_utf16: 2,
        }),
      )
      false
    } catch {
      DocumentTooLong("Q", 2) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        build_index([query], limits={
          ..default_index_limits(),
          max_corpus_utf16: 2,
        }),
      )
      false
    } catch {
      CorpusTooLong(2) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        build_index([query, { ..query, id: "R", }], limits={
          ..default_index_limits(),
          max_documents: 1,
        }),
      )
      false
    } catch {
      DocumentLimit(1) => true
      _ => false
    },
  )
}
