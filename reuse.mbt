///|
/// Reverse-direction reuse: how much of one indexed reference is covered by
/// the hits of a report. covered_units and fraction are measured on the
/// reference side, not the query side. In a partial report they are verified
/// lower bounds and fraction is None.
#derive(Eq, Debug)
pub(all) struct ReferenceReuse {
  reference_id : String
  occurrences : Int32
  covered_units : Int32
  reference_units : Int32
  fraction : Double?
  complete : Bool
}

///|
pub impl ToJson for ReferenceReuse with fn to_json(self) {
  let fraction = match self.fraction {
    Some(value) => Json::number(value)
    None => Json::null()
  }
  {
    "reference_id": self.reference_id,
    "occurrences": self.occurrences,
    "covered_units": self.covered_units,
    "reference_units": self.reference_units,
    "fraction": fraction,
    "complete": self.complete,
  }
}

///|
/// Aggregate the union of matched reference intervals for every reference
/// that has at least one verified hit. Rows sort by reference_id. A reference
/// hit by several overlapping query passages counts each covered unit once.
/// The report must have been produced from this index's mode and layout.
pub fn reference_reuse(
  index : PassageIndex,
  report : LocateReport,
) -> Array[ReferenceReuse] raise PassageError {
  guard index.mode == report.mode else { raise InvalidMatch }
  let grouped : Map[String, Array[Span]] = Map([])
  for hit in report.matches {
    ignore(verify_match(index, report, hit))
    match grouped.get(hit.reference_id) {
      Some(spans) => spans.push(hit.reference.units)
      None => grouped[hit.reference_id] = [hit.reference.units]
    }
  }
  let complete = report.is_complete()
  let rows : Array[ReferenceReuse] = []
  for id, spans in grouped {
    guard index.document_ids.get(id) is Some(document) else {
      raise InvalidMatch
    }
    let reference_units = index.texts[document].units.length()
    let covered_units = span_length(union_spans(spans))
    rows.push({
      reference_id: id,
      occurrences: spans.length(),
      covered_units,
      reference_units,
      fraction: if complete && reference_units > 0 {
        Some(covered_units.to_double() / reference_units.to_double())
      } else {
        None
      },
      complete,
    })
  }
  rows.sort_by(fn(a, b) { a.reference_id.compare(b.reference_id) })
  rows
}
