extends Node

const SAVE_DIR = "user://saves/"
const SLOT_COUNT = 5
const MapSceneClass = preload(Config.PATHS.MAP_SCENE_SCRIPT)

signal save_completed(slot: int)
signal load_completed(slot: int, success: bool)

var current_slot: int = -1
var suppress_save : bool = false


func _ready():
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)


func save_game(slot: int, auto: bool = false) -> bool:
	if suppress_save:
		return false
	if slot < 0 or slot >= SLOT_COUNT:
		push_error("无效存档槽: " + str(slot)); return false
	var save = _build_save_data()
	if not save: return false
	save.save_time = Time.get_unix_time_from_system()
	var path = _get_slot_path(slot)
	# ★ v6.54：原子写——先存临时文件再 rename 覆盖，避免异常中断留下半截存档
	if not _atomic_save(save, path):
		push_error("保存失败: " + path); return false
	current_slot = slot
	print("存档已保存 (槽", slot, ", ", "自动" if auto else "手动", ")")
	save_completed.emit(slot)
	return true


func auto_save():
	if suppress_save: return
	if current_slot == -1: save_game(0, true)
	else: save_game(current_slot, true)


func load_game(slot: int) -> bool:
	if slot < 0 or slot >= SLOT_COUNT:
		push_error("无效存档槽: " + str(slot)); return false
	var path = _get_slot_path(slot)
	if not ResourceLoader.exists(path):
		push_error("存档不存在: " + path); return false
	var save = load(path) as SaveData
	if not save:
		push_error("无法加载存档: " + path); return false

	if not _validate_save(save):
		push_error("存档校验失败: " + path); return false

	_apply_save_data(save)
	current_slot = slot
	Globals.pending_save_slot = -1
	load_completed.emit(slot, true)
	return true


# ============================================================
#  构建
# ============================================================
func _build_save_data() -> SaveData:
	var save = SaveData.new()
	save.save_version = SaveData.CURRENT_VERSION
	save.music_volume = Globals.music_volume
	save.sound_volume = Globals.sound_volume
	save.game_speed = Globals.game_speed

	var mode = DisplayServer.window_get_mode()
	save.window_mode = 1 if mode == DisplayServer.WINDOW_MODE_FULLSCREEN else 0
	save.window_size = DisplayServer.window_get_size()

	save.current_day = GameState.current_day
	save.run_seed = GameState.run_seed
	save.main_unit_name = GameState.main_unit_name
	save.current_faction = GameState.current_faction
	save.current_node_key = GameState.current_node_key
	save.should_advance_day = GameState.should_advance_day
	save.map_snapshot = GameState.map_snapshot.duplicate(true)
	save.shop_level = GameState.shop_level

	var sorted_visited = []
	for key in GameState.visited_nodes.keys():
		sorted_visited.append([key, GameState.visited_nodes[key]])
	sorted_visited.sort()
	save.visited_nodes = sorted_visited
	save.selected_node_id = GameState.resume_node_id

	save.party_data = []
	for unit_data in GameState.party:
		save.party_data.append(unit_data.to_dict())

	save.equipped_passives = []
	for p in GameState.get_passives():
		save.equipped_passives.append(_serialize_passive(p))
	# ★ v6.59：老虎机专用遗物槽
	save.equipped_roll_relics = []
	for p in GameState.get_roll_relics():
		save.equipped_roll_relics.append(_serialize_passive(p))

	save.soul = GameState.soul
	save.keys = GameState.keys
	save.keys_bought = GameState.keys_bought
	save.pending_tag_pin = GameState.pending_tag_pin
	save.active_tag_pin = GameState.active_tag_pin
	save.soul_fire_threshold_override = GameState.soul_fire_threshold_override
	save.cycle_start_soul = GameState.cycle_start_soul
	save.temp_gold = GameState.temp_gold
	save.armor_roll_quality_level = GameState.armor_roll_quality_level   # ★ v6.72

	save.relic_levels = GameState.relic_levels.duplicate(true)

	save.soul_fire_current = GameState.soul_fire_current
	save.soul_fire_altar_level = SoulFireManager.altar_level
	save.soul_fire_initial_level = GameState.soul_fire_initial_level
	save.unit_attr_cap = GameState.unit_attr_cap.duplicate(true)
	save.unit_level_cap = GameState.unit_level_cap.duplicate(true)
	save.tag_purchase_count = GameState.tag_purchase_count.duplicate(true)

	save.unlocked_auras = GameState.unlocked_auras.duplicate()
	save.active_aura_research = GameState.active_aura_research.duplicate(true)
	save.aura_research_progress = GameState.aura_research_progress.duplicate(true)

	save.interrupt_state = GameState.interrupt_state
	save.battlefield_data = GameState.battlefield_data

	save.unlocked_units = Globals.unlocked_units.duplicate()
	save.unlocked_items = Globals.unlocked_items.duplicate()
	save.unlocked_relics = RelicManager.get_unlocked_relics()
	save.unlocked_talents = Globals.unlocked_talents.duplicate()
	save.unlocked_recipes = GameState.unlocked_recipes.duplicate()
	save.unlocked_stories = GameState.unlocked_stories.duplicate()
	save.unlocked_avatars = GameState.unlocked_avatars.duplicate()
	save.unlocked_npc_avatars = GameState.unlocked_npc_avatars.duplicate()

	save.eligible_units = GameState.eligible_units.duplicate()
	save.current_node_unlock_relics = GameState.current_node_unlock_relics.duplicate()
	save.current_node_unlock_units = GameState.current_node_unlock_units.duplicate()

	save.unit_growth = GameState.unit_growth.duplicate(true)
	save.talent_exp = GameState.talent_exp.duplicate(true)

	save.arena_target_talents = GameState.arena_target_talents.duplicate(true)
	save.arena_best_streak = GameState.arena_best_streak
	save.arena_clear_count = GameState.arena_clear_count
	save.arena_survival_clear = GameState.arena_survival_clear
	save.arena_survival_best = GameState.arena_survival_best
	save.arena_total_crystals = GameState.arena_total_crystals
	save.arena_total_runs = GameState.arena_total_runs

	save.pending_sacrifice_rewards = []
	for inst in GameState.pending_sacrifice_rewards:
		save.pending_sacrifice_rewards.append(_serialize_item_instance(inst))
	save.pending_forge_rewards = []
	for inst in GameState.pending_forge_rewards:
		save.pending_forge_rewards.append(_serialize_item_instance(inst))
	save.pending_armor_roll = GameState.resource_state.pending_armor_roll.duplicate(true)
	save.sacrifice_count = GameState.sacrifice_count
	save.tutorial_stage = GameState.tutorial_stage

	save.npc_dialogue_seen = GameState.npc_dialogue_seen.duplicate(true)
	save.npc_dialogue_flags = GameState.npc_dialogue_flags.duplicate()
	save.total_run_count = GameState.total_run_count
	save.total_dispatch_count = GameState.total_dispatch_count
	save.campaign_progress = GameState.campaign_progress
	save.progress_unlock_claimed = ProgressUnlockManager.get_claimed()
	save.npc_affinity = GameState.npc_affinity.duplicate(true)

	save.npc_interact_counts = GameState.npc_interact_counts.duplicate(true)
	save.dialogue_play_counts = GameState.dialogue_play_counts.duplicate(true)
	save.active_narrative_effects = GameState.active_narrative_effects.duplicate(true)
	save.revealed_intel = GameState.revealed_intel.duplicate(true)
	save.fusion_hints = GameState.fusion_hints.duplicate(true)

	save.save_time = Time.get_unix_time_from_system()
	return save


func _apply_save_data(save: SaveData):
	Globals.music_volume = save.music_volume
	Globals.sound_volume = save.sound_volume
	Globals.set_game_speed(save.game_speed)
	
	GameState.current_day = save.current_day
	GameState.run_seed = int(save.run_seed)
	LevelManager.current_day = save.current_day - 1
	GameState.main_unit_name = save.main_unit_name
	GameState.resume_node_id = save.selected_node_id
	GameState.current_faction = save.current_faction
	GameState.current_node_key = save.current_node_key
	GameState.should_advance_day = save.should_advance_day
	GameState.map_snapshot = _safe_dict(save.map_snapshot)
	GameState.shop_level = save.shop_level

	GameState.visited_nodes.clear()
	if save.visited_nodes is Array:
		for pair in save.visited_nodes:
			if pair is Array and pair.size() == 2:
				GameState.visited_nodes[pair[0]] = pair[1]

	GameState.party.clear()
	for d in save.party_data:
		if d is Dictionary:
			GameState.party.append(UnitData.from_dict(d))

	GameState.init_passive_slots()
	var arr = save.equipped_passives
	if arr is Array:
		for i in range(min(arr.size(), 6)):  # ★ v6.59：团队遗物槽 4→6
			GameState.set_passive_at_slot(i, _deserialize_passive(arr[i]))
	# ★ v6.59：老虎机专用遗物槽
	var roll_arr = save.equipped_roll_relics
	if roll_arr is Array:
		for i in range(min(roll_arr.size(), 4)):
			GameState.set_roll_relic_at_slot(i, _deserialize_passive(roll_arr[i]))

	GameState.soul = save.soul
	GameState.keys = save.keys
	GameState.keys_bought = save.keys_bought
	GameState.pending_tag_pin = save.pending_tag_pin
	GameState.active_tag_pin = save.active_tag_pin
	GameState.soul_fire_threshold_override = save.soul_fire_threshold_override
	GameState.cycle_start_soul = save.cycle_start_soul
	GameState.temp_gold = save.temp_gold
	GameState.armor_roll_quality_level = save.armor_roll_quality_level   # ★ v6.72（旧档默认0，自然兼容）

	GameState.relic_levels = _safe_dict(save.relic_levels)

	GameState.soul_fire_current = save.soul_fire_current
	SoulFireManager.current = save.soul_fire_current
	SoulFireManager.altar_level = save.soul_fire_altar_level
	GameState.soul_fire_initial_level = save.soul_fire_initial_level

	GameState.unit_attr_cap = _safe_dict(save.unit_attr_cap)
	GameState.unit_level_cap = _safe_dict(save.unit_level_cap)
	GameState.tag_purchase_count = _safe_dict(save.tag_purchase_count)

	GameState.unlocked_auras = _safe_array(save.unlocked_auras)
	GameState.active_aura_research = _safe_dict(save.active_aura_research)
	GameState.aura_research_progress = _safe_dict(save.aura_research_progress)

	GameState.interrupt_state = int(save.interrupt_state) as GameState.InterruptState
	GameState.battlefield_data = _safe_dict(save.battlefield_data)

	RelicManager.set_unlocked_relics(_safe_array(save.unlocked_relics))
	Globals.unlocked_units = _filter_valid_unit_keys(_safe_array(save.unlocked_units))
	Globals.unlocked_items = _safe_array(save.unlocked_items)
	# ★ v8.x：默认解锁永远保留——合并 item_unlock.json 的 default_unlocked（当前 = 全部 42 件防具）。
	#   旧存档的 unlocked_items 是旧版道具 id 列表，不合并会导致防具图鉴/商店池只剩几件。
	Globals.merge_default_unlocked_items()
	GameState.unlocked_avatars = _safe_dict(save.unlocked_avatars)
	GameState.unlocked_npc_avatars = _safe_dict(save.unlocked_npc_avatars)

	if Globals.unlocked_units.is_empty():
		print("[SaveManager] unlocked_units 为空，回退默认解锁")
		Globals._load_unlock_config()

	# ★ 测试期：开关开启时，旧存档也补齐全部非 boss 单位（boss 永不解锁）
	if bool(Globals.unlock_config.get("unlock_all_non_boss", false)):
		for key in Globals.get_all_unlockable_unit_keys():
			if key not in Globals.unlocked_units:
				Globals.unlocked_units.append(key)

	GameState.tutorial_stage = save.tutorial_stage
	if save.unlocked_talents.is_empty():
		Globals.reload_talent_unlock()
	else:
		Globals.unlocked_talents = _safe_array(save.unlocked_talents)

	GameState.unlocked_recipes = _safe_array(save.unlocked_recipes)
	GameState.unlocked_stories = _safe_array(save.unlocked_stories)

	GameState.eligible_units = _filter_valid_unit_keys(_safe_array(save.eligible_units))
	GameState.current_node_unlock_relics = _safe_string_array(save.current_node_unlock_relics)
	GameState.current_node_unlock_units = _safe_string_array(save.current_node_unlock_units)

	GameState.unit_growth = _safe_dict(save.unit_growth)
	GameState.talent_exp = _safe_dict(save.talent_exp)

	GameState.arena_target_talents = _safe_dict(save.arena_target_talents)
	GameState.arena_best_streak = save.arena_best_streak
	GameState.arena_clear_count = save.arena_clear_count
	GameState.arena_survival_clear = save.arena_survival_clear
	GameState.arena_survival_best = save.arena_survival_best
	GameState.arena_total_crystals = save.arena_total_crystals
	GameState.arena_total_runs = save.arena_total_runs

	GameState.pending_sacrifice_rewards.clear()
	if save.pending_sacrifice_rewards is Array:
		for d in save.pending_sacrifice_rewards:
			var inst = _deserialize_item_instance(d)
			if inst != null:
				GameState.pending_sacrifice_rewards.append(inst)

	GameState.pending_forge_rewards.clear()
	if save.pending_forge_rewards is Array:
		for d in save.pending_forge_rewards:
			var inst = _deserialize_item_instance(d)
			if inst != null:
				GameState.pending_forge_rewards.append(inst)

	GameState.resource_state.pending_armor_roll = save.pending_armor_roll.duplicate(true) if save.pending_armor_roll is Dictionary else {}
	GameState.sacrifice_count = save.sacrifice_count

	GameState.npc_dialogue_seen = _safe_dict(save.npc_dialogue_seen)
	GameState.npc_dialogue_flags = _safe_array(save.npc_dialogue_flags)
	GameState.total_run_count = save.total_run_count
	GameState.total_dispatch_count = save.total_dispatch_count
	GameState.campaign_progress = save.campaign_progress
	ProgressUnlockManager.set_claimed(_safe_dict(save.progress_unlock_claimed))
	ProgressUnlockManager.sync_progress(false)
	GameState.npc_affinity = _safe_dict(save.npc_affinity)

	if Globals.unlocked_items.is_empty():
		Globals.unlocked_items = Globals.item_unlocked_items.duplicate()

	LevelManager.current_level_index = 0
	LevelManager.is_map_mode = true
	Globals.is_map_mode = true

	if GameState.current_node_key != "":
		GameState.visited_nodes.erase(GameState.current_node_key)
		GameState.current_node_key = ""


# ============================================================
#  类型安全辅助
# ============================================================
static func _safe_dict(v : Variant) -> Dictionary:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	return {}

static func _safe_array(v : Variant) -> Array:
	if v is Array:
		return (v as Array).duplicate()
	return []


static func _safe_string_array(v : Variant) -> Array[String]:
	var result : Array[String] = []
	if v is Array:
		for item in v:
			if item is String and (item as String) != "":
				result.append(item)
	return result


static func _filter_valid_unit_keys(keys: Array) -> Array:
	var result : Array = []
	for k in keys:
		if not (k is String) or k == "":
			continue
		var key : String = UnitDataManager.normalize_unit_key(k)
		var data : Dictionary = UnitDataManager.get_unit_data(key)
		if data.is_empty():
			continue
		# ★ boss 单位永不解锁
		if bool(data.get("is_boss", false)):
			continue
		if key not in result:
			result.append(key)
	return result


# ============================================================
#  序列化辅助
# ============================================================
func _serialize_item_instance(inst) -> Dictionary:
	if inst == null: return {}
	if inst is ItemInstance:
		return {
			"item_id": inst.item_id, "count": inst.count,
			"quality": inst.quality,   # ★ v8.x：实例品质
			"affixes": inst.affixes.duplicate(true),
			"direction": inst.direction,   # ★ v5.0：防具方向
		}
	return {}


func _deserialize_item_instance(d) -> Variant:
	if not (d is Dictionary) or d.is_empty(): return null
	var item_id : String = d.get("item_id", "")
	if item_id == "": return null
	var inst = ItemInstance.new()
	inst.item_id = item_id
	inst.count = d.get("count", 1)
	inst.quality = str(d.get("quality", ""))
	var af : Variant = d.get("affixes", [])
	if af is Array:
		inst.affixes.clear()
		for a in af:
			if a is Dictionary:
				var entry : Dictionary = {"id": a.get("id", ""), "value": int(a.get("value", 0))}
				if a.has("quality"):
					entry["quality"] = str(a.get("quality", ""))
				# ★ v8.x（第20条）：保留词条独立倍率档（tier/mult），旧档缺省按普通 ×1.0
				if a.has("tier"):
					entry["tier"] = str(a.get("tier", "normal"))
				if a.has("mult"):
					entry["mult"] = float(a.get("mult", 1.0))
				inst.affixes.append(entry)
	# ★ v5.0：旧档没有 direction → 默认 0（无箭头）
	inst.direction = int(d.get("direction", 0))
	return inst


func _serialize_passive(entry) -> Dictionary:
	if entry == null: return {"type": "empty"}
	if entry is ItemInstance:
		return {"type": "relic", "item_id": entry.item_id}
	if entry is Dictionary and entry.get("type", "") == "aura":
		return {"type": "aura", "aura_id": entry.get("aura_id", "")}
	return {"type": "empty"}


func _deserialize_passive(d) -> Variant:
	if not (d is Dictionary): return null
	var t = d.get("type", "empty")
	if t == "relic":
		var item_id = d.get("item_id", "")
		if item_id == "": return null
		var inst = ItemInstance.new()
		inst.item_id = item_id; inst.count = 1
		return inst
	if t == "aura":
		var aid = d.get("aura_id", "")
		if aid == "": return null
		return {"type": "aura", "aura_id": aid}
	return null


# ============================================================
#  校验
# ============================================================
func _validate_save(save: SaveData) -> bool:
	if not save: return false
	if save.save_version <= 0: return false
	return true


func load_save_data(slot: int) -> SaveData:
	var path = _get_slot_path(slot)
	if not ResourceLoader.exists(path): return null
	return load(path) as SaveData


func is_map_data_valid(save: SaveData) -> bool:
	return not save.party_data.is_empty()


func clean_invalid_progress(slot: int):
	var save = load_save_data(slot)
	if not save: return
	save.visited_nodes = []
	save.current_day = 1
	save.selected_node_id = ""
	save.interrupt_state = 1
	save.temp_gold = 0
	_atomic_save(save, _get_slot_path(slot))


## ★ v6.54：原子写——先写 .tmp，成功后 rename 覆盖目标。
##   rename 在同分区是原子操作，异常中断时目标保持旧档而非半截新档。
func _atomic_save(res: Resource, path: String) -> bool:
	# ★ 临时文件必须保留 .tres 扩展名：ResourceSaver 按扩展名选资源格式，
	#   用 .tmp 结尾会被判为未知格式导致保存失败。
	var tmp_path : String = path.trim_suffix(".tres") + ".tmp.tres"
	var err := ResourceSaver.save(res, tmp_path)
	if err != OK:
		push_error("临时存档写入失败: " + tmp_path)
		return false
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		push_error("无法打开存档目录: " + SAVE_DIR)
		return false
	# 目标已存在时 rename_absolute 会覆盖（Godot 4 行为）
	var ren_err := DirAccess.rename_absolute(tmp_path, path)
	if ren_err != OK:
		# 部分平台 rename 不允许覆盖目标 → 先删目标再 rename
		dir.remove(path)
		ren_err = DirAccess.rename_absolute(tmp_path, path)
	if ren_err != OK:
		push_error("存档 rename 失败: " + path)
		return false
	return true


func _get_slot_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.tres" % slot


func _get_map_scene():
	var scene = get_tree().current_scene
	if scene and scene is MapSceneClass: return scene
	return null


func has_save(slot: int) -> bool:
	return ResourceLoader.exists(_get_slot_path(slot))


func get_save_info(slot: int) -> Dictionary:
	var path = _get_slot_path(slot)
	if not ResourceLoader.exists(path): return {}
	var save = load(path) as SaveData
	if not save: return {}
	return {
		"time": save.save_time, "day": save.current_day,
		"main_unit": save.main_unit_name,
		"party": save.party_data.size(), "soul": save.soul
	}


func delete_save(slot: int):
	var path = _get_slot_path(slot)
	if ResourceLoader.exists(path):
		DirAccess.remove_absolute(path)
		if current_slot == slot: current_slot = -1


func find_empty_slot() -> int:
	for i in range(SLOT_COUNT):
		if not has_save(i): return i
	return -1


## ★ 读档统一入口：加载存档 → 按中断状态分发场景。
##   肉鸽 run 进度靠遍布全局的 auto_save 持续写盘；战斗中断档无法恢复战场，
##   回营地继续并把状态固化为 CAMP（队伍/天数/遗物等 run 主体进度全部保留），
##   不照搬火纹「读后即焚」——那是为硬核难度服务的，不适合这里的持续记录。
func resume_game(slot: int) -> bool:
	if not load_game(slot):
		return false
	var state: int = GameState.interrupt_state
	var scene_path: String = Config.PATHS.MAP_SCENE
	if state == GameState.InterruptState.BATTLEFIELD:
		GameState.interrupt_state = GameState.InterruptState.CAMP
		save_game(slot, false)
		scene_path = Config.PATHS.CAMP
	elif state == GameState.InterruptState.CAMP:
		scene_path = Config.PATHS.CAMP
	elif GameState.party.is_empty():
		GameState.interrupt_state = GameState.InterruptState.CAMP
		scene_path = Config.PATHS.CAMP
	get_tree().change_scene_to_file(scene_path)
	return true


## ★ 读档后进入游戏：统一入口，收口 MainMenu「继续游戏」与 SaveSelectUI「加载」。
##   mode="auto" 按 interrupt_state 路由（肉鸽靠遍布全局的 auto_save 持续记录，
##   interrupt_state 只决定落到营地还是地图）；
##   mode="camp" 用于战斗中断档——强制回营地并写回存档，避免下次仍卡在战斗中。
func load_and_enter(slot: int, mode: String = "auto") -> bool:
	if not load_game(slot):
		return false
	var scene_path: String
	if mode == "camp":
		GameState.interrupt_state = GameState.InterruptState.CAMP
		save_game(slot, false)
		scene_path = Config.PATHS.CAMP
	elif GameState.interrupt_state == GameState.InterruptState.CAMP or GameState.party.is_empty():
		scene_path = Config.PATHS.CAMP
	else:
		scene_path = Config.PATHS.MAP_SCENE
	get_tree().change_scene_to_file(scene_path)
	return true


## ★ 主菜单「继续游戏」用：找最近保存的存档槽。
##   current_slot 只是运行时变量（重启归 -1），不能作为"上次玩到哪"的依据；
##   肉鸽靠遍布全局的 auto_save 持续写盘，save_time 才是真正的进度标记。
##   优先 current_slot（本次会话内有效），否则按 save_time 倒序找最新的有效档。
func find_latest_save_slot() -> int:
	if current_slot >= 0 and current_slot < SLOT_COUNT and has_save(current_slot):
		return current_slot
	var best_slot: int = -1
	var best_time: int = -1
	for i in range(SLOT_COUNT):
		if not has_save(i):
			continue
		var data: SaveData = load_save_data(i)
		if data == null:
			continue
		if data.save_time > best_time:
			best_time = data.save_time
			best_slot = i
	return best_slot


func reset_current_slot():
	current_slot = -1
