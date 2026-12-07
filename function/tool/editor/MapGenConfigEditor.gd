@tool
extends Control

## MapGenConfigEditor — 地图生成配置工具（类似 GameDataEditor 的独立场景）
## 页签：规则 / 权重 / 插槽 / 拓扑规则 / 预览
## 数据落点：content/data/config/MapGenConfig*.tres、rules/*.tres、
##          MapTopologyPolicy_*.tres、UnitLevelMap.tres（阵营 → 配置挂载）
## ★ L3：拓扑改为策略驱动自动生成，不再有手工节点树编辑器。
## ★ 阵营差异化：每个 UnitLevelMapEntry 挂自己的 gen_config，五个插槽各自独立。
##   本工具可切换/复制配置，并把当前配置挂到任一阵营。

const CONFIG_DIR : String = "res://content/data/config/"
const CONFIG_PATH : String = CONFIG_DIR + "MapGenConfigDefault.tres"
const UNIT_MAP_PATH : String = "res://content/scenes/levels/UnitLevelMap.tres"
const RULES_DIR : String = CONFIG_DIR + "rules/"
const DEFAULT_RULES_PATH : String = RULES_DIR + "MapGenRules_Default.tres"
const DEFAULT_POLICY_PATH : String = CONFIG_DIR + "MapTopologyPolicyDefault.tres"

const TYPE_ENTRIES : Array = [
	{"id": 1, "name": "普通"},
	{"id": 2, "name": "精英"},
	{"id": 3, "name": "宝箱"},
	{"id": 4, "name": "首领"},
	{"id": 5, "name": "魂栈"},
	{"id": 6, "name": "英灵殿"},
	{"id": 7, "name": "未知"},
]

const FS : int = 7
const COL_BG : Color = Color(0.08, 0.08, 0.10)

var _config: MapGenConfig = null
## 当前正在编辑的配置路径（切换配置时改变；所有保存都写这里）
var _config_path: String = CONFIG_PATH
var _config_paths: Array = []
var _config_opt: OptionButton = null
var _new_cfg_edit: LineEdit = null
var _faction_opt: OptionButton = null
var _faction_entries: Array = []
var _new_rules_edit: LineEdit = null
var _new_policy_edit: LineEdit = null
var _rules: MapGenRules = null
var _rules_path: String = ""
var _policy: MapTopologyPolicy = null
var _policy_path: String = ""

var _max_spins: Dictionary = {}
var _min_spins: Dictionary = {}
var _weight_spins: Dictionary = {}

var _status: Label = null
var _tab_btns: Array = []
var _tab_panels: Array = []

var _preset_opt: OptionButton = null
var _cfg_name_edit: LineEdit = null
var _salt_spin: SpinBox = null
var _resolver_opt: OptionButton = null

var _topo_rule_spins: Dictionary = {}
var _topo_pool_edits: Dictionary = {}
var _topo_relic_edits: Dictionary = {}

var _preview_day_opt: OptionButton = null
var _preview_seed_spin: SpinBox = null
var _preview_out: RichTextLabel = null
var _preview_canvas: Control = null
var _preview_line_layer: Node2D = null
var _preview_node_layer: Node2D = null
var _preview_last_data: MapLevelData = null
var _preview_last_day: int = 1
var _preview_hint: Label = null


func _ready():
	_scan_config_paths()
	_scan_factions()
	_load_data()
	_apply_theme()
	_build_ui()
	# 预览页延迟生成一次：布局完成后画布才有真实尺寸，立即画会拿到 0。
	call_deferred("_auto_preview")
	_set_status("已加载配置：%s / 规则：%s / 拓扑：%s" % [
		_config.config_name if _config else "无",
		_rules.rules_name if _rules else "无",
		_policy.policy_name if _policy else "无"])


# ============================================================
#  数据
# ============================================================
func _load_data() -> void:
	if ResourceLoader.exists(_config_path):
		_config = load(_config_path) as MapGenConfig
	if _config == null:
		_config = MapGenConfig.new()

	_rules = _config.rules
	_rules_path = _rules.resource_path if _rules and _rules.resource_path != "" else DEFAULT_RULES_PATH
	if _rules == null:
		if ResourceLoader.exists(DEFAULT_RULES_PATH):
			_rules = load(DEFAULT_RULES_PATH) as MapGenRules
		if _rules == null:
			_rules = MapGenRules.new()
		_config.rules = _rules

	_policy = _config.topology_policy
	_policy_path = _policy.resource_path if _policy and _policy.resource_path != "" else DEFAULT_POLICY_PATH
	if _policy == null:
		if ResourceLoader.exists(DEFAULT_POLICY_PATH):
			_policy = load(DEFAULT_POLICY_PATH) as MapTopologyPolicy
		if _policy == null:
			_policy = MapTopologyPolicy.new()
		_config.topology_policy = _policy


## 扫描所有可选地图线配置。多阵营各自挂一份时，这里能一次看到。
func _scan_config_paths() -> void:
	_config_paths.clear()
	var dir := DirAccess.open(CONFIG_DIR)
	if dir != null:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if not dir.current_is_dir() and fname.begins_with("MapGenConfig") and fname.ends_with(".tres"):
				_config_paths.append(CONFIG_DIR + fname)
			fname = dir.get_next()
		dir.list_dir_end()
	if not _config_paths.has(_config_path):
		_config_paths.append(_config_path)
	_config_paths.sort()


## 扫描 UnitLevelMap.tres 里的阵营条目（含 default_entry）。
func _scan_factions() -> void:
	_faction_entries.clear()
	if not ResourceLoader.exists(UNIT_MAP_PATH):
		return
	var umc := load(UNIT_MAP_PATH) as UnitLevelMapConfig
	if umc == null:
		return
	if umc.default_entry != null:
		_faction_entries.append({"name": "默认条目", "entry": umc.default_entry})
	for e in umc.entries:
		if e != null:
			var label: String = e.faction if e.faction != "" else "（未命名阵营）"
			_faction_entries.append({"name": label, "entry": e})


func _on_select_config(idx: int) -> void:
	if idx < 0 or idx >= _config_paths.size():
		return
	_config_path = _config_paths[idx]
	_load_data()
	_rebuild_ui()
	_set_status("已切换配置：" + _config_path)


## 以当前配置为模板复制一份新配置。内联插槽（权重/种子/解析器）深拷贝，
## 改新配置不会污染原配置；外部预设（规则/拓扑策略）保留引用以便统一调整。
func _on_new_config() -> void:
	var n: String = _new_cfg_edit.text.strip_edges() if _new_cfg_edit != null else ""
	if n == "":
		_set_status("请先输入新配置名")
		return
	var path: String = CONFIG_DIR + "MapGenConfig_%s.tres" % n
	if ResourceLoader.exists(path):
		_set_status("配置已存在：" + path)
		return
	if _config == null:
		return
	var copy := _config.duplicate(true) as MapGenConfig
	copy.config_name = n
	if _config.rules != null and _config.rules.resource_path != "":
		copy.rules = _config.rules
	if _config.topology_policy != null and _config.topology_policy.resource_path != "":
		copy.topology_policy = _config.topology_policy
	if _save_resource(copy, path, "配置"):
		_config_path = path
		_load_data()
		_rebuild_ui()
		_set_status("已创建并切换到：" + path)


## 把当前配置挂到指定阵营。运行时 LevelManager 按 GameState.current_faction
## 选 entry，再取 entry.gen_config —— 这就是阵营差异化的落点。
func _on_attach_faction() -> void:
	if _faction_opt == null or _faction_opt.selected < 0 or _faction_opt.selected >= _faction_entries.size():
		_set_status("没有可挂载的阵营")
		return
	if not _save_resource(_config, _config_path, "配置"):
		return
	var info: Dictionary = _faction_entries[_faction_opt.selected]
	var entry: UnitLevelMapEntry = info["entry"] as UnitLevelMapEntry
	if entry == null:
		return
	entry.gen_config = _config
	var umc := load(UNIT_MAP_PATH) as UnitLevelMapConfig
	if umc != null and _save_resource(umc, UNIT_MAP_PATH, "阵营表"):
		_set_status("已将 %s 挂载到 %s" % [_config_path.get_file(), info["name"]])


## 切换配置 / 新建配置后重建整窗，避免页签控件仍指向旧资源。
func _rebuild_ui() -> void:
	for c in get_children():
		remove_child(c)
		c.free()
	_tab_btns.clear()
	_tab_panels.clear()
	_max_spins.clear()
	_min_spins.clear()
	_weight_spins.clear()
	_topo_rule_spins.clear()
	_topo_pool_edits.clear()
	_topo_relic_edits.clear()
	_scan_config_paths()
	_scan_factions()
	_build_ui()


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text
	print("[MapGenConfigEditor] ", text)


func _ensure_dir(path: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)


func _save_resource(res: Resource, path: String, label: String) -> bool:
	if res == null:
		return false
	_ensure_dir(path)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		_set_status("%s保存失败：%s（%d）" % [label, path, err])
		return false
	return true


# ============================================================
#  UI 基础
# ============================================================
func _apply_theme() -> void:
	var t := Theme.new()
	for cls in ["Button", "Label", "LineEdit", "SpinBox", "OptionButton", "RichTextLabel", "CheckBox"]:
		t.set_font_size("font_size", cls, FS)
	theme = t


func _mk_btn(text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 16)
	b.pressed.connect(callback)
	return b


func _mk_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(0, 14)
	return l


func _mk_row(parent: Node, label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var l := _mk_label(label_text)
	l.custom_minimum_size = Vector2(112, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _mk_int_spin(value: int, min_v: int, max_v: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = 1
	s.value = value
	s.custom_minimum_size = Vector2(48, 0)
	return s


func _mk_float_spin(value: float, min_v: float, max_v: float, step_v: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = value
	s.custom_minimum_size = Vector2(56, 0)
	return s


func _mk_line(text: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	return e


func _mk_check(text: String, pressed: bool) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = pressed
	return c


func _parse_int_array(text: String, fallback: Array[int]) -> Array[int]:
	var result: Array[int] = []
	for part in text.split(",", false):
		var s: String = str(part).strip_edges()
		if s == "":
			continue
		result.append(int(s))
	if result.is_empty():
		return fallback.duplicate()
	return result


func _parse_float_array(text: String, fallback: Array[float]) -> Array[float]:
	var result: Array[float] = []
	for part in text.split(",", false):
		var s: String = str(part).strip_edges()
		if s == "":
			continue
		result.append(float(s))
	if result.is_empty():
		return fallback.duplicate()
	return result


func _array_to_text(arr: Array) -> String:
	var parts: Array = []
	for v in arr:
		parts.append(str(v))
	return ", ".join(parts)


# ============================================================
#  主界面
# ============================================================
func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COL_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 4
	root.offset_top = 3
	root.offset_right = -4
	root.offset_bottom = -3
	root.add_theme_constant_override("separation", 3)
	add_child(root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	root.add_child(top)
	top.add_child(_mk_label("编辑配置"))

	_config_opt = OptionButton.new()
	for p in _config_paths:
		_config_opt.add_item(str(p).get_file())
	var sel: int = _config_paths.find(_config_path)
	_config_opt.selected = max(sel, 0)
	_config_opt.item_selected.connect(_on_select_config)
	top.add_child(_config_opt)

	_new_cfg_edit = _mk_line("")
	_new_cfg_edit.placeholder_text = "新配置名"
	_new_cfg_edit.custom_minimum_size = Vector2(100, 0)
	top.add_child(_new_cfg_edit)
	top.add_child(_mk_btn("复制为新配置", _on_new_config))
	top.add_child(_mk_btn("✕ 退出", func(): get_tree().quit()))

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(bar)

	var names: Array = ["规则", "权重", "插槽", "拓扑规则", "预览"]
	for i in range(names.size()):
		var b := _mk_btn(names[i], func(): _switch_tab(i))
		b.toggle_mode = true
		bar.add_child(b)
		_tab_btns.append(b)

	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	_tab_panels.append(_build_rules_tab(body))
	_tab_panels.append(_build_weights_tab(body))
	_tab_panels.append(_build_slots_tab(body))
	_tab_panels.append(_build_topology_tab(body))
	_tab_panels.append(_build_preview_tab(body))

	_status = _mk_label("")
	root.add_child(_status)
	_switch_tab(0)


func _switch_tab(idx: int) -> void:
	for i in range(_tab_btns.size()):
		_tab_btns[i].button_pressed = (i == idx)
	for i in range(_tab_panels.size()):
		_tab_panels[i].visible = (i == idx)


func _make_scroll_tab(parent: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	scroll.add_child(box)
	return box


# ============================================================
#  规则页
# ============================================================
func _build_rules_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("类型配额（上限 / 下限）"))
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		box.add_child(row)
		var l := _mk_label("%d %s" % [id, entry["name"]])
		l.custom_minimum_size = Vector2(112, 0)
		row.add_child(l)
		var mx := _mk_int_spin(_rules.max_count_for(id) if id != 4 else 1, 0, 9)
		row.add_child(mx)
		var mn := _mk_int_spin(_rules.min_count_for(id) if id != 4 else 1, 0, 9)
		row.add_child(mn)
		_max_spins[id] = mx
		_min_spins[id] = mn

	box.add_child(_mk_check("问号保底", _rules.question_guarantee))
	box.add_child(_mk_check("每层非战斗保底", _rules.noncombat_per_layer))
	box.add_child(_mk_check("精英不相邻", _rules.elite_no_adjacent))
	box.add_child(_mk_check("倍率 >1 必须带强度", _rules.reward_mult_requires_intensity))
	box.add_child(_mk_check("问号按流派标签加权", _rules.tag_bias_enabled))

	_mk_row(box, "精英最早层", _mk_int_spin(_rules.elite_min_layer, 0, 5))
	_mk_row(box, "全天非战斗下限", _mk_int_spin(_rules.min_noncombat_per_day, 0, 5))
	_mk_row(box, "强度抖动", _mk_int_spin(_rules.intensity_jitter, 0, 2))
	_mk_row(box, "强度曲线(按层)", _mk_line(_array_to_text(_rules.intensity_by_layer)))
	_mk_row(box, "波次曲线(按层)", _mk_line(_array_to_text(_rules.wave_by_layer)))
	_mk_row(box, "增援曲线(按层)", _mk_line(_array_to_text(_rules.reinforce_by_layer)))
	_mk_row(box, "倍率池", _mk_line(_array_to_text(_rules.reward_mult_pool)))

	var save_btn := _mk_btn("保存规则到 " + _rules_path, func(): _on_save_rules())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)

	_new_rules_edit = _mk_line("")
	_new_rules_edit.placeholder_text = "新预设名"
	_mk_row(box, "另存规则名", _new_rules_edit)
	var as_btn := _mk_btn("另存为新规则预设", func():
		_on_save_rules(_new_rules_edit.text.strip_edges()))
	as_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(as_btn)
	return box


func _find_node_by_label_text(node: Node, wanted: String) -> Node:
	if node is Label and (node as Label).text == wanted:
		return node.get_parent()
	for child in node.get_children():
		var found := _find_node_by_label_text(child, wanted)
		if found != null:
			return found
	return null


func _find_row_control(label: String, cls: String) -> Control:
	var row := _find_node_by_label_text(self, label)
	if row != null:
		for c in row.get_children():
			if c.is_class(cls):
				return c as Control
	return null


func _find_check_by_text(node: Node, wanted: String) -> CheckBox:
	if node is CheckBox and (node as CheckBox).text == wanted:
		return node as CheckBox
	for child in node.get_children():
		var found := _find_check_by_text(child, wanted)
		if found != null:
			return found
	return null


func _on_save_rules(save_as: String = "") -> void:
	if _rules == null:
		return
	var new_max: Dictionary = {}
	var new_min: Dictionary = {}
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		new_max[id] = int((_max_spins[id] as SpinBox).value)
		new_min[id] = int((_min_spins[id] as SpinBox).value)
	_rules.max_per_type = new_max
	_rules.min_per_type = new_min
	_rules.elite_min_layer = int((_find_row_control("精英最早层", "SpinBox") as SpinBox).value)
	_rules.min_noncombat_per_day = int((_find_row_control("全天非战斗下限", "SpinBox") as SpinBox).value)
	_rules.intensity_jitter = int((_find_row_control("强度抖动", "SpinBox") as SpinBox).value)
	_rules.intensity_by_layer = _parse_int_array(
		(_find_row_control("强度曲线(按层)", "LineEdit") as LineEdit).text, _rules.intensity_by_layer)
	_rules.wave_by_layer = _parse_int_array(
		(_find_row_control("波次曲线(按层)", "LineEdit") as LineEdit).text, _rules.wave_by_layer)
	_rules.reinforce_by_layer = _parse_int_array(
		(_find_row_control("增援曲线(按层)", "LineEdit") as LineEdit).text, _rules.reinforce_by_layer)
	_rules.reward_mult_pool = _parse_float_array(
		(_find_row_control("倍率池", "LineEdit") as LineEdit).text, _rules.reward_mult_pool)
	_rules.question_guarantee = _find_check_by_text(self, "问号保底").button_pressed
	_rules.noncombat_per_layer = _find_check_by_text(self, "每层非战斗保底").button_pressed
	_rules.elite_no_adjacent = _find_check_by_text(self, "精英不相邻").button_pressed
	_rules.reward_mult_requires_intensity = _find_check_by_text(self, "倍率 >1 必须带强度").button_pressed
	_rules.tag_bias_enabled = _find_check_by_text(self, "问号按流派标签加权").button_pressed

	var target: MapGenRules = _rules
	var path: String = _rules_path
	if save_as != "":
		path = RULES_DIR + "MapGenRules_%s.tres" % save_as
		if ResourceLoader.exists(path):
			_set_status("规则预设已存在：" + path)
			return
		target = _rules.duplicate(true) as MapGenRules
		target.rules_name = save_as
	if _save_resource(target, path, "规则"):
		if save_as != "":
			_rules = target
			_rules_path = path
			_config.rules = target
			_save_resource(_config, _config_path, "配置")
		_set_status("规则已保存：" + path)


# ============================================================
#  权重页
# ============================================================
func _build_weights_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("全局类型权重（0=禁用）"))
	var provider: MapStaticWeightProvider = _config.weight_provider as MapStaticWeightProvider
	var existing: Dictionary = {}
	if provider != null:
		for e in provider.entries:
			if e != null:
				existing[int(e.node_type)] = e.weight
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		var spin := _mk_float_spin(float(existing.get(id, 1.0)), 0.0, 20.0, 0.5)
		_mk_row(box, "%d %s 权重" % [id, entry["name"]], spin)
		_weight_spins[id] = spin
	var save_btn := _mk_btn("保存权重到配置", func(): _on_save_weights())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)
	return box


func _on_save_weights() -> void:
	var provider: MapStaticWeightProvider = _config.weight_provider as MapStaticWeightProvider
	if provider == null:
		provider = MapStaticWeightProvider.new()
		_config.weight_provider = provider
	var entries: Array[MapWeightEntry] = []
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		var w: float = float((_weight_spins[id] as SpinBox).value)
		if w <= 0.0:
			continue
		var we := MapWeightEntry.new()
		we.node_type = id as MapNode.NodeType
		we.weight = w
		entries.append(we)
	provider.entries = entries
	if _save_resource(_config, _config_path, "配置"):
		_set_status("权重已保存")


# ============================================================
#  插槽页
# ============================================================
func _build_slots_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	_preset_opt = OptionButton.new()
	for p in ["默认线", "高压线", "探索线"]:
		_preset_opt.add_item(p)
	_mk_row(box, "规则预设", _preset_opt)

	_cfg_name_edit = _mk_line(_config.config_name)
	_mk_row(box, "配置名", _cfg_name_edit)
	_salt_spin = _mk_int_spin(
		_config.seed_provider.salt if _config.seed_provider != null else 0, -99999, 99999)
	_mk_row(box, "种子 salt", _salt_spin)

	_resolver_opt = OptionButton.new()
	_resolver_opt.add_item("MapQuotaResolver（规则配额）")
	_resolver_opt.add_item("MapDedupResolver（整天去重）")
	_resolver_opt.selected = 0 if _config.node_resolver is MapQuotaResolver else 1
	_mk_row(box, "节点逻辑", _resolver_opt)

	var load_btn := _mk_btn("载入预设", func(): _on_load_preset())
	load_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(load_btn)
	var save_btn := _mk_btn("保存配置", func(): _on_save_slots())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)

	box.add_child(_mk_label("── 阵营挂载 ──"))
	box.add_child(_mk_label("当前配置：" + _config_path))
	_faction_opt = OptionButton.new()
	if _faction_entries.is_empty():
		_faction_opt.add_item("（无阵营数据）")
	else:
		for f in _faction_entries:
			_faction_opt.add_item(str(f["name"]))
		# 若当前配置已挂到某个阵营，默认选中它，方便确认
		for i in range(_faction_entries.size()):
			var e: UnitLevelMapEntry = _faction_entries[i]["entry"] as UnitLevelMapEntry
			if e != null and e.gen_config != null and e.gen_config.resource_path == _config_path:
				_faction_opt.selected = i
				break
	_mk_row(box, "挂载阵营", _faction_opt)
	var attach_btn := _mk_btn("把当前配置挂到该阵营", func(): _on_attach_faction())
	attach_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(attach_btn)
	box.add_child(_mk_label("不同阵营挂不同配置即可拥有独立的权重/规则/拓扑/种子逻辑。"))
	return box


func _on_load_preset() -> void:
	var names: Array = ["Default", "HighPressure", "Explorer"]
	var path: String = RULES_DIR + "MapGenRules_%s.tres" % names[_preset_opt.selected]
	if not ResourceLoader.exists(path):
		_set_status("预设不存在：" + path)
		return
	var loaded := load(path) as MapGenRules
	if loaded == null:
		_set_status("预设加载失败：" + path)
		return
	_rules = loaded
	_rules_path = path
	_config.rules = loaded
	_set_status("已载入预设：" + loaded.rules_name)
	var idx: int = 0
	for i in range(_tab_panels.size()):
		if _tab_panels[i] == _tab_panels[0]:
			idx = i
			break
	var old: Node = _tab_panels[idx]
	old.queue_free()
	_tab_panels[idx] = _build_rules_tab(old.get_parent())
	_tab_panels[idx].visible = false
	_switch_tab(2)


func _on_save_slots() -> void:
	_config.config_name = _cfg_name_edit.text
	if _config.seed_provider == null:
		_config.seed_provider = MapSeedProvider.new()
	_config.seed_provider.salt = int(_salt_spin.value)
	if _resolver_opt.selected == 0:
		if not (_config.node_resolver is MapQuotaResolver):
			_config.node_resolver = MapQuotaResolver.new()
	else:
		if not (_config.node_resolver is MapDedupResolver):
			_config.node_resolver = MapDedupResolver.new()
	_config.rules = _rules
	_config.topology_policy = _policy
	if _save_resource(_config, _config_path, "配置"):
		_set_status("配置已保存：" + _config_path)


# ============================================================
#  拓扑规则页（替代手工节点树编辑）
# ============================================================
func _build_topology_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	_new_policy_edit = null
	box.add_child(_mk_label("按天配置拓扑骨架。运行时按 seed 自动生成节点树。"))
	if _policy == null:
		box.add_child(_mk_label("没有拓扑策略，请先在插槽页配置。"))
		return box

	for day in range(1, 4):
		box.add_child(_mk_label("── Day %d ──" % day))
		var rule: MapTopologyDayRule = _policy.get_rule(day)
		if rule == null:
			rule = MapTopologyDayRule.new()
			match day:
				1: _policy.day1_rule = rule
				2: _policy.day2_rule = rule
				3: _policy.day3_rule = rule
		var prefix: String = "D%d_" % day
		var k_min: String = prefix + "min_layers"
		var k_max: String = prefix + "max_layers"
		var k_nmin: String = prefix + "middle_min"
		var k_nmax: String = prefix + "middle_max"
		var k_branch: String = prefix + "branch"
		var k_mode: String = prefix + "mode"
		var k_bonus: String = prefix + "bonus"
		var s_min := _mk_int_spin(rule.min_layers, 1, 8)
		_mk_row(box, "Day%d 最少层" % day, s_min)
		_topo_rule_spins[k_min] = s_min
		var s_max := _mk_int_spin(rule.max_layers, 1, 8)
		_mk_row(box, "Day%d 最多层" % day, s_max)
		_topo_rule_spins[k_max] = s_max
		var s_nmin := _mk_int_spin(rule.middle_nodes_min, 1, 6)
		_mk_row(box, "Day%d 中层最少点" % day, s_nmin)
		_topo_rule_spins[k_nmin] = s_nmin
		var s_nmax := _mk_int_spin(rule.middle_nodes_max, 1, 6)
		_mk_row(box, "Day%d 中层最多点" % day, s_nmax)
		_topo_rule_spins[k_nmax] = s_nmax
		var s_branch := _mk_int_spin(rule.branch_count, 1, 4)
		_mk_row(box, "Day%d 分叉数" % day, s_branch)
		_topo_rule_spins[k_branch] = s_branch
		var mode := OptionButton.new()
		mode.add_item("相邻映射")
		mode.add_item("宽覆盖")
		mode.selected = rule.link_mode
		_mk_row(box, "Day%d 连线" % day, mode)
		_topo_rule_spins[k_mode] = mode
		var s_bonus := _mk_int_spin(rule.boss_intensity_bonus, -3, 3)
		_mk_row(box, "Day%d BOSS强度+" % day, s_bonus)
		_topo_rule_spins[k_bonus] = s_bonus

		var pool_edit := _mk_line(_array_to_text(rule.middle_pool))
		_mk_row(box, "Day%d 类型池" % day, pool_edit)
		_topo_pool_edits[day] = pool_edit
		var relic_edit := _mk_line(_array_to_text(rule.boss_unlock_relics))
		_mk_row(box, "Day%d BOSS解锁" % day, relic_edit)
		_topo_relic_edits[day] = relic_edit

	var save_btn := _mk_btn("保存拓扑策略到 " + _policy_path, func(): _on_save_topology())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)

	_new_policy_edit = _mk_line("")
	_new_policy_edit.placeholder_text = "新策略名"
	_mk_row(box, "另存策略名", _new_policy_edit)
	var as_btn := _mk_btn("另存为新拓扑策略", func():
		_on_save_topology(_new_policy_edit.text.strip_edges()))
	as_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(as_btn)
	return box


func _on_save_topology(save_as: String = "") -> void:
	if _policy == null:
		return
	for day in range(1, 4):
		var rule: MapTopologyDayRule = _policy.get_rule(day)
		if rule == null:
			continue
		var prefix: String = "D%d_" % day
		rule.min_layers = int((_topo_rule_spins[prefix + "min_layers"] as SpinBox).value)
		rule.max_layers = int((_topo_rule_spins[prefix + "max_layers"] as SpinBox).value)
		rule.middle_nodes_min = int((_topo_rule_spins[prefix + "middle_min"] as SpinBox).value)
		rule.middle_nodes_max = int((_topo_rule_spins[prefix + "middle_max"] as SpinBox).value)
		rule.branch_count = int((_topo_rule_spins[prefix + "branch"] as SpinBox).value)
		rule.link_mode = (_topo_rule_spins[prefix + "mode"] as OptionButton).selected
		rule.boss_intensity_bonus = int((_topo_rule_spins[prefix + "bonus"] as SpinBox).value)
		var pool_ids: Array[int] = _parse_int_array(
			(_topo_pool_edits[day] as LineEdit).text, [])
		var pool: Array[MapNode.NodeType] = []
		for id in pool_ids:
			if id >= 1 and id <= 7 and id != 4:
				pool.append(id as MapNode.NodeType)
		rule.middle_pool = pool
		var relics: Array[String] = []
		for rid in (_topo_relic_edits[day] as LineEdit).text.split(",", false):
			var s: String = str(rid).strip_edges()
			if s != "":
				relics.append(s)
		rule.boss_unlock_relics = relics
	var target: MapTopologyPolicy = _policy
	var path: String = _policy_path
	if save_as != "":
		path = CONFIG_DIR + "MapTopologyPolicy_%s.tres" % save_as
		if ResourceLoader.exists(path):
			_set_status("拓扑策略已存在：" + path)
			return
		target = _policy.duplicate(true) as MapTopologyPolicy
		target.policy_name = save_as
	if _save_resource(target, path, "拓扑策略"):
		_policy = target
		_policy_path = path
		_config.topology_policy = target
		if _save_resource(_config, _config_path, "配置"):
			_set_status("拓扑策略已保存：" + path)


# ============================================================
#  预览页
# ============================================================
func _build_preview_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 4)
	box.add_child(ctrl_row)

	_preview_day_opt = OptionButton.new()
	for d in ["Day 1", "Day 2", "Day 3"]:
		_preview_day_opt.add_item(d)
	ctrl_row.add_child(_preview_day_opt)

	_preview_seed_spin = _mk_int_spin(0, 0, 2147483647)
	_preview_seed_spin.custom_minimum_size = Vector2(110, 0)
	ctrl_row.add_child(_preview_seed_spin)
	ctrl_row.add_child(_mk_btn("生成预览", func(): _on_preview()))
	ctrl_row.add_child(_mk_btn("换随机 seed", func():
		_preview_seed_spin.value = int(Time.get_ticks_msec()) % 2000000000
		_on_preview()))

	# 画布：与局内 MapScene 的逻辑视口严格一致 —— 400×240（project.godot 的
	# viewport_width/height，背景图 mapui_scene_*.png 也是原生 400×240）。
	# 外层 ScrollContainer 只作滚动兜底；画布本身绝不变大，否则节点会溢出画框。
	_preview_canvas = Control.new()
	_preview_canvas.custom_minimum_size = Vector2(400, 240)
	# 关键：容器里默认 SIZE_FILL 会把画布拉宽到窗口宽度，导致背景被放大铺满、
	# 节点溢出。设为 0（不填充），严格保持 400×240 逻辑视口。
	_preview_canvas.size_flags_horizontal = 0
	_preview_canvas.size_flags_vertical = 0
	box.add_child(_preview_canvas)

	var canvas_bg := ColorRect.new()
	canvas_bg.color = Color(0.07, 0.07, 0.09)
	canvas_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_canvas.add_child(canvas_bg)

	var bg_tex := TextureRect.new()
	bg_tex.name = "MapBackground"
	bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_tex.modulate = Color(1, 1, 1, 0.65)
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_canvas.add_child(bg_tex)

	_preview_line_layer = Node2D.new()
	_preview_line_layer.name = "LineLayer"
	_preview_canvas.add_child(_preview_line_layer)
	_preview_node_layer = Node2D.new()
	_preview_node_layer.name = "NodeLayer"
	_preview_canvas.add_child(_preview_node_layer)

	_preview_hint = _mk_label("正在生成预览…")
	_preview_hint.set_anchors_preset(Control.PRESET_CENTER)
	_preview_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_canvas.add_child(_preview_hint)

	_preview_out = RichTextLabel.new()
	_preview_out.fit_content = false
	_preview_out.bbcode_enabled = true
	_preview_out.custom_minimum_size = Vector2(0, 62)
	box.add_child(_preview_out)
	_clear_preview_node_info()
	return box


func _auto_preview() -> void:
	_on_preview()


func _on_preview() -> void:
	if _config == null or _config.topology_policy == null:
		_preview_out.text = "未配置拓扑策略"
		if _preview_hint != null:
			_preview_hint.text = "未配置拓扑策略"
		return
	var day: int = _preview_day_opt.selected + 1
	var data: MapLevelData = MapGenerator.generate_day(
		day, [], _config, int(_preview_seed_spin.value))
	if data == null:
		_preview_out.text = "生成失败"
		if _preview_hint != null:
			_preview_hint.text = "生成失败"
		return
	_preview_last_data = data
	_preview_last_day = day
	_draw_preview(data, day)
	_set_status("预览完成：%s · Day%d · %d 节点" % [
		_config.config_name, day, data.nodes.size()])


## 按局内 MapScene 的方式绘制节点树：共用 MapConst 布局函数、MapNodeButton 图标、
## Line2D 连线与按天背景图。预览只写临时生成的数据，不影响局内地图。
func _draw_preview(data: MapLevelData, day: int) -> void:
	if _preview_line_layer == null or _preview_node_layer == null:
		return
	for c in _preview_line_layer.get_children():
		c.free()
	for c in _preview_node_layer.get_children():
		c.free()

	# 背景按 400×240 原生尺寸绘制，保持 1:1，不缩放、不裁切。
	var bg_tex := _preview_canvas.get_node_or_null("MapBackground") as TextureRect
	if bg_tex != null:
		var path: String = "res://content/images/ui/mapui_scene_%03d.png" % day
		if ResourceLoader.exists(path):
			bg_tex.texture = load(path) as Texture2D
			bg_tex.visible = true
		else:
			bg_tex.texture = null
			bg_tex.visible = false

	if _preview_hint != null:
		_preview_hint.visible = false
	# 用固定逻辑视口，而不是画布控件被拉伸后的实际 size —— 后者正是节点溢出的来源。
	var canvas_width: float = 400.0
	var canvas_height: float = 240.0
	var max_layer: int = 0
	for n in data.nodes:
		max_layer = maxi(max_layer, n.layer)
	var layer_count: int = max_layer + 1
	# 与局内 MapScene._compute_node_positions / _get_node_layout_width 完全同参：
	# top=40 bottom=50，横向布局宽度 = 视口宽 - 80。
	var top_margin: float = 40.0
	var bottom_margin: float = 50.0
	var available_h: float = maxf(canvas_height - top_margin - bottom_margin, 60.0)
	var layer_height: float = clampf(available_h / float(layer_count), 40.0, 200.0)
	var total_h: float = layer_count * layer_height
	var top_offset: float = top_margin + (available_h - total_h) / 2.0

	var by_layer: Dictionary = {}
	for n in data.nodes:
		if not by_layer.has(n.layer):
			by_layer[n.layer] = []
		by_layer[n.layer].append(n)

	var pos_map: Dictionary = {}
	for layer_key in by_layer:
		var arr: Array = by_layer[layer_key]
		for i in range(arr.size()):
			var n: MapNode = arr[i]
			var px: float = MapConst.compute_layer_node_x(
				i, arr.size(), canvas_width - 80.0, MapConst.MAP_NODE_SIZE.x)
			var py: float = MapConst.compute_layer_node_y(
				n.layer, max_layer, top_offset, layer_height)
			pos_map[n] = Vector2(px, py)

	for n in data.nodes:
		var from_pos: Vector2 = pos_map.get(n, n.position)
		for conn in n.connected_nodes:
			var to_pos: Vector2 = pos_map.get(conn, conn.position)
			var line := Line2D.new()
			line.width = MapConst.MAP_LINE_WIDTH
			line.default_color = MapConst.MAP_LINE_COLOR
			line.joint_mode = Line2D.LINE_JOINT_ROUND
			line.begin_cap_mode = Line2D.LINE_CAP_ROUND
			line.end_cap_mode = Line2D.LINE_CAP_ROUND
			line.add_point(from_pos)
			line.add_point(to_pos)
			_preview_line_layer.add_child(line)

	for n in data.nodes:
		n.is_available = true
		var btn := MapNodeButton.new()
		btn.setup(n, null, pos_map.get(n, n.position))
		btn.mouse_entered.connect(_show_preview_node_info.bind(n))
		btn.mouse_exited.connect(_clear_preview_node_info)
		_preview_node_layer.add_child(btn)
	_clear_preview_node_info()


func _show_preview_node_info(n: MapNode) -> void:
	if _preview_out == null or n == null:
		return
	var real_type: int = n.node_type
	if real_type == MapNode.NodeType.QUESTION and n.hidden_node_type != -1:
		real_type = n.hidden_node_type
	var md: MapData = n.map_data
	var head: String = "[b]%s[/b]  L%d  出边 %d" % [
		MapConst.get_node_display_name(n.node_type), n.layer, n.connected_nodes.size()]
	if n.node_type == MapNode.NodeType.QUESTION:
		head += "  （实际：%s）" % MapConst.get_node_display_name(real_type)
	var detail: String = ""
	if md != null:
		detail = "强度 I%d · 波次 %d · 增援 %d · 倍率 ×%.1f · 目标 %s" % [
			md.intensity, md.max_waves, md.reinforcement_count,
			md.reward_multiplier, _preview_objective_name(n.objective_type)]
	_preview_out.text = head + "\n" + detail


func _clear_preview_node_info() -> void:
	if _preview_out == null:
		return
	_preview_out.text = "[color=#9a9aa5]悬停节点查看强度 / 波次 / 倍率；图标、连线、布局均与局内 MapScene 一致。[/color]"


func _preview_objective_name(t: int) -> String:
	match t:
		MapData.ObjectiveType.CAPTURE: return "占领"
		MapData.ObjectiveType.FLAG: return "夺旗"
		MapData.ObjectiveType.ASSAULT: return "突进"
		_: return "全灭"
