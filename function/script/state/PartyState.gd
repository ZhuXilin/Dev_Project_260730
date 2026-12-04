class_name PartyState
extends RefCounted

const MAX_PASSIVE_SLOTS : int = 6       # ★ v6.59：团队遗物槽 4→6
const MAX_ROLL_RELIC_SLOTS : int = 4    # ★ v6.59：老虎机专用遗物槽

var party : Array[UnitData] = []
var max_party_size : int = 3
var main_unit_name : String = ""
var main_unit_index : int = 0
var current_faction : String = ""

var equipped_passives : Array = []
## ★ v6.59：老虎机专用遗物槽（与团队遗物分开，独立生效在 roll 机制上）
var equipped_roll_relics : Array = []

func initialize_party(selected_units: Array[String], main_index: int):
	party.clear()
	for unit_name in selected_units:
		party.append(UnitDataManager.create_unit_data(unit_name))
	main_unit_index = main_index
	main_unit_name = selected_units[main_index] if selected_units.size() > main_index else ""

func get_party_units() -> Array[UnitData]:
	return party

func get_main_unit() -> UnitData:
	if party.size() > main_unit_index:
		return party[main_unit_index]
	return null


# ============================================================
#  战后同步（v5.0：阵亡单位装备自动回收）
#  返回 { "reclaimed_count": N, "revived_count": N }
#  - 所有防具（含熔铸防具）统一回收进 GameState.pending_forge_rewards
#  - ★ v7.49：胜利时战死单位立即复活（HP 回满），不再需要英灵殿复活；
#    本来就 is_dead 的（被献祭单位）保持死亡，由英灵殿「复活献祭单位」入口处理。
# ============================================================
func sync_units_from_battlefield(battle_units: Array, revive_fallen: bool = false, battle_start_alive: Dictionary = {}) -> Dictionary:
	var result : Dictionary = {"reclaimed_count": 0, "revived_count": 0}
	var battle_map : Dictionary = {}
	for bu in battle_units:
		if bu == null or not is_instance_valid(bu): continue
		var key = "%s|%s" % [bu.unit_stats.unit_name, bu.unit_stats.display_name]
		battle_map[key] = bu
	for party_unit in party:
		var key = "%s|%s" % [party_unit.unit_name, party_unit.display_name]
		if battle_map.has(key):
			var bu = battle_map[key]
			# v5.1：先把本场战斗的临时 HP/移动加成从持久层扣回。
			# 词条/套装/交叉/连通直接改了 unit_stats.max_hp / move_range，
			# 而 unit_stats 与 party_unit 是同一引用，不回滚就会跨战斗累加。
			# 该操作幂等（计数清零后无副作用），失败/退出路径在 Battlefield._exit_tree 兜底。
			bu.revert_battle_temp_stats()
			party_unit.hit_points = clampi(bu.hit_points, 0, party_unit.max_hp)
			party_unit.armor_slots = bu.armor_slots.duplicate()
			party_unit.max_armor_slots = bu.max_armor_slots
		else:
			# ★ v7.49：Battlefield 在阵亡瞬间就把 party 的 is_dead 置 true 了，
			#   不能用它区分战死/献祭；用 battle_start_alive（开战 HP 字典）判断。
			#   未出场且原本存活的单位不参与战后阵亡处理，保持原状。
			var was_in_battle : bool = battle_start_alive.has(party_unit.unit_name) \
					and int(battle_start_alive.get(party_unit.unit_name, 0)) > 0
			if not was_in_battle and not party_unit.is_dead:
				continue
			var stats : Dictionary = _reclaim_dead_unit_armor(party_unit)
			result["reclaimed_count"] += int(stats.get("reclaimed", 0))
			if revive_fallen and was_in_battle:
				party_unit.is_dead = false
				party_unit.hit_points = party_unit.max_hp
				result["revived_count"] += 1
			else:
				party_unit.hit_points = 0
				party_unit.is_dead = true
	return result


# ============================================================
#  v5.0：阵亡单位装备回收
#  - 所有防具（含熔铸防具）回收进 GameState.pending_forge_rewards
#  - 熔铸防具的"不可覆盖"限制只在"已装备到槽位"时生效；
#    回收进待领取区后，玩家可重新拖到任意存活单位槽位
# ============================================================
func _reclaim_dead_unit_armor(unit_data: UnitData) -> Dictionary:
	var result : Dictionary = {"reclaimed": 0}
	if unit_data == null:
		return result
	if not GameState:
		return result
	for i in range(unit_data.armor_slots.size()):
		var inst = unit_data.armor_slots[i]
		if inst == null:
			continue
		GameState.pending_forge_rewards.append(inst)
		unit_data.armor_slots[i] = null
		result["reclaimed"] += 1
	if result["reclaimed"] > 0:
		SaveManager.auto_save()
	return result


func init_passive_slots():
	equipped_passives.clear()
	for i in range(MAX_PASSIVE_SLOTS):
		equipped_passives.append(null)
	equipped_roll_relics.clear()
	for i in range(MAX_ROLL_RELIC_SLOTS):
		equipped_roll_relics.append(null)

func _ensure_passive_size():
	while equipped_passives.size() < MAX_PASSIVE_SLOTS:
		equipped_passives.append(null)
	while equipped_passives.size() > MAX_PASSIVE_SLOTS:
		equipped_passives.pop_back()

func get_passives() -> Array:
	_ensure_passive_size()
	return equipped_passives

func set_passive_at_slot(idx: int, value):
	if idx < 0 or idx >= MAX_PASSIVE_SLOTS: return
	_ensure_passive_size()
	equipped_passives[idx] = value

func remove_passive_at_slot(idx: int):
	set_passive_at_slot(idx, null)

func is_passive_full() -> bool:
	for p in get_passives():
		if p == null: return false
	return true

func add_relic_to_passive_slot(inst: ItemInstance) -> bool:
	_ensure_passive_size()
	for i in range(MAX_PASSIVE_SLOTS):
		if equipped_passives[i] == null:
			equipped_passives[i] = inst
			return true
	return false

func get_relics_from_passives() -> Array:
	var result = []
	for p in get_passives():
		if p is ItemInstance:
			result.append(p)
	return result

# ★ 光环占被动槽
func add_aura_to_passive_slot(aura_id: String) -> bool:
	if aura_id == "": return false
	_ensure_passive_size()
	for i in range(MAX_PASSIVE_SLOTS):
		var p : Variant = equipped_passives[i]
		if p is Dictionary and p.get("type", "") == "aura" and p.get("aura_id", "") == aura_id:
			return false
	for i in range(MAX_PASSIVE_SLOTS):
		if equipped_passives[i] == null:
			equipped_passives[i] = {"type": "aura", "aura_id": aura_id}
			return true
	return false

func get_auras_from_passives() -> Array:
	var result : Array = []
	for p in get_passives():
		if p is Dictionary and p.get("type", "") == "aura":
			var aid : String = p.get("aura_id", "")
			if aid != "": result.append(aid)
	return result

func is_aura_equipped(aura_id: String) -> bool:
	if aura_id == "": return false
	for p in get_passives():
		if p is Dictionary and p.get("type", "") == "aura" and p.get("aura_id", "") == aura_id:
			return true
	return false

func remove_aura_from_passives(aura_id: String) -> bool:
	if aura_id == "": return false
	for i in range(MAX_PASSIVE_SLOTS):
		var p : Variant = equipped_passives[i]
		if p is Dictionary and p.get("type", "") == "aura" and p.get("aura_id", "") == aura_id:
			equipped_passives[i] = null
			return true
	return false


# ============================================================
#  ★ v6.59 老虎机专用遗物槽
# ============================================================
func _ensure_roll_relic_size():
	while equipped_roll_relics.size() < MAX_ROLL_RELIC_SLOTS:
		equipped_roll_relics.append(null)
	while equipped_roll_relics.size() > MAX_ROLL_RELIC_SLOTS:
		equipped_roll_relics.pop_back()

func get_roll_relics() -> Array:
	_ensure_roll_relic_size()
	return equipped_roll_relics

func set_roll_relic_at_slot(idx: int, value) -> void:
	if idx < 0 or idx >= MAX_ROLL_RELIC_SLOTS: return
	_ensure_roll_relic_size()
	equipped_roll_relics[idx] = value

func remove_roll_relic_at_slot(idx: int) -> void:
	set_roll_relic_at_slot(idx, null)

func add_roll_relic(inst: ItemInstance) -> bool:
	_ensure_roll_relic_size()
	for i in range(MAX_ROLL_RELIC_SLOTS):
		if equipped_roll_relics[i] == null:
			equipped_roll_relics[i] = inst
			return true
	return false

func get_roll_relic_instances() -> Array:
	var result : Array = []
	for p in get_roll_relics():
		if p is ItemInstance:
			result.append(p)
	return result
