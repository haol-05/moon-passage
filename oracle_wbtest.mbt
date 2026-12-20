///|
// Enumerate all interval lengths independently of the index, rolling hashes,
// and rightward extension. Keep exactly those that cannot grow on either end.
fn brute_force(
  query : Array[Int32],
  reference : Array[Int32],
  minimum : Int32,
) -> Array[(Int32, Int32, Int32)] {
  let result = []
  for q in 0..<query.length() {
    for end in (q + 1)..<=query.length() {
      let length = end - q
      if length < minimum {
        continue
      }
      for r in 0..<=(reference.length() - length) {
        if query[q:end] != reference[r:r + length] {
          continue
        }
        let can_grow_left = q > 0 && r > 0 && query[q - 1] == reference[r - 1]
        let can_grow_right = end < query.length() &&
          r + length < reference.length() &&
          query[end] == reference[r + length]
        if !can_grow_left && !can_grow_right {
          result.push((q, end, r))
        }
      }
    }
  }
  result
}

///|
test "exhaustive independent oracle on 19845 pairs and thresholds" {
  let strings = [(String::from_array([]), [])]
  for length in 1..<=5 {
    for bits in 0..<(1 << length) {
      let units = Array::makei(length, fn(i) {
        'a'.to_int() + ((bits >> i) & 1)
      })
      let text = String::from_array(
        units.map(fn(unit) { unit.unsafe_to_char() })[:],
      )
      strings.push((text, units))
    }
  }
  let mut cases = 0
  for item in strings {
    let (reference, r) = item
    let index = build_index(
      [{ id: "reference", text: reference, }],
      seed_length=1,
    )
    for other in strings {
      let (query, q) = other
      for minimum in 1..<=5 {
        let result = locate(
          index,
          { id: "query", text: query, },
          minimum_length=minimum,
        )
        assert_true(result.is_complete())
        let actual = result
          .matches()
          .map(fn(hit) {
            (
              hit.query.units.start,
              hit.query.units.end,
              hit.reference.units.start,
            )
          })
        assert_eq(actual, brute_force(q, r, minimum))
        cases += 1
      }
    }
  }
  assert_eq(cases, 19_845)
}

///|
test "coverage and per-reference counts agree with character masks" {
  let query = { id: "Q", text: "abacabacabaz", }
  let refs : Array[Document] = [
    { id: "A", text: "abacab", },
    { id: "B", text: "caba", },
    { id: "C", text: "abazaba", },
  ]
  let report = locate(build_index(refs[:], seed_length=2), query)
  let hits = report.matches()
  let size = query.text.length()
  for a in 0..<=size {
    for b in a..<=size {
      let cuts : Array[Span] = [{ start: a, end: b, }, { start: 2, end: 5, }]
      let result = coverage(report, exclusions=cuts[:])
      let mut excluded = 0
      let mut raw_covered = 0
      let mut net_covered = 0
      let mut uncovered = 0
      let by_reference = Map([("A", 0), ("B", 0), ("C", 0)])
      for i in 0..<size {
        let keep = !(a <= i && i < b) && !(2 <= i && i < 5)
        let contains = fn(hit : Match) {
          hit.query.units.start <= i && i < hit.query.units.end
        }
        let hit = hits.any(contains)
        if !keep {
          excluded += 1
        }
        if hit {
          raw_covered += 1
        }
        if keep && hit {
          net_covered += 1
        }
        if keep && !hit {
          uncovered += 1
        }
        for reference in refs {
          if keep &&
            hits.any(fn(hit) {
              hit.reference_id == reference.id && contains(hit)
            }) {
            by_reference[reference.id] = by_reference[reference.id] + 1
          }
        }
      }
      assert_eq(result.excluded_units, excluded)
      assert_eq(result.raw_covered_units, raw_covered)
      assert_eq(result.eligible_units, size - excluded)
      assert_eq(result.covered_units, net_covered)
      guard result.uncovered is Some(gaps) else {
        fail("complete report has no gaps field")
      }
      assert_eq(span_length(gaps.map(fn(span) { span.units })), uncovered)
      for row in result.by_reference {
        assert_eq(row.covered_units, by_reference[row.reference_id])
      }
    }
  }
}
