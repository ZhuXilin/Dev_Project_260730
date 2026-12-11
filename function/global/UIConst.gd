class_name UIConst
extends RefCounted

# ============================================================
#  UI 面板尺寸
# ============================================================

## 模态消息框（show_modal_message）
const MODAL_PANEL_SIZE : Vector2 = Vector2(160, 80)

## 短暂提示框（show_message）
const MSG_PANEL_SIZE : Vector2 = Vector2(180, 60)

## 装备菜单最小宽度
const EQUIP_MENU_MIN_WIDTH : float = 60.0
const EQUIP_CONTAINER_MIN_WIDTH : float = 80.0


# ============================================================
#  通用字号
# ============================================================
const FONT_SIZE_TINY : int = 4
const FONT_SIZE_SMALL : int = 6
const FONT_SIZE_NORMAL : int = 8
const FONT_SIZE_LARGE : int = 10
const FONT_SIZE_TITLE : int = 12

# ============================================================
#  按钮统一口径（v6.72：所有按钮文字统一 8 号；确认/取消按钮尺寸统一）
# ============================================================
## 所有按钮文字统一字号（不传字号时也用这个）
const BUTTON_FONT_SIZE : int = 8
## 确认 / 取消 / 关闭 这类标准操作按钮的统一最小尺寸
const BUTTON_CONFIRM_SIZE : Vector2 = Vector2(64, 24)

## 动态创建的文本按钮统一套 8bit 按钮皮肤。
## 注意：只给代码 new 出来的按钮用；场景里的按钮在 .tscn 配，不用代码兜底覆盖。
static func style_button(btn: Button) -> void:
	var sb := load(Config.PATHS.STYLEBOX_8BIT_BUTTON) as StyleBox
	if sb == null:
		return
	for state in ["normal", "pressed", "hover", "disabled", "focus"]:
		btn.add_theme_stylebox_override(state, sb)


## 纯文字按钮（战场 Setting 菜单 / 队伍查看）：无底图无边框，hover 只轻微提亮字色。
## normal 用 StyleBoxEmpty，UIButtonManager 会据此跳过，不会把通用按钮皮肤套回来。
static func style_plain_button(btn: Button, base_color: Color = Color(0.78, 0.78, 0.8, 1)) -> void:
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "pressed", "hover", "disabled", "focus"]:
		btn.add_theme_stylebox_override(state, empty)
	btn.add_theme_color_override("font_color", base_color)
	btn.add_theme_color_override("font_hover_color", base_color.lightened(0.2))
	btn.add_theme_color_override("font_pressed_color", base_color)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.48, 1))


# ============================================================
#  UI 动画 / 计时时长（秒）
# ============================================================

## 对话音乐过渡
const DIALOGUE_MUSIC_DELAY : float = 0.5

## 回合过渡总时长
const TURN_TRANSITION_DURATION : float = 0.5

## 道具获得弹窗自动关闭时长
const ITEM_POPUP_DURATION : float = 2.0

## 事件动作间隔
const EVENT_ACTION_DELAY : float = 0.3

## AI 行动间隔
const AI_ACTION_DELAY : float = 0.5

## 胜利面板弹出前的等待
const VICTORY_WAIT_DELAY : float = 1.5


# ============================================================
#  高亮 / 预览相关 UI
# ============================================================

## 攻击指示器 z_index
const ATTACK_INDICATOR_Z_INDEX : int = 5

## 菜单拦截层 z_index
const MENU_BLOCKER_Z_INDEX : int = 10

## 拖拽预览 z_index
const DRAG_PREVIEW_Z_INDEX : int = 100


# ============================================================
#  奖励结算面板
# ============================================================

## 结算面板最大高度（占视口比例）
const REWARD_PANEL_MAX_HEIGHT_RATIO : float = 0.9

## 结算面板最小宽度
const REWARD_PANEL_MIN_WIDTH : float = 120.0

## 结算面板最大宽度（占视口比例）
const REWARD_PANEL_MAX_WIDTH_RATIO : float = 0.4


# ============================================================
#  回合过渡文字
# ============================================================
const TURN_TEXT_PLAYER : String = "我方第 %d 回合"
const TURN_TEXT_ENEMY : String = "敌方第 %d 回合"

## 品质颜色（统一来源）
const QUALITY_COLORS : Dictionary = {
	"common":    Color(1.0, 1.0, 1.0),
	"rare":      Color(0.3, 0.6, 1.0),
	"epic":      Color(0.7, 0.3, 1.0),
	"legendary": Color(1.0, 0.7, 0.0),
}

## ★ v8.x：属性 / 派生值的统一中文名——全游戏唯一真源。
## 装备详情、物品详情、战场提示、通用信息面板（InfoPanelUI）都从这里取，
## 不要再在各自的脚本里各写一份（此前有 4 份重复定义，改一处漏三处）。
## 注意 vitality 与 max_hp 是两个不同概念：体质 vs 生命上限。
const ATTR_LABELS : Dictionary = {
	"max_hp":             "生命",
	"vitality":           "体质",
	"strength":           "力量",
	"dexterity":          "敏捷",
	"intelligence":       "智力",
	"faith":              "信仰",
	"physical_defense":   "物防",
	"magic_defense":      "魔防",
	"move_range":         "移动",
	"attack_range_bonus": "射程",
	"attack":             "攻击",
}

## v5.1：Build 标签颜色（临时配色，统一来源）
## 用于防具图标背后的方向方块 + 队伍标签统计槽
## ★ v7.28：六特性流派配色（力量/信仰/智力挂靠）
## ★ v8.x：流派色已迁到 content/data/config/status_icons.json → palette.schools，
##   由 Palette.school_color() 统一提供（特效染色 / 防具垫底方块 / 流派徽标同源）。
##   这里只保留一份兜底常量：读不到配置时仍能出图，数值与 palette.schools 保持一致。
const BUILD_TAG_COLORS : Dictionary = {
	"暴击": Color(0.949, 0.651, 0.200),  # 暴击金 #f2a633
	"吸血": Color(0.761, 0.149, 0.247),  # 吸血深红 #c2263f
	"冰冻": Color(0.451, 0.749, 0.949),  # 冰冻冰蓝 #73bff2
	"灼烧": Color(0.941, 0.333, 0.165),  # 灼烧火焰橙 #f0552a
	"中毒": Color(0.451, 0.800, 0.302),  # 中毒毒绿 #73cc4d
	"守护": Color(0.200, 0.851, 0.902),  # 守护青 #33d9e6
}
const BUILD_TAG_ORDER : Array = ["暴击", "吸血", "冰冻", "灼烧", "中毒", "守护"]
const NO_TAG_COLOR : Color = Color(0.35, 0.35, 0.35)  # 无标签（熔铸防具等）
