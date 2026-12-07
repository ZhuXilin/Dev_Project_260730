# 项目长期约定（Godot Dev_Project_260730）

## 引擎设置：绝不用代码兜底硬编码
- **规则**：凡是引擎资源/节点的属性设置（StyleBox 的 margin/axis_stretch、UI 布局、颜色、纹理参数等），一律交给 Godot 编辑器/检查器（Inspector）配置，写进 `.tres`/`.tscn`，**不要用代码在运行时兜底覆盖**。
- **原因**：代码兜底会静默覆盖 Inspector 里的调整，表现为"我改了但不生效"，排查成本极高（v6.72af 就踩过：Config.gd:_ready 强制 margin 5/8/5/8，覆盖了用户在 Inspector 设的 9/9/9/9 + Tile）。
- **反过来**：如果 Inspector 改了不生效，第一反应是查有没有代码在运行时改同一属性，而不是继续调参数。
- 资源单例缓存：`load()` 同一路径返回同一实例，代码里改属性会全局生效——所以尤其不能在代码里随手改资源属性。

## 存档：不用兼顾老版本
- **规则（2026-12-04 用户明确）**：改存档结构/机制时**不要为旧存档写兼容分支或防御性转换**（如新字段加 `bool()` 兜底、旧档缺失字段回退等），直接按新结构读写。
- 用户原话："不用兼顾老版本"。后续 `SaveData` 加字段、`SaveManager` 改 build/apply 都按此执行。

## 美术素材：不许擅自重新生成
- **规则**：任何图片/资源（`*.png`、`*.tres` 等）在"重新生成 / 修色 / 覆盖"之前，先看 mtime、先问用户——**用户手改过的素材以用户版本为准，不要按旧规则重刷**（v6.72ap 事故：用户手改的 `8bit_frame_button.png` 被我按旧配色覆盖，旧 ctex 被 Godot 重导入清掉、git untracked，原图不可恢复）。
- 曾经的"必改配色"之类的规则若与用户手改冲突，一律以用户当前文件为准，先确认再动。

## 界面背景层写法（v6.72aq 定）
- 全屏界面 = 最底 `Background` ColorRect（纯色兜底）+ 其上 `BackgroundImage` TextureRect（400×240 subui_*_0X.png）+ 再上 `Panel`（全屏但留 6~8px 边距，套 `8bit_style_box_texture.tres` 当窗口框）。
- **禁止**把 `8bit_style_box_texture.tres` 当背景铺满全屏（九宫格会被拉成整屏花框、中间死黑）。边框资源只做窗口框。
- 没有专属背景图的界面统一用 `subui_equipment_01.png`（暗色石拱门，400×240）。MainMenu 用自己的 `mainmenu_001.png`，不改。
- **例外（v6.72at）**：ConfirmUI 是「全屏 + 无 stylebox」——`Panel` 全屏铺 `StyleBoxEmpty`（加 `sub_resource StyleBoxEmpty`，不能删 override，否则回退 Godot 默认灰底），里面 `WindowBg` 纯色兜底 + `BackgroundImage` 400×240 铺底。弹窗不再套窗口框。
- 换「全屏/窗口」形态时，**`ConfirmUI.gd` 里动态内容的内缩量（`_choice_root`、`set_reward_detail` 的 root）必须跟着改**，否则双卡/奖励详情会撑出界。

## 9-slice 边框（8bit_style_box_texture.tres）
- 源图 `8bit_frame.png` 保持 22×22，**用户明确不要放大分辨率**；编织装饰纹要保留。
- 9-slice 参数全部在 `.tres` 里配（texture_margin / axis_stretch Tile / region_rect），由用户在 Inspector 调整，代码不介入。
- Godot 4 的 StyleBoxTexture 9-slice 属性名是 `texture_margin_*`（不是 `patch_margin_*`，那是 NinePatchRect）。

## 头像列表
- 所有头像按钮走 `UnitDataManager.create_unit_avatar_button` / `create_unit_avatar_with_frame`；头像下不垫任何 UI 块（v6.72z 已删画框 Panel）。
- 对话/信息面板的 AvatarBg 用内联 `StyleBoxEmpty` 显式透明（删 style override 会回退 Godot 默认灰底）。

## 按钮统一口径（v6.72 起，2026-11-28 全量收口）
- 唯一来源：`UIConst.BUTTON_FONT_SIZE = 8`、`UIConst.BUTTON_CONFIRM_SIZE = Vector2(64, 24)`；不要在脚本里写死 6/7/9/10 作为按钮字号。
- 场景 `.tscn` 里所有**文本按钮**都要有 `theme_override_font_sizes/font_size = 8`；确认/取消/关闭/返回/离开这类标准操作按钮还要有 `custom_minimum_size = Vector2(64, 24)`。
- 动态创建的按钮统一用上面两个 UIConst 常量；`EquipmentConfigStyle.create_styled_button` 已忽略调用方字号参数，保持该签名不要回退。
- 例外：**纯图标按钮**（头像、`UnitDataManager.create_unit_avatar_button`、图标格）和 Camp 的场景切换箭头（字号 20 是符号本身）不套 8 号规则。
- 改按钮尺寸时**必须同步检查父容器宽度**：MapScene BottomBar 已从 112px 加宽到 224px；SettingBar SettingPanel 已从 48px 加宽到 88px，否则 64px 按钮会溢出。

## 防具防御数值口径（2026-12-02 起）
- 防具基础防御用**整数点**：`physical_defense`/`magic_defense`，**1 点 = 1% 减伤**，**不乘品质倍率**（v7.69 起品质只决定词条档 C/R/E/L）。展示/存储是整数，伤害公式仍是百分比减伤池，不可改成"伤害减 N 点"（单位攻击只有 3~6，会全打保底）。
- 统一从 `ItemData.get_defense_points(is_magic)` 读取；旧 `physical_reduction`/`magic_reduction` 仅兼容，点数为 0 时回退 `旧值 × 100`。
- **只有防具基础**用整数；流派词条、buff、地形、遗物、敌方固有减伤、破甲/穿透**全部保持百分比**。
- 模拟器 `BattleSimEngine.gd` 攻击段已对齐 `CombatManager`（`compute_attack()*品质倍率 + 词条 attack_flat`），不要再按 modifier 二次加成。

## 易伤 / DOT 平衡（v7.69）
- 易伤 = 受到伤害 **×1.3 + 目标减伤减半**；不再「×1.5 + 减伤归零」，保留守护/减伤流派收益。
- 灼烧/中毒 DOT 各 **3% maxHP/回合**；同一目标同回合 DOT 合计封顶 **6% maxHP**，毒爆加成后仍吃上限。
- 异常 Build 仍强，但不得压过暴击/守护/吸血的选择空间。

## 词条聚合口径（v7.69）
- **同名词条（同 affix id）只取最高**，重复携带不叠加；**不同词条按 type 聚合**。
- 机制反应强度读聚合值，但不会因「多带同一条」翻倍；`ItemInstance.get_affix_value` 与 `BuildManager.get_scaled_affix_total` 均已去重取最高。
