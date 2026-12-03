class_name CombatStatus
extends RefCounted

## ★ v7.24：单位战斗状态效果统一工具类。
##   把散落在 CombatManager/TurnManager 的"改状态字段 + 刷头顶图标 + 发提示"
##   收敛到一处，避免每加一个机制就复制一遍三行代码。
##
##   管理状态：护盾(shell_guard) / 眩晕(stun_rounds) / 圣伤(holy_wound_rounds)
##             / 隐藏(hide_ready) / 蓄力(stockpile_ready)
##   纯静态工具，无需实例化；调用方式 CombatStatus.grant_shield(unit)。

# ---- 提示文案开关（避免刷屏） ----
const HINT_SHIELD : String = "护甲 · %s 免疫一次物理受击"
const HINT_STUN : String = "眩晕 · %s 跳过 %d 回合"
const HINT_HOLY_WOUND : String = "圣伤 · %s 下回合减伤失效"
const HINT_DURATION : float = 1.0


# ============================================================
#  护盾（shell_guard）——免疫一次物理受击
# ============================================================

## 授予护盾。show_hint=true 时发提示（砥石技能/圣盾被动用）
static func grant_shield(unit, show_hint: bool = false) -> void:
	if not _valid(unit): return
	unit.shell_guard = true
	_refresh(unit)
	if show_hint:
		_hint(HINT_SHIELD % _name(unit))


## 消耗护盾（被物理攻击命中时）。返回 true=成功免疫本次伤害
static func consume_shield(unit) -> bool:
	if not _valid(unit) or not bool(unit.shell_guard): return false
	unit.shell_guard = false
	_refresh(unit)
	return true


static func has_shield(unit) -> bool:
	return _valid(unit) and bool(unit.shell_guard)


# ============================================================
#  眩晕（stun_rounds）——跳过行动
# ============================================================

## 施加眩晕，取现有回合数最大值（不叠加缩短）。
static func apply_stun(unit, rounds: int, show_hint: bool = false) -> void:
	if not _valid(unit) or rounds <= 0: return
	unit.stun_rounds = maxi(int(unit.stun_rounds), rounds)
	_refresh(unit)
	if show_hint:
		_hint(HINT_STUN % [_name(unit), rounds])


## 回合结束递减，返回递减后的回合数。
static func tick_stun(unit) -> int:
	if not _valid(unit) or int(unit.stun_rounds) <= 0: return 0
	unit.stun_rounds -= 1
	_refresh(unit)
	return int(unit.stun_rounds)


static func is_stunned(unit) -> bool:
	return _valid(unit) and int(unit.stun_rounds) > 0


# ============================================================
#  圣伤（holy_wound_rounds）——下回合减伤失效
# ============================================================

static func apply_holy_wound(unit, rounds: int, show_hint: bool = false) -> void:
	if not _valid(unit) or rounds <= 0: return
	unit.holy_wound_rounds = maxi(int(unit.holy_wound_rounds), rounds)
	_refresh(unit)
	if show_hint:
		_hint(HINT_HOLY_WOUND % _name(unit))


static func tick_holy_wound(unit) -> int:
	if not _valid(unit) or int(unit.holy_wound_rounds) <= 0: return 0
	unit.holy_wound_rounds -= 1
	_refresh(unit)
	return int(unit.holy_wound_rounds)


static func has_holy_wound(unit) -> bool:
	return _valid(unit) and int(unit.holy_wound_rounds) > 0


# ============================================================
#  隐藏 / 蓄力（hide_ready / stockpile_ready）——上回合未攻击激活
# ============================================================

## 回合结束时根据"本回合是否攻击"刷新隐藏/蓄力状态。
static func refresh_idle_states(unit) -> void:
	if not _valid(unit): return
	var idle : bool = not bool(unit.attacked_this_round)
	unit.stockpile_ready = idle and TalentManager.has_passive(unit, "pass_stockpile")
	unit.hide_ready = idle and TalentManager.has_passive(unit, "pass_hide")
	unit.attacked_this_round = false
	_refresh(unit)


## 攻击时清除隐藏（攻击即暴露）。
static func on_attack(unit) -> void:
	if not _valid(unit): return
	unit.attacked_this_round = true
	unit.hide_ready = false
	_refresh(unit)


static func is_hidden(unit) -> bool:
	return _valid(unit) and bool(unit.hide_ready)


static func is_stockpiled(unit) -> bool:
	return _valid(unit) and bool(unit.stockpile_ready)


## 蓄力消耗（伤害倍率结算后调用，清除本回合的蓄力状态）。
static func consume_stockpile(unit) -> void:
	if not _valid(unit) or not bool(unit.stockpile_ready): return
	unit.stockpile_ready = false
	_refresh(unit)


# ============================================================
#  内部工具
# ============================================================

static func _valid(unit) -> bool:
	return unit != null and is_instance_valid(unit)


static func _refresh(unit) -> void:
	if unit.has_method("refresh_burst_ready_icon"):
		unit.refresh_burst_ready_icon()


static func _name(unit) -> String:
	if unit.unit_stats != null:
		return str(unit.unit_stats.display_name)
	return str(unit.get("display_name"))


static func _hint(text: String) -> void:
	SignalBus.request_hint_override.emit(text, HINT_DURATION)
