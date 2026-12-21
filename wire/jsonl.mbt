///|
pub(all) struct QueryInput {
  document : @passage.Document
  exclude_utf16 : Array[@passage.Span]
}

///|
#derive(Debug)
pub(all) suberror InputError {
  InvalidRecord(Int32, String)
}

///|
fn parse_line(
  line : StringView,
  number : Int32,
) -> Map[String, Json] raise InputError {
  let parsed = @json.parse(line, reject_duplicate_keys=true) catch {
    error => raise InvalidRecord(number, error.to_string())
  }
  guard parsed is Object(fields) else {
    raise InvalidRecord(number, "expected a JSON object")
  }
  fields
}

///|
fn read_document(
  fields : Map[String, Json],
  line : Int32,
) -> @passage.Document raise InputError {
  guard fields.get("id") is Some(String(id)) && !id.is_empty() else {
    raise InvalidRecord(line, "id must be a non-empty string")
  }
  guard fields.get("text") is Some(String(text)) else {
    raise InvalidRecord(line, "text must be a string")
  }
  { id, text, }
}

///|
pub fn decode_references(
  source : String,
  max_records~ : Int32 = @passage.default_index_limits().max_documents,
) -> Array[@passage.Document] raise InputError {
  let documents = []
  let mut number = 0
  for line in source.split("\n") {
    number += 1
    if line.trim(chars=" \t\r").is_empty() {
      continue
    }
    guard documents.length() < max_records else {
      raise InvalidRecord(number, "reference record limit exceeded")
    }
    let fields = parse_line(line, number)
    guard fields.length() == 2 else {
      raise InvalidRecord(number, "reference fields must be id and text")
    }
    documents.push(read_document(fields, number))
  }
  documents
}

///|
fn read_exclusions(
  fields : Map[String, Json],
  line : Int32,
) -> Array[@passage.Span] raise InputError {
  guard fields.get("exclude_utf16") is Some(value) else { return [] }
  guard value is Array(items) else {
    raise InvalidRecord(
      line, "exclude_utf16 must be an array of [start, end] ranges",
    )
  }
  let spans : Array[@passage.Span] = []
  for item in items {
    guard item is Array([Number(a, ..), Number(b, ..)]) &&
      a >= 0.0 &&
      a <= 715827882.0 &&
      b >= a &&
      b <= 715827882.0 &&
      a == a.to_int().to_double() &&
      b == b.to_int().to_double() else {
      raise InvalidRecord(
        line, "expected two non-negative integer UTF-16 offsets in order",
      )
    }
    spans.push({ start: a.to_int(), end: b.to_int(), })
  }
  spans
}

///|
pub fn decode_queries(
  source : String,
  max_records~ : Int32 = 20_000,
) -> Array[QueryInput] raise InputError {
  let queries = []
  let ids : Map[String, Unit] = Map([])
  let mut number = 0
  for line in source.split("\n") {
    number += 1
    if line.trim(chars=" \t\r").is_empty() {
      continue
    }
    guard queries.length() < max_records else {
      raise InvalidRecord(number, "query record limit exceeded")
    }
    let fields = parse_line(line, number)
    let document = read_document(fields, number)
    let extra = if fields.contains("exclude_utf16") { 1 } else { 0 }
    guard fields.length() == 2 + extra else {
      raise InvalidRecord(
        number, "query fields must be id, text and optional exclude_utf16",
      )
    }
    guard !ids.contains(document.id) else {
      raise InvalidRecord(number, "duplicate query ID: " + document.id)
    }
    ids[document.id] = ()
    queries.push({ document, exclude_utf16: read_exclusions(fields, number), })
  }
  queries
}

///|
pub fn encode_report(
  report : @passage.LocateReport,
  coverage : @passage.Coverage,
) -> Json {
  let stop = match report.stop_reason() {
    Some(CandidateLimit) => Json::string("candidate_limit")
    Some(ComparisonLimit) => Json::string("comparison_limit")
    Some(MatchLimit) => Json::string("match_limit")
    None => Json::null()
  }
  {
    "schema_version": 1,
    "query_id": report.query_id(),
    "complete": report.is_complete(),
    "stop_reason": stop,
    "matches": report.matches(),
    "stats": report.stats(),
    "coverage": coverage,
  }
}

///|
/// Encode a complete corpus audit result. Each edge keeps its own complete
/// flag; an incomplete edge is a verified lower bound from its query budget.
pub fn encode_audit(
  edges : Array[@passage.CorpusOverlap],
  stats : @passage.IndexStats,
) -> Json {
  let rows = edges.map(fn(edge) { Json(edge) })
  {
    "schema_version": 1,
    "index": stats,
    "edge_count": edges.length(),
    "edges": Json::array(rows),
  }
}
