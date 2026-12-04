class_name ElementalReactions
extends RefCounted
## ★ v7.41：流派机制反应（状态咬合，非数值叠加）
##
## 核心设计：流派之间的化学反应 = 一个流派制造的状态，被另一个流派消耗/转换/放大。
## 玩家一眼能看懂：「带灼烧词条 + 冰冻词条 → 蒸汽爆裂」，不靠读数值表。
##
## 规则（用户 2026-12-04 确认）：
##   1. 带词条即触发，不受防具数量限制；
##   2. 多件同类叠加 → 强度读 get_scaled_affix_value（BuildManager 聚合所有防具槽），自然增强；
##   3. 反应是正向白给——不消耗异常层/魂火等额外资源（个别反应本身消耗状态作为机制，见注释）；
##   4. 不做反应链——反应造成的伤害不再触发新反应。
##
## 5 个反应：
##   R1 蒸汽爆裂  灼烧施加命中带冻寒层的敌人 → 冻寒层融化，十字5格范围伤害
##   R2 剧毒增殖  灼烧施加命中带中毒层的敌人 → 中毒层复制到相邻4格（原层不消耗）
##   R3 碎冰封印  冰冻消费(碎冰)且攻击者有护盾 → 目标眩晕1回合
##   R4 血盾      吸血回血溢出(目标满血) → 溢出量转护盾
##   R5 致命一击  暴击命中带任意异常层的敌人 → 消耗1层，目标眩晕1回合

const REACTION_STEAM      : String = "蒸汽爆裂"
const REACTION_VIRUS      : String = "剧毒增殖"
const REACTION_FREEZE     : String = "碎冰封印"
const REACTION_BLOODSHIELD: String = "血盾"
const REACTION_EXECUTE    : String = "致命一击"

## 反应触发时的统一提示（跳字+hint），让玩家看懂是"哪个反应"
const HINT_PREFIX : String = "【反应】"


## ============ R1 蒸汽爆裂 ============
## 触发：灼烧施加命中时，目标已有冻寒层。
## 机制：冻寒被高温瞬间汽化 → 十字5格溅射伤害，清掉冻寒层。
## 强度：由「灼烧施加」聚合值决定（多带灼烧防具 → 爆炸更强）。
static func on_burn_applied(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	# 带词条即触发：有灼烧施加聚合值 + 目标有冻寒层
	var burn_power : float = attacker.get_scaled_affix_value("burn_apply")
	if burn_power <= 0.0:
		return
	if AbnormalManager.get_stacks(defender, AbnormalManager.TYPE_FROST) <= 0:
		return

	var frost_stacks : int = AbnormalManager.get_stacks(defender, AbnormalManager.TYPE_FROST)
	var atk : float = float(attacker.unit_stats.attack) + float(attacker.buff_attack_flat)
	# 蒸汽伤害 = 攻击 × 层数 × 灼烧强度系数（灼烧聚合值÷10，多件叠加）
	var steam : int = maxi(1, int(atk * float(frost_stacks) * maxf(burn_power / 10.0, 0.1)))

	# 十字5格溅射（from_cell=攻击者，方向由攻击者指向目标）
	var cells : Array[Vector2i] = AreaCells.get_cells(defender.grid_cell, 5, attacker.grid_cell)
	for c in cells:
		var victim : Unit = UnitManager.get_unit_at_cell(c)
		if victim == null or not is_instance_valid(victim):
			continue
		if victim.hit_points <= 0 or victim.unit_stats.team_id == attacker.unit_stats.team_id:
			continue
		var dead : bool = victim.apply_damage(steam)
		SignalBus.request_damage_popup.emit(victim.global_position, steam, false, false, false)
		if dead:
			CombatManager._on_kill(attacker, victim)

	# 消耗冻寒层（这是反应本身的机制：汽化）
	AbnormalManager.clear_stacks(defender, AbnormalManager.TYPE_FROST)
	_hint("%s！%s 的冻寒汽化，十字溅射 %d" % [REACTION_STEAM, defender.unit_stats.display_name, steam])


## ============ R2 剧毒增殖 ============
## 触发：灼烧施加命中时，目标已有中毒层。
## 机制：高温让毒雾挥发 → 中毒层复制到目标相邻4格，原层不消耗。
## 强度：由「中毒施加」聚合值决定（多带中毒防具 → 复制层数更多）。
static func on_burn_applied_poison(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	var poison_power : float = attacker.get_scaled_affix_value("poison_apply")
	if poison_power <= 0.0:
		return
	var poison_stacks : int = AbnormalManager.get_stacks(defender, AbnormalManager.TYPE_POISON)
	if poison_stacks <= 0:
		return
	# 复制层数 = 原层数，受聚合值加成（每满10点 +1 层，上限3）
	var copy_stacks : int = mini(3, poison_stacks + int(poison_power / 10.0))
	var dirs : Array = [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
	var spread : int = 0
	for d in dirs:
		var neighbor : Unit = UnitManager.get_unit_at_cell(defender.grid_cell + d)
		if neighbor == null or not is_instance_valid(neighbor):
			continue
		if neighbor.hit_points <= 0 or neighbor.unit_stats.team_id == attacker.unit_stats.team_id:
			continue
		AbnormalManager.apply_poison_stacks(attacker, neighbor, copy_stacks)
		spread += 1
	if spread > 0:
		_hint("%s！毒雾扩散到 %d 个相邻敌人" % [REACTION_VIRUS, spread])


## ============ R3 碎冰封印 ============
## 触发：冰冻「碎冰」消费命中，且攻击者有护盾。
## 机制：冰盾共振 → 敌人被冻结，眩晕1回合。
## 强度：白给控制（不随数值叠加；多带冰冻防具通过消费伤害本身体现）。
static func on_frost_consumed(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	if not CombatStatus.has_shield(attacker):
		return
	CombatStatus.apply_stun(defender, 1, true)
	_hint("%s！护盾共振，%s 冻结 1 回合" % [REACTION_FREEZE, defender.unit_stats.display_name])


## ============ R4 血盾 ============
## 触发：吸血治疗溢出（目标满血时仍产生的治疗量）。
## 机制：血量已满，多余生命力凝成护盾。
## 强度：溢出多少 → 多少护盾（多带吸血防具溢出更多）。
static func on_heal_overflow(_healer: Unit, target: Unit, overflow: int) -> void:
	if overflow <= 0 or not is_instance_valid(target):
		return
	CombatStatus.grant_shield(target, true)
	_hint("%s！%s 满血，溢出 %d 转化为护盾" % [REACTION_BLOODSHIELD, target.unit_stats.display_name, overflow])


## ============ R5 致命一击 ============
## 触发：暴击命中带任意异常层的敌人。
## 机制：暴击冲击震碎敌人身上的异常 → 消耗1层，眩晕1回合。
## 强度：白给控制；暴击率本身已按多件叠加。
static func on_crit_hit(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	var t : String = _first_stacked_type(defender)
	if t == "":
		return
	AbnormalManager.clear_one_stack(defender, t)
	CombatStatus.apply_stun(defender, 1, true)
	_hint("%s！暴击震碎 %s，%s 眩晕 1 回合" % [REACTION_EXECUTE, t, defender.unit_stats.display_name])


## ============ R6 余烬霜燃（焚天战铠传说特质）============
## 触发：引爆灼烧结算时，目标仍带冻寒层，且攻击者装备焚天战铠。
## 机制：高温引爆寒霜 → 追加一次火焰伤害；不消耗冻寒层，不引发反应链。
static func on_burn_detonate_frost(attacker: Unit, defender: Unit, bonus_percent: float = 0.8) -> void:
	if not _valid_pair(attacker, defender):
		return
	var frost_stacks : int = AbnormalManager.get_stacks(defender, AbnormalManager.TYPE_FROST)
	if frost_stacks <= 0:
		return
	var atk : float = float(attacker.unit_stats.attack) + float(attacker.buff_attack_flat)
	var extra : int = maxi(1, int(atk * float(frost_stacks) * maxf(bonus_percent, 0.1)))
	SignalBus.request_damage_popup.emit(defender.global_position, extra, false, false, false)
	if defender.apply_damage(extra):
		CombatManager._on_kill(attacker, defender)
	_hint("余烬霜燃！%s 的冻寒助燃，追加 %d 火焰伤害" % [defender.unit_stats.display_name, extra])


## ============ 工具 ============
static func _valid_pair(a: Unit, b: Unit) -> bool:
	return is_instance_valid(a) and is_instance_valid(b) \
		and a.hit_points > 0 and b.hit_points > 0 \
		and a.unit_stats.team_id != b.unit_stats.team_id


static func _first_stacked_type(unit: Unit) -> String:
	for t in AbnormalManager.ALL_TYPES:
		if AbnormalManager.get_stacks(unit, t) > 0:
			return t
	return ""


static func _hint(text: String) -> void:
	if SignalBus.has_signal("request_hint_override"):
		SignalBus.request_hint_override.emit(HINT_PREFIX + text, 1.0)
