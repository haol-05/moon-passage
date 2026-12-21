///|
test "add_documents incrementally matches a fresh build and updates all statistics" {
  let initial : Array[Document] = [{ id: "A", text: "alpha shared", }]
  let additions : Array[Document] = [
    { id: "B", text: "beta shared", },
    { id: "C", text: "gamma other", },
  ]
  let index = build_index(initial[:], seed_length=4)
  let before = index.stats()
  assert_eq((before.documents, before.postings), (1, 9))
  index.add_documents(additions[:])
  let fresh = build_index(
    [
      { id: "A", text: "alpha shared", },
      { id: "B", text: "beta shared", },
      { id: "C", text: "gamma other", },
    ],
    seed_length=4,
  )
  assert_eq(index.stats(), fresh.stats())
  assert_eq(index.stats().documents, 3)
  assert_eq(index.stats().comparison_units, 34)
  assert_eq(index.stats().original_utf16, 34)
  assert_eq(index.stats().postings, 25)
  for
    query in [
      { id: "q1", text: "the shared token", },
      { id: "q2", text: "alpha only", },
      { id: "q3", text: "no match at all", },
    ] {
    assert_eq(locate(index, query).matches(), locate(fresh, query).matches())
  }
  assert_eq(audit_corpus(index), audit_corpus(fresh))
}

///|
test "successive appends keep complete results stable and follow append order when truncated" {
  let index = build_index([{ id: "Z", text: "zeta token", }], seed_length=4)
  let empty : Array[Document] = []
  let before = index.stats()
  index.add_documents(empty[:])
  assert_eq(index.stats(), before)
  index.add_documents([{ id: "A", text: "alpha token", }])
  index.add_documents([{ id: "M", text: "more token", }])
  assert_eq(index.documents.map(fn(doc) { doc.id }), ["Z", "A", "M"])
  let fresh = build_index(
    [
      { id: "Z", text: "zeta token", },
      { id: "A", text: "alpha token", },
      { id: "M", text: "more token", },
    ],
    seed_length=4,
  )
  assert_eq(index.stats(), fresh.stats())
  for doc in index.documents {
    assert_eq(locate(index, doc).matches(), locate(fresh, doc).matches())
  }
  let order = build_index([{ id: "Z", text: "SAME", }], seed_length=4)
  order.add_documents([{ id: "A", text: "SAME", }])
  let partial = locate(order, { id: "Q", text: "SAME", }, budget={
    max_candidates: 100,
    max_comparisons: 100,
    max_matches: 1,
  })
  assert_eq(partial.stop_reason(), Some(MatchLimit))
  assert_eq(partial.matches().map(fn(hit) { hit.reference_id }), ["Z"])
}

///|
test "appended documents use the index mode and participate in audit evidence" {
  let index = build_index(
    [{ id: "A", text: "HELLO world", }],
    seed_length=4,
    mode=FoldAsciiCaseWhitespace,
  )
  index.add_documents([{ id: "B", text: "hello\r\n  WORLD", }])
  let fresh = build_index(
    [{ id: "A", text: "HELLO world", }, { id: "B", text: "hello\r\n  WORLD", }],
    seed_length=4,
    mode=FoldAsciiCaseWhitespace,
  )
  assert_eq(index.stats(), fresh.stats())
  let report = locate(index, { id: "Q", text: "Hello world", })
  let hits = report.matches()
  assert_eq(hits.map(fn(hit) { hit.reference_id }), ["A", "B"])
  assert_eq(verify_match(index, report, hits[0]), {
    query: "Hello world",
    reference: "HELLO world",
  })
  assert_eq(verify_match(index, report, hits[1]), {
    query: "Hello world",
    reference: "hello\r\n  WORLD",
  })
  let groups = group_passages(report)
  assert_eq(groups.length(), 1)
  assert_eq(groups[0].reference_count(), 2)
  let edges = audit_corpus(index)
  assert_eq(edges.map(fn(edge) { (edge.query_id, edge.reference_id) }), [
    ("A", "B"),
    ("B", "A"),
  ])
  assert_eq(edges[0].fraction, Some(1.0))
}

///|
test "failed append batches are atomic and a later valid append succeeds" {
  let index = build_index([{ id: "A", text: "abc", }], seed_length=1, limits={
    max_documents: 3,
    max_document_utf16: 4,
    max_corpus_utf16: 6,
  })
  let before = index.stats()
  assert_true(
    try {
      index.add_documents([{ id: "B", text: "xy", }, { id: "A", text: "z", }])
      false
    } catch {
      DuplicateDocumentId("A") => true
      _ => false
    },
  )
  assert_eq(index.stats(), before)
  assert_eq(index.documents.length(), 1)
  assert_true(
    try {
      index.add_documents([{ id: "B", text: "xy", }, { id: "B", text: "z", }])
      false
    } catch {
      DuplicateDocumentId("B") => true
      _ => false
    },
  )
  assert_true(
    try {
      index.add_documents([{ id: "", text: "x", }])
      false
    } catch {
      EmptyDocumentId => true
      _ => false
    },
  )
  assert_true(
    try {
      index.add_documents([
        { id: "B", text: "x", },
        { id: "C", text: "x", },
        { id: "D", text: "x", },
      ])
      false
    } catch {
      DocumentLimit(3) => true
      _ => false
    },
  )
  assert_true(
    try {
      index.add_documents([{ id: "B", text: "12345", }])
      false
    } catch {
      DocumentTooLong("B", 4) => true
      _ => false
    },
  )
  assert_true(
    try {
      index.add_documents([{ id: "B", text: "1234", }])
      false
    } catch {
      CorpusTooLong(6) => true
      _ => false
    },
  )
  assert_eq(index.stats(), before)
  assert_eq(index.texts.length(), 1)
  assert_true(
    index.postings.get(
      initial_seed(prepare({ id: "B", text: "xy", }, Exact).units, 1),
    )
    is None,
  )
  index.add_documents([{ id: "B", text: "xy", }])
  assert_eq(index.stats().documents, 2)
  assert_eq(index.stats().original_utf16, 5)
  let report = locate(index, { id: "Q", text: "xy", })
  assert_eq(report.matches().length(), 1)
  assert_eq(report.matches()[0].reference_id, "B")
  assert_eq(verify_match(index, report, report.matches()[0]).query, "xy")
}

///|
test "appending to an empty index and appending short documents are consistent" {
  let empty = build_index([], seed_length=6)
  assert_eq(empty.stats().postings, 0)
  empty.add_documents([
    { id: "short", text: "tiny", },
    { id: "long", text: "a long enough passage here", },
  ])
  let fresh = build_index([
    { id: "short", text: "tiny", },
    { id: "long", text: "a long enough passage here", },
  ])
  assert_eq(empty.stats(), fresh.stats())
  assert_eq(empty.stats().documents, 2)
  let report = locate(empty, { id: "Q", text: "enough passage", })
  assert_eq(report.matches().map(fn(hit) { hit.reference_id }), ["long"])
}
