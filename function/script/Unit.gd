extends Area2D
class_name Unit

@export var unit_stats : UnitData
@export var hit_offset_distance: float = MapConst.HIT_OFFSET_DISTANCE

# ---- 状态 ----
var hit_points : int
var grid_cell : Vector2i
var previous_grid_cell : Vector2i
var previous_remaining_move : int = 0
var can_act_this_turn : bool = true
var has_moved : bool = false
var has_attacked : bool = false
var has_acted : bool = false
var remaining_move : int = 0
var used_move : int = 0
var is_gray : bool = false
var bleed_stacks : int = 0
## ★ v7.58：异常状态（战斗内临时，不写存档）——持续回合制，已取消层数。
##   结构 {type: {"turns": int, "source": Unit, "level": int, "quality": String}}；
##   type ∈ {灼烧, 冻寒, 中毒}；turns=剩余回合，期间效果恒定、到期清除。
##   异常是防具词条的运行时表现，详见 AbnormalManager。
var abnormal_stacks : Dictionary = {}
## ★ v6.62y：异常品质变体的战斗内临时状态（同样不写存档）。
## no_heal_rounds：引爆 epic+ 禁疗剩余回合；abnormal_slow_rounds：融雪 epic+ 减速剩余回合；
## abnormal_free_detonate_used：引爆 legendary「每场首次不消耗状态」是否已用。
var no_heal_rounds : int = 0
var abnormal_slow_rounds : int = 0
var abnormal_free_detonate_used : bool = false
## ★ v6.67：击退撞墙眩晕（只在本场战斗有效，跳过行动）
var stun_rounds : int = 0
## ★ v7.16：砥石护甲——免疫一次物理受击，击破后消失；头顶显示蓝色贝壳图标。
var shell_guard : bool = false
## ★ v7.22：转职被动状态——蓄力斩(上回合未攻击则本回合×1.5)、隐藏(上回合未攻击则本回合隐藏)
var stockpile_ready : bool = false
var hide_ready : bool = false
var attacked_this_round : bool = false
## ★ v7.69：易伤——受到伤害 ×1.3 + 目标减伤减半（原圣伤已并入），可与其他状态叠加。
##   ★ v8.x：降级为受到伤害 ×1.2 + 目标减伤 ×0.7（见 StatusManager 常量）。
##   vulnerable_rounds      : 独立易伤的剩余回合（无源时自己倒数，默认 3）。
##   vulnerable_sources     : 绑定的源状态 id 列表（如 burn/frost/poison/slow）；
##                            源在则易伤在、源消失则易伤自动失效，多源取最长剩余回合。
var vulnerable_rounds : int = 0
var vulnerable_sources : Array = []
## ★ v7.61：减速与易伤同为「基础机制」，支持动态绑定。
##   abnormal_slow_rounds : 独立减速剩余回合；slow_sources : 绑定的源状态 id 列表。
var slow_sources : Array = []
## ★ v7.62：累积条系统——每次命中累加 buildup，满阈值触发状态。
##   key = 累积类型 id（burn/frost/poison/bleed/stun/death_blight），value = 当前累积值。
##   （睡眠已并入眩晕，不再有独立 sleep 状态）
var status_buildup : Dictionary = {}
## ★ v8.x：本回合内被「同类机制」刷新过的累积类型标记 {buildup_id: true}。
##   回合开始时 StatusBuildupManager.tick_decay() 消费：有标记 → 保留，无标记 → 按回合消退。
##   语义即「持续被同类攻击打就一直在涨，一旦停手就慢慢退掉」。
var status_buildup_fresh : Dictionary = {}
## 命中时给目标累加的累积量 {buildup_id: amount}，由技能/敌人配置写入。
var status_apply_on_hit : Dictionary = {}
var movement_after_attack : bool = false
var previous_flip_h : bool = false

# ★ 新增：记录完整的 4 向朝向（用于未来的背击判定）
var facing_dir : Vector2i = Vector2i(1, 0)

# ---- 血条节点引用 ----
@onready var hp_bar_container = $HPBar
@onready var hp_bar_fill = $HPBar/Fill
@onready var hp_bar_bg = $HPBar/Background
@onready var abnormal_icons_root : Node2D = $AbnormalIcons
@onready var status_icons : UnitStatusIcons = $AbnormalIcons/StatusIcons  # ★ v7.23：头顶图标统一管理器
var _hp_bar_visible : bool = true
var _burst_icon_visible : bool = true           # ★ Tab 开关：头顶图标是否显示（与血条同开关）
var _moving_hidden : bool = false               # ★ 移动动画中：临时隐藏血条与头顶状态图标，移动结束恢复

# ---- Buff（v4.6：减伤率） ----
var buff_attack_percent : float = 0.0
var buff_crit_damage_bonus : float = 0.0
var buff_physical_reduction : float = 0.0
var buff_magic_reduction : float = 0.0
var buff_damage_reduction : float = 0.0
var buff_attack_flat : int = 0
var buff_magic_attack_flat : int = 0
var buff_lifesteal_percent : float = 0.0
## 守护自身减伤——守护单位受击时给自己加 2 回合减伤（独立字段，不并入 buff_damage_reduction）
var guard_self_dr : float = 0.0
var guard_self_dr_rounds : int = 0

# ---- v6.2 流派机制临时状态（只在本场战斗有效） ----
## 献祭：本回合攻击加成，TurnManager 每回合重算，不写存档
var school_sacrifice_attack_bonus : float = 0.0
## 余烬：魂火耗尽后的下一次攻击必暴，魂火恢复后自动重置
var ember_crit_consumed : bool = false

# ---- v8.x 技能临时真实伤害（替代旧「临时穿透」）----
var temp_physical_true_damage : float = 0.0
var temp_magic_true_damage : float = 0.0

# ---- v4.7 暴击削防 ----
var buff_defense_shred : float = 0.0

## ★ v7.99：属性升降标记状态（头顶箭头图标）——由装备的技能/词条扫描写入，
##   与伤害数值无关，仅作可视化提示。
var stat_status_flags : Dictionary = {}       # 由技能/词条推导（每次 refresh 重算）
var stat_status_manual : Dictionary = {}      # 外部 StatusManager.apply 显式施加（不被推导清掉）

# ★ 兼容旧字段（不参与计算）
var buff_defense_flat : int = 0

# ---- 主动技能 ----

# ---- 嘲讽 ----
var taunt_rounds: int = 0
var taunt_by: Unit = null
var taunt_rounds_left: int = 0

# ---- 遗物 ----
var relic_first_attack_crit_available: bool = false
var relic_low_hp_damage_reduce: float = 0.0
var relic_kill_grants_extra_move: int = 0
var relic_first_spell_free_available: bool = false
var relic_turn_first_hit_regen: float = 0.0
var relic_turn_first_hit_regen_used: bool = false
var relic_strength_scale_damage: float = 0.0
var relic_counter_damage_bonus: float = 0.0
var relic_heal_bonus: float = 0.0
var relic_auto_revive_available: bool = false
## ★ v6.70 方案A 钩子遗物：轮回击杀后给最近敌人施加灼烧；守护反击后给攻击者施加冻寒（均为 3 回合）。
var relic_cycle_kill_burn : int = 0
var relic_counter_frost : int = 0
## ★ v8.x：光环遗物「血脉燃烧」(aura_sacrifice) —— 击杀时按最大 HP 百分比回复自身。
var relic_kill_heal_percent : float = 0.0

var relic_first_attack_crit_remaining : int = 0
var relic_first_spell_free_remaining : int = 0
var relic_low_hp_threshold : float = 0.3
var relic_phoenix_revive_attack_bonus : float = 0.0

# ---- 连锁词条 ----
var vengeance_triggered: bool = false
var zeal_target: String = ""
var zeal_stacks: int = 0

# ---- 装备（★ 彻底移除 weapon_slot） ----
var armor_slots: Array[ItemInstance] = []
var max_armor_slots: int = 2

# ---- v5.1：战斗临时属性增量 ----
# 战斗层 unit_stats 与 GameState.party 的 UnitData 是同一引用。
# 词条/套装/连通的 hp_flat / move_flat / hp_pct 会直接改 max_hp / move_range，
# 若不记录并在战后回滚，这些临时加成会跨战斗累加。
# level up 等持久成长走 _apply_one_attr，不计入这里，仍正常写回持久层。
var battle_temp_hp_bonus : int = 0
var battle_temp_move_bonus : int = 0

# ---- 词条 ----
var talent_slots: Array[TalentInstance] = []
var advanced_talent_inst : TalentInstance = null
var max_talent_slots: int = 1

# ---- 连击 ----
var combo_last_target: String = ""
var combo_count: int = 0

# ---- 光环 ----
var active_auras : Dictionary = {}
var charge_stacks : int = 0

# ---- 动画 / 材质 ----
var animated_sprite : AnimatedSprite2D
var current_anim : String = "idle"
var facing_flip_h : bool = false
var _color_material : ShaderMaterial = null
## 方向动作动画令牌：连续攻击/受击时，只有最后一次的「回 idle」定时器生效
var _action_anim_token : int = 0

# ---- 等级 / 射程 / 暴伤 ----
var current_level: int = 1
var bonus_attack_range: int = 0
var static_crit_damage_bonus: float = 0.0

var _initialized: bool = false


func _ready():
	if not _initialized:
		if not animated_sprite:
			animated_sprite = $Sprite as AnimatedSprite2D
		if animated_sprite and not animated_sprite.sprite_frames:
			var image = Image.create(MapConst.CELL_SIZE, MapConst.CELL_SIZE, false, Image.FORMAT_RGBA8)
			image.fill(Color.MAGENTA)
			var placeholder = ImageTexture.create_from_image(image)
			var frames = SpriteFrames.new()
			frames.add_animation("idle")
			frames.add_frame("idle", placeholder)
			animated_sprite.sprite_frames = frames
			animated_sprite.play("idle")
			animated_sprite.visible = true
			animated_sprite.z_index = 2
		_initialized = true

	update_hp_bar()
	update_hp_label()
	_refresh_overlays_visible()
	# ★ v6.73：魂火变化时刷新我方爆发态标记（↯N/↯）。
	#   用 CONNECT_DEFERRED 避免在 SoulFireManager 信号发射链中重入。
	if not SoulFireManager.soul_fire_changed.is_connected(_on_soul_fire_changed):
		SoulFireManager.soul_fire_changed.connect(_on_soul_fire_changed, CONNECT_DEFERRED)
	# ★ 开局即显示爆发态标记（魂火未达阈值为白色 ↯N）
	refresh_burst_ready_icon()


func _on_soul_fire_changed(_current: int, _max_carried: int) -> void:
	refresh_burst_ready_icon()


func update_hp_label():
	var hp_label = $HPLabel
	if hp_label:
		hp_label.text = str(hit_points) + "/" + str(unit_stats.max_hp)
	update_hp_bar()


func update_hp_bar():
	if not is_instance_valid(hp_bar_container) or unit_stats == null: return
	var ratio = float(hit_points) / float(max(1, unit_stats.max_hp))
	hp_bar_fill.size.x = 12.0 * clampf(ratio, 0.0, 1.0)
	hp_bar_fill.color = Color(0.9, 0.1, 0.1)


## ★ v7.58：纯转发——异常图标/剩余回合显示全部收口到 UnitStatusIcons。
##   保留此入口仅为兼容各模块已有调用，不再承载任何显示逻辑。
func refresh_abnormal_icons() -> void:
	refresh_burst_ready_icon()


## ★ v7.23：头顶图标统一刷新——委托给 UnitStatusIcons 模块。
##   魂火倒数、护甲/眩晕/隐藏/易伤/蓄力图标的显隐、颜色、排列全由模块管理。
func refresh_burst_ready_icon() -> void:
	# ★ v7.99：先从已装备技能/词条推导属性升降状态，再刷新头顶图标
	StatusManager.refresh_stat_statuses(self)
	if status_icons != null and is_instance_valid(status_icons):
		status_icons.refresh(self, _burst_icon_visible)
	# ★ 魂火状态改由 spritesheet 标记像素表达，随同一刷新链更新颜色。
	_refresh_soulfire_marker()


## 根据魂火技能可用性给 spritesheet 的 #e7281c 标记像素换色：
## 可用 → shader 内在魂火橙与黑色之间慢速呼吸闪烁；不可用/无技能 → 常亮黑色。
func _refresh_soulfire_marker() -> void:
	if _color_material == null or not is_instance_valid(_color_material):
		return
	var lack : int = SoulFireManager.get_skill_lack(self)
	# ★ v8.x：变量名不能叫 ready——Node 基类已有 ready 信号，会触发 SHADOWED_VARIABLE_BASE_CLASS
	var skill_ready : bool = (lack == 0)
	var marker_color : Color = Config.SOULFIRE_MARKER_OFF_COLOR
	if skill_ready:
		# 峰值色为魂火橙，闪烁交给 shader 的 soulfire_pulse 完成。
		marker_color = Config.SOULFIRE_MARKER_ON_COLOR
	_color_material.set_shader_parameter("assign_color_3", marker_color)
	_color_material.set_shader_parameter("soulfire_pulse", skill_ready)


## Tab 开关：与血条同步显示/隐藏全部头顶图标
func set_burst_icon_visible(v : bool) -> void:
	_burst_icon_visible = v
	if status_icons != null and is_instance_valid(status_icons):
		status_icons.set_global_visible(v)
	_refresh_overlays_visible()


## ★ 移动动画中临时隐藏血条与头顶状态图标，移动结束恢复。
##   与 Tab 开关（_hp_bar_visible / _burst_icon_visible）叠加，两者互不影响。
func set_moving_hidden(v : bool) -> void:
	if _moving_hidden == v:
		return
	_moving_hidden = v
	_refresh_overlays_visible()


## ★ 血条容器 / 状态图标整组的最终可见性 = Tab 开关 AND 非移动中。
##   status_icons 是整组节点，设它的 visible 不会与内部逐图标 refresh 冲突。
func _refresh_overlays_visible() -> void:
	var show_hp : bool = _hp_bar_visible and not _moving_hidden
	if is_instance_valid(hp_bar_container):
		hp_bar_container.visible = show_hp
	if status_icons != null and is_instance_valid(status_icons):
		status_icons.visible = _burst_icon_visible and not _moving_hidden



func _resolve_sprite_path() -> String:
	# ★ v7.50：赋能单位不再替换为统一 overlord 图片/动画——保留被赋能单位自身图片和动画，
	#   超极化状态改由魂火色描边 shader 表达（见 _apply_empowered_outline）。
	if unit_stats and unit_stats.override_sprite_path != "":
		if ResourceLoader.exists(unit_stats.override_sprite_path):
			return unit_stats.override_sprite_path
	return UnitDataManager.get_sprite_frames_path(unit_stats.unit_name)


## ★ v7.51：献祭产生的超级单位——保留自身图片/动画，叠加魂火色描边表示超极化。
##   描边参数直接设在 replace_color 的同一个 ShaderMaterial 上——之前单独换 pixel_outline
##   材质会被紧随其后的 update_color() 覆盖，所以完全看不到描边。
const EMPOWER_OUTLINE_COLOR : Color = Color(0.91, 0.49, 0.27, 1.0)  # 与 Battlefield.SF_COLOR_BURST / 魂火色统一

func _apply_empowered_outline() -> void:
	if _color_material == null or not is_instance_valid(_color_material):
		return
	var empowered : bool = unit_stats != null and unit_stats.is_empowered
	_color_material.set_shader_parameter("outline_enabled", empowered)
	_color_material.set_shader_parameter("outline_color", EMPOWER_OUTLINE_COLOR)
	_color_material.set_shader_parameter("outline_width", 1.0)
	_color_material.set_shader_parameter("outline_direction", 0)  # 只做外描边


func setup_unit(stats_data: UnitData, start_cell: Vector2i, initial_items: Array[ItemEntry] = []):
	if not animated_sprite:
		animated_sprite = $Sprite as AnimatedSprite2D
	if not animated_sprite:
		push_error("Unit %s: 缺少 AnimatedSprite2D 节点！" % stats_data.unit_name)
		return

	reset_combat_buffs()
	reset_relic_effects()
	reset_chain_talents()
	battle_temp_hp_bonus = 0
	battle_temp_move_bonus = 0

	unit_stats = stats_data
	grid_cell = start_cell
	previous_grid_cell = start_cell
	hit_points = unit_stats.max_hp
	has_moved = false
	has_attacked = false
	has_acted = false
	can_act_this_turn = true
	remaining_move = get_total_move_range()
	used_move = 0
	previous_remaining_move = get_total_move_range()
	is_gray = false
	facing_dir = Vector2i(-1, 0) if unit_stats.team_id == 1 else Vector2i(1, 0)

	# 防具槽初始化
	max_armor_slots = stats_data.max_armor_slots
	armor_slots.clear()
	if not stats_data.armor_slots.is_empty():
		for s in stats_data.armor_slots:
			armor_slots.append(s)
		while armor_slots.size() < max_armor_slots:
			armor_slots.append(null)
	else:
		for _i in range(max_armor_slots):
			armor_slots.append(null)

	for entry in initial_items:
		if entry and entry.item_id != "":
			var data = ItemManager.get_item_data(entry.item_id)
			if not data: continue
			if data.equipment_slot == "armor":
				if not can_equip_armor(entry.item_id): continue
				for i in range(armor_slots.size()):
					if armor_slots[i] == null:
						var inst = ItemInstance.new()
						inst.item_id = entry.item_id
						inst.count = 1
						armor_slots[i] = inst
						break

	_init_talent_slots_from_data(stats_data)

	var frames_path = _resolve_sprite_path()
	var loaded_ok = false
	if frames_path != "" and ResourceLoader.exists(frames_path):
		var frames = load(frames_path) as SpriteFrames
		if frames:
			animated_sprite.sprite_frames = frames
			if animated_sprite.sprite_frames.has_animation("idle"):
				animated_sprite.play("idle")
			else:
				var anims = animated_sprite.sprite_frames.get_animation_names()
				if anims.size() > 0:
					animated_sprite.play(anims[0])
			animated_sprite.visible = true
			animated_sprite.z_index = 2
			loaded_ok = true

	if not loaded_ok:
		var image = Image.create(MapConst.CELL_SIZE, MapConst.CELL_SIZE, false, Image.FORMAT_RGBA8)
		image.fill(Color.MAGENTA)
		var placeholder = ImageTexture.create_from_image(image)
		var frames = SpriteFrames.new()
		frames.add_animation("idle")
		frames.add_frame("idle", placeholder)
		animated_sprite.sprite_frames = frames
		animated_sprite.play("idle")
		animated_sprite.visible = true
		animated_sprite.z_index = 2

	animated_sprite.flip_h = (unit_stats.team_id == 1)
	facing_flip_h = animated_sprite.flip_h
	previous_flip_h = facing_flip_h

	update_hp_label()
	update_color()

	combo_last_target = ""
	combo_count = 0
	taunt_rounds = 0
	taunt_by = null
	taunt_rounds_left = 0

	current_level = stats_data.level
	bonus_attack_range = stats_data.attack_range_bonus
	static_crit_damage_bonus = stats_data.static_crit_damage_bonus

	_initialized = true

	update_hp_bar()
	_refresh_overlays_visible()
	refresh_burst_ready_icon()


func reset_relic_effects():
	relic_first_attack_crit_available = false
	relic_low_hp_damage_reduce = 0.0
	relic_kill_grants_extra_move = 0
	relic_first_spell_free_available = false
	relic_turn_first_hit_regen = 0.0
	relic_turn_first_hit_regen_used = false
	relic_strength_scale_damage = 0.0
	relic_counter_damage_bonus = 0.0
	relic_heal_bonus = 0.0
	relic_auto_revive_available = false
	relic_cycle_kill_burn = 0
	relic_counter_frost = 0
	relic_kill_heal_percent = 0.0
	relic_first_attack_crit_remaining = 0
	relic_first_spell_free_remaining = 0
	relic_low_hp_threshold = 0.3
	relic_phoenix_revive_attack_bonus = 0.0


func reset_chain_talents():
	vengeance_triggered = false
	zeal_target = ""
	zeal_stacks = 0
	taunt_rounds = 0
	taunt_by = null
	taunt_rounds_left = 0


# ★ 修改：直接返回内联的武器名
func get_equipped_weapon_id() -> String:
	if unit_stats != null:
		return unit_stats.weapon_name
	return ""

# ★ 修改：直接返回内联的武器类别
func get_weapon_type() -> String:
	if unit_stats != null:
		return unit_stats.weapon_category
	return ""

# ★ 修改：直接通过内联属性计算武器面板数值
func get_weapon_stats() -> Dictionary:
	var default_stats := {
		"attack": 0, "magic_attack": 0, "heal_amount": 0,
		"attack_range": 0, "min_attack_range": 0, "attack_style": "standard",
	}
	if unit_stats == null or unit_stats.weapon_name == "": 
		return default_stats

	var s = unit_stats
	var attack_base : float = CombatManager.get_current_attack_base(self)

	var stats := default_stats.duplicate()
	stats["attack"] = int(attack_base)
	stats["attack_range"] = s.attack_range + bonus_attack_range
	stats["min_attack_range"] = s.min_attack_range
	stats["attack_style"] = s.attack_style

	if s.magic_attack.get("ignore_defense", false):
		stats["magic_attack"] = int(attack_base)
		if not s.heal_effect.is_empty():
			if s.heal_effect.get("base_heal_percent", 0.0) > 0.0:
				var pct : float = float(s.heal_effect["base_heal_percent"])
				var faith_pct : float = float(s.heal_effect.get("faith_percent_per_point", 0.01))
				var ref_pct : float = pct + s.faith * faith_pct
				stats["heal_amount"] = int(s.max_hp * ref_pct)
			else:
				stats["heal_amount"] = s.heal_effect.get("base_heal", 0)

	return stats


func can_use_weapon(_item_id: String) -> bool: return true


func get_armor_slots() -> Array[ItemInstance]: return armor_slots

## ★ v7.78：Unit.armor_slots 与 unit_stats.armor_slots 保持同步，
##   否则战斗内换装后 compute_attack() 读到的还是旧防具属性，攻防来源会漏算。
func _sync_armor_slots_to_stats() -> void:
	if unit_stats == null: return
	unit_stats.armor_slots.clear()
	for s in armor_slots:
		unit_stats.armor_slots.append(s)
	unit_stats.max_armor_slots = max_armor_slots

func equip_armor(index: int, item: ItemInstance) -> ItemInstance:
	if index < 0 or index >= armor_slots.size(): return null
	var old = armor_slots[index]
	armor_slots[index] = item
	_sync_armor_slots_to_stats()
	return old

func unequip_armor(index: int) -> ItemInstance:
	if index < 0 or index >= armor_slots.size(): return null
	var old = armor_slots[index]
	armor_slots[index] = null
	_sync_armor_slots_to_stats()
	return old

func add_armor_slot():
	armor_slots.append(null)
	max_armor_slots += 1
	_sync_armor_slots_to_stats()

func count_used_armor_slots() -> int: return unit_stats.count_used_armor_slots()
func can_equip_armor(item_id: String, exclude_slot_idx: int = -1) -> bool:
	return unit_stats.can_equip_armor(item_id, exclude_slot_idx)


func get_total_affix_value(affix_type: String) -> int:
	var total : int = 0
	for slot in armor_slots:
		if slot == null: continue
		total += slot.get_affix_value(affix_type)
	return total

func get_total_affix_value_float(affix_type: String) -> float:
	return float(get_total_affix_value(affix_type)) / 100.0


## ★ v7.27：特性词条按单位属性缩放聚合——词条值 × 挂靠属性 ÷ 10。
##   词条 JSON 带 scale_by_attr=true + attr 字段时走缩放；其余词条保持固定值。
##   返回词条原值量纲（如暴击率百分点），消费方自行 /100 转比例。
func get_scaled_affix_value(affix_type: String) -> float:
	# ★ v7.28：聚合逻辑收口到 BuildManager，Unit / UnitData / 竞技场同口径。
	return BuildManager.get_scaled_affix_total(self, affix_type)


## ★ v7.27：缩放版比例（/100），供暴击/吸血等按比例的消费点直接调用。
func get_scaled_affix_value_float(affix_type: String) -> float:
	return get_scaled_affix_value(affix_type) / 100.0


func has_core_trait(trait_id: String) -> bool:
	return unit_stats != null and unit_stats.core_trait == trait_id


# ★ 修改：直接通过内联属性汇总面板
func get_total_stats() -> Dictionary:
	var total = {
		"max_hp": unit_stats.max_hp,
		"strength": unit_stats.strength,
		"dexterity": unit_stats.dexterity,
		"intelligence": unit_stats.intelligence,
		"faith": unit_stats.faith,
		"move_range": unit_stats.move_range,
		"attack": 0, "magic_attack": 0, "heal_amount": 0,
		"attack_range": 0, "min_attack_range": 0, "attack_style": "standard"
	}

	var s = unit_stats
	if s.weapon_name != "":
		var attack_base : float = CombatManager.get_current_attack_base(self)
		total["attack"] = int(attack_base)
		total["attack_range"] = s.attack_range + bonus_attack_range
		total["min_attack_range"] = s.min_attack_range
		total["attack_style"] = s.attack_style
		if s.magic_attack.get("ignore_defense", false):
			total["magic_attack"] = int(attack_base)
		if not s.heal_effect.is_empty():
			total["heal_amount"] = s.heal_effect.get("base_heal", 0)

	var armor_mod := unit_stats.get_armor_modifier_bonus()
	for key in armor_mod:
		if key in total:
			total[key] += int(armor_mod[key])

	var relic_bonus = GameState.get_global_relic_stats()
	for key in relic_bonus:
		# ★ v7.79：attack/magic_attack 已由 get_current_attack_base 计入（含 buff_attack_flat），
		#   这里再加一次会把遗物固定攻击双算。
		if key == "attack" or key == "magic_attack": continue
		if key in total:
			total[key] += relic_bonus[key]

	return total


func serialize_inventory() -> Array[Dictionary]:
	# ★ 彻底移除武器，不再序列化
	var result: Array[Dictionary] = []
	for i in range(armor_slots.size()):
		var slot = armor_slots[i]
		if slot:
			result.append({
				"item_id": slot.item_id, "count": slot.count,
				"upgrade_level": slot.upgrade_level,
				"slot": "armor", "index": i
			})
	return result


func restore_from_unit_data(data: UnitData, cell: Vector2i):
	reset_combat_buffs()
	reset_relic_effects()
	reset_chain_talents()
	battle_temp_hp_bonus = 0
	battle_temp_move_bonus = 0

	unit_stats = data
	grid_cell = cell
	previous_grid_cell = cell
	hit_points = data.hit_points
	remaining_move = get_total_move_range()
	can_act_this_turn = true
	has_moved = false
	has_attacked = false
	has_acted = false
	facing_dir = Vector2i(-1, 0) if unit_stats.team_id == 1 else Vector2i(1, 0)

	# 防具槽还原
	armor_slots.clear()
	for slot in data.armor_slots:
		if slot:
			var inst := ItemInstance.new()
			inst.item_id = slot.item_id
			inst.count = slot.count
			inst.upgrade_level = slot.upgrade_level
			inst.quality = slot.quality
			inst.affixes = slot.affixes.duplicate(true)
			armor_slots.append(inst)
		else:
			armor_slots.append(null)
	max_armor_slots = data.max_armor_slots
	while armor_slots.size() < max_armor_slots:
		armor_slots.append(null)
	while armor_slots.size() > max_armor_slots:
		# ★ v6.55：越界裁剪会静默丢失防具，加日志便于发现其他越界写入点
		push_warning("[Unit] %s 防具槽数组越界(%d>%d)，裁剪可能丢失防具" % [
			unit_stats.display_name if unit_stats else "?", armor_slots.size(), max_armor_slots])
		armor_slots.pop_back()

	_init_talent_slots_from_data(data)
	while talent_slots.size() < max_talent_slots:
		talent_slots.append(null)

	if not animated_sprite:
		animated_sprite = $Sprite as AnimatedSprite2D

	if animated_sprite:
		var frames_path = _resolve_sprite_path()
		var loaded_ok = false
		if frames_path != "" and ResourceLoader.exists(frames_path):
			var frames = load(frames_path) as SpriteFrames
			if frames:
				animated_sprite.sprite_frames = frames
				if animated_sprite.sprite_frames.has_animation("idle"):
					animated_sprite.play("idle")
				else:
					var anims = animated_sprite.sprite_frames.get_animation_names()
					if anims.size() > 0:
						animated_sprite.play(anims[0])
				animated_sprite.visible = true
				animated_sprite.z_index = 2
				loaded_ok = true
		if not loaded_ok:
			var image = Image.create(MapConst.CELL_SIZE, MapConst.CELL_SIZE, false, Image.FORMAT_RGBA8)
			image.fill(Color.MAGENTA)
			var placeholder = ImageTexture.create_from_image(image)
			var frames = SpriteFrames.new()
			frames.add_animation("idle")
			frames.add_frame("idle", placeholder)
			animated_sprite.sprite_frames = frames
			animated_sprite.play("idle")
			animated_sprite.visible = true
			animated_sprite.z_index = 2

	animated_sprite.flip_h = (unit_stats.team_id == 1)
	facing_flip_h = animated_sprite.flip_h
	previous_flip_h = facing_flip_h

	update_color()
	update_hp_label()

	combo_last_target = ""
	combo_count = 0
	taunt_rounds = 0
	taunt_by = null
	taunt_rounds_left = 0

	_initialized = true

	update_hp_bar()
	_refresh_overlays_visible()
	refresh_burst_ready_icon()


func mark_attacked():
	has_attacked = true
	has_acted = true
	movement_after_attack = false
	_try_burst_extra_action()

## ★ v7.08：飞马爆发"每回合再动1次"——行动完成后自动重置，每回合限一次（meta 在 reset_turn 清除）。
func mark_non_attack_action():
	has_acted = true
	_try_burst_extra_action()


func _try_burst_extra_action() -> void:
	if unit_stats == null or unit_stats.team_id != 0:
		return
	# ★ v7.34：击杀最后一个敌人导致战斗结束时，不再触发再动——
	#   否则 has_acted 被重置为 false，_post_attack_check 会保持选中态（紫红光标），
	#   在胜利表演等待期间表现为"卡在选中我方单位、无法回到正常操作"。
	if TurnManager.is_game_over:
		return
	if not SoulFireManager.is_bursting(unit_stats.unit_name, unit_stats.advanced_class):
		return
	var bt : Dictionary = SoulFireIdentity.get_burst_trait(unit_stats.unit_name, unit_stats.advanced_class)
	if int(bt.get("extra_action", 0)) <= 0:
		return
	if get_meta("burst_extra_used", false):
		return
	set_meta("burst_extra_used", true)
	# 重置行动状态，给一次完整再动
	has_acted = false
	has_attacked = false
	has_moved = false
	remaining_move = get_total_move_range()
	SignalBus.request_hint_override.emit("★ 爆发再动：%s" % unit_stats.display_name, 1.2)


func reset_turn():
	# ★ v6.72h-P0：清除燃烧态攻击后再移动的每回合标记
	if has_meta("burn_move_after_used"):
		set_meta("burn_move_after_used", false)
	# ★ v7.08：清除爆发再动的每回合限次标记
	if has_meta("burst_extra_used"):
		set_meta("burst_extra_used", false)
	can_act_this_turn = true
	# ★ v6.67：撞墙眩晕——跳过本回合行动（灰显），不清除 stun_rounds（由 TurnManager 回合结束递减）
	if stun_rounds > 0:
		can_act_this_turn = false
	has_moved = false
	has_attacked = false
	has_acted = false
	movement_after_attack = false
	var total_move : int = get_total_move_range()
	remaining_move = total_move
	used_move = 0
	previous_remaining_move = total_move
	relic_turn_first_hit_regen_used = false
	set_gray(stun_rounds > 0)
	play_animation("idle")
	# ★ v7.34：回合开始状态变化后必须刷新头顶图标——
	#   否则敌方被眩晕后，灰显/回合切换时眩晕图标不更新，看起来像"修复没生效"。
	refresh_burst_ready_icon()


func apply_level_up() -> bool:
	if current_level >= 6:
		return false
	var unit_key : String = unit_stats.unit_name
	var idx : int = current_level - 1

	var attr : Dictionary = UnitDataManager.get_attr_cap_level_bonus(unit_key, idx)
	for k in attr:
		# ★ v8.x：成长值带小数（取消 modifier 后摊平），必须按 float 传，不能再 int() 截断
		_apply_one_attr(k, float(attr[k]))

	var mech : Dictionary = UnitDataManager.get_level_mechanics(unit_key, idx)
	for mk in mech:
		if not bool(mech[mk]): continue
		match mk:
			"range_plus_1":
				bonus_attack_range += 1
				unit_stats.attack_range_bonus = bonus_attack_range
			"move_plus_1":
				unit_stats.move_range += 1

	current_level += 1
	unit_stats.level = current_level
	update_hp_label()
	return true


func _apply_one_attr(attr_key: String, amount: float) -> void:
	if amount <= 0.0: return
	match attr_key:
		"vitality", "max_hp":
			var iv : int = int(roundf(amount))
			unit_stats.max_hp += iv
			hit_points += iv
		# ★ v8.x：四维是 float，保留小数（如枪兵 +0.95 力量）
		"strength":     unit_stats.strength += amount
		"dexterity":    unit_stats.dexterity += amount
		"intelligence": unit_stats.intelligence += amount
		"faith":        unit_stats.faith += amount
		"move_range":   unit_stats.move_range += int(roundf(amount))


func get_effective_attack_range() -> int:
	var s = unit_stats
	if s.weapon_name == "": return 0
	return s.attack_range + bonus_attack_range


func get_effective_min_attack_range() -> int:
	var s = unit_stats
	if s.weapon_name == "": return 0
	return s.min_attack_range


func consume_move(cost: int):
	# ★ v6.72h-P0：攻击后移动已实际发生，标记本次燃烧再动已用
	if has_attacked and get_meta("burn_move_after_used", false) == false:
		set_meta("burn_move_after_used", true)
	remaining_move -= cost
	if remaining_move < 0: remaining_move = 0
	# 原代码： used_move = unit_stats.move_range - remaining_move
	# 改为：
	used_move = get_total_move_range() - remaining_move
	has_moved = true
	if has_attacked:
		movement_after_attack = true


func can_move() -> bool:
	# ★ v6.72h-P0：燃烧态「攻击后再移动1格」（身份 move_after_attack）。
	#   v7.29/v7.32：原挂载的剑士狂战士身份已删除；v7.32 恢复的斧手狂战士 burst_trait 为空、不带此字段。
	#   此通用钩子保留供后续身份配置复用（当前无任何身份挂载 move_after_attack）。
	#   攻击后 has_attacked=true 通常锁移动；身份加成时放行一次，用 meta 防重复。
	if has_attacked and can_act_this_turn and remaining_move > 0:
		# ★ v7.33：魂火是我方专属资源，敌方单位不触发燃烧态位移增益。
		if unit_stats != null and SoulFireManager.is_unit_bursting(self):
			var bt: Dictionary = SoulFireIdentity.get_burn_trait(unit_stats.unit_name, unit_stats.advanced_class)
			var after: int = int(bt.get("move_after_attack", 0))
			if after > 0 and not get_meta("burn_move_after_used", false):
				return true
		return false
	return can_act_this_turn and remaining_move > 0 and not has_attacked


func save_previous_position():
	previous_grid_cell = grid_cell
	previous_remaining_move = remaining_move
	if animated_sprite:
		previous_flip_h = animated_sprite.flip_h


func revert_to_previous_position():
	grid_cell = previous_grid_cell
	update_position(grid_cell)
	remaining_move = previous_remaining_move
	used_move = 0
	has_moved = false
	can_act_this_turn = true
	movement_after_attack = false
	if animated_sprite:
		animated_sprite.flip_h = previous_flip_h
		facing_flip_h = previous_flip_h
	play_animation("idle")


func update_position(new_cell: Vector2i): grid_cell = new_cell


func apply_damage(damage_amount : int) -> bool:
	if get_meta("gm_god", false):
		return hit_points <= 0
	var was_alive : bool = hit_points > 0
	hit_points -= damage_amount
	if hit_points < 0: hit_points = 0
	update_hp_label()
	update_hp_bar()
	var now_dead : bool = hit_points <= 0
	# ★ v6.57：把"击杀即判胜"做成全局不变量——任何伤害来源（普攻/觉醒爆发/溅射/DoT）
	#   只要让敌方单位 HP 从>0变0，就排队一次胜利判定，不再依赖 _on_kill 单一路径。
	#   deferred 在本帧末执行；Boss 一形态死亡会被 BossMechanicManager.process_damage_phase
	#   在同帧同步拉回 HP（复活），届时判定看到 HP>0 不会误判。最终形态归零则立即判胜。
	if was_alive and now_dead and unit_stats != null and unit_stats.team_id != 0 \
			and TurnManager and TurnManager.is_battle_ready():
		TurnManager.call_deferred("check_victory")
	return now_dead


func play_animation(anim_name: String, force: bool = false):
	if not animated_sprite or not animated_sprite.sprite_frames: return
	if not animated_sprite.sprite_frames.has_animation(anim_name):
		if animated_sprite.sprite_frames.has_animation("idle"):
			anim_name = "idle"
		else:
			return
	# ★ 定格首帧期间同名动画也要能正常起播（此时 is_playing()==false），
	#   仅"同名且正在播放"才跳过，避免移动接管时被 current_anim 误判为已在播。
	if current_anim == anim_name and not force and animated_sprite.is_playing(): return
	# force 时先 stop 再 play：同一动画重复触发（连续攻击/受击同方向）需要从头播
	if force and animated_sprite.is_playing():
		animated_sprite.stop()
	animated_sprite.play(anim_name)
	current_anim = anim_name
	if animated_sprite:
		animated_sprite.flip_h = facing_flip_h


## 定格在指定动画的第一帧（不播放）：攻击/受击表演复用行走帧时使用
func hold_animation_first_frame(anim_name: String) -> bool:
	if not animated_sprite or not animated_sprite.sprite_frames: return false
	if not animated_sprite.sprite_frames.has_animation(anim_name): return false
	animated_sprite.stop()
	animated_sprite.set_animation(anim_name)
	# set_frame_and_progress 显式归零到第 0 帧、进度 0，且不启动播放
	animated_sprite.set_frame_and_progress(0, 0.0)
	current_anim = anim_name
	animated_sprite.flip_h = facing_flip_h
	return true


## 四方向动画名（与 MovementAnimator 同一口径）：斜向按位移主轴取舍
##  |x|>=|y| → side（左右由 set_facing_direction 的 flip_h 区分）
##  |y|>|x|  → down / up
func direction_anim_name(dir: Vector2) -> String:
	if dir == Vector2.ZERO: return "idle"
	if absf(dir.x) >= absf(dir.y): return "side"
	return "down" if dir.y > 0 else "up"


## 方向性动作表演（攻击 / 受击共用）：朝 dir 方向定格在行走动画第一帧，duration 后回 idle。
## 说明：单位 spritesheet 只有 down/idle/side/up 四方向、没有专用攻击/受击帧，
## 复用行走帧表达"朝谁动/被谁推动"；表演期间只取第一帧静态显示，不播放动画。
func play_directional_action(dir: Vector2, duration: float = 0.18) -> void:
	if dir == Vector2.ZERO: return
	if not animated_sprite or not animated_sprite.sprite_frames: return
	set_facing_direction(dir)
	var anim := direction_anim_name(dir)
	if not hold_animation_first_frame(anim): return
	# 令牌：多段攻击/连续受击时，只让最后一次的回 idle 生效，避免提前打断
	var token := _action_anim_token + 1
	_action_anim_token = token
	var tween := create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_interval(duration)
	tween.tween_callback(func():
		if not is_instance_valid(self): return
		if _action_anim_token != token: return
		# 期间若被移动/其它动作接管了动画（已在播放），不强行打断
		if current_anim != anim: return
		if animated_sprite and animated_sprite.is_playing(): return
		play_animation("idle")
	)


## 取消尚未结束的方向动作回 idle 定时器（死亡/击退位移接管等情况调用）
func cancel_directional_action() -> void:
	_action_anim_token += 1


func set_facing_direction(dir: Vector2):
	if dir == Vector2.ZERO or not animated_sprite: return
	if abs(dir.x) >= abs(dir.y):
		facing_dir = Vector2i(sign(dir.x), 0)
	else:
		facing_dir = Vector2i(0, sign(dir.y))

	if dir.x != 0:
		animated_sprite.flip_h = (dir.x > 0)
		facing_flip_h = animated_sprite.flip_h


func set_gray(gray: bool):
	is_gray = gray
	if hit_points <= 0:
		is_gray = true
	update_color()


func update_color():
	if not animated_sprite: return
	var shader = preload(Config.PATHS.SHADER_REPLACE_COLOR)
	if not shader:
		push_error("无法加载替换 Shader")
		return
	var mat = ShaderMaterial.new()
	mat.shader = shader
	# ★ 与竞技场/地图摆放同一组 Config 色彩参数（主色+副色）
	mat.set_shader_parameter("target_color_1", Config.SPRITESHEET_TARGET["primary"])
	mat.set_shader_parameter("target_color_2", Config.SPRITESHEET_TARGET["secondary"])
	# ★ 魂火标记像素的源色固定为 #e7281c，实际显示色由 _refresh_soulfire_marker 决定。
	mat.set_shader_parameter("target_color_3", Config.SPRITESHEET_TARGET["soulfire_marker"])

	var color1 : Color
	var color2 : Color
	if is_gray:
		# ★ 待机/阵亡：沿用本队伍色相，饱和度降到 40%，与正常态明确区分
		var idle_colors : Dictionary = Config.get_idle_colors(unit_stats.team_id)
		color1 = idle_colors["primary"]
		color2 = idle_colors["secondary"]
	else:
		var colors : Dictionary = Config.get_team_colors(unit_stats.team_id)
		color1 = colors["primary"]
		color2 = colors["secondary"]
	mat.set_shader_parameter("assign_color_1", color1)
	mat.set_shader_parameter("assign_color_2", color2)
	animated_sprite.material = mat
	_color_material = mat
	_refresh_soulfire_marker()
	_apply_empowered_outline()  # ★ v7.51：描边必须挂在最终材质上（此处之后不能再换 material）
	# ★ v6.72h-P0：转职身份外观色调（soulfire_identity.json advanced_overrides.tint）
	var tint_hex : String = ""
	if unit_stats != null and unit_stats.advanced_class != "":
		tint_hex = str(SoulFireIdentity.get_advanced_override(unit_stats.advanced_class).get("tint", ""))
	if tint_hex != "" and tint_hex.is_valid_html_color():
		animated_sprite.modulate = Color.from_string(tint_hex, Color.WHITE)
	else:
		animated_sprite.modulate = Color.WHITE


## 击退位移到位后调用：若主伤害延迟了受击动画（hurt_fx_deferred），
##   用记录的方向补播一次并清标记；否则用 fallback 方向正常播。
func flush_pending_hurt(fallback_dir: Vector2) -> void:
	if has_meta("hurt_fx_deferred") and bool(get_meta("hurt_fx_deferred")):
		var d: Vector2 = get_meta("pending_hurt_dir") if has_meta("pending_hurt_dir") else fallback_dir
		remove_meta("hurt_fx_deferred")
		if has_meta("pending_hurt_dir"): remove_meta("pending_hurt_dir")
		play_hit_effect(d, true)
	else:
		play_hit_effect(fallback_dir, true)


func play_hit_effect(direction: Vector2, is_hit: bool):
	if not animated_sprite or not _color_material: return
	var dir_norm = direction.normalized()
	var offset = dir_norm * hit_offset_distance

	# ★ 受击方向动画：面朝攻击来源播一次移动帧——direction 是"攻击者→受击者"的被推方向，
	#   取反才是"受击者→攻击者"（面朝对方）。shader 击退位移仍沿被推方向不变。
	#   结束自动回 idle，让"谁被攻击、攻击从哪来"可读。
	play_directional_action(-direction, MapConst.HIT_OFFSET_DURATION)

	_color_material.set_shader_parameter("hit_offset_amount", offset)
	_color_material.set_shader_parameter("hit_duration", MapConst.HIT_OFFSET_DURATION)
	_color_material.set_shader_parameter("hit_elapsed", 0.0)
	_color_material.set_shader_parameter("hit_flash_color", Color.RED if is_hit else Color.WHITE)
	_color_material.set_shader_parameter("hit_enable_flash", true)

	var tween = create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_method(
		func(val):
			if is_instance_valid(_color_material):
				_color_material.set_shader_parameter("hit_elapsed", val),
		0.0, MapConst.HIT_OFFSET_DURATION, MapConst.HIT_OFFSET_DURATION
	)
	tween.tween_callback(func():
		if is_instance_valid(_color_material):
			_color_material.set_shader_parameter("hit_enable_flash", false)
			_color_material.set_shader_parameter("hit_elapsed", 0.0)
	)

	var flash_tween = create_tween()
	flash_tween.set_ignore_time_scale(true)
	flash_tween.tween_callback(func():
		if is_instance_valid(_color_material):
			_color_material.set_shader_parameter("hit_enable_flash", false)
	).set_delay(MapConst.HIT_FLASH_DURATION)


func set_hp_bar_visible(v : bool):
	_hp_bar_visible = v
	_refresh_overlays_visible()


func show_hp_label(v: bool) -> void:
	var hp = get_node_or_null("HPLabel")
	if hp: hp.visible = v


func _init_talent_slots_from_data(data: UnitData):
	talent_slots.clear()
	var target_max = data.max_talent_slots
	if target_max <= 0: target_max = 1
	max_talent_slots = target_max

	if data.talent_slots is Array:
		for slot_data in data.talent_slots:
			if talent_slots.size() >= max_talent_slots: break
			if slot_data and slot_data is TalentInstance and slot_data.is_active:
				var new_inst = TalentInstance.new()
				new_inst.talent_id = slot_data.talent_id
				new_inst.current_stack = 0
				new_inst.is_active = true
				# ★ v6.71：保留基础技能/roll 锚点标记（配装 UI 与后续判定需要）
				new_inst.is_base = (slot_data as TalentInstance).is_base
				new_inst.roll_anchor = (slot_data as TalentInstance).roll_anchor
				new_inst.locked = (slot_data as TalentInstance).locked
				var tdata = TalentManager.get_talent_data(slot_data.talent_id)
				if tdata and tdata.is_active_skill:
					new_inst.is_ready = true
					new_inst.cooldown_remaining = 0
				else:
					new_inst.is_ready = false
				talent_slots.append(new_inst)
			else:
				talent_slots.append(null)

	while talent_slots.size() < max_talent_slots:
		talent_slots.append(null)

	advanced_talent_inst = null
	if data.advanced_talent_id != "":
		var new_adv := TalentInstance.new()
		new_adv.talent_id = data.advanced_talent_id
		new_adv.is_active = true
		var tdata_adv = TalentManager.get_talent_data(data.advanced_talent_id)
		if tdata_adv and tdata_adv.is_active_skill:
			new_adv.is_ready = true
			new_adv.cooldown_remaining = 0
		else:
			new_adv.is_ready = false
		advanced_talent_inst = new_adv


func get_talent_instance(talent_id: String) -> TalentInstance:
	for inst in talent_slots:
		if inst and inst.talent_id == talent_id and inst.is_active:
			return inst
	if advanced_talent_inst and advanced_talent_inst.talent_id == talent_id and advanced_talent_inst.is_active:
		return advanced_talent_inst
	return null


func equip_talent(talent_id: String) -> bool:
	var data = TalentManager.get_talent_data(talent_id)
	if not data: return false
	if get_talent_instance(talent_id) != null: return false
	for i in range(talent_slots.size()):
		if talent_slots[i] == null:
			var inst = TalentInstance.new()
			inst.talent_id = talent_id
			inst.is_active = true
			talent_slots[i] = inst
			return true
	if talent_slots.size() < max_talent_slots:
		var inst = TalentInstance.new()
		inst.talent_id = talent_id
		inst.is_active = true
		talent_slots.append(inst)
		return true
	return false


func unequip_talent(talent_id: String):
	for i in range(talent_slots.size()):
		var inst = talent_slots[i]
		if inst and inst.talent_id == talent_id:
			talent_slots[i] = null
			return


func get_talent_threshold(talent_id: String) -> int:
	var data = TalentManager.get_talent_data(talent_id)
	return data.accumulation_threshold if data else 0


func get_talents_by_school(school: String) -> Array:
	var result = []
	for inst in talent_slots:
		if inst and inst.is_active:
			var data = TalentManager.get_talent_data(inst.talent_id)
			if data and data.school == school:
				result.append(inst.talent_id)
	return result


func reset_all_talents():
	for inst in talent_slots:
		if inst: inst.reset()
	if advanced_talent_inst:
		advanced_talent_inst.reset()
	refresh_burst_ready_icon()


func get_talent_school_count(school: String) -> int:
	var count = 0
	for inst in talent_slots:
		if inst and inst.is_active:
			var data = TalentManager.get_talent_data(inst.talent_id)
			if data and data.school == school:
				count += 1
	return count


func accumulate_all_talents():
	TalentManager.accumulate_talents(talent_slots)
	if advanced_talent_inst:
		TalentManager.accumulate_talents([advanced_talent_inst])
	# 回合开始冷却 -1，同步刷新头顶闪电/倒数
	refresh_burst_ready_icon()


func equip_talent_to_slot(slot_index: int, talent_id: String) -> bool:
	if slot_index < 0 or slot_index >= talent_slots.size(): return false
	var data = TalentManager.get_talent_data(talent_id)
	if not data: return false
	var inst = TalentInstance.new()
	inst.talent_id = talent_id
	inst.current_stack = 0
	inst.is_ready = false
	inst.is_active = true
	talent_slots[slot_index] = inst
	return true


func get_talent_slots() -> Array[TalentInstance]: return talent_slots


func reset_combat_buffs():
	buff_attack_percent = 0.0
	buff_crit_damage_bonus = 0.0
	buff_physical_reduction = 0.0
	buff_magic_reduction = 0.0
	buff_damage_reduction = 0.0
	guard_self_dr = 0.0
	guard_self_dr_rounds = 0
	buff_attack_flat = 0
	buff_magic_attack_flat = 0
	buff_defense_flat = 0
	temp_physical_true_damage = 0.0
	temp_magic_true_damage = 0.0
	buff_defense_shred = 0.0
	charge_stacks = 0
	active_auras.clear()
	abnormal_stacks.clear()
	no_heal_rounds = 0
	abnormal_slow_rounds = 0
	vulnerable_rounds = 0
	vulnerable_sources.clear()
	slow_sources.clear()
	status_buildup.clear()
	status_buildup_fresh.clear()
	status_apply_on_hit.clear()
	abnormal_free_detonate_used = false
	stun_rounds = 0
	stat_status_flags.clear()
	stat_status_manual.clear()
	refresh_abnormal_icons()


## v5.1：把本场战斗累计的临时 max_hp / move_range 加成从持久层扣回。
## 由于 unit_stats 与 GameState.party 的 UnitData 是同一引用，战斗中的
## 词条/套装/连通加成会直接写进持久层；这里只回滚被记录过的临时增量，
## level up 走 _apply_one_attr 的持久成长不计入，因此不会被误伤。
## 幂等：计数清零后重复调用无副作用。
func revert_battle_temp_stats() -> void:
	if battle_temp_hp_bonus != 0:
		unit_stats.max_hp = maxi(1, unit_stats.max_hp - battle_temp_hp_bonus)
		battle_temp_hp_bonus = 0
	if battle_temp_move_bonus != 0:
		unit_stats.move_range = maxi(0, unit_stats.move_range - battle_temp_move_bonus)
		battle_temp_move_bonus = 0


func can_counter() -> bool:
	return get_talent_instance("counter_boost") != null


func set_hp_label_visible(v: bool) -> void:
	var hp = get_node_or_null("HPLabel")
	if hp: hp.visible = v


# ============================================================
#  ★ 修复：计算移动力时包含装备与词条的加成
# ============================================================
func get_total_move_range() -> int:
	var base : int = unit_stats.get_effective_attr("move_range")
	if unit_stats.team_id == 0 and SoulFireManager.get_state() == SoulFireManager.State.BURNING:
		# ★ v6.74：燃烧态通用移动 +1 已移除，改为单位专属——只有 burn_trait.move_bonus_override
		#   的单位（飞马 +2、剑狂战 +2）才有移动加成，其余单位靠各自的差异化强化。
		var bt : Dictionary = SoulFireIdentity.get_burn_trait(unit_stats.unit_name, unit_stats.advanced_class)
		base += int(bt.get("move_bonus_override", 0))
	# ★ v7.58：冻寒期间移动固定 -2（原满层值），至少保留 1 格（不硬控、不跳过行动）
	if AbnormalManager.get_turns(self, AbnormalManager.TYPE_FROST) > 0:
		base = maxi(1, base - AbnormalManager.FROST_MOVE_PENALTY)
	# ★ v6.62y：融雪 epic+ 减速 2 回合，额外 -1（与冻寒惩罚叠加但不跳过行动）
	if abnormal_slow_rounds > 0:
		base = maxi(1, base - 1)
	return base


func apply_boss_form(new_stats: UnitData, hp_mode: String, min_hp: int,
		reset_turn_state: bool, preserve_buffs: bool) -> void:
	var old_max: int = maxi(1, unit_stats.max_hp)
	var old_hp: int = hit_points
	var ratio: float = float(old_hp) / float(old_max)

	unit_stats = new_stats

	match hp_mode:
		"full":
			hit_points = unit_stats.max_hp
		"keep_ratio":
			hit_points = clampi(int(round(float(unit_stats.max_hp) * ratio)), min_hp, unit_stats.max_hp)
		"keep_absolute":
			hit_points = clampi(old_hp, min_hp, unit_stats.max_hp)
		"custom_ratio":
			hit_points = clampi(int(round(float(unit_stats.max_hp) * 0.5)), min_hp, unit_stats.max_hp)
		_:
			hit_points = unit_stats.max_hp

	max_armor_slots = unit_stats.max_armor_slots
	armor_slots.clear()
	for s in unit_stats.armor_slots:
		armor_slots.append(s)
	while armor_slots.size() < max_armor_slots:
		armor_slots.append(null)

	# ★ v6.72：Boss 变形复活不要清空技能冷却——先按 id 快照旧冷却，重建后恢复。
	#   同一场战斗内变形不应让正在冷却的技能瞬间满状态（冷却绕过 bug）。
	var prev_cd: Dictionary = {}
	var prev_ready: Dictionary = {}
	for old_inst in talent_slots:
		if old_inst and old_inst.is_active:
			prev_cd[old_inst.talent_id] = old_inst.cooldown_remaining
			prev_ready[old_inst.talent_id] = old_inst.is_ready

	_init_talent_slots_from_data(unit_stats)

	for new_inst in talent_slots:
		if new_inst and new_inst.is_active and prev_cd.has(new_inst.talent_id):
			new_inst.cooldown_remaining = int(prev_cd[new_inst.talent_id])
			new_inst.is_ready = bool(prev_ready[new_inst.talent_id]) and new_inst.cooldown_remaining <= 0

	var frames_path: String = _resolve_sprite_path()
	if frames_path != "" and ResourceLoader.exists(frames_path):
		var frames := load(frames_path) as SpriteFrames
		if frames:
			animated_sprite.sprite_frames = frames
			animated_sprite.play("idle")
			animated_sprite.visible = true
			animated_sprite.z_index = 2

	if not preserve_buffs:
		reset_combat_buffs()

	if reset_turn_state:
		can_act_this_turn = true
		has_moved = false
		has_attacked = false
		has_acted = false
		remaining_move = get_total_move_range()
		used_move = 0
		previous_remaining_move = remaining_move

	update_hp_label()
	update_color()
	set_gray(has_acted)
	refresh_burst_ready_icon()
