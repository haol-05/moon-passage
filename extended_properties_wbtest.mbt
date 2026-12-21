///|
fn incremental_documents() -> Array[Document] {
  [
    { id: "doc-01", text: "Alpha shared checkpoint", },
    { id: "doc-02", text: "alpha   SHARED checkpoint!", },
    { id: "doc-03", text: "beta unique tail", },
    { id: "doc-04", text: "BETA Unique tail?", },
    { id: "doc-05", text: "Alpha shared checkpoint and more", },
    { id: "doc-06", text: "common phrase::shared::value", },
    { id: "doc-07", text: "common phrase::shared::other", },
    { id: "doc-08", text: "😀 common phrase", },
    { id: "doc-09", text: "common\r\nphrase::shared::value", },
    { id: "doc-10", text: "unrelated text entirely", },
  ]
}

///|
test "incremental appends agree with fresh builds across every mode and budget" {
  let documents = incremental_documents()
  let modes : Array[TextMode] = [
    Exact,
    FoldAsciiWhitespace,
    FoldAsciiCase,
    FoldAsciiCaseWhitespace,
  ]
  for mode in modes {
    let fresh = build_index(documents[:], seed_length=4, mode~)
    let growing = build_index(documents[:2], seed_length=4, mode~)
    growing.add_documents(documents[2:6])
    growing.add_documents(documents[6:8])
    growing.add_documents(documents[8:])
    assert_eq(growing.stats(), fresh.stats())
    assert_eq(growing.stats().documents, 10)
    for original in documents {
      let query : Document = {
        id: "query-" + original.id,
        text: original.text,
      }
      let actual = locate(growing, query, minimum_length=4)
      let rebuilt = locate(fresh, query, minimum_length=4)
      assert_eq(actual.matches(), rebuilt.matches())
      assert_eq(actual.stats(), rebuilt.stats())
      assert_eq(actual.stop_reason(), rebuilt.stop_reason())
      assert_eq(
        reference_reuse(growing, actual),
        reference_reuse(fresh, rebuilt),
      )
      assert_eq(group_passages(actual), group_passages(rebuilt))
    }
    let probe : Document = {
      id: "probe",
      text: "alpha shared checkpoint common phrase shared value beta",
    }
    let tight = { max_candidates: 24, max_comparisons: 160, max_matches: 2, }
    let incremental_partial = locate(
      growing,
      probe,
      minimum_length=4,
      budget=tight,
    )
    let fresh_partial = locate(fresh, probe, minimum_length=4, budget=tight)
    assert_eq(incremental_partial.matches(), fresh_partial.matches())
    assert_eq(incremental_partial.stats(), fresh_partial.stats())
    assert_eq(incremental_partial.stop_reason(), fresh_partial.stop_reason())
    assert_eq(
      reference_reuse(growing, incremental_partial),
      reference_reuse(fresh, fresh_partial),
    )
    assert_eq(audit_corpus(growing), audit_corpus(fresh))
  }
}

///|
test "reference_reuse agrees with independent reference-side bitmasks" {
  let documents : Array[Document] = []
  for length in 0..<=3 {
    for bits in 0..<(1 << length) {
      let units = Array::makei(length, fn(i) {
        'a'.to_int() + ((bits >> i) & 1)
      })
      let text = String::from_array(
        units.map(fn(unit) { unit.unsafe_to_char() })[:],
      )
      documents.push({ id: "doc-\{documents.length()}", text, })
    }
  }
  let index = build_index(documents[:], seed_length=1)
  let mut checked_reports = 0
  for query in documents {
    let report = locate(index, { id: "query-" + query.id, text: query.text, })
    assert_true(report.is_complete())
    let hits = report.matches()
    let expected : Array[ReferenceReuse] = []
    for document in documents {
      let total = document.text.length()
      if total == 0 {
        continue
      }
      let mask = Array::make(total, false)
      let mut occurrences = 0
      for hit in hits {
        if hit.reference_id == document.id {
          occurrences += 1
          for unit in hit.reference.units.start..<hit.reference.units.end {
            mask[unit] = true
          }
        }
      }
      if occurrences > 0 {
        let mut covered = 0
        for used in mask {
          if used {
            covered += 1
          }
        }
        expected.push({
          reference_id: document.id,
          occurrences,
          covered_units: covered,
          reference_units: total,
          fraction: Some(covered.to_double() / total.to_double()),
          complete: true,
        })
      }
    }
    expected.sort_by(fn(a, b) { a.reference_id.compare(b.reference_id) })
    let actual = reference_reuse(index, report)
    assert_eq(actual, expected)
    checked_reports += 1
  }
  assert_eq(checked_reports, 15)
}

///|
test "reference_reuse keeps verified lower bounds on every partial row" {
  let index = build_index(
    [
      { id: "R0", text: "shared tail", },
      { id: "R1", text: "shared body", },
      { id: "R2", text: "shared head", },
    ],
    seed_length=5,
  )
  let report = locate(index, { id: "Q", text: "xx shared yy", }, budget={
    max_candidates: 100,
    max_comparisons: 100,
    max_matches: 1,
  })
  assert_eq(report.stop_reason(), Some(MatchLimit))
  let rows = reference_reuse(index, report)
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].reference_id, "R0")
  assert_eq(rows[0].occurrences, 1)
  assert_eq(rows[0].covered_units, 7)
  assert_eq(rows[0].reference_units, 11)
  assert_eq(rows[0].fraction, None)
  assert_false(rows[0].complete)
}

///|
test "match_context clamps extreme windows and works on partial reports" {
  let index = build_index([
    { id: "B", text: "可支持离线导出", },
    {
      id: "A",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ])
  let report = locate(
    index,
    { id: "Q", text: "支持离线导出；保留修改记录。", },
    budget={ ..default_query_budget(), max_matches: 1, },
  )
  assert_false(report.is_complete())
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let context = match_context(
    index,
    report,
    hits[0],
    context_units=2_147_483_647,
  )
  assert_eq(context, {
    query: {
      before: "",
      matched: "支持离线导出",
      after: "；保留修改记录。",
      line: 1,
      column_utf16: 1,
    },
    reference: {
      before: "保留修改记录，",
      matched: "支持离线导出",
      after: "！支持离线导出",
      line: 1,
      column_utf16: 8,
    },
  })
  let folded = build_index(
    [{ id: "R", text: "out of scope", }],
    seed_length=4,
    mode=FoldAsciiWhitespace,
  )
  assert_true(
    try {
      ignore(match_context(folded, report, hits[0], context_units=1))
      false
    } catch {
      InvalidMatch => true
      _ => false
    },
  )
}

///|
test "match_context keeps each side independent at document boundaries" {
  let index = build_index([{ id: "R", text: "0123456789", }], seed_length=3)
  let report = locate(index, { id: "Q", text: "xx567yy", }, minimum_length=3)
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let wide = match_context(index, report, hits[0], context_units=100)
  assert_eq(wide.query.before, "xx")
  assert_eq(wide.query.matched, "567")
  assert_eq(wide.query.after, "yy")
  assert_eq(wide.query.column_utf16, 3)
  assert_eq(wide.reference.before, "01234")
  assert_eq(wide.reference.after, "89")
  assert_eq(wide.reference.column_utf16, 6)
  let narrow = match_context(index, report, hits[0], context_units=1)
  assert_eq((narrow.query.before, narrow.query.after), ("x", "y"))
  assert_eq((narrow.reference.before, narrow.reference.after), ("4", "8"))
}
