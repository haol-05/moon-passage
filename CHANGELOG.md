# Changelog

## 0.2.0 — 2026-12-21

- 新增 ASCII 大小写折叠 `FoldAsciiCase`：仅把 `A-Z` 映射为小写，非 ASCII 字符保持原样。
- 新增 `FoldAsciiCaseWhitespace`：同时启用 ASCII 空白折叠与大小写折叠，仍保留完整原文坐标和回查原文。
- 新增 `audit_corpus` 与 `CorpusOverlap`：对语料每篇文档执行有向复用审计，输出重叠次数、覆盖单元、占比与截断状态。
- JSONL CLI 支持可组合的 `--fold-case` / `--fold-whitespace`；示例新增语料复用边，测试增至 21 项。

## 0.1.0 — 2026-12-20

- 新增多文档滚动哈希索引，枚举达到阈值的极大连续相同区间，保留重叠、重排与多次出现。
- 新增四种坐标、原文回查、ASCII 空白折叠、排除区间和去重覆盖率，并提供显式预算与稳定排序。
- 新增 JSONL 命令行、三场景示例、性能基准和独立穷举对照测试。
- 配置检查、构建、测试和示例的 GitHub Actions，验证 JS、WasmGC、Wasm 与 Native 目标。
