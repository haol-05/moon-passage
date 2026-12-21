///|
test "match_context counts mixed LF and CRLF lines in original UTF-16 coordinates" {
  let index = build_index(
    [{ id: "R", text: "L1\r\nL2\n\nL4 [target] tail", }],
    seed_length=4,
  )
  let report = locate(
    index,
    { id: "Q", text: "xx target yy", },
    minimum_length=4,
  )
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let context = match_context(index, report, hits[0], context_units=3)
  assert_eq(context, {
    query: {
      before: "xx ",
      matched: "target",
      after: " yy",
      line: 1,
      column_utf16: 4,
    },
    reference: {
      before: "4 [",
      matched: "target",
      after: "] t",
      line: 4,
      column_utf16: 5,
    },
  })
  assert_eq(verify_match(index, report, hits[0]).reference, "target")
}

///|
test "group_passages partitions every exhaustive binary report without reordering" {
  let documents : Array[Document] = []
  for length in 0..<=3 {
    for bits in 0..<(1 << length) {
      let units = Array::makei(length, fn(i) {
        'a'.to_int() + ((bits >> i) & 1)
      })
      let text = String::from_array(
        units.map(fn(unit) { unit.unsafe_to_char() })[:],
      )
      documents.push({ id: "ref-\{documents.length()}", text, })
    }
  }
  let index = build_index(documents[:], seed_length=1)
  let mut reports = 0
  let mut groups_seen = 0
  let mut occurrences_seen = 0
  for document in documents {
    let report = locate(
      index,
      { id: "query-" + document.id, text: document.text, },
      minimum_length=1,
    )
    let hits = report.matches()
    let groups = group_passages(report)
    let flattened : Array[Match] = []
    let mut previous_start = -1
    let mut previous_end = -1
    for group in groups {
      assert_true(group.occurrences.length() > 0)
      assert_true(
        group.query.units.start > previous_start ||
        (
          group.query.units.start == previous_start &&
          group.query.units.end > previous_end
        ),
      )
      previous_start = group.query.units.start
      previous_end = group.query.units.end
      let references : Map[String, Unit] = Map([])
      for hit in group.occurrences {
        assert_eq(hit.query, group.query)
        references[hit.reference_id] = ()
        flattened.push(hit)
      }
      assert_eq(group.reference_count(), references.length())
    }
    assert_eq(flattened.length(), hits.length())
    for i in 0..<hits.length() {
      assert_eq(flattened[i], hits[i])
    }
    reports += 1
    groups_seen += groups.length()
    occurrences_seen += flattened.length()
  }
  assert_eq(reports, 15)
  assert_true(groups_seen > 0)
  assert_true(groups_seen < occurrences_seen)
}

///|
test "reports produced before an append stay verifiable and keep their source set" {
  let index = build_index(
    [{ id: "A", text: "prefix shared phrase suffix", }],
    seed_length=4,
  )
  let query : Document = { id: "Q", text: "xx shared phrase yy", }
  let report = locate(index, query, minimum_length=4)
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let evidence = verify_match(index, report, hits[0])
  let context = match_context(index, report, hits[0], context_units=5)
  let before_reuse = reference_reuse(index, report)
  index.add_documents([{ id: "B", text: "shared phrase appears again", }])
  assert_eq(locate(index, query, minimum_length=4).matches().length(), 2)
  assert_eq(report.matches(), hits)
  assert_eq(verify_match(index, report, hits[0]), evidence)
  assert_eq(match_context(index, report, hits[0], context_units=5), context)
  assert_eq(reference_reuse(index, report), before_reuse)
  assert_eq(before_reuse.map(fn(row) { row.reference_id }), ["A"])
  let fresh = locate(index, query, minimum_length=4)
  assert_eq(fresh.matches().map(fn(hit) { hit.reference_id }), ["A", "B"])
  assert_eq(fresh.matches().length(), 2)
  let groups = group_passages(fresh)
  assert_eq(groups.length(), 2)
  assert_eq(groups[0].reference_count(), 1)
  assert_eq(groups[1].reference_count(), 1)
}

///|
test "audit_corpus observes references appended in several batches" {
  let index = build_index([{ id: "A", text: "A::token::1", }], seed_length=4)
  assert_eq(audit_corpus(index).length(), 0)
  index.add_documents([{ id: "B", text: "B::token::2", }])
  let one_batch = audit_corpus(index)
  assert_eq(one_batch.map(fn(edge) { (edge.query_id, edge.reference_id) }), [
    ("A", "B"),
    ("B", "A"),
  ])
  index.add_documents([{ id: "C", text: "C::different::3", }])
  let two_batches = audit_corpus(index)
  assert_eq(two_batches.length(), 2)
  assert_eq(two_batches, one_batch)
  assert_eq(index.stats().documents, 3)
}
