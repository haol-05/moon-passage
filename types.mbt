///|
/// Comparison rules for both the query and all indexed documents.
/// ASCII modes map only A-Z to a-z; non-ASCII case and normalization stay
/// untouched. Whitespace modes collapse ASCII space, tab, CR and LF runs.
#derive(Eq, Debug)
pub(all) enum TextMode {
  Exact
  FoldAsciiWhitespace
  FoldAsciiCase
  FoldAsciiCaseWhitespace
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct Document {
  id : String
  text : String
}

///|
/// A zero-based, half-open interval.
#derive(Eq, Debug, ToJson)
pub(all) struct Span {
  start : Int32
  end : Int32
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TextSpan {
  units : Span
  scalars : Span
  utf8 : Span
  utf16 : Span
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct Match {
  query : TextSpan
  reference_id : String
  reference : TextSpan
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MatchText {
  query : String
  reference : String
}

///|
/// Original text around one verified match. before and after contain up to
/// the requested number of comparison units; line is 1-based and
/// column_utf16 counts UTF-16 code units from the last LF plus one.
#derive(Eq, Debug, ToJson)
pub(all) struct TextContext {
  before : String
  matched : String
  after : String
  line : Int32
  column_utf16 : Int32
}

///|
/// Verified match text with independently clipped query and reference context.
#derive(Eq, Debug, ToJson)
pub(all) struct MatchContext {
  query : TextContext
  reference : TextContext
}

///|
#derive(Eq, Debug)
pub(all) struct IndexLimits {
  max_documents : Int32
  max_document_utf16 : Int32
  max_corpus_utf16 : Int32
}

///|
pub fn default_index_limits() -> IndexLimits {
  {
    max_documents: 20_000,
    max_document_utf16: 500_000,
    max_corpus_utf16: 2_000_000,
  }
}

///|
#derive(Eq, Debug)
pub(all) struct QueryBudget {
  max_candidates : Int32
  max_comparisons : Int32
  max_matches : Int32
}

///|
pub fn default_query_budget() -> QueryBudget {
  {
    max_candidates: 1_000_000,
    max_comparisons: 8_000_000,
    max_matches: 20_000,
  }
}

///|
#derive(Eq, Debug)
pub(all) enum StopReason {
  CandidateLimit
  ComparisonLimit
  MatchLimit
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct QueryStats {
  candidates_visited : Int32
  units_compared : Int32
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct IndexStats {
  documents : Int32
  comparison_units : Int32
  original_utf16 : Int32
  distinct_seed_hashes : Int32
  postings : Int32
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct ReferenceCoverage {
  reference_id : String
  occurrences : Int32
  covered_units : Int32
}

///|
/// If complete is false, covered counts and spans describe verified lower
/// bounds. In that case uncovered is unavailable and fraction is None.
#derive(Debug)
pub(all) struct Coverage {
  complete : Bool
  total_units : Int32
  raw_covered_units : Int32
  excluded_units : Int32
  eligible_units : Int32
  covered_units : Int32
  fraction : Double?
  covered : Array[TextSpan]
  excluded : Array[TextSpan]
  uncovered : Array[TextSpan]?
  by_reference : Array[ReferenceCoverage]
}

///|
pub impl ToJson for Coverage with fn to_json(self) {
  let fraction = match self.fraction {
    Some(value) => Json::number(value)
    None => Json::null()
  }
  let uncovered = match self.uncovered {
    Some(spans) => Json::array(spans.map(fn(span) { Json(span) }))
    None => Json::null()
  }
  {
    "complete": self.complete,
    "total_units": self.total_units,
    "raw_covered_units": self.raw_covered_units,
    "excluded_units": self.excluded_units,
    "eligible_units": self.eligible_units,
    "covered_units": self.covered_units,
    "fraction": fraction,
    "covered": self.covered,
    "excluded": self.excluded,
    "uncovered": uncovered,
    "by_reference": self.by_reference,
  }
}

///|
#derive(Debug)
pub(all) suberror PassageError {
  InvalidSeedLength(Int32)
  InvalidLimits
  InvalidMinimumLength(Int32, Int32)
  InvalidBudget
  EmptyDocumentId
  DuplicateDocumentId(String)
  InvalidUnicode(String, Int32)
  DocumentLimit(Int32)
  DocumentTooLong(String, Int32)
  CorpusTooLong(Int32)
  InvalidExclusion(Span)
  InvalidContext(Int32)
  InvalidMatch
}
