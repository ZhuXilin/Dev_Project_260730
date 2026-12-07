# MapGenRules 数据表（L2 提案，待确认后实现）

## 原则

- **节点树形式不变**：层数、节点数、`connects_to`、三天顺序、BOSS 位置全部不属于规则表管辖范围。
- 规则表只管"固定骨架上填什么"：类型配额、强度/波次曲线、保底、变体倾向、场景池倾向。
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

- L1 **已完成**：加权抽取、run seed 存档、局部 RNG 贯通到战场池分配、三个插槽与默认配置资源。
- L2 **已完成**：`MapGenRules` 资源、`MapQuotaResolver`（配额 + min 保底 + 精英层/相邻约束）、三份规则预设、`mapgen` 预览命令。
- **字段已声明但暂未生效**：`exclude_last_variant`、`scene_pool_strategy`、`variant_weights`（L1 权重槽可部分覆盖）。`intensity_jitter`、`reward_mult_requires_intensity`、`tag_bias_enabled`、`min_noncombat_per_day` 已生效。
- **始终不动**：`MapLayoutDefault.tres` 的 `position` / `layer` / `connects_to`；`VictoryObjectiveTrigger` 的唯一数据源地位。

---

## 6. 设置工具怎么用

专用工具：`function/tool/editor/MapGenConfigEditor.tscn`（在 Godot 里 F6 运行；debug 运行时 GM 命令 `mapconfig` 也能打开）。**两个工具已合并成同一窗口**，六个页签（「节点布局」页按需加载 MapLayoutEditor）：

| 页签 | 能做什么 |
|---|---|
| 规则 | 按类型 1-7 填「上限 / 下限」；开关问号保底、每层非战斗、精英不相邻、倍率代价、流派加权；填强度/波次/增援曲线和倍率池。点底部按钮保存到 `MapGenRules_*.tres`。 |
| 权重 | 按类型 1-7 填全局权重（0=禁用），保存到 `MapStaticWeightProvider.entries`。逐节点覆盖仍在 `MapLayoutDefault.tres` 的 `weight_overrides` 里改。 |
| 插槽 | 载入默认/高压/探索预设；改配置名、种子 salt；切换节点逻辑（配额 / 整天去重）；保存 `MapGenConfigDefault.tres`。 |
| 拓扑生成 | 选天 + 变体索引，填「各层节点数」（如 `1,2,3,2,1`）、分叉数、连线方式、中间层随机池（如 `1,2,3,5,7`），一键生成并写回 `MapLayoutDefault.tres`。生成后可在 MapLayoutEditor 里继续手改。 |
| 预览 | 输入 run_seed 和天数，直接调用生成器打印节点类型/层/强度/波次/倍率/出边数，不进战场。 |
| 节点布局 | 内嵌原 MapLayoutEditor，拖拽/连线/插层/复制粘贴/撤销重做/配解锁与强度/校验都在这里。拓扑重新生成后切到本页会自动刷新。 |

类型 ID：`1`普通 `2`精英 `3`宝箱 `4`首领 `5`魂栈 `6`英灵殿 `7`未知。强度/波次/增援曲线按层索引，超出层数时用最后一项。

**拓扑自动生成的约束**：首层强制 1 个起点、末层强制 1 个 BOSS；中间层节点数按输入；每个下层节点保证至少有一个父节点，避免死路。连线有两种模式：相邻（按比例映射）与宽连线（每点向下一层连多条）。重新生成会覆盖该变体的节点与连线，但按「层 + 层内序号」继承旧节点的 `unlock_relics` / `unlock_units` / `max_waves` / `reinforcement_count` / `reward_multiplier` / `intensity`。

**手工微调拓扑**：在「拓扑生成」页点「切换到节点布局页微调」按钮，或直接打开合并后的 `MapGenConfigEditor.tscn` 的第六页。该页内嵌 MapLayoutEditor，负责拖节点/连线/插入层、跨变体复制粘贴、撤销重做、逐节点配解锁与强度/波次/倍率、关卡池测试、布局校验。原独立场景 `MapLayoutEditor.tscn` 仍保留，方便单独运行。保存后 `UnitLevelMap.tres` 自动更新。

**新建一条地图线**：复制 `MapGenConfigDefault.tres` → 改 `config_name` / `rules` / `weight_provider.salt` → 在 `UnitLevelMap.tres` 里新建一条 `UnitLevelMapEntry`，把新配置挂到 `gen_config`。生成器代码不用改。

**注意**：规则只补默认值——`MapLayoutNode` 上显式配的 `intensity` / `max_waves` / `reward_multiplier` / `reinforcement_count` 仍然优先，规则不会覆盖它们。想让某条规则完全生效，需要把对应布局节点的显式值清零。
