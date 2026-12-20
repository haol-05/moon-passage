# MoonPassage

[![MoonBit checks](https://github.com/haol-05/moon-passage/actions/workflows/check.yml/badge.svg)](https://github.com/haol-05/moon-passage/actions/workflows/check.yml)

MoonPassage 是一个纯 MoonBit 原文比对库。给它一篇待查文本和一批参考资料，它会找出达到长度阈值的连续相同片段，列出原文在两侧的每一次出现，并计算待查文本的覆盖率。

例如，改版说明中的「支持离线导出」在手册出现两次，在 FAQ 出现一次。三个位置全部可回查，计算覆盖率时这六个字只计一次。同一段文字出现在哪份资料里，无法单独证明引用方向或作者归属。

## 本地运行

需要 MoonBit 工具链和 Node.js 22.13 或更新版本。库只依赖 MoonBit 核心库。请安装最新 MoonBit 工具链；本版已在 `moon 0.1.20261207` / `moonc v1.0.0-rc2` 上完成本地验证。

```sh
moon run cmd/demo --target js -j 1
moon run cmd/scan --target js -j 1 -- examples/references.jsonl examples/queries.jsonl
```

第一条命令演示文档批量改版、训练语料与评测题比对、引文与多份底本核对。第二条命令输出两行 JSON。第一份查询有 4 对位置，原始命中 12/14 个字，排除指定模板后覆盖率为 6/8。

构建后可直接用 Node.js 调用命令。

```sh
moon build --target js -j 1
node _build/js/debug/build/cmd/scan/scan.js --help
node _build/js/debug/build/cmd/scan/scan.js examples/references.jsonl examples/queries.jsonl
```

## 作为 MoonBit 库调用

在本项目旁创建 `consumer` 目录。调用方的 `consumer/moon.mod` 引用 MoonPassage。

```moonbit
name = "local/passage-consumer"
version = "0.1.0"

import {
  "haol-05/moon-passage@0.1.0",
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

## 匹配与坐标

- 匹配是一对连续相同区间，两端分别在对应方向上无法继续同步延伸。重叠、重排、同段多次出现以及多个来源都保留。默认跳过与查询 ID 相同的参考文档，允许用 `include_self=true` 改变这一行为。
- 所有区间均从 0 开始并使用 `[start,end)`。匹配提供比较单元 `units`、原文 Unicode 标量 `scalars`、UTF-8 字节 `utf8` 和 UTF-16 代码单元 `utf16` 四套坐标。
- 默认比较 Unicode 标量。可用 `FoldAsciiWhitespace` 将连续的 ASCII 空格、制表符、CR 和 LF 折叠为一个空格。该单元的原文区间覆盖整个空白串。大小写、繁简、组合字符和 Unicode 规范化形式按各自原文处理。
- `coverage` 的排除区间用待查原文的 UTF-16 坐标，起止须对齐比较单元边界。重叠排除区间会合并。覆盖率是命中并集在有效文本中的占比。空文或全部排除时 `fraction` 为 `null`。
- `by_reference` 按参考 ID 汇总 `occurrences` 和 `covered_units`。后者是该参考命中的待查区间并集扣除排除后的长度；不同参考的命中区间可能重叠，不能相加当成总覆盖率。
- 完整结果按查询起点、终点、参考 ID 和参考起点排序。候选访问、实际比较或输出数达到预算后，还需继续相应工作时才判定截断。部分报告的命中和覆盖计数是已查到的下界，`fraction` 与 `uncovered` 为 `null`。

## 文件格式与命令选项

参考文件每行一个 `{"id":"A","text":"原文"}`。查询文件可多一个 `exclude_utf16` 字段，例如 `{"id":"Q","text":"题头正文","exclude_utf16":[[0,2]]}`。接受 UTF-8、文件起始 BOM、LF/CRLF 和空白行。两个文件各限 16 MiB，各自的 ID 必须唯一。JSON 解析错误会报告行号。参考文件通过校验后建立一次索引，对每条查询输出一行 JSON。

| 参数 | 用途 |
| --- | --- |
| `--min N` | 最短匹配长度，默认 6 个比较单元 |
| `--seed N` | 索引键长度，范围 1 到 256 且不大于 `--min`，默认取 6 与最短长度中的较小值 |
| `--fold-whitespace` | 折叠连续的 ASCII 空白 |
| `--include-self` | 包含同 ID 的参考文档 |
| `--max-candidates N` | 每条查询最多访问的候选位置，默认 1,000,000 |
| `--max-comparisons N` | 每条查询最多执行的单元比较，默认 8,000,000 |
| `--max-matches N` | 每条查询最多保留的匹配，默认 20,000 |

退出码 0 表示全部查询完成。退出码 2 表示输入或参数错误，独立查询失败时对应 JSON 行包含 `error`。退出码 3 表示至少一条查询返回部分结果且无输入错误。参考资料默认上限为 20,000 篇、每篇 500,000 个 UTF-16 单元、总计 2,000,000 个 UTF-16 单元。调用库时可调整索引限制。

## 项目结构

- 根包：公开 API、滚动哈希索引、极大匹配、覆盖统计和对照测试。
- `wire`：JSONL 输入检查与报告编码。
- `cmd/demo`、`cmd/scan`、`cmd/bench`：可运行场景、JSONL 命令行和 JS 性能基准。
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
moon run cmd/bench --release --target js -j 1 -- 1000
moon run cmd/bench --release --target js -j 1 -- 10000
```

测试含 19,845 组穷举匹配对照和区间覆盖的独立逐字对照。GitHub Actions 会检查格式与生成接口，并在 JS、WasmGC、Wasm 和 Native 四个目标上构建、测试和运行场景示例。更多信息见 [本地验证记录](docs/VALIDATION.md) 和 [选题查重记录](SOURCES.md)。

采用 MIT 许可证。源文件、合成样例及实现参考关系见 [LICENSE](LICENSE) 与 [SOURCES.md](SOURCES.md)。
