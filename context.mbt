///|
fn line_column_utf16(text : String, offset : Int32) -> (Int32, Int32) {
  let units = text.code_units()
  let mut line = 1
  let mut line_start = 0
  for i in 0..<offset {
    if units[i].to_int() == 10 {
      line += 1
      line_start = i + 1
    }
  }
  (line, offset - line_start + 1)
}

///|
fn original_between_units(
  prepared : PreparedText,
  start : Int32,
  end : Int32,
) -> String {
  let from = prepared.boundaries[start].utf16
  let to = prepared.boundaries[end].utf16
  prepared.original[from:to].to_owned()
}

///|
fn text_context(
  prepared : PreparedText,
  span : Span,
  matched : String,
  radius : Int32,
) -> TextContext {
  let total = prepared.units.length()
  let before_start = if radius < span.start { span.start - radius } else { 0 }
  let remaining = total - span.end
  let after_end = if radius < remaining { span.end + radius } else { total }
  let start_utf16 = prepared.boundaries[span.start].utf16
  let (line, column_utf16) = line_column_utf16(prepared.original, start_utf16)
  {
    before: original_between_units(prepared, before_start, span.start),
    matched,
    after: original_between_units(prepared, span.end, after_end),
    line,
    column_utf16,
  }
}

///|
/// Recheck a match and return original text around it. context_units counts
/// comparison units taken independently before and after the match on each
/// side; it may be zero and is clamped at document boundaries. Lines end at
/// LF (CRLF is handled as one terminator); columns count UTF-16 code units.
pub fn match_context(
  index : PassageIndex,
  report : LocateReport,
  hit : Match,
  context_units~ : Int32 = 24,
) -> MatchContext raise PassageError {
  guard context_units >= 0 else { raise InvalidContext(context_units) }
  let originals = verify_match(index, report, hit)
  guard index.document_ids.get(hit.reference_id) is Some(reference_index) else {
    raise InvalidMatch
  }
  let reference = index.texts[reference_index]
  {
    query: text_context(
      report.query,
      hit.query.units,
      originals.query,
      context_units,
    ),
    reference: text_context(
      reference,
      hit.reference.units,
      originals.reference,
      context_units,
    ),
  }
}
