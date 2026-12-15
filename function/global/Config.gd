extends Node

const PATHS : Dictionary = {
	# JSON 数据
	"ITEM_DATA":        "res://content/data/item_data.json",
	"ITEM_UNLOCK":      "res://content/data/item_unlock.json",
	"SPECIAL_ITEM_DATA": "res://content/data/special_items.json",
	"UNIT_DATA":        "res://content/data/unit_data.json",
	"UNIT_UNLOCK":      "res://content/data/unit_unlock.json",
	"RELIC_DATA":       "res://content/data/relic_data.json",
	"RELIC_UNLOCK":     "res://content/data/relic_unlock.json",
	"TALENT_DATA":      "res://content/data/talents.json",
	"EVENT_DATA":       "res://content/data/events.json",
	"RECIPE_DATA":      "res://content/data/recipes.json",
	"ARENA_ENEMIES":    "res://content/data/arena_enemies.json",
	"AURA_DATA":        "res://content/data/auras.json",
	"AFFIX_DATA":       "res://content/data/affixes.json",
	"SET_BONUS_DATA":   "res://content/data/set_bonuses.json",
	"MECHANIC_REACTION_DATA": "res://content/data/mechanic_reactions.json",
	"NARRATIVE_DATA":   "res://content/data/narrative.json",
	"ATTACK_EFFECT_DATA": "res://content/data/attack_effects.json",

	# 配置资源
	"MUSIC_CONFIG":     "res://content/scenes/levels/MusicConfig.tres",
	"SOUND_CONFIG":     "res://content/scenes/levels/SoundConfig.tres",
	"UNIT_LEVEL_MAP":   "res://content/scenes/levels/UnitLevelMap.tres",

	# 样式 / 着色器
	"STYLEBOX_8BIT":        "res://content/resource/stylebox/8bit_style_box_texture.tres",
	"STYLEBOX_8BIT_BUTTON": "res://content/resource/stylebox/8bit_style_box_button.tres",
	"STYLEBOX_8BIT_BUTTON_HOVER": "res://content/resource/stylebox/8bit_style_box_button_hover.tres",
	"STYLEBOX_8BIT_BUTTON_PRESSED": "res://content/resource/stylebox/8bit_style_box_button_pressed.tres",
	"STYLEBOX_8BIT_CARD":   "res://content/resource/stylebox/8bit_style_box_card.tres",
	"IMAGE_8BIT_BUTTON_FRAME": "res://content/images/ui/element/8bit_frame_button.png",
	"IMAGE_VICTORY_INFO":   "res://content/images/ui/element/victory_info.png",
	"IMAGE_DEFEAT_INFO":    "res://content/images/ui/element/defeat_info.png",
	"SHADER_REPLACE_COLOR": "res://content/resource/shader/replace_color.gdshader",
	"SHADER_EFFECT_TINT":   "res://content/resource/shader/effect_tint.gdshader",

	# 场景：关卡 / 单位
	"UNIT_SCENE":           "res://content/scenes/units/Unit.tscn",
	"BATTLEFIELD_SCENE":    "res://content/scenes/levels/Battlefield.tscn",
	"ATTACK_EFFECT_SCENE":  "res://content/scenes/combat/AttackEffect.tscn",
	"ATTACK_EFFECT_LAYER_SCENE": "res://content/scenes/combat/AttackEffectLayer.tscn",
	"LOOPING_EFFECT_SCENE":  "res://content/scenes/combat/LoopingEffect.tscn",

	# 场景：UI
	"MAIN_MENU":            "res://content/scenes/ui/MainMenu.tscn",
	"CAMP":                 "res://content/scenes/ui/Camp.tscn",
	"LOADING":              "res://content/scenes/ui/Loading.tscn",
	"MAP_SCENE":            "res://content/scenes/ui/MapScene.tscn",
	"UNIT_SELECT_UI":       "res://content/scenes/ui/UnitSelectUI.tscn",
	"EQUIPMENT_CONFIG":     "res://content/scenes/ui/EquipmentConfig.tscn",
	"BUILD_VIEWER":         "res://content/scenes/ui/BuildViewer.tscn",
	"FORGE_ALTAR":          "res://content/scenes/ui/ForgeAltar.tscn",
	# ★ v6.57：技能/防具 Roll 完全合并——同一场景、同一脚本（ArmorRollUI.gd），
	#   通过 set_skill_mode()/setup_skill() 进入技能模式。
	"SKILL_ROLL_UI":        "res://content/scenes/ui/ArmorRollUI.tscn",
	"ARMOR_ROLL_UI":        "res://content/scenes/ui/ArmorRollUI.tscn",
	"SAVE_SELECT_UI":       "res://content/scenes/ui/SaveSelectUI.tscn",
	"SAVE_SLOT_ROW":        "res://content/scenes/ui/SaveSlotRow.tscn",
	"UNIT_INFO_UI":         "res://content/scenes/ui/UnitInfoUI.tscn",
	"ITEM_INFO_UI":         "res://content/scenes/ui/ItemInfoUI.tscn",
	"CONFIRM_UI":           "res://content/scenes/ui/ConfirmUI.tscn",
	"DIALOGUE_UI":          "res://content/scenes/ui/DialogueUI.tscn",
	# ★ v8.x：通用模态信息面板（暂停 + 列表 + 点左/右键继续）。
	#   布局/文案/配色在 content/data/config/ui_panel_layouts.json 里按 layout_id 定义。
	"INFO_PANEL_UI":        "res://content/scenes/ui/InfoPanelUI.tscn",
	"ITEM_DETAIL_POPUP":    "res://content/scenes/ui/ItemDetailPopup.tscn",
	"RELIC_SELECT_UI":      "res://content/scenes/ui/RelicSelectUI.tscn",
	"REWARD_SUMMARY_UI":    "res://content/scenes/ui/RewardSummaryUI.tscn",
	"TREASURE_UI":          "res://content/scenes/ui/Treasure.tscn",
	"ANVIL_TAVERN_UI":      "res://content/scenes/ui/AnvilTavern.tscn",
	"HERO_SHRINE_UI":       "res://content/scenes/ui/HeroShrineUI.tscn",
	"SOUL_ALTAR_UI":        "res://content/scenes/ui/SoulAltar.tscn",
	"ARENA_UI":             "res://content/scenes/ui/Arena.tscn",
	"ARENA_BATTLE_UI":      "res://content/scenes/ui/ArenaBattle.tscn",
	"SACRIFICE_UI":         "res://content/scenes/ui/SacrificeUI.tscn",
	"CHAPEL_UI":            "res://content/scenes/ui/ChapelUI.tscn",
	"DISPATCH_UI":          "res://content/scenes/ui/DispatchUI.tscn",
	"TALENT_UNLOCK_UI":     "res://content/scenes/ui/TalentUnlockUI.tscn",

	# 脚本
	"DAMAGE_POPUP_SCRIPT":      "res://function/script/DamagePopup.gd",
	"ATTACK_EFFECT_SCRIPT":     "res://function/script/combat/AttackEffectPlayer.gd",
	"SHOP_MANAGER_SCRIPT":      "res://function/script/ShopManager.gd",
	"MAP_SCENE_SCRIPT":         "res://function/script/MapScene.gd",
	"EQUIPMENT_CONFIG_SCRIPT":  "res://function/script/equipmentconfig/EquipmentConfig.gd",

	# 图片 / 纹理
	"CURSOR_TEXTURE":       "res://content/images/system/cursor_001.png",
}

# ============================================================
#  单位 spritesheet 统一色彩配置 —— 全游戏唯一真源
#  战场 / 竞技场 / 地图摆放 / 各 UI 界面全部读这一组
#  team_id: 0 = 我方(PLAYER)，1 = 敌方(ENEMY)
# ============================================================

## 魂火标记的【识别源色】：spritesheet 中人工涂的 #e7281c 像素。
## 注意：这是 shader 用来匹配像素的 target_color_3，不是最终显示色。
const SOULFIRE_MARKER_SOURCE_COLOR : Color = Color(0.9059, 0.1569, 0.1098) # #e7281c

## 魂火标记亮色（技能可用时呼吸闪烁的峰值色）：魂火橙，与原魂火激活图标同色号。
const SOULFIRE_MARKER_ON_COLOR : Color = Color(0.9098, 0.4902, 0.2667) # #e87d44

## spritesheet 原图待替换的源色（亮蓝主色 + 肉色辅色）
## shader 实时替换与像素级染色两条路径共用同一组源色与容差
const SPRITESHEET_TARGET := {
	"primary":   Color(0.1216, 0.2196, 0.9373), # #1F38EF 原图亮蓝
	"secondary": Color(1.0,    0.7490, 0.6863), # #FFBFAF 原图肉色
	"tolerance": 0.05,
	# ★ 魂火状态标记：spritesheet 中用 #e7281c 涂的像素，运行时按技能可用性改色。
	"soulfire_marker": SOULFIRE_MARKER_SOURCE_COLOR,
}

## 魂火技能不可用（含无技能）时标记像素的颜色。
const SOULFIRE_MARKER_OFF_COLOR : Color = Color(0, 0, 0, 1)

## 敌我各一组 spritesheet 显示色
## secondary = 高亮偏白部分；黑色（描边/轮廓）不命中源色匹配，天然保持原样
const SPRITESHEET_TEAM_COLORS := {
	0: { "primary": Color(0.0549, 0.2235, 0.6549), "secondary": Color(0.9137, 0.8118, 0.8196) }, # 我方 主#0e39a7 副#e9cfd1
	1: { "primary": Color(0.3725, 0.0980, 0.2431), "secondary": Color(0.9137, 0.6314, 0.6588) }, # 敌方 主#5f193e 副#e9a1a8
}

## 待机（行动完毕 / 阵亡灰显）：饱和度降到原色的 40%，明度再降到 50%
const IDLE_SATURATION_SCALE : float = 0.4
const IDLE_VALUE_SCALE : float = 0.5

## 兼容旧调用的待机色（我方队伍色 40% 饱和度 + 50% 明度）；实际按队伍取色请用 get_idle_colors()
const SPRITESHEET_GRAY := {
	"primary":   Color(0.2075, 0.2412, 0.3275), # #353d54
	"secondary": Color(0.4569, 0.4365, 0.4380), # #746f70
}


## 注意：Config 是 autoload 实例，这些方法用实例方法（非 static），
## 调用点统一写 Config.xxx()，避免 STATIC_CALLED_ON_INSTANCE 警告。
func get_team_colors(team_id: int) -> Dictionary:
	return SPRITESHEET_TEAM_COLORS.get(team_id, SPRITESHEET_TEAM_COLORS[0])


## 取队伍主色（快捷入口，等价于 get_team_colors(team_id)["primary"]）
func get_team_color(team_id: int, primary: bool = true) -> Color:
	var colors = get_team_colors(team_id)
	return colors["primary"] if primary else colors["secondary"]


## 待机色：沿用队伍色相，饱和度压到 40%（IDLE_SATURATION_SCALE），
## 明度再压到 50%（IDLE_VALUE_SCALE）；敌我仍能靠 hue 区分，但明显比正常态暗淡。
func get_idle_colors(team_id: int) -> Dictionary:
	var colors : Dictionary = get_team_colors(team_id)
	return {
		"primary": _scale_idle_color(colors["primary"]),
		"secondary": _scale_idle_color(colors["secondary"]),
	}


func get_idle_color(team_id: int, primary: bool = true) -> Color:
	var colors : Dictionary = get_idle_colors(team_id)
	return colors["primary"] if primary else colors["secondary"]


static func _scale_idle_color(color: Color) -> Color:
	return Color.from_hsv(color.h, color.s * IDLE_SATURATION_SCALE,
		color.v * IDLE_VALUE_SCALE, color.a)


# ------------------------------------------------------------
#  像素级染色：给"不走 shader 的界面"（TextureRect / Button.icon 等）
#  用同一组 config 参数把 spritesheet 源色换成队伍色，带缓存。
# ------------------------------------------------------------
var _tinted_texture_cache : Dictionary = {}
var _tinted_frames_cache : Dictionary = {}


func get_tinted_texture(src: Texture2D, team_id: int = 0) -> Texture2D:
	if src == null: return null
	var key : String = "%s|%d" % [src.get_instance_id(), team_id]
	if _tinted_texture_cache.has(key): return _tinted_texture_cache[key]

	var img : Image = src.get_image()
	if img == null: return src
	img = img.duplicate()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)

	var src_p : Color = SPRITESHEET_TARGET["primary"]
	var src_s : Color = SPRITESHEET_TARGET["secondary"]
	var src_m : Color = SPRITESHEET_TARGET["soulfire_marker"]
	var tol : float = float(SPRITESHEET_TARGET["tolerance"])
	var dst : Dictionary = get_team_colors(team_id)
	var dst_p : Color = dst["primary"]
	var dst_s : Color = dst["secondary"]

	var w : int = img.get_width()
	var h : int = img.get_height()
	for y in range(h):
		for x in range(w):
			var px : Color = img.get_pixel(x, y)
			if px.a <= 0.05: continue
			# 只比 RGB（与 shader 一致，避免半透明边缘被距离计算漏掉）
			# 黑色不命中源色（亮蓝/肉色）的容差匹配，天然不被替换
			var d1 : float = Vector3(px.r - src_p.r, px.g - src_p.g, px.b - src_p.b).length()
			var d2 : float = Vector3(px.r - src_s.r, px.g - src_s.g, px.b - src_s.b).length()
			var dm : float = Vector3(px.r - src_m.r, px.g - src_m.g, px.b - src_m.b).length()
			if dm < tol:
				# 不走 shader 的 UI 预览没有技能状态上下文，统一按“不可用”显示黑色。
				img.set_pixel(x, y, Color(SOULFIRE_MARKER_OFF_COLOR.r, SOULFIRE_MARKER_OFF_COLOR.g, SOULFIRE_MARKER_OFF_COLOR.b, px.a))
			elif d1 < tol:
				img.set_pixel(x, y, Color(dst_p.r, dst_p.g, dst_p.b, px.a))
			elif d2 < tol:
				img.set_pixel(x, y, Color(dst_s.r, dst_s.g, dst_s.b, px.a))

	var tex : ImageTexture = ImageTexture.create_from_image(img)
	_tinted_texture_cache[key] = tex
	return tex


## 给整份 SpriteFrames 染色（转职演出等 AnimatedSprite2D 用）
func get_tinted_frames(src: SpriteFrames, team_id: int = 0) -> SpriteFrames:
	if src == null: return null
	var key : String = "%s|%d" % [src.get_instance_id(), team_id]
	if _tinted_frames_cache.has(key): return _tinted_frames_cache[key]

	var out : SpriteFrames = src.duplicate(true) as SpriteFrames
	for anim in out.get_animation_names():
		var n : int = out.get_frame_count(anim)
		for i in range(n):
			var t : Texture2D = out.get_frame_texture(anim, i)
			if t == null: continue
			# Godot 4 的 SpriteFrames 没有 set_frame_texture()：
			# 只能 remove_frame + add_frame(at=i)，并保留原帧时长
			var dur : float = out.get_frame_duration(anim, i)
			out.remove_frame(anim, i)
			out.add_frame(anim, get_tinted_texture(t, team_id), dur, i)
	_tinted_frames_cache[key] = out
	return out
