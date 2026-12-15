# 状态系统说明与规则改写表（v7.69）

> **★ v7.69 平衡口径覆盖**：易伤由「受伤 ×1.5 + 减伤归零」改为「受伤 ×1.3 + 目标减伤减半」；灼烧/中毒 DOT 由各 5% maxHP 改为各 3%，且同一目标每回合 DOT 合计封顶 6% maxHP。异常 Build 仍强，但不再压过暴击/守护/吸血。下文历史章节中出现的旧数值以本条为准。
>
> **★ v8.x 单位级 Build 覆盖（2026-12-15）**：
> 1. **易伤降级**：受伤 ×1.3 → **×1.2**，目标减伤减半 → **×0.7**（`VULNERABLE_MULT=1.2`、`VULNERABLE_REDUCTION_FACTOR=0.7`）。
> 2. **中毒套重做**：不再与吸血套重复。中毒套 tier1 = 中毒附加**禁疗 2 回合** + 中毒持续 +1 回合；tier2 = 中毒附加禁疗 2 回合 + **减速 2 回合** + 持续 +2 回合 + DOT +50%。中毒本身仍**不附带易伤**。
> 3. **灼烧/冻寒**仍附带易伤（绑定），但数值按上条 ×1.2 / ×0.7。
> 4. **词条去基础数值**：`attack_flat`/`defense_flat`/`hp_flat`/`flame_damage` 已从词条体系移除，改为 `attack_percent`/`damage_reduction`/`kill_heal_percent`/`burn_target_damage` 等百分比型；词条不再直接改攻击/HP/防御/火焰伤害。
> 5. **无队伍级效果**：删除 `cross_bonuses` 全队交叉套装与灼烧套「魂火上限」；状态与套装只作用于单个单位。
> 6. **三件套接线**：霜链/燎原/疫核/血契/处刑/壁垒六条机制型三件套已全部在战斗中生效（见 `SchoolSetEffects.gd`）。

## 一、架构分工

| 层 | 模块 | 职责 |
| :--- | :--- | :--- |
| 统一入口 | `function/global/StatusManager.gd` | 唯一的 `apply` / `remove` / `has` / `value` / `purge` 入口；状态互动、互斥、净化白名单 |
| 状态操作 | `function/script/combat/CombatStatus.gd` | 具体状态字段的落地、回合递减、查询、提示文案 |
| 异常状态 | `function/global/AbnormalManager.gd` | 灼烧/冻寒/中毒的持续回合、DOT、消费；**不再掷概率** |
| 累积条 | `function/global/StatusBuildupManager.gd` | 六种累积（烧/冻/毒/出血/眩晕/死亡枯萎）、阈值计算、触发结算 |
| 显示管理 | `function/script/combat/UnitStatusIcons.gd` | 头顶全部图标唯一出口；图标/颜色从 `status_icons.json` 读 |

**调用规则**：业务代码一律通过 `StatusManager.apply/remove` 操作状态；异常累积走 `StatusBuildupManager.add_buildup`；不再直接改单位字段。

---

## 二、核心机制（v7.63）

### 2.1 累积条替代概率掷骰

异常**不再靠概率触发**。每次命中按攻击方词条/属性累加 buildup 值，累积满目标阈值才触发状态，触发后清零重新累积。收益：可预期（打 N 下必触发）、敌人差异可通过抗性配置、构筑针对性强。

| 累积类型 | id | 触发效果 | 属性来源（敌方阈值加成） |
| :--- | :--- | :--- | :--- |
| 灼烧 | `burn` | 施加灼烧（3% maxHP DOT + 易伤） | 信仰 |
| 冻寒 | `frost` | 施加冻寒（移动 -2 + 易伤） | 智力 |
| 中毒 | `poison` | 施加中毒（3% maxHP DOT，无易伤；中毒套可附带禁疗/减速、延长持续） | 信仰 |
| 出血 | `bleed` | 瞬间掉目标最大生命 15% | 力量 |
| 眩晕 | `stun` | 跳过行动 2 回合（原「睡眠」已并入） | 智力 |
| 死亡枯萎 | `death_blight` | 即死 | 信仰 |
| 易伤 | `vulnerable` | 施加易伤（受伤 ×1.2 + 减伤 ×0.7，3 回合） | 信仰 |
| 禁疗 | `no_heal` | 施加禁疗（2 回合） | 信仰 |
| 减速 | `slow` | 施加减速（3 回合） | 智力 |

**阈值公式**：`threshold = 基础值 + 敌方属性值 × 每点系数 + 抗性装备件数 × 30`
- 基础值：烧/冻/毒/出血/眩晕 = 100，死亡枯萎 = 120
- 每点系数：烧/冻/毒/眩晕 = 4，出血/死亡枯萎 = 5
- **只有单位作为敌人（team_id != 0）时才吃属性与抗性装备加成**；我方单位走纯基础阈值，玩家自身构筑不会降低自己被施加异常的抗性。

**累积量来源**：攻击方异常词条的聚合值（`apply_chance` 字段现作每次命中累积量）+ 流派等级 ×5；出血/眩晕由防具施加词条的聚合值提供（`bleed_apply` / `stun_apply`）；**易伤/眩晕/禁疗/减速由防具施加词条**（`vulnerable_apply`/`stun_apply`/`no_heal_apply`/`slow_apply`）的聚合值提供——这是 v7.64「被赋予状态走 build」的落地。

> ✅ **v8.x 实况（已接通）**：死亡枯萎现在有真实来源——第三天 Boss **深渊龙主·终焉**（`boss_dragonlord_form3`）
> 的专属技能 **「枯萎之息」**（`active_death_blight`）。走的是**技能 `effect_params.status_apply_on_hit`** 这条路：
>
> 1. `CombatManager.execute_attack()` 确认本次是主动技能后，把 `effect_params.status_apply_on_hit`
>    写入攻击者的临时上下文 `skill_status_on_hit`（meta），**不是** `Unit.status_apply_on_hit` 字段——
>    两者刻意分开：「本次技能带什么」与「单位常驻带什么」互不覆盖。
> 2. `_apply_damage_with_effects()` 命中结算时读取该 meta 并 `add_buildup`，**一次攻击只施加一次**
>    （多段技能不会一回合打满）。
> 3. 每次攻击开始时清空该 meta，普攻不会继承上一次技能的枯萎。
> 4. 敌方放技能**不消耗魂火**（魂火是全场共享池，旧逻辑会让 Boss 扣玩家的魂火）。
>
> 单次累积 **45**，玩家单位阈值固定 **120**（我方不吃属性加成）→ **连续 3 次命中必死**；
> 中间漏一回合则消退 30，需 4~5 次才能致死。提示只报「累积中 / 已满」，不给数字。
>
> 注：`Unit.status_apply_on_hit` 字段仍保留给「单位常驻配置」用，目前无数据写入它（出血/眩晕走防具词条）。

### 2.1.1 按回合消退（v8.x）

累积值**不再永久驻留**。规则：

| 情况 | 处理 |
|---|---|
| 本回合内被**同类机制**重新累加过（`Unit.status_buildup_fresh[type]` 有标记） | 保留原值，不清退 |
| 本回合内没有被同类机制打过 | 扣掉该类型**阈值的 25%**（至少 5 点），扣到 0 即清除 |

- 调用点：`TurnManager.start_turn()` 里与 `AbnormalManager.tick_dot()` 同处，**每回合每单位一次**。
- 标记写入点：`StatusBuildupManager.add_buildup()` 成功累加时置 `status_buildup_fresh[type] = true`；
  `tick_decay()` 消费后整表清空。
- 手感：满条状态下停手 → **4 回合退干净**；持续被同类攻击 → 一路涨到触发。
  设计意图是让玩家**看头顶图标猜进度**，而不是算数值（工程内**没有累积条 UI**，也不打算加）。
- 以死亡枯萎（基础阈值 120）为例：被连续同类攻击时 100 → 100 → 100…（每回合保留），
  一旦停手则 100 → 70 → 40 → 10 → 0。

### 2.2 异常持续回合制

灼烧/冻寒/中毒只有「剩余回合」（`Unit.abnormal_stacks[type].turns`），施加后持续 **3 回合**、期间效果恒定、**不随回合临近递减**，到期直接消失；重复施加刷新满额，不叠加。

**三种异常的定位差异**：
- 灼烧 = 每回合掉目标 maxHP 3% + 易伤窗口 + 引爆爆发
- 冻寒 = 控制（移动 -2）+ 易伤窗口 + 碎冰消费（蒸汽爆裂即"火解冻"反制）
- 中毒 = 每回合掉目标 maxHP 3%（无易伤；中毒套附带禁疗/减速并延长持续）+ 降解消费回血
- 同一目标灼烧+中毒同回合 DOT 合计封顶 maxHP 6%（毒爆加成后仍吃上限）

### 2.3 动态绑定（易伤 / 减速）

易伤与减速是「基础机制」，均可独立存在或被其他状态触发：

| 状态 | 独立存在 | 被状态触发 | 失效条件 |
| :--- | :--- | :--- | :--- |
| 易伤 `vulnerable` | 3 回合 | 灼烧/冻寒施加时附带，绑定到该异常；圣者被动传入 `rounds` 走独立倒计时 | 源被消费/净化/到期 → 同步失效；多源取最长 |
| 减速 `slow` | 3 回合（融化 epic+ 传 2） | 支持 `source_status` 绑定；中毒套 tier2 施加中毒时附带（2 回合） | 同上（`Unit.slow_sources`） |

**★ v7.63：圣伤已并入易伤；★ v7.69 平衡下调；★ v8.x 再降级**——易伤承担「受到伤害 ×1.2」与「目标减伤 ×0.7」两个效果，旧的独立 `holy_wound` 状态/字段/模块函数全部删除。减伤不再归零，守护/减伤流在易伤窗口内仍有收益。回合数计算仍走易伤机制（独立 3 回合 / 绑定跟随源）。中毒**不**附带易伤，而是由中毒套按 tier 附带禁疗/减速。

**★ v7.64：状态按来源重构为两类——职业只保留自生，被赋予全走防具 build**

| 类别 | 状态 | 来源 |
| :--- | :--- | :--- |
| 自生（绑职业/技能/转职词条） | 护盾 `shell`、蓄力 `stockpile`、隐藏 `hide` | `pass_shield` / `pass_holy_shield` / `pass_stockpile` / `pass_hide` / 砥石、俯冲技能 |
| 被赋予（防具 build 触发） | 易伤 `vulnerable`、眩晕 `stun`、禁疗 `no_heal`、减速 `slow` | 四个新增施加词条 + 累积条；异常三件套烧/冻/毒本就 build 驱动 |

旧转职词条「施加状态」效果已改纯数值：`pass_holy_wound`→圣疗（治疗 +25%）、`pass_crush`→破甲（物理真实伤害 +15%）、`pass_silence`→破魔（魔法真实伤害 +15%）。飞马俯冲去掉眩晕，改为「伤害 ×1.5 + 自身获得护盾」。新增防具词条：`affix_vulnerable_apply`（破绽/信仰）、`affix_stun_apply`（震击/力量）、`affix_no_heal_apply`（封脉/信仰）、`affix_slow_apply`（凝滞/智力），聚合值作为每次命中累积量，满阈值（基础 100 + 敌方属性/抗性加成）才施加。

实现：`StatusManager.has/value` 动态读 `vulnerable_sources` / `slow_sources` 里的源状态，源消失即失效，**无需主动清理**。独立部分才走自己的倒计时。

### 2.4 净化白名单

`StatusManager.purge(unit)` 是统一净化入口，**只清白名单**：
- 状态：眩晕、易伤、禁疗
- 累积条：出血、眩晕（累积）、死亡枯萎

**不清**：灼烧/中毒/冻寒造成的持续掉血与减速（烙印型效果，无法用净化抹除）。

### 2.5 图标配置

头顶图标与颜色全部由 `content/data/config/status_icons.json` 驱动，在 **GameDataEditor → 数值编辑 → 状态图标** 页可直接手工编辑，保存后运行时立即刷新。图标素材统一放在 `res://content/images/ui/statusicon/`（新增状态图标直接放这里，再在配置里填路径）；地图节点图标在 `res://content/images/ui/mapicon/`。

**取色规则（v8.x）**：`icons.*.color` 可以写 `colors` 段的 key，也可以**直接写 `palette` 里的中文机制名**——`UnitStatusIcons._color_of` 在 `colors` 查不到时会回落查 `Palette`（`palette.mechanics` → `palette.schools`），因此机制色只在 `palette` 一处维护，不再于 `colors` 里抄第二份。完整配色规则见 `GameplayDesignDoc.md` 15.4。

| 状态 | 图标 | 颜色 key | 色值 |
| :--- | :--- | :--- | :--- |
| 减速 | `status_slow_icon.png` | 减速 | 灰 `#9a9a9a`（控制类 debuff 统一灰） |
| 眩晕 | `status_dizz_icon.png` | 眩晕 | 灰 `#9a9a9a`（同上） |
| 禁疗 | `status_unheal_icon.png` | 禁疗 | 灰 `#9a9a9a`（同上） |
| 易伤（含原圣伤） | `status_unshell_icon.png` | 易伤 | 深红 `#a8181f`（唯一例外，增伤警告） |
| 冻寒 | `status_frost_icon.png` | frost_blue | 冰蓝 `#73bff2` |
| 灼烧 | `status_burn_icon.png` | burn_red | 橙红 `#f0552a` |
| 中毒 | `status_poison_icon.png` | poison | 毒绿 `#73cc4d` |
| 护甲 | `status_shell_icon.png` | shell | 蓝 `#5aa6ff` |
| 蓄力 | `status_stockpile_icon.png` | 蓄力 | 琥珀金 `#d9a441` |
| 隐藏 | `status_hide_icon.png` | 隐藏 | 灰蓝 `#7fb2c6`（原减速色） |
| 出血 | `status_blooding_icon.png` | 流血 | 亮红 `#f04040` |
| 死亡枯萎 | `status_dying_icon.png` | 死亡枯萎 | 紫 `#8c4ad9` |

**出血 / 死亡枯萎的显示口径**：二者是「累积满即触发」的瞬时效果（出血瞬掉 15% 最大生命、死亡枯萎即死），没有持久状态字段，因此图标跟随 `status_buildup` 累积值——`> 0` 即显示，作为「即将触发」的预警。累积值按回合消退（见 2.1.1），所以停手几回合后图标会自己消失。**工程内没有累积条 UI**，玩家只能看到「在累积 / 没在累积」，看不到具体进度——这是刻意的，让玩家猜而不是算。

属性升降箭头（`status_up_icon.png` / `status_down_icon.png`，按属性染色，v7.99）：

| 属性 | 颜色 key | 色值 | 增量来源 |
| :--- | :--- | :--- | :--- |
| 攻击力 | attr_attack | 红 #f24033 | 当前派生攻击 − 裸属性派生攻击（词条 attack_percent / buff / 遗物） |
| 魔力 | attr_magic | 蓝 #4aa8ff | 同上，法系单位走魔力 |
| 物防 | attr_physdef | 米沙 #d0bd91 | `calculate_reduction(false)` 各分项净和 ×100 |
| 魔防 | attr_magicdef | 紫 #a666e6 | `calculate_reduction(true)` 各分项净和 ×100 |
| 信仰 | attr_faith | 粉 #ff7fb0 | 有效信仰 − 基础信仰 |
| 敏捷 | attr_agility | 黄 #ffd23f | 有效敏捷 − 基础敏捷（减速 −1） |
| HP | attr_hp | 绿 #73cc4d | 有效最大 HP − 基础最大 HP |

**这些标记是状态，不是数值增量的自动显示**：14 个 id 注册在 `StatusManager.STATUS_DEFS`，落在 `Unit.stat_status_flags`（技能/词条推导）与 `stat_status_manual`（外部 `StatusManager.apply` 显式施加）两个字典， `UnitStatusIcons._eval_condition` 通过 `StatusManager.has()` 读取。上升显示 `status_up_icon.png`，下降显示 `status_down_icon.png`，不参与任何伤害公式。

激活来源（`StatusManager.refresh_stat_statuses()`，每次头顶图标刷新前从装备重算）：
- 技能 `effect_params`：`passive_physical_reduction`/`physical_reduction`→物防↑，`passive_magic_reduction`/`magic_reduction`→魔防↑，`attack_flat`→攻击↑（法系转魔力↑），`magic_attack_flat`→魔力↑，`heal_boost`/`passive_heal_boost`→信仰↑，`lifesteal_percent`→HP↑。
- 防具词条：铁壁→物防↑，锋锐→攻击↑，余温→HP↑，恩泽→信仰↑。
- 负面状态：减速→敏捷↓，易伤/破甲→物防↓、魔防↓。
- 核心特性光环（v8.x，按当前站位实时查询，与伤害公式同源）：相邻友军壁垒（bulwark）→物防↑；相邻敌方龙威（dragon_might）→攻击↓（敌方法系转魔力↓）。光环数值本身实时算不写字段，但图标由 `_refresh_aura_status_icons()` 在移动完成/撤销/击退后统一触发刷新。

因此重甲兵（砥石+披甲）显示米沙色物防↑，法师/修女/龙裔（初始技能常驻魔减）显示紫色魔防↑，斧手无标记；**法师站在重甲相邻格时会额外出现米沙色物防↑**（来自壁垒光环，与面板里的物减 15% 同源），离开该格后自动消失。

配置结构：`colors`（颜色 key → #RRGGBB）、`icons`（id → texture/color/order/hint）、`abnormal_texts`（类型 → 文字/颜色）。

---

## 三、状态列表

| # | 状态 | 字段 | 触发机制 | 效果 | 消失机制 |
| :-- | :--- | :--- | :--- | :--- | :--- |
| 1 | 护盾 `shell` | `shell_guard` | 砥石/俯冲技能、守护者/盾卫被动、血盾反应 | 免疫一次物理受击，魔法不消耗 | 被物理攻击命中消耗 |
| 2 | 眩晕 `stun` | `stun_rounds` | 碎冰封印、致命一击、撞墙、传说/爆发、累积条（原睡眠并入，统一为一个状态）；**技能施加已移除** | 灰显、跳过行动；可被净化 | 反应/爆发 1~2 回合 / 防具词条累积触发 2 回合，回合结束递减；隐藏/蓄力时施加被拒绝 |
| 3 | 隐藏 `hide` | `hide_ready` | 猎杀者转职，上回合未攻击 | 敌方 AI 单体目标过滤隐藏单位；AOE 仍命中 | 攻击即暴露；期间免疫眩晕 |
| 4 | 蓄力 `stockpile` | `stockpile_ready` | 转职被动，上回合未攻击 | 下回合普攻 ×1.5 | 结算后或攻击时清除 |
| 5 | 灼烧 `burn` | `abnormal_stacks["灼烧"]` | 灼热之刃累积条、轮回余烬遗物 | 每回合 maxHP 3% DOT + 易伤（绑定）；引爆消费 | 3 回合到期；引爆/致命一击清除；净化不清 |
| 6 | 冻寒 `frost` | `abnormal_stacks["冻寒"]` | 寒霜累积条、受击反挂、守护反击遗物 | 移动力 -2 + 易伤（绑定）；碎冰消费 | 3 回合到期；碎冰/致命一击清除；净化不清 |
| 7 | 中毒 `poison` | `abnormal_stacks["中毒"]` | 淬毒累积条、剧毒增殖复制；中毒套 tier1/2 附带禁疗（2 回合）、tier2 再附带减速（2 回合）并延长持续 | 每回合 maxHP 3% DOT（无易伤，中毒套按 tier 增伤/延长）；降解消费回血 | 3 回合（中毒套 +1/+2）到期；降解/致命一击清除；净化不清 |
| 8 | 禁疗 `no_heal` | `no_heal_rounds` | 引爆 epic+；中毒套 tier1/2 施加中毒时附带 2 回合 | 治疗回血不生效，吸血/再生不受影响 | 回合结束递减；可净化 |
| 9 | 减速 `slow` | `abnormal_slow_rounds` + `slow_sources` | 融化 epic+；中毒套 tier2；霜链三件套；基础机制支持动态绑定 | 移动力 -1 | 独立 3 回合/绑定跟随源；净化不清 |
| 10 | 易伤 `vulnerable`（含原圣伤） | `vulnerable_rounds` + `vulnerable_sources` | 防具词条累积触发、烧/冻施加时附带；**圣者被动已改纯数值** | 受到伤害 ×1.2 **且目标减伤 ×0.7**，接入主伤害公式，可叠加 | 独立 3 回合/绑定跟随源；可净化 |
| 11 | 出血 `bleed` | `status_buildup["bleed"]` | 累积条满阈值（敌方力量相关） | 触发瞬间掉最大生命 15% | 触发后累积清零；可净化累积；未刷新则每回合 -25% 阈值 |
| 12 | 死亡枯萎 `death_blight` | `status_buildup["death_blight"]` | 累积条满阈值（敌方信仰相关）⚠️ **当前无来源，见 2.1 注** | 触发即死 | 触发后累积清零；可净化累积；未刷新则每回合 -25% 阈值 |

> 注：原「睡眠」已并入眩晕，原「圣伤」已并入易伤，均不再单列。所有伤害系数集中在 `AbnormalManager` / `StatusBuildupManager` / `StatusManager` 顶部常量。眩晕在代码中始终是**一个** `StatusManager.STUN` 状态，技能/累积只是两个触发入口，回合数由触发源传入。

---

## 四、状态互动 / 互斥（规则改写入口）

在 `StatusManager.gd` 顶部表里改，不需要动战斗代码。

### 互斥表 `MUTEX`

| apply | conflicts | mode | 效果 |
| :--- | :--- | :--- | :--- |
| `STUN` | `HIDE`、`STOCKPILE` | block | 目标隐藏或蓄力时，本次眩晕被拒绝（`apply` 返回 `false`）——硬控保护窗口 |

临时状态按法环"同类互斥"思路：目前只有硬控（眩晕）与收益状态（隐藏/蓄力）互斥；睡眠并入眩晕后不再单列。要新增同类互斥（如多个控制类），在表里加 `{"apply": X, "conflicts": [...], "mode": "block"}` 即可。

### 互动表 `INTERACTIONS`

| apply | with | reaction | 效果 |
| :--- | :--- | :--- | :--- |
| `BURN` | `FROST` | steam_burst | 对带冻寒的目标强制挂灼烧时触发蒸汽爆裂（清冻寒，即"火解冻"反制） |

`reaction` 可用值：`steam_burst` / `frost_seal` / `clear_with`。新增类型在 `StatusManager._resolve_interaction()` 的 `match` 里加分支。

```gdscript
const MUTEX : Array = [
	{"apply": STUN, "conflicts": [HIDE, STOCKPILE], "mode": "block"},
]
const INTERACTIONS : Array = [
	{"apply": BURN, "with": FROST, "reaction": "steam_burst"},
]
const PURGEABLE_STATUSES : Array = [STUN, VULNERABLE, NO_HEAL]
const PURGEABLE_BUILDUPS : Array = [TYPE_BLEED, TYPE_STUN, TYPE_DEATH_BLIGHT]
```

> **不重复触发口径**：累积条触发走 `StatusBuildupManager._trigger` → `AbnormalManager._apply_status`，机制反应由 `MechanicReactionManager` 统一判定；`INTERACTIONS` 表只覆盖 `StatusManager.apply()` 的强制施加路径，不会叠两次。

---

## 五、敌人抗性配置

单位配置新增 `enemy_resist_armors: Dictionary`（如 `{"burn":1, "bleed":2}`），**仅该单位作为敌人时生效**，作为我方时忽略。在 GameDataEditor → 单位编辑 → 敌方抗性装备 编辑（JSON 形式）。每件提供 +30 阈值。

DB 中还可直接给单位配 `status_apply_on_hit: Dictionary`（攻击时给目标累加的异常类型与量），用于敌人专属攻击或技能。

---

## 六、新增状态流程

1. 在 `StatusManager.STATUS_DEFS` 登记 id（字段、类别、是否永久）
2. 若要头顶图标：在 `status_icons.json` 的 `icons` 加项 + `_eval_condition` 加分支
3. 若要文字回合标记：在 `status_icons.json` 的 `abnormal_texts` 加项
4. 在 `StatusManager.apply/remove/has/value` 的 `match` 里加落地分支
5. 若走累积条：在 `StatusBuildupManager.ALL_TYPES` / `BASE_THRESHOLD` / `ATTR_SOURCE` 登记 + `_trigger` 加分支
6. 业务处统一调用 `StatusManager.apply/remove` 或 `StatusBuildupManager.add_buildup`，不再直接改字段
