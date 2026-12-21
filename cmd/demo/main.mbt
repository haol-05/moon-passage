///|
fn documentation() -> Unit raise @passage.PassageError {
  let index = @passage.build_index([
    { id: "FAQ", text: "可支持离线导出", },
    {
      id: "手册",
      text: "保留修改记录，支持离线导出！支持离线导出",
    },
  ])
  let result = @passage.locate(index, {
    id: "待改说明",
    text: "支持离线导出；保留修改记录。",
  })
  let metrics = @passage.coverage(result)
  println(
    "文档改版 | \{result.matches().length()} 处 | \{metrics.raw_covered_units}/\{metrics.total_units} 字",
  )
  for hit in result.matches() {
    let original = @passage.verify_match(index, result, hit)
    let target = hit.reference.utf16
    println(
      "  \{hit.reference_id}[\{target.start},\{target.end}) \{original.reference}",
    )
  }
}

///|
fn evaluation() -> Unit raise @passage.PassageError {
  let index = @passage.build_index([
    {
      id: "训练-001",
      text: "请回答下列问题。此前章节详细介绍过铜在潮湿环境中会逐渐变暗这一现象。",
    },
    { id: "训练-002", text: "请回答下列问题。换一个题目。", },
  ])
  let query : @passage.Document = {
    id: "评测-01",
    text: "请回答下列问题。铜在潮湿环境中会逐渐变暗。",
  }
  let result = @passage.locate(index, query)
  let metric = @passage.coverage(result, exclusions=[{ start: 0, end: 8, }])
  println(
    "语料核对 | 原始命中 \{metric.raw_covered_units}/\{metric.total_units} | 排除题头后 \{metric.covered_units}/\{metric.eligible_units}",
  )
  for item in metric.by_reference {
    println("  \{item.reference_id} 净覆盖 \{item.covered_units} 字")
  }
  let overlaps = @passage.audit_corpus(index)
  println("语料复用 | \{overlaps.length()} 条有向重叠边")
  for overlap in overlaps {
    println(
      "  \{overlap.query_id} → \{overlap.reference_id}: \{overlap.covered_units}/\{overlap.query_units} 字",
    )
  }
}

///|
fn quotations() -> Unit raise @passage.PassageError {
  let index = @passage.build_index(
    [
      { id: "底本甲", text: "卷一。渡口今\r\n  夜有雾。续。", },
      { id: "底本乙", text: "里记：渡口今 夜有雾。又记。", },
    ],
    seed_length=5,
    mode=FoldAsciiWhitespace,
  )
  let result = @passage.locate(index, {
    id: "稿件",
    text: "按，渡口今 夜有雾。疑为旧稿。",
  })
  let by_quote : Map[String, Array[String]] = Map([])
  for hit in result.matches() {
    let text = @passage.verify_match(index, result, hit).query
    match by_quote.get(text) {
      Some(ids) => ids.push(hit.reference_id)
      None => by_quote[text] = [hit.reference_id]
    }
  }
  println("引文核对 | 同一段原文见于多份底本")
  for text, ids in by_quote {
    println("  \{text}  →  \{ids.join("、")}")
  }
}

///|
fn main raise {
  documentation()
  evaluation()
  quotations()
}
