# MoonPassage 0.2.0 本地验证

验证日期为 2026-12-21。Windows x64，Intel Core i5-13500H，moon 0.1.20261207，moonc v1.0.0-rc2+ca74ebe6d，Node.js v24.19.0。CI 每次安装当时的 MoonBit 最新工具链，实际版本记录在 Actions 日志中。

| 检查项 | 本地结果 |
| --- | --- |
| `moon fmt --check`、`moon info`、`moon check --deny-warn --target all -j 1` | 通过，公开接口由工具链生成 |
| JS、WasmGC、Wasm、Native 构建 | 四目标均通过 `moon build --deny-warn` |
| JS、WasmGC、Wasm、Native 测试 | 每目标 21 项全部通过，含 19,845 组独立匹配对照 |
| ASCII 折叠 | `FoldAsciiCase` 仅折叠 A-Z；非 ASCII 大小写保持差异；`FoldAsciiCaseWhitespace` 组合空白与大小写折叠，四个目标切回原文一致 |
| 语料复用审计 | `audit_corpus` 只返回有命中的有向边，排序、占比和逐查询截断下界通过测试，并在四目标演示中输出 2 条边 |
| 三个使用场景 | 同一个 `cmd/demo` 在四个目标得到相同结果，并展示语料复用边 |
| JSONL CLI | Node.js 集成检查通过，覆盖多个查询、排序、覆盖率、预算、`--fold-case`、`--fold-whitespace`、UTF-8、重复 ID 和错误退出码 |
| 隔离副本与独立调用 | 在临时目录的纯源码副本中按 README 建立独立 `consumer` 模块，先运行 `moon work init moon-passage consumer`，再在四个目标调用并得到 4 行输出；另核对新增扩展调用 |
| 本地打包清单 | `moon package --list` 包含 0.2.0 源码、文档、示例和 MIT 许可证，排除本地申报材料和构建缓存 |

## 性能实测

处理器为 Intel Core i5-13500H。以 JS Release 目标各运行一次。每组 30 次查询均包含定位与覆盖率计算。索引时间从参考文本已在内存中开始，峰值 RSS 为整个 Node.js 进程的峰值，含运行时和末尾的高重复边界样例。合成中文短文共享模板，编号各异。结果用于复现与比较。

| 参考文档 | 比较单元 | 不同种子哈希 | 索引位置数 | 建索引 | 查询中位数 | 查询 P95 | 进程峰值 RSS | 完成查询 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 50,780 | 12,146 | 42,780 | 26.5 ms | 0.027 ms | 0.125 ms | 71.9 MiB | 30/30 |
| 10,000 | 527,780 | 111,346 | 447,780 | 190.6 ms | 0.092 ms | 0.634 ms | 188.8 MiB | 30/30 |

另用 30 篇各含 1,000 个重复字符的文档测试上限。候选预算设为 1,000 后，在访问 1,000 个位置、比较 505,475 个单元时返回 `CandidateLimit`。重复数据的可疑区间须结合已证实下界判断。

```sh
moon run cmd/bench --deny-warn --release --target js -j 1 -- 1000
moon run cmd/bench --deny-warn --release --target js -j 1 -- 10000
```

## 验证边界

本文件只记录本地验证。线上 CI 的最近一次结果以 [GitHub Actions](https://github.com/haol-05/moon-passage/actions/workflows/check.yml) 为准；Mooncakes 发布、报名和官方验收需要分别完成，不能由本地测试代替。
