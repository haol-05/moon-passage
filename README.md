# MoonPassage

[![MoonBit checks](https://github.com/haol-05/moon-passage/actions/workflows/check.yml/badge.svg)](https://github.com/haol-05/moon-passage/actions/workflows/check.yml)

MoonPassage 是一个纯 MoonBit 原文比对库。给它一篇待查文本和一批参考资料，它会找出达到长度阈值的连续相同片段，列出原文在两侧的每一次出现，并计算待查文本的覆盖率。

例如，改版说明中的「支持离线导出」在手册出现两次，在 FAQ 出现一次。三个位置全部可回查，计算覆盖率时这六个字只计一次。同一段文字出现在哪份资料里，无法单独证明引用方向或作者归属。

0.3.0 把匹配结果接成可复核的证据：`match_context` 给出原文上下文与行列，`group_passages` 归并一对多证据，`reference_reuse` 度量参考侧覆盖，`add_documents` 支持带原子校验的增量索引；另提供 `audit` / `review` 两个 JSON 命令。0.2.0 的 ASCII 大小写/空白折叠与语料审计继续可用，默认精确匹配行为不变。

## 本地运行

需要 MoonBit 工具链和 Node.js 22.13 或更新版本。库只依赖 MoonBit 核心库。请安装最新 MoonBit 工具链；本版已在 `moon 0.1.20261207` / `moonc v1.0.0-rc2` 上完成本地验证。

```sh
moon run cmd/demo --target js -j 1
moon run cmd/scan --target js -j 1 -- examples/references.jsonl examples/queries.jsonl
moon run cmd/audit --target js -j 1 -- examples/references.jsonl
moon run cmd/review --target js -j 1 -- examples/references.jsonl examples/queries.jsonl --context 3
```

第一条命令演示文档批量改版、训练语料与评测题比对、语料复用审计、引文与多份底本核对。第二条命令输出两行 JSON。第一份查询有 4 对位置，原始命中 12/14 个字，排除指定模板后覆盖率为 6/8。

构建后可直接用 Node.js 调用命令。

```sh
moon build --target js -j 1
node _build/js/debug/build/cmd/scan/scan.js --help
node _build/js/debug/build/cmd/scan/scan.js examples/references.jsonl examples/queries.jsonl
```

## 作为 MoonBit 库调用

已发布到 Mooncakes，可在新的 MoonBit 项目中直接安装：

```sh
moon add haol-05/moon-passage
```

在本项目旁创建 `consumer` 目录。调用方的 `consumer/moon.mod` 引用 MoonPassage。

```moonbit
name = "local/passage-consumer"
version = "0.1.0"

import {
  "haol-05/moon-passage@0.3.0",
}
```

调用方的 `moon.pkg`。

```moonbit
import {
  "haol-05/moon-passage" @passage,
}

pkgtype(kind: "executable")
```

调用方的 `main.mbt`。

```moonbit
fn main raise {
  let index = @passage.build_index([
    { id: "manual", text: "保留修改记录，支持离线导出！支持离线导出" },
    { id: "faq", text: "可支持离线导出" },
  ])
  let report = @passage.locate(index, {
    id: "release-note",
    text: "支持离线导出；保留修改记录。",
  })
  let metrics = @passage.coverage(report, exclusions=[{ start: 0, end: 6 }])
  assert_true(report.is_complete())
  assert_eq(report.matches().length(), 4)
  assert_eq(metrics.fraction, Some(0.75))
  for hit in report.matches() {
    let originals = @passage.verify_match(index, report, hit)
    println(originals.reference)
  }
}
```

在两个目录的共同上级运行下面的命令。Workspace 从本地 `moon-passage` 目录解析依赖。

```sh
moon work init moon-passage consumer
moon run consumer --target js -j 1
```

同一个 `PassageIndex` 可以重复传给 `locate`。该索引保留原文，`verify_match` 可复核指定位置并切回两边的原文。核对会检查坐标、长度、相同内容和两端是否还能延伸。调用 `coverage` 可以用不同排除区间重算，同一个报告仍保留原始匹配。

大小写/空白组合折叠与语料审计的最小调用：

```moonbit
fn extension_demo() -> Unit raise {
  let index = @passage.build_index(
    [
      { id: "A", text: "Hello\r\n  WORLD" },
      { id: "B", text: "hello world" },
    ],
    mode=FoldAsciiCaseWhitespace,
  )
  let report = @passage.locate(index, { id: "q", text: "HELLO world" })
  assert_eq(report.matches().length(), 2)
  assert_eq(
    @passage.verify_match(index, report, report.matches()[0]).query,
    "HELLO world",
  )
  let edges = @passage.audit_corpus(index)
  assert_eq(edges.length(), 2)
  assert_eq(edges[0].fraction, Some(1.0))
  let grouped = @passage.group_passages(report)
  assert_eq(grouped.length(), 1)
  assert_eq(grouped[0].reference_count(), 2)
  let context = @passage.match_context(index, report, report.matches()[0], context_units=3)
  assert_eq(context.reference.matched, "Hello\r\n  WORLD")
  let reverse = @passage.reference_reuse(index, report)
  assert_eq(reverse.length(), 2)
  index.add_documents([{ id: "C", text: "say HELLO world" }])
  assert_eq(@passage.locate(index, { id: "q2", text: "hello world" }).matches().length(), 3)
}
```

## 匹配与坐标

- 匹配是一对连续相同区间，两端分别在对应方向上无法继续同步延伸。重叠、重排、同段多次出现以及多个来源都保留。默认跳过与查询 ID 相同的参考文档，允许用 `include_self=true` 改变这一行为。
- 所有区间均从 0 开始并使用 `[start,end)`。匹配提供比较单元 `units`、原文 Unicode 标量 `scalars`、UTF-8 字节 `utf8` 和 UTF-16 代码单元 `utf16` 四套坐标。
- 默认 `Exact` 按 Unicode 标量逐项比较。`FoldAsciiWhitespace` 将连续的 ASCII 空格、制表符、CR 和 LF 折叠为一个空格，该单元的原文区间覆盖整个空白串。
- `FoldAsciiCase` 只把 ASCII `A-Z` 映射为小写；`FoldAsciiCaseWhitespace` 同时启用空白与大小写折叠。非 ASCII 大小写、繁简、组合字符和 Unicode 规范化形式仍按各自原文比较；折叠不改变原文切片和四套坐标。
- `coverage` 的排除区间用待查原文的 UTF-16 坐标，起止须对齐比较单元边界。重叠排除区间会合并。覆盖率是命中并集在有效文本中的占比。空文或全部排除时 `fraction` 为 `null`。
- `by_reference` 按参考 ID 汇总 `occurrences` 和 `covered_units`。后者是该参考命中的待查区间并集扣除排除后的长度；不同参考的命中区间可能重叠，不能相加当成总覆盖率。
- `audit_corpus(index, minimum_length~, budget~)` 把索引中的每篇文档依次作为查询，默认跳过同 ID 参考，只返回有命中的有向 `CorpusOverlap` 边，按 `query_id`、`reference_id` 排序。每条边的 `fraction` 是该参考覆盖的查询单元占比，不同参考的边会重叠、不能相加；预算独立作用于每篇查询，`complete=false` 时计数是下界且 `fraction=None`。该接口适合离线语料审查，N 篇文档会执行 N 次查询。
- 完整结果按查询起点、终点、参考 ID 和参考起点排序。候选访问、实际比较或输出数达到预算后，还需继续相应工作时才判定截断。部分报告的命中和覆盖计数是已查到的下界，`fraction` 与 `uncovered` 为 `null`。

## 上下文、分组与增量索引

- `match_context(index, report, hit, context_units~)` 先复核命中，再分别从查询与参考切回 `matched` 原文及最多 `context_units` 个比较单元的前后文；`line` 从 1 开始，`column_utf16` 按 UTF-16 码元计数，行以 LF 结束（CRLF 视为一个换行）。半径为 0 合法，过大时自动夹在文档边界，负数抛 `InvalidContext`。
- `group_passages(report)` 按完全相同的查询 `TextSpan` 归并命中；组按查询顺序、组内命中保持报告顺序，`reference_count()` 统计不同参考数。部分报告只归并预算耗尽前已验证的命中。
- `reference_reuse(index, report)` 对每个出现的参考计算其参考区间并集，返回参考侧 `covered_units`、`reference_units`、`fraction` 与完整性。它与 `Coverage.by_reference`（查询侧口径）方向相反，两者都不能跨参考简单相加；截断报告只给下界且 `fraction=None`。
- `PassageIndex::add_documents(references)` 先校验整批文档再追加：重复 ID、空 ID、超长、语料上限或非法编码会抛出错误且不改动原索引；成功时只索引新增窗口并更新统计。完整查询与重建结果一致，预算截断时靠后的追加文档可能不被访问，旧报告仍可复核。

## 文件格式与命令选项

参考文件每行一个 `{"id":"A","text":"原文"}`。查询文件可多一个 `exclude_utf16` 字段，例如 `{"id":"Q","text":"题头正文","exclude_utf16":[[0,2]]}`。接受 UTF-8、文件起始 BOM、LF/CRLF 和空白行。两个文件各限 16 MiB，各自的 ID 必须唯一。JSON 解析错误会报告行号。参考文件通过校验后建立一次索引，对每条查询输出一行 JSON。

| 参数 | 用途 |
| --- | --- |
| `--min N` | 最短匹配长度，默认 6 个比较单元 |
| `--seed N` | 索引键长度，范围 1 到 256 且不大于 `--min`，默认取 6 与最短长度中的较小值 |
| `--fold-whitespace` | 折叠连续的 ASCII 空白，可与 `--fold-case` 组合 |
| `--fold-case` | 折叠 ASCII `A-Z` 为小写，非 ASCII 字符保持原样 |
| `--include-self` | 包含同 ID 的参考文档 |
| `--max-candidates N` | 每条查询最多访问的候选位置，默认 1,000,000 |
| `--max-comparisons N` | 每条查询最多执行的单元比较，默认 8,000,000 |
| `--max-matches N` | 每条查询最多保留的匹配，默认 20,000 |
| `--context N` | 仅 `review`：匹配两侧的上下文比较单元数，默认 24 |

退出码 0 表示全部查询完成。退出码 2 表示输入或参数错误，独立查询失败时对应 JSON 行包含 `error`。退出码 3 表示至少一条查询返回部分结果（`audit` 为至少一条已报告边是下界）且无输入错误。参考资料默认上限为 20,000 篇、每篇 500,000 个 UTF-16 单元、总计 2,000,000 个 UTF-16 单元。调用库时可调整索引限制。

### `cmd/audit`

`audit REFERENCE.jsonl [options]` 只接收一个参考文件，把每条记录依次作为查询，支持上表的 `--min`、`--seed`、折叠与预算选项。标准输出是一个 JSON 对象：`schema_version`、`index` 统计、`edge_count` 与按查询/参考 ID 排序的 `edges`。每条边含 `query_id`、`reference_id`、`occurrences`、`covered_units`、`query_units`、`fraction`、`complete`；截断边显式输出 `"fraction": null`。预算独立作用于每条查询。

```sh
node _build/js/debug/build/cmd/audit/audit.js examples/references.jsonl --fold-case
```

### `cmd/review`

`review REFERENCE.jsonl QUERY.jsonl [options]` 在 `scan` 的选项上增加 `--context N`，每条查询输出一个 JSON 对象：`query_id`、`complete`、`stop_reason`、`stats`、`coverage`，以及按查询片段分组的 `groups` 和参考侧的 `references`。每个分组包含 `query` 跨度、`reference_count` 与 `occurrences`；每条出现含 `reference_id`、双侧坐标和 `context` 原文窗口。部分报告的 `references[].fraction` 为 `null`，不会给出伪精确比例。

```sh
node _build/js/debug/build/cmd/review/review.js examples/references.jsonl examples/queries.jsonl --context 3
```


## 项目结构

- 根包：公开 API、滚动哈希索引、极大匹配、覆盖统计、上下文/分组/参考复用、增量索引与对照测试。
- `wire`：JSONL 输入检查与报告/审计 JSON 编码。
- `cmd/demo`、`cmd/scan`、`cmd/audit`、`cmd/review`、`cmd/bench`：场景示例、逐查询命令行、语料总览、证据审查和 JS 性能基准。
- `examples`、`scripts`：合成样例和 Node.js CLI 集成检查。

## 实现与验证

索引使用固定长度文本窗口的滚动哈希查找候选位置。哈希相等后逐单元复核，滑窗每步常数次更新。因为每个符合阈值的片段都以一个可查窗口开始，只要预算允许，报告会穷尽所有位置对。重复文本可能产生平方级候选和大量真实匹配，预算可控。该库处理纯文本，语义转述和 OCR 差异需要单独处理。

```sh
moon check --deny-warn --target all -j 1
moon info
moon test --deny-warn --target js -j 1
moon test --deny-warn --target wasm-gc -j 1
moon test --deny-warn --target wasm -j 1
moon test --deny-warn --target native -j 1
moon build --deny-warn --target js -j 1
moon build --deny-warn --target native -j 1
node scripts/check-cli.mjs
node scripts/check-audit-cli.mjs
node scripts/check-review-cli.mjs
moon run cmd/bench --release --target js -j 1 -- 1000
moon run cmd/bench --release --target js -j 1 -- 10000
```

每个目标包含 50 项测试，覆盖 19,845 组穷举匹配、区间覆盖独立逐字对照、ASCII 折叠边界、上下文行列、分组划分、参考侧掩码穷举、增量构建差分与语料审计截断。当前手写 `.mbt` / `.mjs` 共 4459 个物理行（其中非空非注释 4050 行）。GitHub Actions 会检查格式与生成接口，并在 JS、WasmGC、Wasm 和 Native 四个目标上构建、测试和运行场景示例，同时执行三套 CLI 集成检查。更多信息见 [本地验证记录](docs/VALIDATION.md) 和 [选题查重记录](SOURCES.md)。

采用 MIT 许可证。源文件、合成样例及实现参考关系见 [LICENSE](LICENSE) 与 [SOURCES.md](SOURCES.md)。
