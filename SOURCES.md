# MoonPassage 选题查重记录

2026-12-20，北京时间。范围为公开 MoonBit 生态和本地已有项目。检索结果保存在 [evidence.json](evidence.json)，含查询表达式、命中项、抓取时的提交号和文件链接。

**结论**　有限范围未发现直接提供“输入整篇文本与参考文档集，自动枚举达到长度阈值的所有连续相同片段及其双侧位置”的同类 MoonBit 项目。检索、匹配、区间和语料检查都有现成实现。最接近的替代方案是用 moonstl 或 difflib 自行构造匹配过程。建议先做小规模验证，保留独立立项的停止条件。

## 查了什么

1. 读取 [Mooncakes 模块目录](https://mooncakes.io/api/v0/modules) 的 4,611 条不同模块记录，包括 157 条已撤回记录。对名称、关键词和简介进行不区分大小写的匹配。直接词组命中 0 条，扩展词组命中 156 条，后者含图像、协议、通用数据结构等无关项。对相邻项目进一步查看源码，未逐包审计全部实现。
2. 保留 14 组 GitHub 仓库与 README 搜索、12 组 `.mbt` 代码搜索。包括中英文的文本复用、片段匹配、跨文档、文本查重、winnowing、maximal exact match、text overlap、longest_common_substring、shingle 等。26 组均返回完整标记，命中数按查询分别记录，结果间有重复。歧义较大的宽泛查询未作为空结果证据。
3. 交叉查看 [Awesome MoonBit](https://github.com/moonbitlang/awesome-moonbit)、本地 moon-howwhy 和 moon-qif 的 README、既有账号公开项目。前两项分别解释关系查询结果来源、评估有限信道信息泄露，输入及输出均不同。与已有文本相关项目的区别见下表。
4. [赛事主页](https://moonbitlang.github.io/Hackathon2026/) 本次显示十二月赛。只做技术选题，不由往期规则推定报名资格、名额或截止日。

## 相邻项目逐项对照

日期为 GitHub 仓库的最近推送日，不能单凭日期断言维护质量。下表所列仓库查询时均未归档。链接固定到本次读取的具体提交，未运行这些库。

| 仓库与证据 | 最近推送 | 已有能力 | 对本选题的影响 |
| --- | --- | --- | --- |
| [bobzhang/difflib.mbt](https://github.com/bobzhang/difflib.mbt/blob/91b604dd3f1ba1c6558bc16d3a030ae4336edb7a/sequence_matcher.mbt#L339-L386) | 2026-12-20 | `get_matching_blocks` 的两个位置序列都单调递增 | 有位置对，无法用一条顺序对齐同时呈现换序和同一句的一对多出现。 |
| [moonbitstack/moonstl](https://github.com/moonbitstack/moonstl/blob/8051324d6878e12501593536784bd613507a3379/src/text/strings.mbt#L492-L522) | 2026-12-20 | `longest_common_substring` 返回一个最佳区间。另有 `SuffixArray::search` 和 LCP 数组 | 最值得复用的底层库。最长区间和给定模式的出现位置仍需上层完成所有极大片段的发现与两端配对。 |
| [Atman-Angle/moonextract](https://github.com/Atman-Angle/moonextract/blob/706a56b9fecc518d7ababa2463ec3145ea00512c/matching.mbt#L118-L157) | 2026-10-21 | `Document::find_all`、`locate` 按给定候选定位 | 候选文字已知时很合适。给出整篇 Q 时，仍需决定从哪里开始、匹配多长、哪些候选位于同一条对齐线上。 |
| [dsyuuii/moonlexicon](https://github.com/dsyuuii/moonlexicon/blob/61ffcf315405c1fa66d45f7123f71681c6b5997a/pkg.generated.mbti#L380-L383) | 2026-08-24 | `Automaton::find_all` 查已编译词典中的词条 | 可用于查指定模板。自动发现两批原文共享的未知长片段仍需另做。 |
| [AlexenderSokolov/moonsplit](https://github.com/AlexenderSokolov/moonsplit/blob/b6a161773747f6e6b819e483ddfdb7e228a9fe59/src/rules/rules.mbt#L421-L460) | 2026-09-14 | 字符 q-gram Jaccard 构建记录间的关系，另支持同源已知区间重叠 | 评测泄漏用途相邻。字符集合相似度和已知区间不能直接回答两份独立文本在哪些位置逐字相同。 |
| [Hjyyutr/moon-minhash](https://github.com/Hjyyutr/moon-minhash/blob/2ed4dd5b1b9e6cfc4653862c4991bdd880f078b3/src/dedup/engine.mbt#L43-L82) | 2026-08-19 | `deduplicate_batch` 输出重复数量、比例和文档簇 | 整篇近重复识别不能替代短片段定位。若先按文档相似度过滤，可能漏掉长文中的局部重复。 |
| [XinOrigin/moon-warc](https://github.com/XinOrigin/moon-warc/blob/81f8893f3e520649397cb7bc12d12ed350efa494/corpus/pkg.generated.mbti#L22-L55) | 2026-12-10 | 网页语料 SimHash、汉明距离和重复行统计 | 可筛选网页记录，未见跨记录的全部连续原文位置对。 |
| [niuniu513-ask/MoonRetrieve](https://github.com/niuniu513-ask/MoonRetrieve/blob/dced3f93d2b5fd4f6fee36b7574823014e485f70/result_ops.mbt#L121-L150) | 2026-09-24 | `deduplicate_by_source` 按来源整理检索结果 | 已有项目。两个不同来源重复同一句时，仍需保留两个来源及各自位置。 |
| [niuniu513-ask/moon-deltasync](https://github.com/niuniu513-ask/moon-deltasync/blob/6823f660cd353d7569d5913eaafee51e4b14ad32/pkg.generated.mbti#L7-L27) | 2026-11-10 | `compute_delta` 和 `apply_delta` 面向字节增量重建 | 已有项目。重建只需可用的拷贝路径，不要求保留所有替代位置。 |
| [yuzhiblue/moon-diff](https://github.com/yuzhiblue/moon-diff/blob/1269a763f080fb1ffa0d26f4d6d5b571a0664f25/src/diff/core.mbt#L547-L568) | 2026-11-27 | `ratio`、编辑脚本和差异展示 | 可对比两个版本。成对相似度或一条编辑序列不等于所有重排、重叠的匹配区间。 |
| [LL728/moonalign](https://github.com/LL728/moonalign/blob/0eb5e6ac65913ce12400b2f8e7fbccfe679be573/README.mbt.md#L3-L25) | 2026-08-24 | 双语句段对齐、置信度、覆盖率及单调性 | 面向翻译句段对应关系。原文复用需要保留交叉匹配，边界也可能落在句中。 |
| [huangzy1204/spanmatch](https://github.com/huangzy1204/spanmatch/blob/bef47da46156b01e470b8b52d83ac4be65d3a8d8/README.md#L1-L7) | 2026-12-12 | 同一文档给定参考、预测区间后求一对一配对 | 这里输入是多份原文，区间需要自动发现，多个位置可以同时成立。 |

## 为什么顺序比对无法直接替代

按 [计划中的样例](PLAN.md)，把 Q、A、B 的每个长度为 6 的窗口逐一做原文比较。Q 与 A 命中的起点对是 (0,7)、(0,14)、(7,0)，Q 与 B 是 (0,1)。逐一检查相邻字符，四对都无法同步继续延伸。Q 的两个有效区间总长为 12，命中长度直接相加会错算为 24。

另用 Python 标准库 SequenceMatcher 关闭 autojunk 后运行对照。Q 与 A 只有非空块 (0,7,6)，Q 与 B 只有 (0,1,6)，第三项为长度。这个实验只能说明顺序对齐的局限。MoonBit 版 difflib 的单调性来自源码注释与实现，未用 Python 结果冒充 MoonBit 实测。

## 真实需求和外部先例

- [Passim](https://github.com/dasmiq/passim) 支持查找引文及复用段落对齐。[Impresso](https://github.com/impresso/impresso-passim) 有历史报刊实践，[KITAB](https://github.com/kitab-project-org/one_to_all) 有一本书与整套语料的复用记录。首版仅承诺所选比较规则下的连续相同片段，无法覆盖 OCR 错字或转述。
- [Google Research 的数据集去重项目](https://github.com/google-research/deduplicate-text-datasets#readme) 提供跨数据集的重复区间查找。[Hugging Face DataTrove](https://github.com/huggingface/datatrove#readme) 提供 ExactSubstr 工作流。两者说明语料审查有成熟先例，也说明这类算法已有公开实现。
- [MoonSplit](https://github.com/AlexenderSokolov/moonsplit) 说明 MoonBit 内已有面向数据泄漏检查的工作流。若后续需要适配，可将两条记录的共享原文区间输出为复核材料。尚未实现集成，未确认上游采用。文档批量改版为拟验证用途，尚无真实团队试用结论。

## 筛选和复查边界

本轮放弃了与 [ExampleLoom](https://mooncakes.io/docs/zhangbowen2006/exampleloom) 重合风险高的示例驱动转换、与 [RollupRound](https://mooncakes.io/docs/LMK-ai-nb/rollupround) 相近的层级报表取整、已由 [toadium/image](https://github.com/toadium/image) 列出的 Seam Carving。这些是排除记录，不列入开发计划。

GitHub 索引、语言分类和模块描述可能缺失或延迟。huanguan-Q/sais 与 rabbyte/suffix-array 所列仓库本次访问返回 404，只能确认目录中的后缀排序简介。私有仓库、未公开参赛作品及其他代码托管站点未穷尽。不能据此证明全球首创、全部功能零交集或必然通过评审。

正式开发前应重新检索，优先核对 moonstl、difflib、moonextract、MoonSplit 新增的接口与示例。若现有项目已能直接发现并枚举多处、乱序的原文位置对，优先考虑协作或换题。新增统计、界面或格式本身不足以支持独立立项。

## 开发前复核与实现来源

- 同日复核了 Mooncakes 的 4,611 条模块条目。以文本复用、原文片段、跨文档、winnowing、passage alignment 等直接词筛查，结果为 0 条。GitHub 两组英文、中文 README 查询分别返回 3 项和 10 项。新增近似命中 moonprose 的 README 说明其用途是 Markdown 排版检查和行内原地修正。它无需参考文档库。GitHub 命中仍受索引范围限制。[moonprose](https://github.com/Waysyou/moonprose)
- 与首次抓取的提交号对照，moonstl、difflib.mbt、moonextract、MoonSplit 的默认分支当次未发生变化。具体提交号和源码链接保留在证据文件。[检索证据](evidence.json)
- MoonPassage 代码围绕位置对的极大匹配自行实现。滚动窗口哈希仅供文本候选查找，实际结果通过逐单元对照。Passim 及 Google Research 用于需求与算法路线比较，本项目未复制其源代码或外部样本文本。运行依赖是 MoonBit 核心库，CLI 和性能示例调用 Node.js 内置 API。样例、覆盖测试与性能语料均为本项目构造数据。
