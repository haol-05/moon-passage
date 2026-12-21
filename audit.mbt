///|
/// One directed reuse edge between two indexed documents. Counts describe how
/// much of the query is covered by this single reference. When complete is
/// false the counts are verified lower bounds and fraction is None.
#derive(Eq, Debug)
pub(all) struct CorpusOverlap {
  query_id : String
  reference_id : String
  occurrences : Int32
  covered_units : Int32
  query_units : Int32
  fraction : Double?
  complete : Bool
}

///|
pub impl ToJson for CorpusOverlap with fn to_json(self) {
  let fraction = match self.fraction {
    Some(value) => Json::number(value)
    None => Json::null()
  }
  {
    "query_id": self.query_id,
    "reference_id": self.reference_id,
    "occurrences": self.occurrences,
    "covered_units": self.covered_units,
    "query_units": self.query_units,
    "fraction": fraction,
    "complete": self.complete,
  }
}

///|
/// Compare every indexed document against the other documents using the
/// index mode and the same per-query budget. Only observed directed pairs with
/// at least one match are returned, sorted by query_id and reference_id.
/// A budget cutoff affects only its query; its rows are lower bounds.
pub fn audit_corpus(
  index : PassageIndex,
  minimum_length~ : Int32 = index.seed_length,
  budget~ : QueryBudget = default_query_budget(),
) -> Array[CorpusOverlap] raise PassageError {
  guard minimum_length >= index.seed_length else {
    raise InvalidMinimumLength(minimum_length, index.seed_length)
  }
  guard budget.max_candidates >= 0 &&
    budget.max_comparisons >= 0 &&
    budget.max_matches >= 0 else {
    raise InvalidBudget
  }
  let rows = []
  for document in index.documents {
    let report = locate(
      index,
      document,
      minimum_length~,
      include_self=false,
      budget~,
    )
    let metrics = coverage(report)
    for item in metrics.by_reference {
      rows.push({
        query_id: document.id,
        reference_id: item.reference_id,
        occurrences: item.occurrences,
        covered_units: item.covered_units,
        query_units: metrics.total_units,
        fraction: if metrics.complete && metrics.total_units > 0 {
          Some(item.covered_units.to_double() / metrics.total_units.to_double())
        } else {
          None
        },
        complete: metrics.complete,
      })
    }
  }
  rows.sort_by(fn(a, b) {
    let query_order = a.query_id.compare(b.query_id)
    if query_order != 0 {
      query_order
    } else {
      a.reference_id.compare(b.reference_id)
    }
  })
  rows
}
