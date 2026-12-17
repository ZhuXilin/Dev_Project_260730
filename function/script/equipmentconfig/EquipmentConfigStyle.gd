class_name EquipmentConfigStyle
extends RefCounted

# ============================================================
#  字号 / 尺寸常量
# ============================================================
const FONT_TINY   = 4
const FONT_SMALL  = 6
const FONT_NORMAL = 6
const FONT_LARGE  = 8
const FONT_TITLE  = 10

# 统一插槽为 20x20 正方形
const BTN_ITEM_SIZE = Vector2(20, 20)
const BTN_TALENT_SIZE = Vector2(20, 20)
const BTN_SHOP_SIZE = Vector2(20, 20)
const BTN_LIBRARY_SIZE = Vector2(20, 20)
const BTN_RELIC_SIZE = Vector2(20, 20)

# 统一物品格子间距：商店防具网格 / 单位列 / 防具槽共用
const ITEM_GRID_GAP : int = 6

const SEPARATOR_TEXT = "──────"


static func create_styled_button(_font_size: int, min_size: Vector2) -> Button:
	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# ★ v6.72：所有按钮文字统一字号（忽略调用方传入的差异值，签名保留避免改几十处调用）
	btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	return btn

static func create_drag_preview(btn: Button) -> Control:
	# 防具按钮为做 24x24 底色方块，会把 icon 转成子节点纹理；
	# 这里优先取缓存的 _item_icon，保证拖拽预览正常显示。
	var icon : Texture2D = btn.icon
	if btn.has_meta("_item_icon"):
		icon = btn.get_meta("_item_icon") as Texture2D
	if icon:
		var tex_rect = TextureRect.new()
		tex_rect.texture = icon
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_SCALE 
		# ★ 核心修改：强制拖拽预览框为统一大小（20x20），不要跟随源按钮尺寸
		tex_rect.custom_minimum_size = Vector2(20, 20)
		tex_rect.size = Vector2(20, 20)
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tex_rect.modulate = btn.get_meta("_original_modulate", Color.WHITE)
		return tex_rect
	else:
		var label = Label.new()
		label.text = btn.get_meta("_original_text", "")
		label.add_theme_font_size_override("font_size", FONT_SMALL)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.modulate = btn.get_meta("_original_modulate", Color.WHITE)
		return label


static func create_label(text: String, font_size: int, center: bool = true) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	if center:
		label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


static func get_rarity_color(rarity: String) -> Color:
	match rarity:
		"common":    return Color(1.0, 1.0, 1.0, 1.0)
		"rare":      return Color(0.3, 0.6, 1.0, 1.0)
		"epic":      return Color(0.7, 0.3, 1.0, 1.0)
		"legendary": return Color(1.0, 0.7, 0.0, 1.0)
		_:           return Color.WHITE

static func get_quality_display_name(quality: String) -> String:
	match quality:
		"common":    return "普通"
		"rare":      return "稀有"
		"epic":      return "史诗"
		"legendary": return "传说"
		_:           return quality


# ============================================================
#  ★ v8.x（第21条）：防具图标等级角标（品质档 1~4，不写 LV）
#  通用：凡承载防具图标的控件（图鉴格 / 装备槽 / 商店 / 待落位 / 待领取）
#  都调用 attach_quality_badge(host, quality)，在右下角挂一个小数字。
# ============================================================
const QUALITY_TIER_ORDER : Array = ["common", "rare", "epic", "legendary"]

## 品质 → 等级数字（common=1 / rare=2 / epic=3 / legendary=4；未知品质回退 1）
static func get_quality_tier_number(quality: String) -> int:
	var idx : int = QUALITY_TIER_ORDER.find(quality)
	return idx + 1 if idx >= 0 else 1

static func get_quality_tier_color(quality: String) -> Color:
	return UIConst.QUALITY_COLORS.get(quality, Color.WHITE)

## 在宿主控件（建议 20x20 图标格）右下角挂等级小数字；返回该 Label 便于测试/后续更新。
## 角标 mouse_filter=IGNORE，不拦截悬停/点击；颜色取品质色，黑描边保证压在图标上仍可读。
static func attach_quality_badge(host: Control, quality: String) -> Label:
	if host == null:
		return null
	var q : String = quality if QUALITY_TIER_ORDER.has(quality) else "common"
	var lbl := Label.new()
	lbl.name = "QualityTierBadge"
	lbl.text = str(get_quality_tier_number(q))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	lbl.add_theme_color_override("font_color", get_quality_tier_color(q))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# ★ v8.x（第22条微调）：角标整体收进宿主 20x20 框内（此前 right/bottom=+2 会溢出到框外）
	lbl.offset_left = -13
	lbl.offset_top = -13
	lbl.offset_right = -1
	lbl.offset_bottom = -1
	host.add_child(lbl)
	return lbl

static func get_attr_display_name(attr: String) -> String:
	match attr:
		"strength":     return "力量"
		"dexterity":    return "敏捷"
		"intelligence": return "智力"
		"faith":        return "信仰"
		"arcane":       return "感应"
		"attack":       return "攻击"
		"defense":      return "防御"
		"magic_attack": return "魔法攻击"
		"move_range":   return "移动力"
		"max_hp":       return "最大HP"
		_:              return attr
