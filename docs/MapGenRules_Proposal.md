# MapGenRules 数据表（L2 提案，待确认后实现）

## 原则

- **早期约束（已迭代）**：最初要求"节点树形式不变"，L3 起已改为**策略驱动自动生成整张节点树**（用户明确要求不用手工做变体）。现在的骨架形态由 `MapTopologyPolicy` 按天描述，层数/节点数/连线随 seed 在规则范围内波动。
- 规则表管"骨架上填什么"：类型配额、强度/波次曲线、保底、变体倾向、场景池倾向；拓扑策略管"骨架长什么样"。
- L1 已经落地的三个插槽（权重 / 种子 / 节点逻辑）继续作为 `MapGenConfig` 的字段，`MapGenRules` 是**第四个插槽**，由 `MapNodeResolver` 读取。

---

## 1. MapGenRules 字段表

状态列：`L1` = 已落地；`L2` = 提案中待实现。

| 组 | 字段 | 类型 | 默认 | 取值/范围 | 作用 | 状态 |
|---|---|---|---|---|---|---|
| 类型预算 | `max_per_type` | Dictionary | `{ELITE:1, QUESTION:2, TREASURE:1, FORGE:1, CHAPEL:1, NORMAL:2}` | 每类型 0~3 | 全天类型上限，替代硬编码"整天去重" | L2 |
| 类型预算 | `min_per_type` | Dictionary | `{NORMAL:1}` | 每类型 0~3 | 全天保底数量 | L2 |
| 类型预算 | `elite_min_layer` | int | 1 | 0~3 | 精英最早出现层，Day1 不首层劝退 | L2 |
| 类型预算 | `elite_no_adjacent` | bool | true | — | 同一条路径上精英不连续 | L2 |
| 保底 | `question_guarantee` | bool | true | — | 布局含问号候选则当天至少一个问号 | L1（现硬编码） |
| 保底 | `noncombat_per_layer` | bool | true | — | 每层至少一个非战斗结果 | L1（现硬编码） |
| 保底 | `min_noncombat_per_day` | int | 1 | 0~3 | 全天非战斗节点下限 | L2 |
| 强度曲线 | `intensity_by_layer` | Array[int] | `[0,1,1,2,3]` | 每项 0~3 | 按层给强度基线，仍由 `intensity` 折算敌方等级 | L2 |
| 强度曲线 | `intensity_jitter` | int | 0 | 0~1 | 在基线上上下浮动的档数 | L2 |
| 波次 | `wave_by_layer` | Array[int] | `[1,2,2,3,3]` | 每项 1~5 | 按层给最大波数 | L2 |
| 波次 | `reinforce_by_layer` | Array[int] | `[0,0,1,1,2]` | 每项 0~3 | 按层给每波增援数 | L2 |
| 奖励耦合 | `reward_mult_requires_intensity` | bool | true | — | 倍率 >1 的节点必须配强度档（编辑器已有同款校验） | L2 |
| 奖励耦合 | `reward_mult_pool` | Array[float] | `[1.0, 2.0]` | 1.0~2.0 | 高收益节点倍率候选池，随机抽取 | L2 |
| 变体 | `variant_weights` | Array[float] | `[]`（等权） | ≥0 | 每天变体池的权重；长度不足按 1.0 补齐 | L1（权重插槽可覆盖） |
| 变体 | `exclude_last_variant` | bool | true | — | 同一天连续进入不重复上一个变体 | L2 |
| 场景 | `scene_pool_strategy` | enum | `ALL` | ALL / PREFER_RARE_OBJECTIVE | 同类型战场池的抽取倾向；目标仍读 trigger，不写回 MapData | L2 |
| 问号 | `tag_bias_enabled` | bool | true | — | 问号按队伍防具标签加权揭示（v6.75 现有逻辑） | L1（现硬编码） |

---

## 2. 规则预设表（一个地图线一份）

| 预设 | 风格目标 | 精英上限 | 强度曲线 | 波次曲线 | 倍率池 | 问号 | 变体倾向 |
|---|---|---:|---|---|---|---:|---|
| 默认线 | 教学 → 构筑 → 决战 | 1 | `[0,1,1,2,3]` | `[1,2,2,3,3]` | `[2.0]` | 1 | 等权 |
| 高压线 | 早期即施压，逼迫资源管理 | 2 | `[1,2,2,3,3]` | `[2,2,3,3,3]` | `[1.5, 2.0]` | 0~1 | 排除上次 + 偏后段变体 |
| 探索线 | 多事件多休整，慢节奏 | 1 | `[0,0,1,1,2]` | `[1,1,2,2,2]` | `[1.0, 1.5]` | 2 | 偏分支多的变体 |

> 三条预设共用同一份拓扑；差异只来自规则表 + 权重表 + 种子 salt。

---

## 3. 可插拔插槽表（权重编辑器里按槽加载）

| 插槽 | 基类 | L1 已落地实现 | 候选实现（后续） | 换槽后的体验差异 |
|---|---|---|---|---|
| 权重池 | `MapWeightProvider` | `MapStaticWeightProvider`（全局表 + 逐节点 `weight_overrides`） | `MapTagBiasProvider`（按队伍防具标签偏移）、`MapLayerWeightProvider`（按层给类型权重矩阵）、两者链式组合 | 同一骨架下偏好战斗 / 事件 / 精英完全不同 |
| 种子 | `MapSeedProvider` | 默认按 `run_seed + day + salt` 派生 | `FixedDaySeedProvider`（调试固定图）、`DailyChallengeSeedProvider`（同日同图）、`CycleSaltProvider`（按 cycle 递增） | 可复现、可分享、可做每日挑战 |
| 节点逻辑 | `MapNodeResolver` | `MapDedupResolver`（整天去重，v6.57 语义）；默认已切到 `MapQuotaResolver` | `MapPureWeightResolver`（不去重，纯权重） | 从"每种最多一次"变成"精英 2 次、问号 2 次"等 |
| 规则表（L2） | `MapGenRules` | 已落地，默认线 / 高压线 / 探索线三份 `.tres` | 按上表继续加字段 | 强度/波次/倍率随层变动，而不是写死在节点上 |

**插槽组合示例**：高压线 = `MapLayerWeightProvider` + `DailyChallengeSeedProvider` + `MapQuotaResolver` + `Rules_HighPressure.tres`。新建地图线时只需新建一份 `MapGenConfig` 并挂到新的 `UnitLevelMapEntry`，生成器代码零改动。

---

## 4. 权重编辑器规划（后续实现）

| 区域 | 内容 |
|---|---|
| 线选择 | 下拉读取 `UnitLevelMapConfig.entries`，每条线挂自己的 `MapGenConfig` |
| 全局倾向页 | 类型 × 层 权重矩阵，写入 `MapStaticWeightProvider.entries` |
| 节点权重页 | 列出每个 layout 节点的 `random_pool`，逐项编辑 `MapWeightEntry`，写入 `weight_overrides` |
| 规则页（L2） | 上表字段，按预设载入 / 另存 `.tres` |
| 插槽页 | 四个 Resource 槽位，拖入不同实现；提供"新建预设"按钮 |
| 预览页 | 输入 run_seed → 展示三天节点树（类型/强度/目标标记），带"重新 roll"按钮 |
| 保存 | `MapGenConfig_*.tres` + `MapGenRules_*.tres`，不改生成器代码 |

---

## 5. 落地边界

- L1 **已完成**：加权抽取、run seed 存档、局部 RNG 贯通到战场池分配、插槽与默认配置资源。
- L2 **已完成**：`MapGenRules` 资源、`MapQuotaResolver`（配额 + min 保底 + 精英层/相邻约束）、三份规则预设、`mapgen` 预览命令。
- L3 **已完成**：`MapTopologyPolicy` + `MapTopologyDayRule`，按天自动生成整张节点树；手工 `MapLayout` 变体资源、`MapLayoutEditor` / `MapLayoutCanvas` 已删除，生成器不再读手工布局。
- **字段已声明但暂未生效**：`exclude_last_variant`、`scene_pool_strategy`、`variant_weights`（L1 权重槽可部分覆盖）。`intensity_jitter`、`reward_mult_requires_intensity`、`tag_bias_enabled`、`min_noncombat_per_day` 已生效。
- **始终不动**：`VictoryObjectiveTrigger` 的唯一数据源地位。

---

## 6. 设置工具怎么用

专用工具：`function/tool/editor/MapGenConfigEditor.tscn`（Godot 里 F6 运行；debug 运行时 GM 命令 `mapconfig` 也能打开）。

打开就是**「测试预览」页**——测试是主入口，配置编辑是辅助页签。

**顶部两行**：第一行是配置下拉 + 退出；第二行左边是页签、右边常驻**「保存全部」+「另存…」**。

- **保存全部**：把当前配置 / 规则 / 拓扑策略 / 阵营表四份资源一次性落盘。
- **另存…**：选「另存配置 / 另存规则 / 另存拓扑」，在出现的输入框里填名字并回车，派生一份新资源并切换过去。
- **编辑不丢**：所有参数改动都会即时写回内存里的资源对象，只有点保存才落盘。切页签、切换配置、载入预设都只是刷新控件值，未保存的编辑仍然留在内存对象里，不会丢失。

五个页签（测试优先）：

| 页签 | 能做什么 |
|---|---|
| **测试预览** | 顶部依次选**阵营** → **天数** → **seed**，即时生成图形化节点树。阵营下拉直接读 `UnitLevelMap.tres` 的条目，自动用该阵营 `gen_config` 生成，并显示配置来源；未挂配置会提示去「插槽与阵营」页挂。和局内 MapScene 一致；悬停节点看强度/波次/增援/倍率/目标；可一键换随机 seed。**页眉（阵营/天数/seed）与页脚（悬停详情）固定常驻，只有中间的 400×240 画布区可滚动**，不会被滚轮滚到 UI 底下。 |
| 拓扑规则 | **不用再填数字/ID**：顶部选「地图风格」（新手友好 / 标准节奏 / 高压硬核 / 探索多变）一键套用三天；每天用中文下拉微调「路线长度 / 路线宽度 / 分岔程度 / 守关难度」，用中文复选框选「可能出现的节点」「守关奖励」，下方实时显示一句白话概括（如 `L4~5 · 每层2~3点 · 适中（随机分叉） · 普通`）。保存走右上角。底层仍是 `MapTopologyDayRule` 的数字字段，由工具自动映射。 |
| 配置规则 | 按类型 1-7 填「上限 / 下限」；开关问号保底、每层非战斗、精英不相邻、倍率代价、流派加权；填强度/波次/增援曲线和倍率池。保存到当前 `MapGenRules_*.tres`（位于 `content/scenes/levels/rules/`），另存走右上角。 |
| 类型权重 | 按类型 1-7 填全局权重（0=禁用），保存到当前配置的 `MapStaticWeightProvider.entries`。 |
| 插槽与阵营 | 改配置名 / 种子 salt / 切换节点逻辑。**「规则预设」= 一套可复用的「类型配额 + 强度/波次曲线 + 保底开关」**（存在 `content/scenes/levels/rules/MapGenRules_*.tres`），点「载入该预设到规则页」只换规则表，不动拓扑与关卡。**「阵营与关卡表」区**直接编辑 `UnitLevelMap.tres`：选阵营 → 改**阵营名字** → 用 Day1/2/3 下拉装配关卡列表（候选来自 `content/scenes/levels/levellists/*.tres`）→ 保存走右上角「保存全部」；还能「新增阵营」「删除选中阵营」（默认条目不可删）。再用「挂载阵营」把当前生成配置写到该 entry 的 `gen_config`。 |

类型 ID：`1`普通 `2`精英 `3`宝箱 `4`首领 `5`魂栈 `6`英灵殿 `7`未知。强度/波次/增援曲线按层索引，超出层数时用最后一项。

**预览页与局内一致性**：画布严格用局内逻辑视口 **400×240**（`project.godot` 的 viewport 尺寸，背景图 `mapui_scene_%03d.png` 也是原生 400×240），且画布 `size_flags` 设为 0 不被父容器拉宽——否则背景会被放大、节点溢出画框。布局参数与 `MapScene` 逐项对齐：上边距 40 / 下边距 50、横向布局宽度 = 视口宽 − 80、层高夹在 40~200。节点位置走 `MapConst.compute_layer_node_x/y`，按钮直接复用局内 `MapNodeButton`（含图标描边与强度/波次/倍率角标），连线用 `Line2D` + `MapConst.MAP_LINE_COLOR`。预览统一把节点设为可用（亮黄描边），便于看清整棵树；不写回任何资源。

**玩法规律（内置在策略里）**：

| 天 | 层数 | 中间层节点 | 连线 | 设计意图 |
|---|---|---|---|---|
| Day1 | 4~5 层 | 2~3 | 随机分叉（`vary_links`） | 铺构筑，比旧的固定 3 层多一层，连线按 seed 变化 |
| Day2 | 4~5 层 | 2~3 | 分叉 2 | 做决策，多层汇合 |
| Day3 | 单层 | 1 | 直连 | 固定决战收束，强度 +1 |

每天首层唯一、末层唯一 BOSS，下层节点保证至少有一个父节点（无死路）。层数、节点数、连线数都在范围内按 seed 波动，所以每次进图骨架与连线都可能不同。`vary_links=true` 时每个父节点连边数在 `[1, branch_count]` 间按 seed 抽取——同样的节点分布也能得到不同分叉组合。

**问号不相邻**：类型解析后若两个 QUESTION 被连线直接相连，把其中一个按权重改写为该节点候选池里的非问号类型（空池回退普通战），且始终保留至少一个问号保底。拓扑连线本身不变，不影响可达性。

**手工拓扑编辑已移除**：`MapLayoutEditor` / `MapLayoutCanvas` 及 `MapLayoutDefault.tres` 变体资源全部删除，`UnitLevelMapEntry.layout` 字段与 `LevelManager.get_current_layout()` 已清理。拓扑只由策略 + seed 自动生成，不再有并行的人工数据源。

**多阵营差异化（推荐流程）**：

| 步骤 | 操作 |
|---|---|
| 1 | 顶部下拉选一份配置，或用右上角「另存…→另存配置」派生一份。内联插槽（权重 / 种子 / 解析器）会深拷贝，改新配置不会污染原配置；外部规则与拓扑预设仍共享引用。 |
| 2 | 「权重」页改类型 1-7 权重 → 即时写进内存配置。 |
| 3 | 「规则」页改配额 / 曲线 → 若不想影响别的阵营共享的那份，用右上角「另存…→另存规则」派生独立预设。 |
| 4 | 「拓扑规则」页改三天骨架参数 → 用右上角「另存…→另存拓扑」派生独立策略。 |
| 5 | 「阵营」页改配置名 / 种子 salt / 节点逻辑，并在「阵营与关卡表」区改阵营名、装配 Day1-3 关卡列表。 |
| 6 | 同页「挂载阵营」选目标阵营 → 点「把当前配置挂到该阵营」。 |
| 7 | 点右上角「保存全部」一次性落盘四份资源。 |
| 8 | 进游戏切到该阵营，GM 命令 `mapgen` 验证——它取 `LevelManager.get_current_gen_config()`，即当前阵营的配置。 |

**运行时链路**：`LevelManager._reload_all_levels()` 按 `GameState.current_faction` 选 `UnitLevelMapEntry` → `get_current_gen_config()` 返回该 entry 的 `gen_config` → `MapGenerator.generate_day()` 从中读取五个插槽（种子 / 拓扑策略 / 规则 / 节点逻辑 / 权重），阵营之间互不干扰。新增阵营只需在 `UnitLevelMap.tres` 建一条 entry 并挂一份配置，生成器代码不用改。
