///|
test "match_context returns original surroundings and CRLF-aware locations" {
  let index = build_index(
    [{ id: "R", text: "1\r\n中shared phrase尾", }],
    seed_length=4,
  )
  let report = locate(
    index,
    { id: "Q", text: "Xshared phraseY", },
    minimum_length=8,
  )
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let context = match_context(index, report, hits[0], context_units=4)
  assert_eq(context, {
    query: {
      before: "X",
      matched: "shared phrase",
      after: "Y",
      line: 1,
      column_utf16: 2,
    },
    reference: {
      before: "1\r\n中",
      matched: "shared phrase",
      after: "尾",
      line: 2,
      column_utf16: 2,
    },
  })
  let tight = match_context(index, report, hits[0], context_units=0)
  assert_eq((tight.query.before, tight.query.after), ("", ""))
  assert_eq(tight.query.column_utf16, 2)
  assert_true(
    try {
      ignore(match_context(index, report, hits[0], context_units=-1))
      false
    } catch {
      InvalidContext(-1) => true
      _ => false
    },
  )
}

///|
test "match_context maps folded whitespace and supplementary scalars back to originals" {
  let index = build_index(
    [{ id: "R", text: "头😀 MATCH尾", }],
    seed_length=3,
    mode=FoldAsciiWhitespace,
  )
  let report = locate(index, { id: "Q", text: "前😀\r\n  MATCH 后", })
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let context = match_context(index, report, hits[0], context_units=2)
  assert_eq(context.query, {
    before: "前",
    matched: "😀\r\n  MATCH",
    after: " 后",
    line: 1,
    column_utf16: 2,
  })
  assert_eq(context.reference, {
    before: "头",
    matched: "😀 MATCH",
    after: "尾",
    line: 1,
    column_utf16: 2,
  })
}

///|
test "context columns count UTF-16 code units after supplementary characters" {
  let index = build_index(
    [{ id: "R", text: "😀\n甲TARGET尾", }],
    seed_length=4,
  )
  let report = locate(
    index,
    { id: "Q", text: "😀xTARGETy", },
    minimum_length=6,
  )
  let hits = report.matches()
  assert_eq(hits.length(), 1)
  let context = match_context(index, report, hits[0], context_units=1)
  assert_eq(context.query, {
    before: "x",
    matched: "TARGET",
    after: "y",
    line: 1,
    column_utf16: 4,
  })
  assert_eq(context.reference, {
    before: "甲",
    matched: "TARGET",
    after: "尾",
    line: 2,
    column_utf16: 2,
  })
}

///|
test "group_passages keeps one-to-many occurrences in query order" {
  let index = build_index([
    { id: "B", text: "可支持离线导出", },
    {
      id: "A",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ])
  let report = locate(index, {
    id: "Q",
    text: "支持离线导出；保留修改记录。",
  })
  let groups = group_passages(report)
  assert_eq(groups.length(), 2)
  assert_eq(groups[0].query.units, { start: 0, end: 6, })
  assert_eq(groups[0].occurrences.length(), 3)
  assert_eq(groups[0].reference_count(), 2)
  assert_eq(
    groups[0].occurrences.map(fn(hit) {
      (hit.reference_id, hit.reference.units.start)
    }),
    [("A", 7), ("A", 14), ("B", 1)],
  )
  assert_eq(groups[1].query.units, { start: 7, end: 13, })
  assert_eq(groups[1].occurrences.length(), 1)
  assert_eq(groups[1].reference_count(), 1)
  assert_eq(groups[1].occurrences[0].reference_id, "A")
  let total = groups.fold(init=0, fn(sum, group) {
    sum + group.occurrences.length()
  })
  assert_eq(total, report.matches().length())
}

///|
test "group_passages represents partial reports and empty reports honestly" {
  let index = build_index([
    { id: "B", text: "可支持离线导出", },
    {
      id: "A",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ])
  let query = { id: "Q", text: "支持离线导出；保留修改记录。", }
  let partial = locate(index, query, budget={
    ..default_query_budget(),
    max_matches: 1,
  })
  assert_false(partial.is_complete())
  let groups = group_passages(partial)
  assert_eq(groups.length(), 1)
  assert_eq(groups[0].occurrences.length(), 1)
  assert_eq(groups[0].occurrences[0].reference_id, "A")
  assert_true(
    group_passages(locate(index, { id: "miss", text: "xx", })).is_empty(),
  )
}

///|
test "reference_reuse measures deduplicated coverage on the reference side" {
  let index = build_index([
    { id: "B", text: "可支持离线导出", },
    {
      id: "A",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ])
  let report = locate(index, {
    id: "Q",
    text: "支持离线导出；保留修改记录。",
  })
  let rows = reference_reuse(index, report)
  assert_eq(rows.length(), 2)
  assert_eq(
    rows.map(fn(row) {
      (
        row.reference_id,
        row.occurrences,
        row.covered_units,
        row.reference_units,
        row.complete,
      )
    }),
    [("A", 3, 18, 20, true), ("B", 1, 6, 7, true)],
  )
  assert_eq(rows[0].fraction, Some(18.0 / 20.0))
  assert_eq(rows[1].fraction, Some(6.0 / 7.0))
}

///|
test "reference_reuse handles partial reports, folded units, and invalid pairs" {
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
  let partial = reference_reuse(index, report)
  assert_eq(partial.length(), 1)
  assert_eq(
    (
      partial[0].reference_id,
      partial[0].occurrences,
      partial[0].covered_units,
      partial[0].fraction,
      partial[0].complete,
    ),
    ("A", 1, 6, None, false),
  )
  let folded = build_index(
    [{ id: "R", text: "A\r\n  B", }],
    seed_length=2,
    mode=FoldAsciiWhitespace,
  )
  let folded_report = locate(folded, { id: "Q", text: "A B", })
  assert_eq(reference_reuse(folded, folded_report), [
    {
      reference_id: "R",
      occurrences: 1,
      covered_units: 3,
      reference_units: 3,
      fraction: Some(1.0),
      complete: true,
    },
  ])
  let other = build_index([{ id: "C", text: "保留修改记录", }])
  let exact_report = locate(other, { id: "Q", text: "保留修改记录", })
  assert_true(
    try {
      ignore(reference_reuse(index, exact_report))
      false
    } catch {
      InvalidMatch => true
      _ => false
    },
  )
}
