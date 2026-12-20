///|
pub struct LocateReport {
  priv query_id : String
  priv query : PreparedText
  priv mode : TextMode
  priv minimum_length : Int32
  priv matches : Array[Match]
  priv stop_reason : StopReason?
  priv stats : QueryStats
}

///|
pub fn LocateReport::query_id(self : LocateReport) -> String {
  self.query_id
}

///|
pub fn LocateReport::matches(self : LocateReport) -> Array[Match] {
  self.matches.copy()
}

///|
pub fn LocateReport::is_complete(self : LocateReport) -> Bool {
  self.stop_reason is None
}

///|
pub fn LocateReport::stop_reason(self : LocateReport) -> StopReason? {
  self.stop_reason
}

///|
pub fn LocateReport::stats(self : LocateReport) -> QueryStats {
  self.stats
}

///|
priv suberror BudgetExhausted {
  OutOfBudget(StopReason)
}

///|
priv struct SearchWork {
  budget : QueryBudget
  mut candidates : Int32
  mut comparisons : Int32
}

///|
fn SearchWork::same(
  self : SearchWork,
  a : Int32,
  b : Int32,
) -> Bool raise BudgetExhausted {
  guard self.comparisons < self.budget.max_comparisons else {
    raise OutOfBudget(ComparisonLimit)
  }
  self.comparisons += 1
  a == b
}

///|
// The predecessor test discards positions inside matches on the same
// diagonal. A hash collision cannot prove a match, even at the seed length.
fn maximal_length(
  work : SearchWork,
  query : Array[Int32],
  q : Int32,
  reference : Array[Int32],
  r : Int32,
) -> Int32 raise BudgetExhausted {
  if q > 0 && r > 0 && work.same(query[q - 1], reference[r - 1]) {
    return 0
  }
  let end = @cmp.minimum(query.length() - q, reference.length() - r)
  for length in 0..<end {
    if !work.same(query[q + length], reference[r + length]) {
      return length
    }
  }
  end
}

///|
fn collect_matches(
  index : PassageIndex,
  query_id : String,
  query : PreparedText,
  minimum_length : Int32,
  include_self : Bool,
  work : SearchWork,
  matches : Array[Match],
) -> Unit raise BudgetExhausted {
  if query.units.length() < minimum_length {
    return
  }
  let seed_length = index.seed_length
  let last = query.units.length() - minimum_length
  let mut hash = initial_seed(query.units, seed_length)
  for q in 0..<=last {
    if index.postings.get(hash) is Some(bucket) {
      for posting in bucket {
        guard work.candidates < work.budget.max_candidates else {
          raise OutOfBudget(CandidateLimit)
        }
        work.candidates += 1
        let reference_id = index.documents[posting.document].id
        if !include_self && reference_id == query_id {
          continue
        }
        let reference = index.texts[posting.document]
        let r = posting.start
        if reference.units.length() - r < minimum_length {
          continue
        }
        let length = maximal_length(work, query.units, q, reference.units, r)
        if length >= minimum_length {
          guard matches.length() < work.budget.max_matches else {
            raise OutOfBudget(MatchLimit)
          }
          matches.push({
            query: query.coordinates(q, q + length),
            reference_id,
            reference: reference.coordinates(r, r + length),
          })
        }
      }
    }
    if q < last {
      hash = roll_seed(
        hash,
        query.units[q],
        query.units[q + seed_length],
        index.leading_factor,
      )
    }
  }
}

///|
fn compare_matches(a : Match, b : Match) -> Int32 {
  let start_order = a.query.units.start.compare(b.query.units.start)
  if start_order != 0 {
    return start_order
  }
  let end_order = a.query.units.end.compare(b.query.units.end)
  if end_order != 0 {
    return end_order
  }
  let id_order = a.reference_id.compare(b.reference_id)
  if id_order != 0 {
    return id_order
  }
  a.reference.units.start.compare(b.reference.units.start)
}

///|
pub fn locate(
  index : PassageIndex,
  document : Document,
  minimum_length~ : Int32 = index.seed_length,
  include_self~ : Bool = false,
  budget~ : QueryBudget = default_query_budget(),
) -> LocateReport raise PassageError {
  guard minimum_length >= index.seed_length else {
    raise InvalidMinimumLength(minimum_length, index.seed_length)
  }
  guard budget.max_candidates >= 0 &&
    budget.max_comparisons >= 0 &&
    budget.max_matches >= 0 else {
    raise InvalidBudget
  }
  validate_document(document, index.limits.max_document_utf16)
  let query = prepare(document, index.mode)
  let matches = []
  let work = { budget, candidates: 0, comparisons: 0, }
  let stop_reason = try {
    collect_matches(
      index,
      document.id,
      query,
      minimum_length,
      include_self,
      work,
      matches,
    )
    None
  } catch {
    OutOfBudget(reason) => Some(reason)
  }
  matches.sort_by(compare_matches)
  {
    query_id: document.id,
    query,
    mode: index.mode,
    minimum_length,
    matches,
    stop_reason,
    stats: {
      candidates_visited: work.candidates,
      units_compared: work.comparisons,
    },
  }
}

///|
/// Recheck the claimed coordinates, text equality, length and maximality.
/// On success, return original slices with whitespace and line breaks intact.
pub fn verify_match(
  index : PassageIndex,
  report : LocateReport,
  hit : Match,
) -> MatchText raise PassageError {
  guard index.mode == report.mode else { raise InvalidMatch }
  guard index.document_ids.get(hit.reference_id) is Some(document) else {
    raise InvalidMatch
  }
  let query = report.query
  let reference = index.texts[document]
  guard query.agrees_with(hit.query) && reference.agrees_with(hit.reference) else {
    raise InvalidMatch
  }
  let q = hit.query.units.start
  let r = hit.reference.units.start
  let length = hit.query.units.end - q
  guard length >= report.minimum_length && length == hit.reference.units.end - r else {
    raise InvalidMatch
  }
  guard q == 0 || r == 0 || query.units[q - 1] != reference.units[r - 1] else {
    raise InvalidMatch
  }
  let qe = q + length
  let re = r + length
  guard qe == query.units.length() ||
    re == reference.units.length() ||
    query.units[qe] != reference.units[re] else {
    raise InvalidMatch
  }
  for i in 0..<length {
    guard query.units[q + i] == reference.units[r + i] else {
      raise InvalidMatch
    }
  }
  {
    query: original_slice(query, hit.query),
    reference: original_slice(reference, hit.reference),
  }
}
