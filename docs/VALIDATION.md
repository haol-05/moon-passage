# MoonPassage 0.3.0 本地验证

验证日期为 2026-12-21。Windows x64，Intel Core i5-13500H，moon 0.1.20261207，moonc v1.0.0-rc2+ca74ebe6d，Node.js v24.19.0。CI 每次安装当时的 MoonBit 最新工具链，实际版本记录在 Actions 日志中。

| 检查项 | 本地结果 |
| --- | --- |
| `moon fmt --check`、`moon info`、`moon check --deny-warn --target all -j 1` | 通过，公开接口由工具链生成 |
| JS、WasmGC、Wasm、Native 构建 | 四目标均通过 `moon build --deny-warn` |
| JS、WasmGC、Wasm、Native 测试 | 每目标 50 项全部通过，含 19,845 组独立匹配对照、15 份全部长度 0–3 二元串的参考侧掩码对照 |
| 上下文与分组 | `match_context` 的原文切片、混合 LF/CRLF 行列、UTF-16 补充字符列、极大半径、部分报告与负数错误通过；`group_passages` 的等跨度归并和划分对照通过 |
| 参考复用与增量索引 | `reference_reuse` 对完整/截断报告和参考侧并集独立对照通过；`add_documents` 在四种模式下的分批增量结果与全量重建一致，失败批次原子回滚 |
| 三个使用场景 | 同一个 `cmd/demo` 在四个目标得到相同结果，并展示语料复用边 |
| JSONL `scan` | Node.js 集成检查通过，覆盖多个查询、排序、覆盖率、预算、`--fold-case`、`--fold-whitespace`、UTF-8、重复 ID 和错误退出码 |
| JSONL `audit` | 语料有向边、模式排序、折叠组合、截断 `fraction: null`、退出码和错误输入通过 |
| JSONL `review` | 分组、逐条原文上下文、参考复用、截断、折叠、`--include-self`、排除区间错误与 exit 3 通过 |
| 隔离副本与独立调用 | 在临时目录的纯源码副本中按 README 建立独立 `consumer`，四个目标通过标准示例与分组/上下文/参考复用/增量索引的新增调用 |
| 本地打包清单 | `moon package --list` 包含 0.3.0 源码、审查命令、文档、示例和 MIT 许可证，排除本地申报材料和构建缓存 |
| 手写代码规模 | `.mbt` / `.mjs` 共 4,459 个物理行；剔除空白与 `//` 注释后 4,050 行；其中 `.mbt` 单独 4,124 行 |

## 性能实测

处理器为 Intel Core i5-13500H。以 JS Release 目标各运行一次。每组 30 次查询均包含定位与覆盖率计算。索引时间从参考文本已在内存中开始，峰值 RSS 为整个 Node.js 进程的峰值，含运行时和末尾的高重复边界样例。合成中文短文共享模板，编号各异。结果用于复现与比较。

| 参考文档 | 比较单元 | 不同种子哈希 | 索引位置数 | 建索引 | 查询中位数 | 查询 P95 | 进程峰值 RSS | 完成查询 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 50,780 | 12,146 | 42,780 | 24.8 ms | 0.029 ms | 0.133 ms | 74.6 MiB | 30/30 |
| 10,000 | 527,780 | 111,346 | 447,780 | 164.9 ms | 0.082 ms | 0.183 ms | 210.8 MiB | 30/30 |

另用 30 篇各含 1,000 个重复字符的文档测试上限。候选预算设为 1,000 后，在访问 1,000 个位置、比较 505,475 个单元时返回 `CandidateLimit`。重复数据的可疑区间须结合已证实下界判断。

```sh
moon run cmd/bench --deny-warn --release --target js -j 1 -- 1000
moon run cmd/bench --deny-warn --release --target js -j 1 -- 10000
```

## 验证边界

本文件只记录本地验证。线上 CI 的最近一次结果以 [GitHub Actions](https://github.com/haol-05/moon-passage/actions/workflows/check.yml) 为准；Mooncakes 发布、报名和官方验收需要分别完成，不能由本地测试代替。
