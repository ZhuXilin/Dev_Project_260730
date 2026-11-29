extends CanvasLayer
signal closed

enum Phase { IDLE, NORMAL, CLEAR, SURVIVAL, END }
var _phase : Phase = Phase.IDLE
var _arena_gold : int = 0
var _arena_shop_level : int = 0
var _streak : int = 0
var _survival_round : int = 0
var _current_player_data : UnitData = null
var _locked_talent_id : String = ""
var _streak_active : bool = false
var _earned_soul : int = 0
var _total_paid : int = 0
var _retreat_fee : int = 0
var _arena_passives : Array = [null, null, null, null]
var _info_ref_unit_type : String = ""

var _hover_exit_serial : int = 0
var _last_hover_unit : String = ""

var CLEAR_TARGET : int = 4
var SURVIVAL_ROUNDS : int = 3
var ENTRY_COST_MINI_BOSS : int = 1
var ENTRY_COST_SURVIVAL : int = 3
var RETREAT_FEE_AFTER_STREAK_4 : int = 1
var GOLD_BY_STREAK : Array = [200, 300, 500, 800]
var SOUL_BY_STREAK : Array = [0, 0, 1, 1]
var GOLD_SURVIVAL : Array = [1200, 1800, 3000]
var SOUL_SURVIVAL : Array = [2, 3, 5]
var ENEMY_SCALE_BY_STREAK : Array = [1.0, 1.2, 1.6, 1.9]
var ENEMY_SCALE_SURVIVAL : Array = [1.8, 2.1, 2.4]
var HERO_SHRINE_DEFAULT_COST : int = 800

const EquipmentConfigClass = preload(Config.PATHS.EQUIPMENT_CONFIG_SCRIPT)
static var _arena_enemy_cache : Dictionary = {}

@onready var unit_list : VBoxContainer = $Panel/VBox/MainHBox/UnitListScroll/UnitList
@onready var selected_unit_label : Label = $Panel/VBox/MainHBox/CenterPanel/SelectedUnitLabel
@onready var info_panel = $InfoPanelContainer
@onready var info_label : Label = $Panel/VBox/MainHBox/CenterPanel/InfoLabel
@onready var streak_label : Label = $Panel/VBox/MainHBox/CenterPanel/StreakLabel
@onready var unit_icon_center = $Panel/VBox/MainHBox/CenterPanel/UnitIconCenter
@onready var start_btn : Button = $Panel/VBox/BottomBar/StartBtn
@onready var back_btn : Button = $Panel/VBox/BottomBar/BackButton
@onready var hint_label : Label = $Panel/VBox/TitleBar/HintLabel

func _ready():
	_apply_config()
	MusicManager.play_arena_music()
	# 标题居中：把提示文字移出 TitleBar，锚到画面右上角，避免标题被挤偏
	_reposition_hint_label()
	_refresh_hint_label()
	_build_unit_list()
	# ★ v6.35（A-B1）：监听 build 觉醒信号，竞技场也给仪式反馈
	if not SignalBus.build_awakened.is_connected(_on_build_awakened_arena):
		SignalBus.build_awakened.connect(_on_build_awakened_arena)
	
	if selected_unit_label: selected_unit_label.visible = false
	if info_label: info_label.visible = false
	
	var main_hbox = $Panel/VBox/MainHBox
	if main_hbox:
		main_hbox.offset_right = -140
	
	_refresh_center_panel()
	_refresh_streak_label()
	
	# 注意：StartBtn/BackButton 的 pressed 已在 Arena.tscn 中静态连接，
	# 这里不再重复 connect（is_connected 用未绑定 Callable 检查可能与 tscn 连接判定不一致导致重复触发）。

func _input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _info_ref_unit_type != "" and info_panel:
			info_panel.toggle_mode()
			get_viewport().set_input_as_handled()
			return

func _apply_config():
	var cfg := GameConfigManager.get_file("arena_config.json")
	CLEAR_TARGET = int(cfg.get("clear_target", CLEAR_TARGET))
	SURVIVAL_ROUNDS = int(cfg.get("survival_rounds", SURVIVAL_ROUNDS))
	ENTRY_COST_MINI_BOSS = int(cfg.get("entry_cost_mini_boss", ENTRY_COST_MINI_BOSS))
	ENTRY_COST_SURVIVAL = int(cfg.get("entry_cost_survival", ENTRY_COST_SURVIVAL))
	RETREAT_FEE_AFTER_STREAK_4 = int(cfg.get("retreat_fee_after_streak_4", RETREAT_FEE_AFTER_STREAK_4))
	GOLD_BY_STREAK = cfg.get("gold_by_streak", GOLD_BY_STREAK).duplicate()
	SOUL_BY_STREAK = cfg.get("soul_by_streak", SOUL_BY_STREAK).duplicate()
	GOLD_SURVIVAL = cfg.get("gold_survival", GOLD_SURVIVAL).duplicate()
	SOUL_SURVIVAL = cfg.get("soul_survival", SOUL_SURVIVAL).duplicate()
	ENEMY_SCALE_BY_STREAK = cfg.get("enemy_scale_by_streak", ENEMY_SCALE_BY_STREAK).duplicate()
	ENEMY_SCALE_SURVIVAL = cfg.get("enemy_scale_survival", ENEMY_SCALE_SURVIVAL).duplicate()
	HERO_SHRINE_DEFAULT_COST = int(cfg.get("hero_shrine_default_cost", HERO_SHRINE_DEFAULT_COST))

func _show_hint(text : String):
	if info_label:
		info_label.text = text
	await get_tree().create_timer(1.5, true, false, true).timeout
	if is_instance_valid(info_label) and is_inside_tree():
		_refresh_center_panel()

func _on_start_pressed():
	if _phase != Phase.IDLE: return
	if not _current_player_data:
		_show_hint("请先选择单位")
		return

	GameState.arena_total_runs += 1
	SaveManager.auto_save()

	_init_arena_state()
	# ★ v6.13：选人后先像主线一样 roll 技能词条（单单位，1 次），
	#   不再先进装备界面；装备只在战后防具 roll（ArmorRollUI）获取。
	_show_opening_skill_roll()


## 开局单单位技能 roll：复用主线 SkillRollUI（注入 Arena 单位对象 + roll 1 次）
## ★ 用回调式而非 await：SkillRollUI.setup() 内若空池会同步 emit finished，
##   await 因建立在 setup 之后会漏接导致卡死；先 connect 再 setup 可覆盖同步/异步两种情况。
func _show_opening_skill_roll():
	var scene = load(Config.PATHS.SKILL_ROLL_UI)
	if not scene:
		push_warning("[Arena] 技能轮盘场景缺失，跳过开局 roll")
		_run_battle_loop()
		return
	# 确保第 1 技能格为空，才能走 roll 落位
	_current_player_data.talent_slots = [null]
	var ui = scene.instantiate()
	# ★ v6.57：SkillRollUI 已合入 ArmorRollUI——先标记技能模式，再进树
	ui.set_skill_mode()
	add_child(ui)
	# ★ 先连接信号（ONE_SHOT），再 setup —— 空池同步 emit 也能接住
	ui.skill_finished.connect(_on_opening_roll_finished, CONNECT_ONE_SHOT)
	ui.setup_skill([_current_player_data.unit_name], [_current_player_data], 1)
	print("[Arena] 开局技能roll已拉起: unit=%s, visible=%s" % [
		_current_player_data.unit_name, str(ui.visible)])



func _on_opening_roll_finished():
	if not is_inside_tree(): return
	# roll 落位的技能已由 SkillRollUI 通过 place_skill 写入 _current_player_data 第 1 格
	var picked: String = ""
	if not _current_player_data.talent_slots.is_empty() and _current_player_data.talent_slots[0] != null:
		picked = str(_current_player_data.talent_slots[0].talent_id)
	if picked != "":
		GameState.arena_target_talents[_current_player_data.unit_name] = picked
		_locked_talent_id = picked
	_run_battle_loop()

func _init_arena_state():
	_phase = Phase.NORMAL
	_arena_gold = 0
	_arena_shop_level = 0
	_streak = 0
	_survival_round = 0
	_streak_active = false
	_earned_soul = 0
	_total_paid = 0
	_retreat_fee = 0
	_arena_passives = [null, null, null, null]
	_locked_talent_id = ""

	_current_player_data.reset_combat_buffs()
	_current_player_data.hit_points = _current_player_data.max_hp
	_current_player_data.level = 1
	_current_player_data.attack_range_bonus = 0
	_current_player_data.static_physical_penetration = 0.0
	_current_player_data.static_magic_penetration = 0.0
	_current_player_data.static_crit_damage_bonus = 0.0

	_current_player_data.max_armor_slots = 2
	_current_player_data.armor_slots = [null, null]
	_current_player_data.max_armor_slots = 2
	_current_player_data.armor_slots = [null, null]

	var saved_talent : String = GameState.arena_target_talents.get(_current_player_data.unit_name, "")
	if saved_talent != "":
		_locked_talent_id = saved_talent

	_current_player_data.hit_points = _current_player_data.max_hp

func _run_battle_loop():
	while _phase != Phase.END:
		var entry_choice : String = ""
		entry_choice = await _check_entry_fee()
		if not is_inside_tree(): return
		if entry_choice == "decline":
			_show_summary(true, "及时止损")
			return

		# ★ v6.13：去掉每场战前的装备界面（原 _show_shop），装备只在战后防具 roll（ArmorRollUI）获取。
		#   开局已 roll 好技能，战斗节奏与主线一致：roll → 战斗 → 战后防具 roll。
		var winner : int = 0
		winner = await _do_one_battle()
		if not is_inside_tree(): return

		if winner != 0:
			_show_summary(false, "失败", true)
			return

		_restore_arena_music()

		if _phase == Phase.NORMAL:
			_streak += 1
			_grant_progress_rewards()

			if _streak >= CLEAR_TARGET:
				_phase = Phase.CLEAR
				var choice : String = await _show_clear_panel()
				if not is_inside_tree(): return
				if choice == "survival":
					await _open_hero_shrine()
					if not is_inside_tree(): return
					_phase = Phase.SURVIVAL
					_survival_round = 0
				else:
					_apply_retreat_fee(RETREAT_FEE_AFTER_STREAK_4)
					_show_summary(true, "撤离")
					return

		elif _phase == Phase.SURVIVAL:
			_survival_round += 1
			if _survival_round >= SURVIVAL_ROUNDS:
				_show_summary(true, "生存通过", true)
				return

		SaveManager.auto_save()

func _apply_retreat_fee(fee: int):
	if fee <= 0: return
	if GameState.soul >= fee:
		GameState.soul -= fee
		_retreat_fee += fee
	else:
		_retreat_fee += GameState.soul
		GameState.soul = 0

func _can_pay_soul(cost: int) -> bool:
	return GameState.soul >= cost

func _pay_soul(cost: int) -> bool:
	if GameState.soul < cost: return false
	GameState.soul -= cost
	_total_paid += cost
	return true

func _check_entry_fee() -> String:
	if _phase != Phase.NORMAL: return "accept"
	var cost : int = 0
	if _streak == 2:
		cost = ENTRY_COST_MINI_BOSS
		if StoryManager.get_affinity("gladiator") >= 10:
			cost = int(cost * 0.5)
	else:
		return "accept"

	var choice : String = await _show_entry_fee_panel(cost)
	if choice != "accept": return "decline"
	if not _pay_soul(cost): return "decline"
	
	_current_player_data.max_armor_slots += 1
	while _current_player_data.armor_slots.size() < _current_player_data.max_armor_slots:
		_current_player_data.armor_slots.append(null)

	SaveManager.auto_save()
	return "accept"

func _show_entry_fee_panel(cost: int) -> String:
	var scene = load(Config.PATHS.CONFIRM_UI)
	if not scene: return "decline"
	var ui = scene.instantiate()
	add_child(ui)

	var soul_now : int = GameState.soul
	var can_afford : bool = soul_now >= cost
	var reward_soul : int = SOUL_BY_STREAK[2]

	var msg : String = "关键节点 · 小Boss\n"
	msg += "下一战难度提升\n\n"
	msg += "支付即得：+1 防具槽（可立即购物）\n"
	msg += "胜利奖励：+%d 魂 +金币\n" % reward_soul
	msg += "参与费：%d 魂\n" % cost
	msg += "当前魂：%d   金币：%d\n" % [soul_now, _arena_gold]

	var holder := {"value": ""}
	if can_afford:
		msg += "\n是否支付并继续？"
		ui.show_confirm(msg, "支付 %d 魂" % cost, "撤退",
			func(): holder["value"] = "accept",
			func(): holder["value"] = "decline", true, 8)
	else:
		msg += "\n\n⚠ 魂不足，本局结束"
		ui.show_confirm(msg, "放弃", "", func(): holder["value"] = "decline", func(): pass, false, 8)

	while is_instance_valid(ui) and holder["value"] == "":
		await get_tree().process_frame
	await get_tree().process_frame
	return holder["value"]

func _show_shop() -> String:
	_restore_arena_music()
	var ctx := ArenaEquipContext.new()
	ctx.arena_gold = _arena_gold
	ctx.player_data = _current_player_data
	ctx.passives = _arena_passives.duplicate()
	ctx.locked_talent_id = _locked_talent_id
	ctx.shop_level = _arena_shop_level

	var scene = load(Config.PATHS.EQUIPMENT_CONFIG)
	if not scene: return "quit"
	var config = scene.instantiate()
	add_child(config)
	var panel = config.get_node("MainPanel")

	var mode : int = EquipmentConfigClass.Mode.DEPLOY if (_streak == 0 or _arena_gold <= 0) else EquipmentConfigClass.Mode.ARENA_REST
	panel.init([_current_player_data.unit_name], -1, mode, ctx)

	await panel.tree_exited
	if not is_inside_tree(): return "quit"

	_arena_gold = ctx.arena_gold
	_arena_shop_level = ctx.shop_level
	_arena_passives = ctx.passives.duplicate()
	_locked_talent_id = ctx.locked_talent_id

	if _locked_talent_id != "" and _current_player_data:
		GameState.arena_target_talents[_current_player_data.unit_name] = _locked_talent_id

	_refresh_streak_label()
	if ctx.was_cancelled(): return "quit"
	return "go"

func _do_one_battle() -> int:
	if not is_inside_tree(): return 1
	await get_tree().process_frame
	if not is_inside_tree(): return 1

	var enemy_type : String = _roll_enemy()
	if enemy_type == "":
		push_error("敌人池为空")
		return 1

	var enemy_data : UnitData = UnitDataManager.create_unit_data(enemy_type)
	_apply_enemy_scaling(enemy_data)

	var gold_gain : int = _calc_gold_reward()
	var soul_gain : int = _calc_soul_reward()
	var exp_gain : int = _calc_exp_gain(enemy_type)

	var battle_index : int = _streak + 1
	if _phase == Phase.SURVIVAL: battle_index = 100 + _survival_round + 1

	var scene = load(Config.PATHS.ARENA_BATTLE_UI)
	if not scene: return 1

	var battle = scene.instantiate()
	add_child.call_deferred(battle)
	await get_tree().process_frame
	if not is_inside_tree(): return 1
	battle.setup(_current_player_data, enemy_data, 0, battle_index)
	var result : Dictionary = await battle.closed

	if not is_inside_tree(): return 1

	if result.get("winner_team", 1) == 0:
		_arena_gold += gold_gain
		if soul_gain > 0:
			GameState.soul += soul_gain
			_earned_soul += soul_gain
		# ★ v6.35（防刷）：竞技场进度反哺仅在刷新历史最佳连胜时给，
		#   避免反复重开竞技场刷解锁进度（每 run 最多 streak=4，共 +2 进度）。
		if _streak > 0 and _streak % 2 == 0 and _streak > GameState.arena_best_streak:
			ProgressUnlockManager.advance(true)
		if _streak > GameState.arena_best_streak:
			GameState.arena_best_streak = _streak

		# ★ v6.61：竞技场战后不再给单位经验——唯一来源是击杀（ArenaBattle._arena_on_kill）。
		#   天赋经验（技能升级）仍按 exp_gain 发放，与单位等级无关。
		var talent_results : Array = _add_talent_exp_to_all(exp_gain)
		_current_player_data.hit_points = _current_player_data.max_hp
		_streak_active = true
		SaveManager.auto_save()

		await _show_battle_rewards(gold_gain, soul_gain, talent_results, battle_index, result)
		if not is_inside_tree(): return 1

		# ★ v6.10：同步局内老虎机——每场胜利后可花 arena_gold 抽防具
		await _show_arena_roll()
		if not is_inside_tree(): return 1
		return 0
	else:
		return 1

func _calc_gold_reward() -> int:
	if _phase == Phase.SURVIVAL:
		var idx : int = mini(_survival_round, 2)
		return GOLD_SURVIVAL[idx]
	return GOLD_BY_STREAK[mini(_streak, GOLD_BY_STREAK.size() - 1)]

func _calc_soul_reward() -> int:
	if _phase == Phase.SURVIVAL:
		var idx : int = mini(_survival_round, 2)
		return SOUL_SURVIVAL[idx]
	return SOUL_BY_STREAK[mini(_streak, SOUL_BY_STREAK.size() - 1)]

func _calc_exp_gain(enemy_type: String) -> int:
	var base : int = _get_enemy_arena_exp(enemy_type)
	if _phase == Phase.SURVIVAL: return int(base * 2.5)
	if _is_mini_boss_battle(): return int(base * 2.0)
	if _is_elite_battle(): return int(base * 2.5)
	return base

## ★ v6.14：竞技场防具老虎机统一用主线 ArmorRollUI（注入单单位 + 独立 arena_gold）。
func _show_arena_roll():
	var scene = load(Config.PATHS.ARMOR_ROLL_UI)
	if not scene or _current_player_data == null:
		return
	var ui = scene.instantiate()
	# ★ setup_for_arena 必须在 add_child 之前（_ready 会构建 UI）
	var get_cb := Callable(self, "_get_arena_gold")
	var set_cb := Callable(self, "_set_arena_gold")
	ui.setup_for_arena(_current_player_data, get_cb, set_cb)
	add_child(ui)
	await ui.closed


func _get_arena_gold() -> int:
	return _arena_gold


func _set_arena_gold(v: int) -> void:
	_arena_gold = maxi(0, v)
	_refresh_streak_label()


func _show_battle_rewards(gold_gain: int, soul_gain: int, talent_results: Array, battle_index: int, stats: Dictionary = {}):
	var summary = Globals.get_reward_summary()
	if not summary: return

	var items : Array = []
	if not stats.is_empty():
		var stat_item := ItemData.new()
		stat_item.id = "arena_stats"
		stat_item.name = "伤害:%d | 承伤:%d | 暴击:%d次" % [
			stats.get("total_damage_dealt", 0), stats.get("total_damage_taken", 0), stats.get("crit_count", 0)
		]
		stat_item.description = "竞技场纯 Build 验证数据"
		items.append(stat_item)

	for r in talent_results:
		var tid : String = r["talent_id"]
		var data : TalentData = TalentManager.get_talent_data(tid)
		var tname : String = data.display_name if data else tid
		var exp_item := ItemData.new()
		exp_item.id = "arena_exp_" + tid
		exp_item.name = "%s Lv%d→Lv%d (+%d)" % [tname, r["old_level"], r["new_level"], r["exp_gain"]]
		if data: exp_item.description = data.description
		items.append(exp_item)

	var title : String = "第 %d 战胜利" % battle_index
	if _phase == Phase.SURVIVAL: title = "生存 %d / %d 胜利" % [_survival_round + 1, SURVIVAL_ROUNDS]

	summary.setup_reward(gold_gain, soul_gain, items, false, title)
	summary.open()
	await summary.confirmed
	summary.close()

func _grant_progress_rewards():
	if _phase != Phase.NORMAL: return
	if _streak == 4:
		if _current_player_data.max_armor_slots < GameState.MAX_ARMOR_SLOTS_CAP:
			_current_player_data.max_armor_slots += 1
			while _current_player_data.armor_slots.size() < _current_player_data.max_armor_slots:
				_current_player_data.armor_slots.append(null)

func _is_elite_battle() -> bool: return _phase == Phase.NORMAL and _streak == 3
func _is_mini_boss_battle() -> bool: return _phase == Phase.NORMAL and _streak == 2

func _roll_enemy() -> String:
	if _arena_enemy_cache.is_empty(): _load_arena_enemy_cache()
	if _arena_enemy_cache.is_empty(): return ""

	var pool_key : String = "easy"
	if _phase == Phase.SURVIVAL: pool_key = "elite" if _survival_round == 0 else "boss"
	elif _streak == 0: pool_key = "easy"
	elif _streak == 1: pool_key = "normal"
	elif _streak == 2: pool_key = "hard"
	else: pool_key = "elite"

	var pool : Array = _arena_enemy_cache.get(pool_key, [])
	if pool.is_empty(): pool = _arena_enemy_cache.get("normal", [])
	if pool.is_empty(): pool = _arena_enemy_cache.get("easy", [])
	if pool.is_empty(): return ""
	return pool[randi() % pool.size()]

static func _load_arena_enemy_cache():
	var path : String = Config.PATHS.ARENA_ENEMIES
	if not FileAccess.file_exists(path): return
	var file = FileAccess.open(path, FileAccess.READ)
	var content : String = file.get_as_text()
	file.close()
	var data : Variant = JSON.parse_string(content)
	if data == null or not (data is Dictionary): return
	_arena_enemy_cache = data

func _apply_enemy_scaling(enemy_data: UnitData):
	var mult : float = 1.0
	if _phase == Phase.SURVIVAL:
		mult = ENEMY_SCALE_SURVIVAL[mini(_survival_round, ENEMY_SCALE_SURVIVAL.size() - 1)]
	else:
		mult = ENEMY_SCALE_BY_STREAK[mini(_streak, ENEMY_SCALE_BY_STREAK.size() - 1)]
	enemy_data.max_hp = int(enemy_data.max_hp * mult)
	enemy_data.hit_points = enemy_data.max_hp
	var attr_mult : float = 1.0 + (mult - 1.0) * 0.4
	enemy_data.strength = int(enemy_data.strength * attr_mult)
	enemy_data.dexterity = int(enemy_data.dexterity * attr_mult)

func _get_enemy_arena_exp(enemy_type: String) -> int:
	return int(UnitDataManager.get_unit_data(enemy_type).get("arena_exp", 30))

func _show_clear_panel() -> String:
	var scene = load(Config.PATHS.CONFIRM_UI)
	if not scene: return "settle"
	var ui = scene.instantiate()
	add_child(ui)

	var soul_now : int = GameState.soul
	var can_afford : bool = soul_now >= ENTRY_COST_SURVIVAL
	var survival_soul_total : int = SOUL_SURVIVAL[0] + SOUL_SURVIVAL[1] + SOUL_SURVIVAL[2]
	var retreat_fee : int = RETREAT_FEE_AFTER_STREAK_4

	var msg : String = "4 连胜达成！\n\n已赚：+%d 魂  已付：-%d 魂\n" % [_earned_soul, _total_paid]
	msg += "当前魂：%d\n\n撤离：结算（-%d 魂手续费）\n" % [soul_now, retreat_fee]
	msg += "生存：付 %d 魂，3 连 Boss\n通过后本局再 +%d 魂\n" % [ENTRY_COST_SURVIVAL, survival_soul_total]
	if not can_afford: msg += "\n⚠ 魂不足（需 %d）" % ENTRY_COST_SURVIVAL

	var holder := {"value": ""}
	if can_afford:
		ui.show_confirm(msg, "付 %d 魂进入" % ENTRY_COST_SURVIVAL, "撤离（-%d 魂）" % retreat_fee,
			func(): holder["value"] = "survival", func(): holder["value"] = "settle", true, 8)
	else:
		ui.show_confirm(msg, "撤离（-%d 魂）" % retreat_fee, "", func(): holder["value"] = "settle", func(): pass, false, 8)

	while is_instance_valid(ui) and holder["value"] == "":
		await get_tree().process_frame
	await get_tree().process_frame

	if holder["value"] == "survival":
		_pay_soul(ENTRY_COST_SURVIVAL)
		SaveManager.auto_save()
	return holder["value"]

func _show_summary(success: bool, reason: String, skip_music: bool = false):
	AnalyticsLogger.record_arena_result(reason, success)
	if not skip_music:
		if success: MusicManager.play_victory_music()
		else: MusicManager.play_defeat_music()

	if success and reason in ["撤离", "生存通过"]: GameState.arena_clear_count += 1
	if success and reason == "生存通过": GameState.arena_survival_clear += 1
	if _phase == Phase.SURVIVAL:
		GameState.arena_survival_best = maxi(GameState.arena_survival_best, _survival_round)

	GameState.arena_total_crystals += _earned_soul
	SaveManager.auto_save()

	var summary = Globals.get_reward_summary()
	if not summary:
		_return_to_idle()
		return

	var net_gain : int = _get_net_gain()
	var items : Array = []

	if _earned_soul > 0:
		var i1 := ItemData.new(); i1.id = "arena_earned"; i1.name = "本局已赚 +%d 魂" % _earned_soul; items.append(i1)
	if _total_paid > 0:
		var i2 := ItemData.new(); i2.id = "arena_paid"; i2.name = "参与费 -%d 魂" % _total_paid; items.append(i2)
	if _retreat_fee > 0:
		var i3 := ItemData.new(); i3.id = "arena_fee"; i3.name = "撤离手续费 -%d 魂" % _retreat_fee; items.append(i3)

	var tail_hint : String = ""
	match reason:
		"及时止损": tail_hint = "✅ 明智撤退，零损失"
		"撤离": tail_hint = "已提前离场，扣手续费 %d 魂" % _retreat_fee
		"生存通过": tail_hint = "★ 生存全通，硬核 Build 验证成功"
		"失败": tail_hint = "再来一次，试试不同 Build"
		"放弃": tail_hint = "已放弃本局，本局收益保留"
	if tail_hint != "":
		var hint_item := ItemData.new(); hint_item.id = "arena_hint"; hint_item.name = tail_hint; items.append(hint_item)

	var title : String = "斗技场 · %s（净 %+d 魂）" % [reason, net_gain]
	summary.setup_reward(0, net_gain, items, true, title)
	summary.open()
	await summary.confirmed
	summary.close()

	if not is_inside_tree(): return
	if success and reason in ["撤离", "生存通过"]:
		await _open_talent_unlock()
		if not is_inside_tree(): return
	_return_to_idle()

func _return_to_idle():
	if not is_inside_tree(): return
	_phase = Phase.IDLE
	_current_player_data = null
	_arena_passives = [null, null, null, null]
	_earned_soul = 0
	_total_paid = 0
	_retreat_fee = 0
	_restore_arena_music()
	_build_unit_list()
	_refresh_center_panel()
	_refresh_streak_label()

func _restore_arena_music():
	if MusicManager.config and MusicManager.config.arena_music:
		MusicManager.play_arena_music()

func _add_talent_exp_to_all(exp_gain: int) -> Array:
	var results : Array = []
	if not _current_player_data: return results
	var unit_name : String = _current_player_data.unit_name

	for inst in _current_player_data.talent_slots:
		if not inst or not inst.is_active: continue
		var r : Dictionary = _add_one_talent_exp(unit_name, inst.talent_id, exp_gain)
		if not r.is_empty(): results.append(r)

	if _current_player_data.advanced_talent_id != "":
		var r2 : Dictionary = _add_one_talent_exp(unit_name, _current_player_data.advanced_talent_id, exp_gain)
		if not r2.is_empty(): results.append(r2)
	return results

func _open_talent_unlock():
	var remaining : int = 0
	for tid in TalentManager.get_all_talent_ids():
		if tid not in Globals.unlocked_talents: remaining += 1
	if remaining == 0: return
	if not ResourceLoader.exists(Config.PATHS.TALENT_UNLOCK_UI): return

	var scene = load(Config.PATHS.TALENT_UNLOCK_UI)
	var ui = scene.instantiate()
	add_child(ui)
	await ui.closed

func _add_one_talent_exp(unit_name: String, tid: String, exp_gain: int) -> Dictionary:
	var old_lv : int = TalentManager.get_talent_level(unit_name, tid)
	var old_in : int = TalentManager.get_talent_exp_in_level(unit_name, tid)
	var old_need : int = TalentManager.get_level_required_exp(unit_name, tid)
	var actual : int = TalentManager.add_talent_exp(unit_name, tid, exp_gain)
	if actual <= 0: return {}
	return {
		"talent_id": tid, "exp_gain": actual, "old_level": old_lv, "old_in": old_in, "old_need": old_need,
		"new_level": TalentManager.get_talent_level(unit_name, tid),
		"new_in": TalentManager.get_talent_exp_in_level(unit_name, tid),
		"new_need": TalentManager.get_level_required_exp(unit_name, tid),
	}

func _open_hero_shrine():
	if not _current_player_data: return
	if _current_player_data.advanced_class != "": return
	var hero_shrine_scene = load(Config.PATHS.HERO_SHRINE_UI)
	if not hero_shrine_scene: return
	var hero_shrine = hero_shrine_scene.instantiate()
	add_child(hero_shrine)
	hero_shrine.setup_arena(self, _current_player_data)
	await hero_shrine.closed

func _on_back_pressed():
	if _phase != Phase.IDLE:
		_show_hint("挑战中无法退出")
		return
	if MusicManager.config and MusicManager.config.camp_music:
		MusicManager.play_music(MusicManager.config.camp_music)
	closed.emit()
	queue_free()

## ★ v6.35（A-B1）：build 觉醒仪式反馈（竞技场版，无世界坐标，用 hint_label + 震屏）
func _on_build_awakened_arena(unit_data, school: String, new_level: int, color: Color) -> void:
	if not is_inside_tree():
		return
	var tag := "觉醒" if new_level <= 1 else "Lv%d 质变" % new_level
	var uname := str(unit_data.display_name) if unit_data != null and str(unit_data.display_name) != "" else "单位"
	if hint_label:
		hint_label.text = "★ %s · %s %s！" % [uname, school, tag]
		hint_label.add_theme_color_override("font_color", color)
		# 2 秒后恢复默认 hint
		await get_tree().create_timer(2.0, true, false, true).timeout
		if is_instance_valid(hint_label) and is_inside_tree():
			_refresh_hint_label()
	SignalBus.request_screen_shake.emit(0.25, 5.0, Vector2.ZERO)


## 提示文字移到右上角不占布局；标题栏移出被收窄的 VBox、相对整个画面全宽居中
func _reposition_hint_label():
	var panel : Control = get_node_or_null("Panel")
	var vbox : Control = get_node_or_null("Panel/VBox")
	var title_bar : HBoxContainer = get_node_or_null("Panel/VBox/TitleBar")
	if not panel or not vbox or not title_bar: return

	# 提示文字锚到右上角，避免挤偏标题
	if hint_label and hint_label.get_parent() == title_bar:
		title_bar.remove_child(hint_label)
		panel.add_child(hint_label)
		hint_label.anchor_left = 1.0
		hint_label.anchor_right = 1.0
		hint_label.anchor_top = 0.0
		hint_label.anchor_bottom = 0.0
		hint_label.offset_left = -136.0
		hint_label.offset_right = -8.0
		hint_label.offset_top = 7.0
		hint_label.offset_bottom = 17.0
		hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# TitleBar 必须留在 VBox 里占独立一行，否则中部内容会顶到画面顶部与标题重叠。
	# 但 VBox 为右侧面板收窄了 120px，标题在其中居中会偏左，
	# 所以只把 TitleLabel 单独挂到 Panel 下全宽锚定居中，TitleBar 留作高度占位。
	title_bar.custom_minimum_size = Vector2(0, 18)
	var title_label : Label = title_bar.get_node_or_null("TitleLabel")
	if title_label:
		title_bar.remove_child(title_label)
		panel.add_child(title_label)
		title_label.anchor_left = 0.0
		title_label.anchor_right = 1.0
		title_label.anchor_top = 0.0
		title_label.anchor_bottom = 0.0
		title_label.offset_left = 8.0
		title_label.offset_right = -8.0
		title_label.offset_top = 6.0
		title_label.offset_bottom = 22.0
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _refresh_hint_label():
	if hint_label:
		hint_label.text = "免费入场 · %d 胜通关 · 生存 %d 魂入场" % [CLEAR_TARGET, ENTRY_COST_SURVIVAL]

func _build_unit_list():
	for child in unit_list.get_children():
		unit_list.remove_child(child)
		child.queue_free()

	var all_units : Array = UnitDataManager.get_all_unit_ids()
	var unlocked_list : Array = []
	for unit_type in all_units:
		if Globals.is_unit_unlocked(unit_type):
			unlocked_list.append(unit_type)

	for unit_type in unlocked_list:
		var hbox := HBoxContainer.new()
		hbox.custom_minimum_size = Vector2(0, 56) # 加大高度
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var btn = UnitDataManager.create_unit_avatar_button(unit_type, Vector2(54, 54), Vector2(48, 48))
		btn.toggle_mode = true
		btn.set_meta("unit_type", unit_type)
		
		var is_selected = _current_player_data and _current_player_data.unit_name == unit_type
		btn.button_pressed = is_selected
		btn.modulate = Color.WHITE if is_selected else Color(0.4, 0.4, 0.4, 1)
		
		UnitDataManager.bind_unit_icon_hover(btn, unit_type, info_panel, self, _on_unit_selected.bind(unit_type))
		
		hbox.add_child(btn)
		var spacer = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(spacer)
		
		unit_list.add_child(hbox)

	if unlocked_list.size() > 0 and not _current_player_data: _on_unit_selected(unlocked_list[0])
	elif unlocked_list.is_empty():
		_current_player_data = null
		_refresh_center_panel()

func _on_icon_hover_entered(unit_id: String, panel: Control):
	if _phase != Phase.IDLE: return
	_hover_exit_serial += 1
	_info_ref_unit_type = unit_id
	_last_hover_unit = unit_id
	if panel: panel.set_unit(unit_id)

func _on_icon_hover_exited(panel: Control):
	if _phase != Phase.IDLE: return
	_info_ref_unit_type = ""
	_hover_exit_serial += 1
	var current_serial = _hover_exit_serial
	
	await get_tree().create_timer(0.1).timeout
	if current_serial == _hover_exit_serial and panel:
		if _last_hover_unit != "":
			panel.set_unit(_last_hover_unit)
		elif _current_player_data:
			panel.set_unit(_current_player_data.unit_name)

func _on_unit_selected(unit_type: String):
	if _phase != Phase.IDLE: return
	_current_player_data = UnitDataManager.create_unit_data(unit_type)
	_current_player_data.hit_points = _current_player_data.max_hp
	for child in unit_list.get_children():
		if child.get_child_count() > 0 and child.get_child(0) is Button:
			var btn = child.get_child(0)
			var ut = btn.get_meta("unit_type", "")
			btn.modulate = Color.WHITE if ut == unit_type else Color(0.4, 0.4, 0.4, 1)
			btn.button_pressed = (ut == unit_type)
	_refresh_center_panel()

func _refresh_center_panel():
	# ★ 中部区域显示当前选中单位的 idle 动画（32×32，与出战单位选择界面同尺寸）
	if unit_icon_center:
		for c in unit_icon_center.get_children():
			unit_icon_center.remove_child(c)
			c.queue_free()
		if _current_player_data:
			var icon := UnitDataManager.create_idle_texture_rect(_current_player_data.unit_name, Vector2(32, 32))
			unit_icon_center.add_child(icon)

	if not _current_player_data:
		if info_panel: info_panel.clear_info()
		return
	if info_panel: info_panel.set_unit(_current_player_data.unit_name)

func _refresh_streak_label():
	var gold_hint : String = "（退出失效）"
	if _phase == Phase.IDLE:
		streak_label.text = "通关次数：%d\n当前魂：%d" % [
			GameState.arena_clear_count, GameState.soul
		]
	elif _phase == Phase.SURVIVAL:
		streak_label.text = "金币：%d %s\n生存：%d / %d\n本局净：%+d 魂" % [_arena_gold, gold_hint, _survival_round, SURVIVAL_ROUNDS, _get_net_gain()]
	else:
		var next_type : String = "普通"
		if _streak == 2: next_type = "★ 小Boss（付 %d 魂）" % ENTRY_COST_MINI_BOSS
		elif _streak == 3: next_type = "★ 精英"
		streak_label.text = "金币：%d %s\n进度：%d / %d\n下一战：%s\n本局净：%+d 魂" % [_arena_gold, gold_hint, _streak, CLEAR_TARGET, next_type, _get_net_gain()]

func _get_net_gain() -> int:
	return _earned_soul - _total_paid - _retreat_fee


func _sync_advanced_class_to_gamestate(src_unit: UnitData):
	if src_unit == null: return
	print("[HeroShrine][DEBUG] _sync_advanced_class_to_gamestate src=%s/%s class=%s talent=%s" % [
		src_unit.unit_name, src_unit.display_name,
		src_unit.advanced_class, src_unit.advanced_talent_id])

	for i in range(GameState.party.size()):
		var u : UnitData = GameState.party[i]
		if u.unit_name == src_unit.unit_name and u.display_name == src_unit.display_name:
			u.advanced_class = src_unit.advanced_class
			u.advanced_talent_id = src_unit.advanced_talent_id
			u.advanced_talent_inst = src_unit.advanced_talent_inst
			u.override_sprite_path = src_unit.override_sprite_path
			u.max_hp = src_unit.max_hp
			u.strength = src_unit.strength
			u.dexterity = src_unit.dexterity
			u.intelligence = src_unit.intelligence
			u.faith = src_unit.faith
			u.move_range = src_unit.move_range

			u.tags.clear()
			for t in src_unit.tags:
				u.tags.append(t)
			return
