extends Node

# ============================================================
#  MechanicReactionManager — 数据驱动的机制反应表
#  反应条件从 mechanic_reactions.json 读取，判定只做一次；
#  具体表现由 ElementalReactions 的 handler 实现，避免在事件点堆 if。
#  与 SetBonusManager.cross_bonuses 的区别：这里是「事件触发的规则改变」，
#  那里是「装备数量触发的属性加成」。
# ============================================================

var _reactions : Dictionary = {}


func _ready():
	load_reactions()


func load_reactions() -> void:
	var path : String = Config.PATHS.MECHANIC_REACTION_DATA
	if not FileAccess.file_exists(path):
		push_error("[MechanicReactionManager] 反应表不存在: " + path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not (data is Dictionary):
		push_error("[MechanicReactionManager] 反应表格式错误")
		return
	_reactions = data
	print("[MechanicReactionManager] 加载 %d 个机制反应" % _reactions.size())


func get_reaction(id: String) -> Dictionary:
	return _reactions.get(id, {})


## 战斗事件统一入口。extra 用于 heal_overflow 的溢出量等数值参数。
func trigger(trigger_id: String, attacker, defender = null, extra: int = 0) -> void:
	if _reactions.is_empty():
		return
	for rid in _reactions:
		var r : Dictionary = _reactions[rid]
		if not bool(r.get("enabled", true)):
			continue
		if str(r.get("trigger", "")) != trigger_id:
			continue
		if not _conditions_met(r, attacker, defender, extra):
			continue
		_dispatch(str(r.get("handler", "")), r, attacker, defender, extra)


func _conditions_met(r: Dictionary, attacker, defender, extra: int) -> bool:
	var attacker_valid : bool = is_instance_valid(attacker) and attacker.hit_points > 0
	var defender_valid : bool = is_instance_valid(defender) and defender.hit_points > 0

	var req_affix : String = str(r.get("requires_affix", ""))
	if req_affix != "":
		if not attacker_valid or attacker.get_scaled_affix_value(req_affix) <= 0.0:
			return false

	var req_fusion : String = str(r.get("requires_fusion", ""))
	if req_fusion != "":
		if not attacker_valid or not attacker.has_fusion_effect(req_fusion):
			return false

	if bool(r.get("requires_shield", false)):
		if not attacker_valid or not CombatStatus.has_shield(attacker):
			return false

	var req_stack : String = str(r.get("target_stack", ""))
	if req_stack != "":
		if not defender_valid or AbnormalManager.get_stacks(defender, req_stack) <= 0:
			return false

	if bool(r.get("target_any_stack", false)):
		if not defender_valid:
			return false
		var any : bool = false
		for t in AbnormalManager.ALL_TYPES:
			if AbnormalManager.get_stacks(defender, t) > 0:
				any = true
				break
		if not any:
			return false

	var min_overflow : int = int(r.get("min_overflow", 0))
	if min_overflow > 0 and extra < min_overflow:
		return false

	# 有防守方的反应必须敌对，避免误伤自己人
	if defender_valid and attacker_valid and attacker != defender:
		if attacker.unit_stats.team_id == defender.unit_stats.team_id:
			return false
	return true


func _dispatch(handler: String, r: Dictionary, attacker, defender, extra: int) -> void:
	match handler:
		"steam_burst":
			ElementalReactions.on_burn_applied(attacker, defender)
		"poison_proliferation":
			ElementalReactions.on_burn_applied_poison(attacker, defender)
		"frost_seal":
			ElementalReactions.on_frost_consumed(attacker, defender)
		"blood_shield":
			ElementalReactions.on_heal_overflow(attacker, defender, extra)
		"crit_shatter":
			ElementalReactions.on_crit_hit(attacker, defender)
		"ember_frost":
			ElementalReactions.on_burn_detonate_frost(
				attacker, defender, float(r.get("bonus_percent", 0.8)))
		_:
			push_warning("[MechanicReactionManager] 未知 handler: " + handler)
