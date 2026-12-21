///|
let usage : String =
  #| MoonPassage review | Group passages and attach original context
  #| Usage: review REFERENCE.jsonl QUERY.jsonl [options]
  #|   --min N             Minimum matched units (default 6)
  #|   --seed N            Seed length, 1..256 and <= min (default min(6, min))
  #|   --fold-whitespace   Fold ASCII space, tab, CR and LF runs
  #|   --fold-case         Fold ASCII A-Z to a-z; may combine with whitespace
  #|   --include-self      Compare records with the same ID
  #|   --context N         Context units on each side (default 24)
  #|   --max-candidates N  Postings visited per query (default 1000000)
  #|   --max-comparisons N Unit comparisons per query (default 8000000)
  #|   --max-matches N     Matches kept per query (default 20000)
  #| Each input file is UTF-8 JSONL (up to 16 MiB). Output is one JSON object
  #| per query with grouped passages, original context and reference reuse.
  #| Exit 3 means at least one query produced a partial report.

///|
priv suberror CliError {
  Usage(String)
  ReadFile(String, String)
}

///|
impl Show for CliError with fn output(self, logger) {
  match self {
    Usage(reason) => logger.write_string(reason + " (see --help)")
    ReadFile(path, reason) => logger.write_string(path + ": " + reason)
  }
}

///|
priv struct Options {
  references : String
  queries : String
  minimum : Int32
  seed : Int32
  mode : @passage.TextMode
  include_self : Bool
  context_units : Int32
  budget : @passage.QueryBudget
}

///|
fn parse_args(args : ArrayView[String]) -> Options raise CliError {
  guard args.length() >= 2 else {
    raise Usage("provide references and queries")
  }
  let mut minimum = 6
  let mut seed = None
  let mut fold_whitespace = false
  let mut fold_case = false
  let mut include_self = false
  let mut context_units = 24
  let mut budget = @passage.default_query_budget()
  let seen : Map[String, Unit] = Map([])
  let mut i = 2
  while i < args.length() {
    let flag = args[i]
    i += 1
    guard !seen.contains(flag) else { raise Usage("duplicate option: " + flag) }
    seen[flag] = ()
    match flag {
      "--fold-whitespace" => fold_whitespace = true
      "--fold-case" => fold_case = true
      "--include-self" => include_self = true
      "--min"
      | "--seed"
      | "--context"
      | "--max-candidates"
      | "--max-comparisons"
      | "--max-matches" => {
        let message = "expected a non-negative integer after " + flag
        guard i < args.length() else { raise Usage(message) }
        let value = @string.parse_int(args[i]) catch {
          _ => raise Usage(message)
        }
        guard value >= 0 else { raise Usage(message) }
        i += 1
        match flag {
          "--min" => minimum = value
          "--seed" => seed = Some(value)
          "--context" => context_units = value
          "--max-candidates" => budget = { ..budget, max_candidates: value, }
          "--max-comparisons" => budget = { ..budget, max_comparisons: value, }
          _ => budget = { ..budget, max_matches: value, }
        }
      }
      _ => raise Usage("unknown option: " + flag)
    }
  }
  let seed = seed.unwrap_or(if minimum < 6 { minimum } else { 6 })
  guard seed >= 1 && seed <= 256 && minimum >= seed else {
    raise Usage("require 1 <= seed <= 256 and seed <= minimum")
  }
  let mode : @passage.TextMode = if fold_whitespace && fold_case {
    FoldAsciiCaseWhitespace
  } else if fold_whitespace {
    FoldAsciiWhitespace
  } else if fold_case {
    FoldAsciiCase
  } else {
    Exact
  }
  {
    references: args[0],
    queries: args[1],
    minimum,
    seed,
    mode,
    include_self,
    context_units,
    budget,
  }
}

///|
fn read_text(path : String) -> String raise CliError {
  let data = read_file(path, 16 * 1024 * 1024)
  let message = data[1:].to_owned()
  guard data[0:1] == "1" else { raise ReadFile(path, message) }
  message
}

///|
fn encode_review(
  index : @passage.PassageIndex,
  report : @passage.LocateReport,
  metrics : @passage.Coverage,
  context_units : Int32,
) -> Json raise @passage.PassageError {
  let groups = @passage.group_passages(report)
  let group_rows : Array[Json] = []
  for group in groups {
    let occurrence_rows : Array[Json] = []
    for hit in group.occurrences {
      let context = @passage.match_context(index, report, hit, context_units~)
      occurrence_rows.push({
        "reference_id": hit.reference_id,
        "query": hit.query,
        "reference": hit.reference,
        "context": Json(context),
      })
    }
    group_rows.push({
      "query": group.query,
      "reference_count": group.reference_count(),
      "occurrences": Json::array(occurrence_rows),
    })
  }
  let reuse = @passage.reference_reuse(index, report)
  let reuse_rows = reuse.map(fn(row) { Json(row) })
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
    "stats": report.stats(),
    "coverage": metrics,
    "groups": Json::array(group_rows),
    "references": Json::array(reuse_rows),
  }
}

///|
fn run(args : ArrayView[String]) -> Int32 raise {
  let options = parse_args(args)
  let references = @wire.decode_references(read_text(options.references)) catch {
    @wire.InvalidRecord(line, reason) =>
      raise ReadFile(options.references, "line \{line}: \{reason}")
    error => raise error
  }
  let queries = @wire.decode_queries(read_text(options.queries)) catch {
    @wire.InvalidRecord(line, reason) =>
      raise ReadFile(options.queries, "line \{line}: \{reason}")
    error => raise error
  }
  let index = @passage.build_index(
    references[:],
    seed_length=options.seed,
    mode=options.mode,
  )
  let mut partial = false
  let mut invalid = false
  for query in queries {
    try {
      let report = @passage.locate(
        index,
        query.document,
        minimum_length=options.minimum,
        include_self=options.include_self,
        budget=options.budget,
      )
      let metrics = @passage.coverage(report, exclusions=query.exclude_utf16[:])
      write_line(
        1,
        encode_review(index, report, metrics, options.context_units).stringify(),
      )
      partial = partial || !report.is_complete()
    } catch {
      error => {
        let details : Json = {
          "schema_version": 1,
          "query_id": query.document.id,
          "error": @debug.to_string(error),
        }
        write_line(1, details.stringify())
        invalid = true
      }
    }
  }
  if invalid {
    2
  } else if partial {
    3
  } else {
    0
  }
}

///|
fn main {
  let args = @env.args()
  if args.length() <= 2 || (args.length() == 3 && args[2] == "--help") {
    write_line(1, usage)
    return
  }
  let status = run(args[2:]) catch {
    error => {
      write_line(2, error.to_string())
      2
    }
  }
  if status != 0 {
    @env.exit(status)
  }
}
