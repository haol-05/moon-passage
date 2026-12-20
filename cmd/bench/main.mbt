///|
extern "js" fn now_ms() -> Double =
  #| () => performance.now()

///|
extern "js" fn peak_rss_kib() -> Int32 =
  #| () => process.resourceUsage().maxRSS

///|
fn fixture(id : Int32) -> String {
  "记录编号\{id}。离线编辑完成后需检查生成记录。各处的修改都保留一份日志。派送批次第\{id}号已执行完毕。"
}

///|
fn main raise {
  let args = @env.args()
  let count = if args.length() > 2 { @string.parse_int(args[2]) } else { 1_000 }
  guard count == 1_000 || count == 10_000 else {
    abort("benchmark corpus size must be 1000 or 10000")
  }
  let references : Array[@passage.Document] = Array::makei(count, fn(id) {
    { id: "ref-\{id}", text: fixture(id), }
  })
  let start_index = now_ms()
  let index = @passage.build_index(references[:], seed_length=9)
  let build_ms = now_ms() - start_index
  let latency = []
  let mut complete = 0
  let mut matches = 0
  let mut candidates = 0
  for number in 0..<30 {
    let id = number * 311 % count
    let document : @passage.Document = {
      id: "q-\{number}",
      text: "派送批次第\{id}号已执行完毕。需要登记。",
    }
    let start_query = now_ms()
    let report = @passage.locate(index, document, minimum_length=13)
    ignore(@passage.coverage(report))
    latency.push(now_ms() - start_query)
    if report.is_complete() {
      complete += 1
    }
    matches += report.matches().length()
    candidates += report.stats().candidates_visited
  }
  guard complete == 30 && matches >= 30 else {
    abort(
      "benchmark yielded \{complete} complete reports with \{matches} matches",
    )
  }
  latency.sort_by(fn(a, b) { a.compare(b) })
  let repetitive : Array[@passage.Document] = Array::makei(30, fn(id) {
    { id: "repeat-\{id}", text: "a".repeat(1_000), }
  })
  let repetitions = @passage.build_index(repetitive[:])
  let partial = @passage.locate(
    repetitions,
    { id: "repeat", text: "a".repeat(1_000), },
    budget={ ..@passage.default_query_budget(), max_candidates: 1_000, },
  )
  guard partial.stop_reason() is Some(CandidateLimit) else {
    abort("high-frequency workload did not exhaust the candidate budget")
  }
  let output : Json = {
    "corpus": index.stats(),
    "build_ms": build_ms,
    "query_count": 30,
    "complete_queries": complete,
    "matches": matches,
    "candidates_visited": candidates,
    "median_query_ms": (latency[14] + latency[15]) / 2.0,
    "p95_query_ms": latency[28],
    "candidate_limit_example": partial.stats(),
    "peak_rss_kib": peak_rss_kib(),
  }
  println(output.stringify())
}
