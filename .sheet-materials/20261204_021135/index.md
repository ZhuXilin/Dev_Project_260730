# 素材索引 — 防具数值与流派词条

来源：Godot 项目 `D:/Project/Dev_Project_260730` 的配置 JSON（本轮由主代理用工具读出后落成 CSV，非上下文手打转写）。

| 数据文件 | 来源 | 内容 | 数字写法 |
|---|---|---|---|
| `armor_values.csv` | `content/data/item_data.json` 中全部 `type=armor` 的 51 项 | ID、名称、品质、品质倍率、物防/魔防点数、配置减伤%、属性修正、词条槽位、专精流派池、标签、价格、描述 | 整数点数；倍率小数(1.0/1.25/1.5/1.8)；减伤%保留2位；价格为浮点原价 |
| `quality_rules.csv` | `content/data/config/combat_config.json` 的 `quality_mult` + `function/global/AffixManager.gd` 的 `QUALITY_AFFIX_COUNT` | 4 档品质的倍率、随机词条数量、换算口径说明 | 倍率小数；词条数整数 |
| `affix_pool.csv` | `content/data/affixes.json` 全部 22 个词条 | 词条ID、名称、效果类型、数值上下限、最低品质、流派标签、品质分档数值、说明 | 数值整数；品质分档用 `/` 分隔；无分档写"按上下限随机" |

## 关键口径（供生成表格时标注）

- 防御换算：`防具防御点数 × 品质倍率 × 1% = 该件减伤率`，全套相加后 clamp 到 `REDUCTION_CAP = 0.75 (75%)`。来源 `CombatManager.gd:calculate_reduction()`。
- 品质倍率：common 1.0 / rare 1.25 / epic 1.5 / legendary 1.8，来自 `combat_config.json:quality_mult`（会覆盖代码默认值，值一致）。
- 随机词条数量：common 1 / rare 2 / epic 2 / legendary 3，来自 `AffixManager.QUALITY_AFFIX_COUNT`。
- 词条取数：普通词条在 `value_min~value_max` 均匀随机；带 `quality_values` 的异常词条按品质取分档上限。来源 `AffixManager._try_append_affix()`。
- 属性中文名：strength=力量、dexterity=敏捷、intelligence=智力、faith=信仰、move_range=移动力。
- 品质中文名：common=普通、rare=稀有、epic=史诗、legendary=传说。
- 专精流派池 `affix_schools` 为空时表示"跟随 tags"；非空则锁定该流派词条。
