class_name EquipmentConfigDrag
extends RefCounted

const Style = preload("res://function/script/equipmentconfig/EquipmentConfigStyle.gd")

var panel = null
var is_dragging : bool = false
var drag_source : Control = null 
var drag_meta : Dictionary = {}
var drag_preview : Control = null
var drag_grab_offset : Vector2 = Vector2.ZERO
var target_states : Dictionary = {}
var drag_start_mouse : Vector2 = Vector2.ZERO   # ★ v6.72u：区分点击与拖拽
var drag_moved : bool = false


func _init(p):
	panel = p


# ============================================================
#  启动拖拽
# ============================================================
func start_drag(btn: Control):
	drag_start_mouse = panel.get_global_mouse_position()
	drag_moved = false
	if btn is Button and btn.disabled: return
	# ★ v6.22：地图装备配置界面为纯查看页——禁止一切拖拽（防具/遗物/光环/技能/单位/丢弃）
	if panel.current_mode == panel.Mode.MAP: return
	# ★ v6.56：魂栈（熔铸）模式——只放行"拖拽单位入献祭熔铸槽"，其余一律不许起拖。
	#   从起点就拦，避免玩家能把遗物/防具/技能拖起来（视觉上像能操作）。
	if (panel.current_mode == panel.Mode.FORGE or panel._is_shop_rest_mode()):
		var st : String = btn.get_meta("slot_type", "")
		# ★ v6.62c：魂栈商店格子可拖起（拖到遗物槽购买）
		if panel.current_mode == panel.Mode.FORGE and st == "relic_shop_item":
			pass
		# ★ v6.59：魂栈遗物商店下，允许遗物槽起拖（拖到出售区卖钱）；熔铸已移至英灵殿
		elif panel.current_mode == panel.Mode.FORGE and st in ["passive_slot", "roll_relic_slot"]:
			if btn.get_meta("item_id", "") == "": return
		elif st != "unit_icon":
			return
	var slot_type : String = btn.get_meta("slot_type", "")

	if panel.current_mode == panel.Mode.DEPLOY and slot_type == "armor": return
	
	var item_id : String = btn.get_meta("item_id", "")
	var talent_id : String = btn.get_meta("talent_id", "")
	var refine_id : String = btn.get_meta("refine_id", "")
	var aura_id : String = btn.get_meta("aura_id", "") # ★ 新增获取光环ID
	
	if slot_type == "unit_icon":
		drag_source = btn
		drag_meta = {
			"slot_type": slot_type,
			"unit_idx": btn.get_meta("unit_idx", -1),
			"source_control": btn,
			"col_node": btn.get_parent()
		}
		var col : Control = drag_meta["col_node"]
		drag_grab_offset = panel.get_global_mouse_position() - col.global_position
		_begin_dragging()
		return

	if slot_type in ["aura_shop", "aura_equipped"]:
		drag_source = btn
		drag_meta = {
			"slot_type": slot_type,
			"aura_id": btn.get_meta("aura_id", ""),
			"aura_price": btn.get_meta("aura_price", 0),
			"source_control": btn,
		}
		var btn_rect2 : Rect2 = btn.get_global_rect()
		drag_grab_offset = panel.get_global_mouse_position() - btn_rect2.position
		_begin_dragging()
		return

	# ★ 核心修改：如果是被动槽（passive_slot），只要不是全空就允许拖拽
	if slot_type == "passive_slot":
		if item_id == "" and refine_id == "" and aura_id == "":
			return
	else:
		if slot_type == "library_talent" and talent_id == "": return
		if slot_type == "shop_item" and item_id == "": return
		if slot_type == "forge_slot" and item_id == "": return
		if slot_type == "armor" and item_id == "": return
		if slot_type == "pending_reward" and item_id == "": return

	drag_source = btn
	drag_meta = {
		"slot_type": slot_type,
		"unit_idx": btn.get_meta("unit_idx", -1),
		"slot_idx": btn.get_meta("slot_idx", -1),
		"item_id": item_id,
		"source_control": btn,
		"shop_index": btn.get_meta("shop_index", -1),
		"talent_id": talent_id,
		"passive_index": btn.get_meta("passive_index", -1),
		"roll_index": btn.get_meta("roll_index", -1),
		"shop_candidate_idx": btn.get_meta("shop_candidate_idx", -1),
		"is_roll_relic": btn.get_meta("slot_machine", false),
		"item_price": btn.get_meta("item_price", 0),
		"forge_slot_index": btn.get_meta("forge_slot_index", -1),
		"pending_idx": btn.get_meta("pending_idx", -1),
		"pending_src": btn.get_meta("pending_src", ""),
		"aura_id": aura_id, # ★ 存入 drag_meta
	}
	
	if slot_type == "shop_item":
		drag_meta["shop_direction"] = btn.get_meta("shop_direction", 0)
		
	if slot_type == "shop_item" and panel.shop_manager:
		var shop_idx : int = drag_meta["shop_index"]
		if shop_idx != -1:
			var items : Array = panel.shop_manager.get_shop_items()
			if shop_idx >= 0 and shop_idx < items.size():
				var entry : Variant = items[shop_idx]
				if entry != null:
					var entry_dict : Dictionary = entry
					drag_meta["item_data"] = entry_dict["item_data"]
					drag_meta["item_price"] = entry_dict["price"]
					
	var btn_rect3 : Rect2 = btn.get_global_rect()
	drag_grab_offset = panel.get_global_mouse_position() - btn_rect3.position
	_begin_dragging()


func _begin_dragging():
	if is_dragging: return
	is_dragging = true
	var btn : Control = drag_source
	if not btn: return
	
	var slot_type : String = drag_meta.get("slot_type", "")
	
	if slot_type == "unit_icon":
		var col : Control = drag_meta.get("col_node")
		var u_idx : int = drag_meta.get("unit_idx", -1)
		if col and u_idx >= 0 and u_idx < panel.party.size():
			drag_preview = panel._create_unit_column(u_idx, true)
			drag_preview.custom_minimum_size = col.size
			drag_preview.size = col.size
			
			var canvas : Node = panel.get_parent()
			if canvas and canvas is CanvasLayer: canvas.add_child(drag_preview)
			else: panel.add_child(drag_preview)
			
			btn.set_meta("_original_modulate", col.modulate)
			col.modulate = Color(1, 1, 1, 0.15)
	else:
		var btn_as_button := btn as Button
		if btn_as_button:
			drag_preview = Style.create_drag_preview(btn_as_button)
			# ★ v6.72s：图标类 preview 要以"图标中心"对齐鼠标抓取点。
			#   原来 grab_offset 按整按钮左上角算，而 preview 是居中的 20×20 图标，
			#   导致预览相对鼠标偏左上（商店格 36px 宽尤其明显）。
			if drag_preview:
				var ps : Vector2 = drag_preview.size
				if ps.x <= 0.0 or ps.y <= 0.0: ps = Vector2(20, 20)
				drag_grab_offset = ps / 2.0
			var canvas : Node = panel.get_parent()
			if canvas and canvas is CanvasLayer: canvas.add_child(drag_preview)
			else: panel.add_child(drag_preview)
			btn.set_meta("_original_modulate", btn.modulate)
			btn.modulate = Color(0.3, 0.3, 0.3, 1.0) 
	
	update_drag_preview()
	_update_targets_visuals()


func _restore_drag_source():
	if not is_instance_valid(drag_source): return
	
	if slot_type_is_unit_icon():
		var col : Control = drag_meta.get("col_node")
		if is_instance_valid(col):
			col.modulate = Color(1, 1, 1, 1)
	else:
		if drag_source.has_meta("_original_modulate"):
			drag_source.modulate = drag_source.get_meta("_original_modulate")
			drag_source.remove_meta("_original_modulate")


func slot_type_is_unit_icon() -> bool:
	return drag_meta.get("slot_type", "") == "unit_icon"


func end_drag():
	if not is_dragging: return
	# ★ v6.72u：纯点击（未拖动）商店格不播放取消音效/失败提示——
	#   购买由按钮 pressed(_on_buy) 处理；这里若也提示会与正常购买冲突。
	var _was_click_not_drag : bool = (not drag_moved) and drag_meta.get("slot_type", "") in ["shop_item", "relic_shop_item"]
	if panel._has_active_confirm_ui():
		if drag_preview: drag_preview.queue_free(); drag_preview = null
		is_dragging = false
		_reset_targets_visuals(); _restore_drag_source()
		drag_source = null; drag_meta = {}
		return
		
	var mouse_pos : Vector2 = panel.get_global_mouse_position()
	var target : Control = _get_target_from_position(mouse_pos)
	var valid : bool = (target != null) and panel._is_valid_drop(drag_meta, target)
	var drop_data : Dictionary = drag_meta.duplicate()
	var source_type : String = drop_data.get("slot_type", "")
	
	if drag_preview: drag_preview.queue_free(); drag_preview = null
	is_dragging = false
	_reset_targets_visuals()
	_restore_drag_source()
	
	if valid:
		panel._execute_drop.call_deferred(drop_data, target)
		SoundManager.play_select_sound()
	else:
		if source_type == "talent" and target == null:
			# ★ v6.56：魂栈模式禁止丢弃技能（此处绕过 _is_valid_drop，需单独挡）
			if (panel.current_mode == panel.Mode.FORGE or panel._is_shop_rest_mode()):
				pass
			else:
				panel._talent.execute_talent_remove.call_deferred(drop_data)
				SoundManager.play_select_sound()
		elif (panel.current_mode == panel.Mode.FORGE or (panel._is_shop_rest_mode() and panel.current_tab == "arena_forge")) \
				and source_type == "forge_slot" and target == null:
			panel._forge.execute_forge_slot_return.call_deferred(drop_data)
			SoundManager.play_select_sound()
		else:
			if not _was_click_not_drag:
				SoundManager.play_cancel_sound()
			# ★ 新增：熔铸防具拖入熔炉槽 → 明确告知
			if source_type == "armor" and target != null \
					and target.get_meta("slot_type", "") == "forge_slot":
				var uidx : int = drop_data.get("unit_idx", -1)
				var sidx : int = drop_data.get("slot_idx", -1)
				if uidx >= 0 and uidx < panel.party.size() \
						and sidx >= 0 and sidx < panel.party[uidx].armor_slots.size():
					var src_inst = panel.party[uidx].armor_slots[sidx]
					if src_inst != null:
						var idata = ItemManager.get_item_data(src_inst.item_id)
						if idata and src_inst.item_id.begins_with("melt_"):
							panel._show_detail_in_zone("熔铸防具不可加工")
							return
			# ★ v6.72s：商店/遗物商品拖到空白区或错误落点——明确提示，绝不改数据。
			#   ★ v6.72u：纯点击交给 pressed(_on_buy) 处理，这里不提示。
			if source_type in ["shop_item", "relic_shop_item"] and not _was_click_not_drag:
				_hint_shop_purchase_failed(drop_data, target)

	drag_source = null
	drag_meta = {}


func update_drag_preview():
	if not drag_preview: return
	var mp : Vector2 = panel.get_global_mouse_position()
	# ★ v6.72u：记录是否真正拖动过（阈值 6px），供 _on_buy 区分点击/拖拽
	if mp.distance_to(drag_start_mouse) > 6.0:
		drag_moved = true
	drag_preview.global_position = mp - drag_grab_offset
	drag_preview.z_index = 100


func _hint_shop_purchase_failed(data: Dictionary, target: Control) -> void:
	var item_data : ItemData = data.get("item_data")
	if not item_data:
		panel._show_detail_in_zone("无法购买：商品已售罄"); return
	var item_name : String = item_data.name
	if target == null:
		panel._show_detail_in_zone("无法购买 %s\n请拖到左侧单位槽位" % item_name); return
	var ttype : String = target.get_meta("slot_type", "")
	if ttype == "" or target == panel.discard_zone:
		panel._show_detail_in_zone("无法购买 %s\n请拖到左侧单位槽位" % item_name); return
	if ttype == "armor":
		if item_data.type != "armor":
			panel._show_detail_in_zone("无法购买 %s\n该物品不是防具" % item_name); return
		var tu : int = target.get_meta("unit_idx", -1)
		var ts : int = target.get_meta("slot_idx", -1)
		if tu < 0 or ts < 0:
			panel._show_detail_in_zone("无法购买 %s\n目标槽无效" % item_name); return
		var unit : UnitData = panel.party[tu]
		var need : int = panel._inst_slots_for_id(item_data.id)
		var used : int = panel._used_slots_excluding(unit, [ts])
		var free : int = unit.max_armor_slots - used
		panel._show_detail_in_zone("无法购买 %s\n需要 %d 格，单位只剩 %d 格" % [item_name, need, free]); return
	panel._show_detail_in_zone("无法购买 %s\n请拖到对应的单位槽位" % item_name)


# ============================================================
#  目标收集
# ============================================================
func _collect_targets() -> Array:
	var targets : Array = []

	if panel.discard_zone and panel.discard_zone.visible:
		targets.append(panel.discard_zone)

	if panel.unit_container:
		_collect_controls_recursive(panel.unit_container, targets)

	if panel.relic_container:
		for btn in panel.relic_container.get_children():
			if btn is Button:
				targets.append(btn)
	# ★ v6.62c：老虎机遗物槽也要作为拖拽目标（商店格子拖入购买）
	if panel.roll_relic_container:
		for btn in panel.roll_relic_container.get_children():
			if btn is Button:
				targets.append(btn)

	if panel._pending_container and panel._pending_section and panel._pending_section.visible:
		for btn in panel._pending_container.get_children():
			if btn is Button:
				targets.append(btn)

	# ★ 核心修复：递归收集商店容器内的所有按钮（不管嵌套多深）
	if panel.shop_container and panel.shop_container.visible:
		_collect_buttons_recursive(panel.shop_container, targets)

	# ★ 核心修复：熔铸拖拽目标也通过深度查找
	if panel.current_tab == "sacrifice" and panel.shop_container and panel.shop_container.visible:
		var dz = panel.shop_container.find_child("SacrificeDropZone", true, false)
		if dz: 
			targets.append(dz)

	return targets

func _collect_controls_recursive(node: Node, out: Array):
	if node is Control and (node is Button or node.get_meta("slot_type", "") == "unit_icon"):
		out.append(node)
	for child in node.get_children():
		_collect_controls_recursive(child, out)

# ★ 新增：只收集 Button 的递归函数
func _collect_buttons_recursive(node: Node, out: Array):
	if node is Button and not node.disabled:
		out.append(node)
	for child in node.get_children():
		_collect_buttons_recursive(child, out)


# ============================================================
#  目标收集
# ============================================================
func _get_all_target_controls() -> Array[Control]:
	var targets : Array[Control] = []
	
	if panel.unit_container:
		_collect_controls_recursive(panel.unit_container, targets)
		
	if panel.relic_container:
		for btn in panel.relic_container.get_children():
			if btn is Button: targets.append(btn)

	# ★ v6.62f：防具遗物槽也要纳入变灰/高亮，否则拖商店防具遗物时这些槽无反馈
	if panel.roll_relic_container:
		for btn in panel.roll_relic_container.get_children():
			if btn is Button: targets.append(btn)

	if panel._pending_container and panel._pending_section and panel._pending_section.visible:
		for btn in panel._pending_container.get_children():
			if btn is Button: targets.append(btn)
			
	if (panel.current_mode == panel.Mode.DEPLOY or panel.current_mode == panel.Mode.MAP) and panel.shop_container.visible:
		_collect_buttons_recursive(panel.shop_container, targets)
		
	if panel._is_shop_rest_mode() and panel.current_tab == "arena_shop" and panel.shop_container.visible:
		_collect_buttons_recursive(panel.shop_container, targets)
		
	if panel.discard_zone.visible: targets.append(panel.discard_zone)
	
	if panel.current_tab == "sacrifice" and panel.shop_container and panel.shop_container.visible:
		var dz = panel.shop_container.find_child("SacrificeDropZone", true, false)
		if dz: targets.append(dz)
		
	return targets


func _update_targets_visuals():
	if drag_meta.is_empty(): _reset_targets_visuals(); return
	var targets : Array[Control] = _get_all_target_controls()
	target_states.clear()
	for target in targets:
		if target == drag_source: continue
		if not target_states.has(target):
			target_states[target] = target.modulate
		var is_valid : bool = panel._is_valid_drop(drag_meta, target)
		if is_valid: target.modulate = Color.WHITE
		else: target.modulate = Color(0.4, 0.4, 0.4, 1.0)


func _reset_targets_visuals():
	for target in target_states.keys():
		if is_instance_valid(target):
			var original : Variant = target_states[target]
			target.modulate = original
	target_states.clear()


# ============================================================
#  坐标查找
# ============================================================
func _find_control_at_position(pos: Vector2) -> Control:
	const BUFFER : int = 4
	var targets : Array = _collect_targets()

	# 第一遍：精确匹配
	for t in targets:
		if t == null or not is_instance_valid(t):
			continue
		if t is Button:
			var b : Button = t
			if b.disabled:
				continue
		if t.get_global_rect().has_point(pos):
			return t

	# 第二遍：宽容匹配
	for t in targets:
		if t == null or not is_instance_valid(t):
			continue
		if t is Button:
			var b : Button = t
			if b.disabled:
				continue
		if t.get_global_rect().grow(BUFFER).has_point(pos):
			return t

	return null


func _get_target_from_position(global_pos: Vector2) -> Control:
	const BUFFER : int = 4
	var targets : Array = _collect_targets()
	# ★ v6.72s：商店商品拖拽只认精确落点——禁止 BUFFER 宽容匹配，
	#   避免在空白区/出售区边缘擦边时误命中相邻按钮，触发非预期的购买/出售。
	var strict_only : bool = drag_meta.get("slot_type", "") in ["relic_shop_item", "shop_item"]
	
	# 第一遍：精确匹配（鼠标明确落在控件矩形内 → 不再被相邻 BUFFER 抢）
	for t in targets:
		if t == null or not is_instance_valid(t):
			continue
		if t is Button:
			var b : Button = t
			var st : String = b.get_meta("slot_type", "")
			var allow_disabled : bool = (st == "forge_slot")
			if b.disabled and not allow_disabled:
				continue
		if t.get_global_rect().has_point(global_pos):
			return t

	# 第二遍：宽容匹配（用于边缘/缝隙，此时才用 BUFFER）——商店拖拽禁用
	if strict_only:
		return null
	# 第二遍：宽容匹配（用于边缘/缝隙，此时才用 BUFFER）
	for t in targets:
		if t == null or not is_instance_valid(t):
			continue
		if t is Button:
			var b : Button = t
			var st : String = b.get_meta("slot_type", "")
			var allow_disabled : bool = (st == "forge_slot")
			if b.disabled and not allow_disabled:
				continue
		if t.get_global_rect().grow(BUFFER).has_point(global_pos):
			return t

	return null
