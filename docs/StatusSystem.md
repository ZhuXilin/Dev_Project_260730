# 状态系统说明与规则改写表（v7.57）

## 一、架构分工

| 层 | 模块 | 职责 |
| :--- | :--- | :--- |
| 统一入口 | `function/global/StatusManager.gd`（autoload） | 唯一的 `apply` / `remove` / `has` / `value` 入口；状态互动与互斥规则表 |
| 状态操作 | `function/script/combat/CombatStatus.gd` | 具体状态字段的落地、回合递减、查询、提示文案 |
| 异常状态 | `function/global/AbnormalManager.gd` | 灼烧/冻寒/中毒的施加概率、持续回合、易伤、DOT、消费 |
| 显示管理 | `function/script/combat/UnitStatusIcons.gd` | 头顶全部图标（魂火/护盾/眩晕/圣伤/隐藏/蓄力/毒/焰/霜）的唯一显示出口 |

**调用规则**：业务代码一律通过 `StatusManager.apply(unit, id, params)` / `StatusManager.remove(unit, id, params)` 操作状态，不再直接改单位字段。`CombatStatus` 只保留回合刷新等内部机制调用。

> **v7.58 玩法调整——异常改为持续回合制**：灼烧/冻寒/中毒取消「层数」概念，只有「剩余回合」（`Unit.abnormal_stacks[type].turns`）。施加后持续 **3 回合**、期间效果恒定、**不随回合临近递减**，到期直接消失；重复施加刷新满额，不叠加。强度按原满层(3 层)总量固定：易伤烧/冻 +9%、毒 +6%；DOT (2+lv)×3；引爆/融化/降解 = 攻击×36%/30%/30%。眩晕持续 **1 回合**。易伤/DOT 等伤害系数全部集中在 `AbnormalManager` 顶部常量，改数值只动那里。

---

## 二、状态列表（规则改写用）

### 1. 护盾 `shell`（字段 `shell_guard`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | ① 砥石技能 `grant_shell`；② 守护者被动 `pass_holy_shield`（普攻治疗队友后）；③ 盾卫被动 `pass_shield`（受击后且存活）；④ 传说特质「魂火归零」`legendary_soul_zero`；⑤ 指定组合「轮回闭环」`soul_rebirth`；⑥ 机制反应「血盾」（吸血/再生溢出，**治疗与血瓶已排除**） |
| 触发后效果 | 免疫**一次物理受击**；魔法攻击不消耗（设计如此）。头顶显示蓝色贝壳图标 |
| 消失机制 | 被物理攻击命中时 `StatusManager.remove(SHELL)` 消耗；无回合倒计时 |

### 2. 眩晕 `stun`（字段 `stun_rounds`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | ① 技能 `stun_rounds` 参数（飞马俯冲等）；② 传说/爆发特质的 `stun` 字段；③ 机制反应「碎冰封印」（带盾者消费冻寒）；④ 机制反应「致命一击」（暴击清除目标异常）；⑤ 撞墙击退 |
| 触发后效果 | 单位灰显、`can_act_this_turn=false`，整回合跳过行动；AI 与自动战斗均读 `StatusManager.has(STUN)` 判定。头顶显示浅灰 `dizz` 图标 |
| 消失机制 | 持续 1 回合：目标所属队伍回合结束时 `CombatStatus.tick_stun` 递减 1；到 0 解除 |
| 互斥 | 目标若处于隐藏或蓄力状态，本次眩晕施加被直接拒绝（不清除旧状态，见 `MUTEX` 表） |

### 3. 圣伤 `holy_wound`（字段 `holy_wound_rounds`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | 修女圣者被动 `pass_holy_wound` 攻击敌人时施加 |
| 触发后效果 | 目标所有减伤归零（物理/魔法都吃），头顶显示浅灰 `sword` 图标 |
| 消失机制 | 目标所属队伍回合结束 `tick_holy_wound` 递减 1 |

### 4. 隐藏 `hide`（字段 `hide_ready`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | 转职被动 `pass_hide`（猎杀者）：**上回合未攻击** → 回合结束时 `CombatStatus.refresh_idle_states` 自动置位 |
| 触发后效果 | 敌方 AI 的单体攻击/移动/嘲讽目标遍历全部过滤隐藏单位（`StatusManager.has(HIDE)`）；AOE 仍能命中（原设计）。头顶显示浅灰 `hide` 图标 |
| 消失机制 | 攻击时 `CombatStatus.on_attack` 立即清除（攻击即暴露）。隐藏期间免疫眩晕施加（`MUTEX` 的 block 规则），不会被覆盖 |

### 5. 蓄力 `stockpile`（字段 `stockpile_ready`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | 转职被动 `pass_stockpile`：**上回合未攻击** → 回合结束时 `refresh_idle_states` 自动置位 |
| 触发后效果 | 下一次普攻伤害 ×1.5（倍率来自被动参数 `stockpile_multiplier`） |
| 消失机制 | 蓄力倍率结算后 `consume_stockpile` 清除；或攻击时 `on_attack` 清除 |

### 6. 灼烧 `burn`（异常 · 持续回合制）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | ① 灼烧流「灼热之刃」按概率施加（智力缩放 + 流派等级）；② 传说特质「余烬霜燃」；③ 遗物「轮回余烬」击杀施加；④ 爆发 `burn_stacks`；⑤ 反应「剧毒增殖」不产生灼烧 |
| 触发后效果 | 全队任何伤害对该目标 +9% 易伤；每回合开始 DOT = (2+lv)×3（吃易伤），期间恒定；可被引爆消费。头顶显示橙色「焰N」（N=剩余回合） |
| 互动 | 通过 `StatusManager` 强制施加到带冻寒的目标时触发蒸汽爆裂（见 `INTERACTIONS` 表） |
| 消失机制 | 持续 3 回合，到期直接消失；期间效果恒定不递减、重复施加刷新满额；引爆/净化/致命一击清除（致命一击直接清除整种异常） |

### 7. 冻寒 `frost`（异常 · 持续回合制）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | ① 冰冻流「寒霜」按概率施加（智力缩放）；② 受击时按防守方寒霜概率反挂给攻击者；③ 守护反击后施加（遗物） |
| 触发后效果 | +9% 易伤（epic+ 再 +6%）；移动力固定 -2（不跳过行动）；可被融化消费。头顶显示蓝色「霜N」（N=剩余回合） |
| 消失机制 | 持续 3 回合，到期直接消失（无 DOT）；期间效果恒定不递减、重复施加刷新满额；碎冰/净化/致命一击清除 |

### 8. 中毒 `poison`（异常 · 持续回合制）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | ① 中毒流「淬毒」按概率施加（信仰缩放）；② 反应「剧毒增殖」复制到相邻敌人 |
| 触发后效果 | +6% 易伤；每回合 DOT = (2+lv)×3（吃易伤），期间恒定；可降解消费。头顶显示绿色毒图标 |
| 消失机制 | 持续 3 回合，到期直接消失；期间效果恒定不递减、重复施加刷新满额；降解/净化/致命一击清除 |

### 9. 禁疗 `no_heal`（字段 `no_heal_rounds`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | 引爆 epic+（灼烧消费）施加 1 回合 |
| 触发后效果 | 治疗类回血不生效（`CombatHeal.apply(..., respect_no_heal=true)`）；吸血/再生不受影响 |
| 消失机制 | 目标所属队伍回合结束递减 1；净化每次 -1 |

### 10. 减速 `slow`（字段 `abnormal_slow_rounds`）

| 项 | 内容 |
| :--- | :--- |
| 触发机制 | 融化 epic+（冻寒消费）施加 2 回合 |
| 触发后效果 | 移动力 -1（不跳过行动） |
| 消失机制 | 目标所属队伍回合结束递减 1；净化每次 -1 |

---

## 三、状态互动 / 互斥（规则改写入口）

在 `StatusManager.gd` 顶部两张表里改，不需要动战斗代码。

### 当前启用的规则

**互斥表 `MUTEX`**

| apply | conflicts | mode | 效果 |
| :--- | :--- | :--- | :--- |
| `STUN`（眩晕） | `HIDE`（隐藏）、`STOCKPILE`（蓄力） | block | 目标处于隐藏或蓄力时，本次眩晕直接被拒绝（`apply` 返回 `false`，不清除隐藏/蓄力）——隐藏/蓄力是对硬控的保护窗口 |

**互动表 `INTERACTIONS`**

| apply | with | reaction | 效果 |
| :--- | :--- | :--- | :--- |
| `BURN`（灼烧） | `FROST`（冻寒） | steam_burst | 对带冻寒的目标强制挂灼烧时，触发蒸汽爆裂（门槛与伤害仍由 `mechanic_reactions.json` 的 `steam_burst` 条目判定：需攻击者带 `burn_apply` 词条） |

> **不重复触发的口径**：概率施加异常走 `AbnormalManager.apply_from_attack`，它自带一次机制反应触发、**不经过本表**；本表只覆盖 `StatusManager.apply()` 的强制施加路径（爆发附加 / 遗物 / 反应复制）。所以这里登记 `steam_burst` 不会和概率施加端叠两次。

### 规则表写法

```gdscript
## 互斥：施加 apply 时若目标已有 conflicts 中任一状态，按 mode 处理
##   mode = "block"（直接拒绝本次施加，apply 返回 false，默认）| "replace"（先清旧状态再施加）
const MUTEX : Array = [
	{"apply": STUN, "conflicts": [HIDE, STOCKPILE], "mode": "block"},
]

## 互动：施加 apply 且目标带有 with 状态时，执行 reaction
##   reaction 可用值：steam_burst / frost_seal / clear_with
const INTERACTIONS : Array = [
	{"apply": BURN, "with": FROST, "reaction": "steam_burst"},
]
```

`reaction` 可用值：`steam_burst` → 触发 `burn_applied` 机制反应；`frost_seal` → 触发 `frost_consumed` 机制反应；`clear_with` → 直接清除 with 状态。要新增反应类型，在 `StatusManager._resolve_interaction()` 的 `match` 里加分支即可。

---

## 四、新增状态流程

1. 在 `STATUS_DEFS` 登记 id（字段、类别、是否永久）
2. 若要头顶图标：在 `UnitStatusIcons.ICON_SPECS` 加规格 + `_eval_condition` 加分支
3. 若要文字回合标记：在 `ABNORMAL_TEXT_SPECS` 加规格
4. 在 `StatusManager.apply/remove/has/value` 的 `match` 里加落地分支
5. 业务处统一调用 `StatusManager.apply/remove`，不再直接改字段
