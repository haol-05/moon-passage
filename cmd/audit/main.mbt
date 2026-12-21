///|
let usage : String =
  #| MoonPassage audit | Summarize directed reuse inside a corpus
  #| Usage: audit REFERENCE.jsonl [options]
  #|   --min N             Minimum matched units (default 6)
  #|   --seed N            Seed length, 1..256 and <= min (default min(6, min))
  #|   --fold-whitespace   Fold ASCII space, tab, CR and LF runs
  #|   --fold-case         Fold ASCII A-Z to a-z; may combine with whitespace
  #|   --max-candidates N  Postings visited per query (default 1000000)
  #|   --max-comparisons N Unit comparisons per query (default 8000000)
  #|   --max-matches N     Matches kept per query (default 20000)
  #| The input file is UTF-8 JSONL (up to 16 MiB). Each record becomes a query
  #| against every other record. One JSON object with directed reuse edges is
  #| written to stdout. Exit 3 means at least one reported edge is a lower bound.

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
  minimum : Int32
  seed : Int32
  mode : @passage.TextMode
  budget : @passage.QueryBudget
}

///|
fn parse_args(args : ArrayView[String]) -> Options raise CliError {
  guard args.length() >= 1 else { raise Usage("provide a references file") }
  let mut minimum = 6
  let mut seed = None
  let mut fold_whitespace = false
  let mut fold_case = false
  let mut budget = @passage.default_query_budget()
  let seen : Map[String, Unit] = Map([])
  let mut i = 1
  while i < args.length() {
    let flag = args[i]
    i += 1
    guard !seen.contains(flag) else { raise Usage("duplicate option: " + flag) }
    seen[flag] = ()
    match flag {
      "--fold-whitespace" => fold_whitespace = true
      "--fold-case" => fold_case = true
      "--min"
      | "--seed"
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
  { references: args[0], minimum, seed, mode, budget, }
}

///|
fn read_text(path : String) -> String raise CliError {
  let data = read_file(path, 16 * 1024 * 1024)
  let message = data[1:].to_owned()
  guard data[0:1] == "1" else { raise ReadFile(path, message) }
  message
}

///|
fn run(args : ArrayView[String]) -> Int32 raise {
  let options = parse_args(args)
  let references = @wire.decode_references(read_text(options.references)) catch {
    @wire.InvalidRecord(line, reason) =>
      raise ReadFile(options.references, "line \{line}: \{reason}")
    error => raise error
  }
  let index = @passage.build_index(
    references[:],
    seed_length=options.seed,
    mode=options.mode,
  )
  let edges = @passage.audit_corpus(
    index,
    minimum_length=options.minimum,
    budget=options.budget,
  )
  write_line(1, @wire.encode_audit(edges, index.stats()).stringify())
  let mut partial = false
  for edge in edges {
    partial = partial || !edge.complete
  }
  if partial {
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
