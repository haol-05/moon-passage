# Changelog

## 0.3.0 — 2026-12-21

- 新增 `match_context`：在重新核验命中后返回两侧原文上下文、原始匹配文本、从 1 开始的行号与 UTF-16 列号，支持 0 到极大值的安全裁剪。
- 新增 `group_passages`：按同一查询区间归并一对多命中，保留命中顺序并统计独立参考数。
- 新增 `reference_reuse`：独立计算每个参考被报告覆盖的原文单元并集、参考侧占比及截断下界。
- 新增 `PassageIndex::add_documents`：分批追加文档并只索引新增窗口，先完整校验批次再原子提交，统计与全量重建一致。
- 新增 `cmd/audit`（语料有向复用总览）与 `cmd/review`（分组证据、上下文、参考复用 JSON）；`CorpusOverlap` 与 `ReferenceReuse` 在截断时显式输出 `fraction: null`。
- 测试增至 50 项，新增逐模式增量差分、穷举参考侧掩码、分组划分与 API 边界测试；手写 `.mbt`/`.mjs` 约 4459 个物理行。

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
