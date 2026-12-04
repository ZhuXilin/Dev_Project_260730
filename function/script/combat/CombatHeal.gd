class_name CombatHeal
extends RefCounted

## ★ v7.26：回血逻辑统一工具类（独立模块，放 combat/ 供各 Manager 共享）。
##   把散落在 CombatManager / AbnormalManager 的"封顶 + 刷血条 + 跳绿字（+ 可选音效）"
##   收敛到一处，消除每段回血都要复制 3~4 行的重复。
##
##   纯静态工具，无需实例化；调用方式 CombatHeal.apply(unit, amount)。
##   注意语义边界：
##   · 禁疗(no_heal_rounds)只挡"治疗类"回血；吸血/再生等被动回血不受影响，
##     由调用方通过 respect_no_heal 显式选择，本工具不擅自判断。
##   · 主动治疗技能(_execute_heal)的禁疗检查/圣盾钩子/爆发特效仍留在调用方，
##     本工具只负责落血 + 表现，不接管技能结算流程。

# ---- 提示/表现口径 ----
const POPUP_IS_HEAL : bool = true    # 回血跳绿字（request_damage_popup 第5参）


# ============================================================
#  核心：安全回血（封顶 + 刷血条 + 跳字 + 可选音效）
# ============================================================

## 回血并返回实际回复量（被 max_hp 截断后的值）。
##   unit            : 目标单位
##   amount          : 期望回血量（<=0 直接返回 0）
##   respect_no_heal : true=禁疗期间不生效（主动治疗/异常汲取用）；false=不受禁疗影响（吸血/再生用）
##   show_popup      : 是否跳绿字
##   play_sound      : 是否播放治疗音效（仅主动治疗技能传 true，避免被动刷屏）
## 返回：实际回复的血量（actual_heal），供调用方做圣盾钩子/爆发特效等后续结算。
## ★ v7.56：allow_blood_shield 显式控制是否把溢出转成护盾。
##   血盾设计意图是「吸血/再生溢出」，不能拿 respect_no_heal 当代理——
##   否则地图血瓶（同样不受禁疗影响）满血拾取也会白拿一层护盾。
static func apply(unit, amount: int, respect_no_heal: bool = false,
		show_popup: bool = true, play_sound: bool = false,
		allow_blood_shield: bool = true) -> int:
	if not _valid(unit) or amount <= 0:
		return 0
	if respect_no_heal and int(unit.get("no_heal_rounds")) > 0:
		return 0
	var old : int = int(unit.hit_points)
	unit.hit_points = mini(old + amount, unit.unit_stats.max_hp)
	var actual : int = unit.hit_points - old
	if actual <= 0:
		# ★ v7.41 机制反应【血盾】：吸血/再生（respect_no_heal=false）溢出时转护盾。
		#   目标已完全满血时也走这里——溢出量=amount，凝成护盾，白给不消耗。
		if allow_blood_shield and not respect_no_heal and amount > 0:
			MechanicReactionManager.trigger("heal_overflow", unit, unit, amount)
		return 0
	unit.update_hp_label()
	# ★ v7.41 血盾：部分溢出（回血被打断在 max_hp）也转护盾
	if allow_blood_shield and not respect_no_heal and amount > actual:
		MechanicReactionManager.trigger("heal_overflow", unit, unit, amount - actual)
	if show_popup:
		SignalBus.request_damage_popup.emit(unit.global_position, actual, false, false, POPUP_IS_HEAL)
	if play_sound:
		SoundManager.play_heal_sound()
	return actual


## 回满目标（自动复活/满血兜底用），返回实际回复量。
static func fill(unit, respect_no_heal: bool = false, show_popup: bool = true) -> int:
	if not _valid(unit):
		return 0
	return apply(unit, unit.unit_stats.max_hp - int(unit.hit_points), respect_no_heal, show_popup, false)


# ============================================================
#  内部工具
# ============================================================

static func _valid(unit) -> bool:
	return unit != null and is_instance_valid(unit) and unit.unit_stats != null
