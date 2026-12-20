///|
fn union_spans(spans : Array[Span]) -> Array[Span] {
  spans.sort_by(fn(a, b) {
    if a.start == b.start {
      a.end.compare(b.end)
    } else {
      a.start.compare(b.start)
    }
  })
  let merged = []
  for span in spans {
    if merged.is_empty() {
      merged.push(span)
      continue
    }
    let last = merged.length() - 1
    let previous = merged[last]
    if span.start > previous.end {
      merged.push(span)
    } else if span.end > previous.end {
      merged[last] = { start: previous.start, end: span.end, }
    }
  }
  merged
}

///|
// Both inputs are sorted and internally disjoint. Keep an exclusion active
// when it extends into the next source interval.
fn subtract_spans(
  source : ArrayView[Span],
  removed : Array[Span],
) -> Array[Span] {
  let remaining = []
  let mut i = 0
  for span in source {
    let mut start = span.start
    while i < removed.length() && removed[i].start < span.end {
      let cut = removed[i]
      if cut.end <= start {
        i += 1
        continue
      }
      if start < cut.start {
        remaining.push({ start, end: cut.start, })
      }
      start = cut.end
      if start >= span.end {
        break
      }
      i += 1
    }
    if start < span.end {
      remaining.push({ start, end: span.end, })
    }
  }
  remaining
}

///|
fn span_length(spans : Array[Span]) -> Int32 {
  let mut count = 0
  for span in spans {
    count += span.end - span.start
  }
  count
}

///|
fn exclusion_units(
  query : PreparedText,
  exclusions : ArrayView[Span],
) -> Array[Span] raise PassageError {
  let units = []
  for span in exclusions {
    guard span.start <= span.end &&
      query.unit_boundary(span.start) is Some(start) &&
      query.unit_boundary(span.end) is Some(end) else {
      raise InvalidExclusion(span)
    }
    if start != end {
      units.push({ start, end, })
    }
  }
  union_spans(units)
}

///|
fn coverage_by_reference(
  matches : Array[Match],
  excluded : Array[Span],
) -> Array[ReferenceCoverage] {
  let grouped : Map[String, Array[Span]] = Map([])
  for hit in matches {
    match grouped.get(hit.reference_id) {
      Some(spans) => spans.push(hit.query.units)
      None => grouped[hit.reference_id] = [hit.query.units]
    }
  }
  // Intersect the union of this reference's spans with the eligible text.
  // Binary search into exclusions avoids rescanning the whole exclusion list
  // for each reference when the report spans many documents.
  let exclusion_prefix = [0]
  for span in excluded {
    exclusion_prefix.push(
      exclusion_prefix[exclusion_prefix.length() - 1] + span.end - span.start,
    )
  }
  let coverage = []
  for id, spans in grouped {
    let occurrences = spans.length()
    let mut covered_units = 0
    for span in union_spans(spans) {
      covered_units += span.end -
        span.start -
        (
          excluded_before(excluded, exclusion_prefix, span.end) -
          excluded_before(excluded, exclusion_prefix, span.start)
        )
    }
    coverage.push({ reference_id: id, occurrences, covered_units, })
  }
  coverage.sort_by(fn(a, b) { a.reference_id.compare(b.reference_id) })
  coverage
}

///|
fn excluded_before(
  excluded : Array[Span],
  prefix : Array[Int32],
  point : Int32,
) -> Int32 {
  let mut lo = 0
  let mut hi = excluded.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if excluded[mid].end <= point {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < excluded.length() && excluded[lo].start < point {
    prefix[lo] + point - excluded[lo].start
  } else {
    prefix[lo]
  }
}

///|
/// Recompute union coverage with exclusion ranges in original UTF-16 units.
pub fn coverage(
  report : LocateReport,
  exclusions~ : ArrayView[Span] = [],
) -> Coverage raise PassageError {
  let query = report.query
  let total_units = query.units.length()
  let complete = report.is_complete()
  let excluded = exclusion_units(query, exclusions)
  let excluded_units = span_length(excluded)
  let eligible_units = total_units - excluded_units
  let raw_covered = union_spans(report.matches.map(fn(hit) { hit.query.units }))
  let covered = subtract_spans(raw_covered[:], excluded)
  let covered_units = span_length(covered)
  let coordinates = fn(span : Span) { query.coordinates(span.start, span.end) }
  let uncovered = if complete {
    let full : Array[Span] = if total_units > 0 {
      [{ start: 0, end: total_units, }]
    } else {
      []
    }
    let full_eligible = subtract_spans(full[:], excluded)
    Some(subtract_spans(full_eligible[:], covered).map(coordinates))
  } else {
    None
  }
  {
    complete,
    total_units,
    raw_covered_units: span_length(raw_covered),
    excluded_units,
    eligible_units,
    covered_units,
    fraction: if complete && eligible_units > 0 {
      Some(covered_units.to_double() / eligible_units.to_double())
    } else {
      None
    },
    covered: covered.map(coordinates),
    excluded: excluded.map(coordinates),
    uncovered,
    by_reference: coverage_by_reference(report.matches, excluded),
  }
}
