class_name VictoryHandler
extends Node

var _bf : Node2D

var RARE_DROP_CHANCE : Dictionary = {
	MapNode.NodeType.NORMAL: 0.05,
	MapNode.NodeType.ELITE: 0.25,
	MapNode.NodeType.BOSS: 0.80,
}

var _battle_start_hp : Dictionary = {}


func _init(bf: Node2D):
	_bf = bf
	var cfg : Dictionary = GameConfigManager.get_value("combat_config.json", "rare_drop_chance", {})
	if cfg.has("NORMAL"): RARE_DROP_CHANCE[MapNode.NodeType.NORMAL] = float(cfg["NORMAL"])
	if cfg.has("ELITE"): RARE_DROP_CHANCE[MapNode.NodeType.ELITE] = float(cfg["ELITE"])
	if cfg.has("BOSS"): RARE_DROP_CHANCE[MapNode.NodeType.BOSS] = float(cfg["BOSS"])


## ★ v6.60：等待所有"胜利表演"收尾后再弹面板，并留一段缓冲避免节奏太快。
##   背景：v6.57 击杀即判胜把胜利信号提前到 HP 归零帧末，此时攻击链
##   （Boss 死亡对话 → 死亡动画 → 击杀升级跳字）才刚要开始。若只看当时的标志，
##   它们全是 false，面板会在表演开始前就弹出。
##   所以：先等 2 帧让表演启动并置位，再循环等所有标志清空，最后留缓冲。
const VICTORY_SETTLE_BUFFER : float = 0.4   ## 表演全结束后的额外停顿（真实时间，不受倍速）
const VICTORY_SETTLE_TIMEOUT_MS : int = 8000

func _wait_for_all_show_performances() -> void:
	# 1) 等 2 帧：攻击链协程从这里开始跑，对话/升级标志会在此时置位
	for _i in range(2):
		await get_tree().process_frame
	# 2) 循环等所有表演收尾（含整条攻击链 is_performing_action、死亡动画、对话、升级、淡入淡出）
	var start := Time.get_ticks_msec()
	while Globals.is_performing_action or Globals.is_dialogue_active \
			or Globals.is_item_get_popup_active or Globals.level_up_performing_count > 0 \
			or Globals.is_fading:
		if Time.get_ticks_msec() - start > VICTORY_SETTLE_TIMEOUT_MS:
			push_warning("VictoryHandler: 等待胜利表演超时(%dms)，强制继续" % VICTORY_SETTLE_TIMEOUT_MS)
			break
		await get_tree().process_frame
	# 3) 缓冲：让最后一个表演有呼吸感，节奏不那么急
	await get_tree().create_timer(VICTORY_SETTLE_BUFFER, true, false, true).timeout


func record_battle_start_hp():
	_battle_start_hp.clear()
	for u in UnitManager.unit_list:
		if u.unit_stats.team_id == 0:
			_battle_start_hp[u.unit_stats.unit_name] = u.hit_points


func _compute_rating() -> String:
	var alive : int = 0
	var total_start : int = _battle_start_hp.size()
	for u in UnitManager.unit_list:
		if u.unit_stats.team_id == 0 and u.hit_points > 0:
			alive += 1

	var alive_ratio : float = float(alive) / float(maxi(total_start, 1))

	var hp_loss_ratio : float = 0.0
	for u in UnitManager.unit_list:
		if u.unit_stats.team_id != 0:
			continue
		var start_hp : int = _battle_start_hp.get(u.unit_stats.unit_name, u.unit_stats.max_hp)
		if start_hp <= 0:
			continue
		hp_loss_ratio += float(start_hp - u.hit_points) / float(start_hp)
	if total_start > 0:
		hp_loss_ratio /= float(total_start)

	var turns : int = Globals.current_battle_turn
	var wave_mult : int = 1
	if GameState.current_map_data:
		wave_mult = maxi(1, GameState.current_map_data.max_waves)
	var turn_score : float = clampf(1.0 - float(turns) / (20.0 * float(wave_mult)), 0.0, 1.0)

	var obj_type : int = MapData.ObjectiveType.ANNIHILATE
	if ObjectiveManager != null:
		obj_type = ObjectiveManager.get_objective_type()

	var score : float = 0.0
	match obj_type:
		MapData.ObjectiveType.CAPTURE:
			var hold_turns : int = 3
			if ObjectiveManager != null:
				# ★ 先把 autoload 方法调用的结果存入类型化局部变量，再传给 maxi。
				#   直接把无 class_name 的 autoload 方法调用作为内置函数实参，
				#   Godot 全局类解析阶段无法推断其返回类型，会报
				#   "Could not parse global class VictoryHandler"（错位报到调用处）。
				var raw_hold_turns : int = ObjectiveManager.get_capture_hold_turns()
				hold_turns = maxi(1, raw_hold_turns)
			var extra_turns : int = maxi(0, turns - hold_turns)
			var hold_score : float = clampf(1.0 - float(extra_turns) / 15.0, 0.0, 1.0)
			score = alive_ratio * 0.2 + (1.0 - hp_loss_ratio) * 0.2 + hold_score * 0.6
		MapData.ObjectiveType.FLAG:
			score = alive_ratio * 0.15 + (1.0 - hp_loss_ratio) * 0.15 + turn_score * 0.7
		MapData.ObjectiveType.ASSAULT:
			score = alive_ratio * 0.15 + (1.0 - hp_loss_ratio) * 0.15 + turn_score * 0.7
		_:
			score = alive_ratio * 0.4 + (1.0 - hp_loss_ratio) * 0.4 + turn_score * 0.2

	if score >= 0.9: return "S"
	if score >= 0.75: return "A"
	if score >= 0.55: return "B"
	return "C"


func _compute_rating_soul_bonus(rating: String) -> int:
	var cfg : Dictionary = GameConfigManager.get_value("economy_config.json", "rating_soul_bonus", {})
	if cfg.is_empty():
		return 0
	return int(cfg.get(rating, 0))


func on_request_show_victory(winning_team: int) -> void:
	if _bf and _bf.has_method("disable_auto_battle"):
		_bf.disable_auto_battle()
	else:
		Globals.is_auto_battle = false
	# ★ v6.40：战斗一结束就清空对话保存的战场曲。必须在 _wait_for_ui_clear 之前——
	#   Boss 死亡对话把 is_dialogue_active 置 false 后会先 resume_saved()（延时后播回 boss 曲），
	#   胜利处理若等它返回才清就晚了，胜利/失败曲会被覆盖。
	MusicManager.clear_saved()

	print("=== _on_request_show_victory 被调用, _victory_processed: ", _bf._victory_processed)
	await _bf._wait_for_ui_clear()
	# ★ v6.60：等所有胜利表演（Boss 死亡对话/死亡动画/击杀升级跳字）收尾 + 缓冲
	await _wait_for_all_show_performances()

	if _bf._victory_processed:
		print("胜利已处理，跳过重复调用")
		return
	_bf._victory_processed = true
	print("胜利处理开始")

	var tree = get_tree()
	if not tree:
		print("错误：无法获取场景树，无法处理胜利")
		_bf._victory_processed = false
		return

	if is_instance_valid(_bf.movement_animator):
		_bf.movement_animator.cancel_movement()
	if is_instance_valid(_bf.camera_controller):
		_bf.camera_controller.cancel_smooth_move()
	if is_instance_valid(_bf.highlight_manager):
		_bf.highlight_manager.clear_highlight()
	_bf._cursor_controller.clear_attack_indicator()
	TurnManager.clear_ai_state()

	if is_instance_valid(_bf.menu_blocker):
		_bf.menu_blocker.visible = false
	if is_instance_valid(_bf.info_panel):
		PanelRevealer.hide_panel(_bf.info_panel)
	if is_instance_valid(_bf.setting_panel):
		PanelRevealer.hide_panel(_bf.setting_panel)
	if is_instance_valid(_bf.team_view_panel):
		PanelRevealer.hide_panel(_bf.team_view_panel)
	if is_instance_valid(_bf.setting_menu_panel):
		PanelRevealer.hide_panel(_bf.setting_menu_panel)

	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_highlight_cells = {}
	InputManager.current_move_attack_targets = {}

	var is_win = (winning_team == 0)
	var is_last = LevelManager.is_last_level()

	var is_boss = (_bf.current_node_type == MapNode.NodeType.BOSS)
	if not is_boss and GameState.current_map_data:
		is_boss = (GameState.current_map_data.node_type == MapNode.NodeType.BOSS)
	print("is_boss 判断结果：", is_boss, " current_node_type=", _bf.current_node_type)

	var player_units = []
	for unit in UnitManager.unit_list:
		if unit.unit_stats.team_id == 0 and unit.hit_points > 0:
			# 活着的单位战后直接满血
			unit.hit_points = unit.unit_stats.max_hp
			unit.update_hp_label()
			player_units.append(unit)

	# ★ v5.0：接收阵亡单位装备回收统计（含熔铸防具）
	# ★ v7.49：胜利时战死单位立即复活（装备仍回收到待领取区），英灵殿不再复活战死单位
	var sync_stats : Dictionary = GameState.sync_units_from_battlefield(player_units, is_win, _battle_start_hp)
	var reclaimed_count : int = int(sync_stats.get("reclaimed_count", 0))
	var revived_count : int = int(sync_stats.get("revived_count", 0))
	if revived_count > 0:
		SignalBus.request_hint_override.emit(
			"★ %d 名战死单位在胜利后复活（装备已回收到待领取区）" % revived_count, 3.5)
	elif reclaimed_count > 0:
		SignalBus.request_hint_override.emit(
			"★ 阵亡单位回收了 %d 件防具到待领取区（含熔铸防具，可在装备配置界面处理）" % reclaimed_count,
			3.5)
	# ★ v7.49：复活状态立即落盘，避免中途退出回退到战死状态
	if revived_count > 0:
		SaveManager.auto_save()

	if Globals.is_map_mode:
		print("当前地图节点类型: ", _bf.current_node_type, " 是否为BOSS: ", is_boss)

		if is_win:
			# ★ v7.48：胜利判定一出就立刻标记节点完成并落盘。
			#   胜利面板、结算、防具抽取里都有 auto_save；若等玩家点完所有 UI 才标记，
			#   中途关游戏会存下"节点未完成"的档，重开就要重打。
			if GameState.current_node_key != "":
				GameState.visited_nodes[GameState.current_node_key] = true
				GameState.current_node_key = ""
				SaveManager.auto_save()

			var is_non_combat_node = _bf.current_node_type in [
				MapNode.NodeType.TREASURE,
				MapNode.NodeType.FORGE,
			]

			if not is_non_combat_node:
				var mult : float = 1.0
				if GameState.current_map_data != null:
					mult = maxf(1.0, GameState.current_map_data.reward_multiplier)

				var reward = EconomyManager.get_battle_reward(_bf.current_node_type, is_boss)
				var gold_gain = int(round(float(reward.gold) * mult))
				var soul_gain = int(round(float(reward.get("soul", 0)) * mult))

				print("--- 奖励配置（倍率 %.2f）---" % mult)
				print("gold_gain: ", gold_gain)
				print("soul_gain: ", soul_gain)

				GameState.current_reward_gold = gold_gain
				GameState.current_reward_soul = soul_gain
				GameState.current_reward_materials = {}

				EconomyManager.add_temp_gold(gold_gain)
				GameState.soul += soul_gain

				# ★ v5.16：地图进度 +1（跨局累计通关节点），驱动天赋/遗物进度解锁
				ProgressUnlockManager.advance(true)

				# ★ v5.0：魂火不再兑现，仅持久化当前值（跨战斗保留）
				GameState.soul_fire_current = SoulFireManager.current

				# ★ v6.61：战后不再发经验——经验唯一来源是击杀（见 5.7）。
				#   旧 battle_exp_reward 按人头发的额外经验已移除。

				# ★ v6：战后不再直接掉落防具。防具改为战后金币 roll（ArmorRollUI）。
				GameState.current_reward_rare_datas.clear()

				if is_win and mult > 1.0:
					AnalyticsLogger.record_high_reward_win()

				# ★ v7.48：资源入账后立即落盘，胜利面板/抽取界面中途退出不丢奖励
				SaveManager.auto_save()
				print("--- 资源累加完成 ---")
				print("temp_gold: ", GameState.temp_gold)
				print("soul: ", GameState.soul)
			else:
				print("非战斗地图，不累加资源")
				GameState.current_reward_gold = 0
				GameState.current_reward_soul = 0
				GameState.current_reward_materials = {}

		if is_win and is_boss:
			GameState.should_advance_day = true

		SignalBus.battle_completed.emit(winning_team, is_boss)

		if is_win:
			if is_last:
				MusicManager.play_win_game_music()
			else:
				MusicManager.play_victory_music()
		else:
			MusicManager.play_defeat_music()

		if is_instance_valid(_bf.ui_manager):
			if is_win:
				if is_last:
					_bf.ui_manager.show_victory("全部胜利！", "回到营地", on_map_victory_continue)
				else:
					_bf.ui_manager.show_victory("战斗胜利！", "继续旅程", on_map_victory_continue)
			else:
				_bf.ui_manager.show_victory("战斗失败", "重启旅程", on_map_defeat_gameover, true)
		else:
			if is_win:
				tree.change_scene_to_file(Config.PATHS.MAP_SCENE)
			else:
				GameState.reset_all()
				tree.change_scene_to_file(Config.PATHS.UNIT_SELECT_UI)
		return

	print("非地图模式（旧版流程）")
	if is_win and is_last:
		MusicManager.play_win_game_music()
	elif is_win:
		MusicManager.play_victory_music()
	else:
		MusicManager.play_defeat_music()

	if is_win:
		if is_last:
			_bf.ui_manager.show_victory("全部胜利", "回到营地", LevelManager.on_victory)
		else:
			_bf.ui_manager.show_victory("战斗胜利", "下一关", LevelManager.on_victory)
	else:
		_bf.ui_manager.show_victory("战斗失败", "回到营地", on_non_map_defeat, true)


func on_map_victory_continue() -> void:
	print("=== _on_map_victory_continue ===")
	print("reward_gold: ", GameState.current_reward_gold)
	print("reward_soul: ", GameState.current_reward_soul)
	print("reward_items: ", GameState.reward_items)
	print("current_node_key: ", GameState.current_node_key)
	print("current_node_type: ", _bf.current_node_type)

	# ★ 胜利后进入结算 / 防具 roll 前，确保本场战死单位已复活（v7.49 语义的最终兜底）。
	#   正常路径在 on_request_show_victory 的 sync_units_from_battlefield 里已复活；
	#   但某些边界（如 sync 时该单位恰好不在 player_units、或 is_dead 被战场层二次写入）
	#   会让 GameState.party 残留 is_dead=true → roll 界面 avatar 置灰、看起来仍是死亡。
	#   这里做幂等补齐：只改 is_dead / hit_points，不再回收装备（sync 已回收过，避免重复落袋）。
	var revived: int = 0
	for ud in GameState.party:
		if ud == null or not ud.is_dead:
			continue
		# 只复活"本场参战且开战存活"的单位；开战即阵亡 / 献祭单位保持死亡（英灵殿职责）
		var start_hp: int = int(_battle_start_hp.get(ud.unit_name, 0))
		if start_hp <= 0:
			continue
		ud.is_dead = false
		ud.hit_points = ud.max_hp
		revived += 1
	if revived > 0:
		print("[VictoryHandler] roll 前兜底复活 %d 名战死单位" % revived)
		SaveManager.auto_save()

	# ★ v7.48：胜利确认后立刻把当前节点标记为已完成并落盘。
	#   下方结算界面 / 防具抽取 / 遗物三选一 / 英灵殿里都有 auto_save，
	#   若等到本函数末尾才标记 visited，中途关游戏会存下"节点未完成"的档，
	#   重开后就要重打已经打过的关卡。末尾那段标记对这里做了幂等兜底。
	if GameState.current_node_key != "":
		GameState.visited_nodes[GameState.current_node_key] = true
		GameState.current_node_key = ""
		SaveManager.auto_save()

	var reward_gold = GameState.current_reward_gold
	var reward_soul = GameState.current_reward_soul
	var rating : String = _compute_rating()

	var rating_soul_bonus : int = _compute_rating_soul_bonus(rating)
	if rating_soul_bonus > 0:
		GameState.soul += rating_soul_bonus
		reward_soul += rating_soul_bonus
	print("[评级] %s（额外 +%d 魂，来自 economy_config.rating_soul_bonus）" % [
		rating, rating_soul_bonus])

	var reward_item_datas: Array = []
	for item_id in GameState.reward_items:
		var data = ItemManager.get_item_data(item_id)
		if data:
			reward_item_datas.append(data)
		else:
			var relic_data = RelicManager.get_relic_data(item_id)
			if not relic_data.is_empty():
				var virtual_data = ItemData.new()
				virtual_data.id = item_id
				virtual_data.name = relic_data.get("name", "未知遗物")
				var icon_path = relic_data.get("icon", "")
				if icon_path != "" and ResourceLoader.exists(icon_path):
					virtual_data.icon = load(icon_path)
				reward_item_datas.append(virtual_data)

	for rare_data in GameState.current_reward_rare_datas:
		if rare_data:
			reward_item_datas.append(rare_data)
			print("添加稀有掉落显示: ", rare_data.name)

	var rating_item := ItemData.new()
	rating_item.id = "rating"
	rating_item.name = "评级：%s" % rating
	if rating_soul_bonus > 0:
		rating_item.name += "（+%d 魂）" % rating_soul_bonus
	rating_item.description = ""
	reward_item_datas.append(rating_item)

	var all_relic_ids : Array = []
	if GameState.current_map_data and GameState.current_map_data.unlock_relics:
		all_relic_ids.append_array(GameState.current_map_data.unlock_relics)
	if GameState.current_node_unlock_relics:
		all_relic_ids.append_array(GameState.current_node_unlock_relics)

	if not all_relic_ids.is_empty():
		var seen : Dictionary = {}
		var unique_relics : Array = []
		for rid in all_relic_ids:
			if rid is String and rid != "" and not seen.has(rid):
				seen[rid] = true
				unique_relics.append(rid)

		var newly : Array = []
		for rid in unique_relics:
			if not RelicManager.is_relic_unlocked(rid):
				newly.append(rid)

		RelicManager.unlock_relics_by_ids(unique_relics)

		for rid in newly:
			var rd : Dictionary = RelicManager.get_relic_data(rid)
			var virtual_data := ItemData.new()
			virtual_data.id = "unlock_relic_" + rid
			virtual_data.name = "★ 新遗物：" + rd.get("name", rid)
			virtual_data.description = rd.get("description", "")
			var icon_res = rd.get("icon", null)
			if icon_res is Texture2D:
				virtual_data.icon = icon_res
			elif icon_res is String and icon_res != "" and ResourceLoader.exists(icon_res):
				virtual_data.icon = load(icon_res)
			reward_item_datas.append(virtual_data)

	GameState.current_node_unlock_relics.clear()

	var map_unlock_ids : Array = []
	if GameState.current_map_data and GameState.current_map_data.unlock_units:
		map_unlock_ids.append_array(GameState.current_map_data.unlock_units)
	if GameState.current_node_unlock_units:
		map_unlock_ids.append_array(GameState.current_node_unlock_units)

	if not map_unlock_ids.is_empty():
		var seen_u : Dictionary = {}
		var unique_map_unlock : Array = []
		for uid in map_unlock_ids:
			if uid is String and uid != "" and not seen_u.has(uid):
				seen_u[uid] = true
				unique_map_unlock.append(uid)

		var resolved : Array = Globals.resolve_map_unlock_units(unique_map_unlock)
		var newly_units : Array = []
		for uid in resolved:
			if not Globals.is_unit_unlocked(uid) and not Globals.is_unit_eligible(uid):
				newly_units.append(uid)
		for uid in resolved:
			Globals.make_unit_eligible(uid)
		for uid in newly_units:
			var display : String = UnitDataManager.get_display_name(uid)
			var virtual_data := ItemData.new()
			virtual_data.id = "unlock_unit_" + uid
			virtual_data.name = "★ 新残魂资格：" + display
			virtual_data.description = "可在守火者「唤醒残魂」中花魂解锁"
			reward_item_datas.append(virtual_data)
		if not newly_units.is_empty():
			print("[Battlefield] 本节点新增 %d 个残魂资格" % newly_units.size())

	GameState.current_node_unlock_units.clear()

	var has_reward = (reward_gold > 0 or reward_soul > 0 or not reward_item_datas.is_empty())

	var is_boss = (_bf.current_node_type == MapNode.NodeType.BOSS)
	if not is_boss and GameState.current_map_data:
		is_boss = (GameState.current_map_data.node_type == MapNode.NodeType.BOSS)

	var is_last_day = (GameState.current_day >= 3)
	print("is_boss=", is_boss, " is_last_day=", is_last_day, " has_reward=", has_reward)

	var need_ui_block = has_reward or is_boss
	if need_ui_block:
		_bf._is_reward_ui_active = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_bf.cursor.visible = false

	var summary = null
	if has_reward:
		print("有奖励，弹出结算界面")
		summary = Globals.get_reward_summary()
		if summary:
			summary.setup_reward(reward_gold, reward_soul, reward_item_datas, false, "关卡结算")
			summary.open()
			await summary.confirmed
			print("结算界面已确认，summary 保持可见")
		else:
			push_error("Battlefield: 无法获取 RewardSummaryUI 实例")

	# ★ v6：普通 / 精英战后弹出防具 roll（金币抽取）；BOSS 战改走遗物三选一，不抽防具
	if not is_boss and has_reward:
		var armor_roll_scene = load(Config.PATHS.ARMOR_ROLL_UI)
		if armor_roll_scene:
			var armor_roll = armor_roll_scene.instantiate()
			_bf.add_child(armor_roll)
			await armor_roll.closed
			print("防具抽取结束")

	if is_boss:
		GameState.should_advance_day = true
		print("Boss 胜利，设置 should_advance_day = true")

		var relics_to_unlock : Array = []
		match GameState.current_day:
			1: relics_to_unlock = ["relic_attack", "relic_defense", "relic_health"]
			2: relics_to_unlock = ["relic_strength", "relic_faith"]
			3: relics_to_unlock = ["relic_phoenix"]
		for rid in relics_to_unlock:
			if not RelicManager.is_relic_unlocked(rid):
				RelicManager.unlock_relic(rid)
				print("[VictoryHandler] Day%d BOSS 解锁遗物：%s" % [GameState.current_day, rid])

		if is_last_day:
			print("第三天最终Boss，跳过遗物三选一和英灵殿")
		else:
			print("弹出遗物三选一，叠加在结算之上")
			var relic_select_scene = load(Config.PATHS.RELIC_SELECT_UI)
			var relic_select = relic_select_scene.instantiate()
			_bf.add_child(relic_select)

			var owned_ids = []
			for relic in GameState.get_relics_from_passives():
				owned_ids.append(relic.item_id)

			relic_select.setup_options(owned_ids)
			await relic_select.relic_selected
			print("遗物选择完成")

			print("弹出英灵殿")
			var hero_shrine_scene = load(Config.PATHS.HERO_SHRINE_UI)
			if hero_shrine_scene:
				var hero_shrine = hero_shrine_scene.instantiate()
				_bf.add_child(hero_shrine)
				hero_shrine.setup_map(1, false)   # ★ v7.29：boss 奖励英灵殿不显示献祭按钮
				await hero_shrine.closed
				print("英灵殿关闭")
			else:
				push_warning("HeroShrineUI 场景未找到")

	if summary:
		print("结算界面已关闭")

	if need_ui_block:
		_bf._is_reward_ui_active = false
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_bf.cursor.visible = true

	if GameState.current_node_key != "":
		GameState.visited_nodes[GameState.current_node_key] = true
		GameState.current_node_key = ""

	GameState.reward_items.clear()
	GameState.clear_current_reward()
	SaveManager.auto_save()

	print("切换场景到 MapScene")
	get_tree().change_scene_to_file(Config.PATHS.MAP_SCENE)


func execute_abandon_battle() -> void:
	Globals.is_transitioning = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _bf.cursor:
		_bf.cursor.visible = false

	GameState.current_node_key = ""
	Globals.is_performing_action = false
	TurnManager.is_game_over = true
	GameState.abandon_and_return_to_camp()


func on_map_defeat_gameover() -> void:
	execute_abandon_battle()


func on_non_map_defeat() -> void:
	execute_abandon_battle()


func on_retry_battle() -> void:
	if GameState.current_node_key != "":
		GameState.visited_nodes.erase(GameState.current_node_key)
		GameState.current_node_key = ""
	get_tree().change_scene_to_file(Config.PATHS.MAP_SCENE)


func roll_rare_drop_for_node(node_type: int) -> Array:
	var chance : float = RARE_DROP_CHANCE.get(node_type, 0.0)
	if randf() > chance:
		return []

	var pool : Array = []

	var owned_relics : Dictionary = {}
	for relic in GameState.get_relics_from_passives():
		owned_relics[relic.item_id] = true
	for rid in RelicManager.get_unlocked_relics():
		if owned_relics.has(rid):
			continue
		# ★ v8.x：老虎机遗物只在魂栈获取，不进稀有掉落遗物池
		if bool(RelicManager.get_relic_data(rid).get("slot_machine", false)):
			continue
		pool.append({"type": "relic", "id": rid})

	for iid in ItemManager.get_all_item_ids():
		var d : ItemData = ItemManager.get_item_data(iid)
		if d == null: continue
		if d.type != "armor": continue
		if d.quality != "epic" and d.quality != "legendary": continue
		if d.price <= 0: continue
		pool.append({"type": "armor", "id": iid})

	if pool.is_empty():
		return []

	var mult : float = 1.0
	if GameState.current_map_data != null:
		mult = maxf(1.0, GameState.current_map_data.reward_multiplier)
	var count : int = 2 if mult >= 2.0 else 1

	pool.shuffle()
	var result : Array = []
	for i in range(mini(count, pool.size())):
		result.append(pool[i])
	return result


func apply_rare_drop(drop : Dictionary) -> ItemData:
	var rtype : String = drop.get("type", "")
	var rid : String = drop.get("id", "")
	if rid == "":
		return null
	var virtual_data : ItemData = null

	match rtype:
		"relic":
			var rd : Dictionary = RelicManager.get_relic_data(rid)
			if rd.is_empty(): return null
			RelicManager.unlock_relic(rid)
			var inst := ItemInstance.new()
			inst.item_id = rid
			inst.count = 1
			if not GameState.add_relic_to_passive_slot(inst):
				print("[稀有掉落] 遗物 %s 解锁但未入槽（槽满）" % rid)
			virtual_data = ItemData.new()
			virtual_data.id = "rare_relic_" + rid
			virtual_data.name = "★ 遗物：" + rd.get("name", rid)
			virtual_data.description = rd.get("description", "")
			var icon_res2 = rd.get("icon", null)
			if icon_res2 is Texture2D:
				virtual_data.icon = icon_res2
			elif icon_res2 is String and icon_res2 != "" and ResourceLoader.exists(icon_res2):
				virtual_data.icon = load(icon_res2)

		"armor":
			var d : ItemData = ItemManager.get_item_data(rid)
			if not d: return null
			var inst2 : ItemInstance = ItemManager.create_instance_with_affixes(rid)
			if inst2 == null:
				inst2 = ItemInstance.new()
				inst2.item_id = rid
				inst2.count = 1
			GameState.pending_forge_rewards.append(inst2)
			virtual_data = ItemData.new()
			virtual_data.id = "rare_armor_" + rid
			virtual_data.name = "★ " + d.name
			virtual_data.description = d.description
			virtual_data.icon = d.icon
			virtual_data.quality = d.quality
			print("[稀有掉落] 防具 %s" % rid)

	return virtual_data
