@tool
extends Control

## MapGenConfigEditor — 地图生成配置工具（类似 GameDataEditor 的独立场景）
## 页签：规则 / 权重 / 插槽 / 拓扑生成 / 预览
## 数据落点：MapGenConfigDefault.tres、MapGenRules_*.tres、MapLayoutDefault.tres

const CONFIG_PATH : String = "res://content/data/config/MapGenConfigDefault.tres"
const LAYOUT_PATH : String = "res://content/scenes/levels/maplayout/MapLayoutDefault.tres"
const RULES_DIR : String = "res://content/data/config/rules/"
const DEFAULT_RULES_PATH : String = RULES_DIR + "MapGenRules_Default.tres"
const LAYOUT_EDITOR_SCENE : String = "res://function/tool/editor/MapLayoutEditor.tscn"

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
const COL_PANEL : Color = Color(0.11, 0.11, 0.14)

var _config: MapGenConfig = null
var _layout: MapLayout = null
var _rules: MapGenRules = null
var _rules_path: String = ""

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

var _topo_day_opt: OptionButton = null
var _topo_variant_spin: SpinBox = null
var _topo_counts_edit: LineEdit = null
var _topo_branch_spin: SpinBox = null
var _topo_mode_opt: OptionButton = null
var _topo_pool_edit: LineEdit = null

var _preview_day_opt: OptionButton = null
var _preview_seed_spin: SpinBox = null
var _preview_out: RichTextLabel = null

var _layout_tab_host: Control = null
var _layout_editor_instance: Node = null
var _layout_editor_dirty: bool = true


func _ready():
	_load_data()
	_apply_theme()
	_build_ui()
	_set_status("已加载配置：%s / 规则：%s" % [
		_config.config_name if _config else "无", _rules.rules_name if _rules else "无"])


# ============================================================
#  数据
# ============================================================
func _load_data() -> void:
	if ResourceLoader.exists(CONFIG_PATH):
		_config = load(CONFIG_PATH) as MapGenConfig
	if _config == null:
		_config = MapGenConfig.new()
	if ResourceLoader.exists(LAYOUT_PATH):
		_layout = load(LAYOUT_PATH) as MapLayout
	if _layout == null:
		_layout = MapLayout.new()

	_rules = _config.rules
	_rules_path = _rules.resource_path if _rules and _rules.resource_path != "" else DEFAULT_RULES_PATH
	if _rules == null:
		if ResourceLoader.exists(DEFAULT_RULES_PATH):
			_rules = load(DEFAULT_RULES_PATH) as MapGenRules
		if _rules == null:
			_rules = MapGenRules.new()
		_config.rules = _rules


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text
	print("[MapGenConfigEditor] ", text)


func _ensure_dir(path: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)


func _save_rules() -> bool:
	if _rules == null:
		return false
	_ensure_dir(_rules_path)
	var err := ResourceSaver.save(_rules, _rules_path)
	if err != OK:
		_set_status("规则保存失败：%s（%d）" % [_rules_path, err])
		return false
	return true


func _save_config() -> bool:
	_ensure_dir(CONFIG_PATH)
	var err := ResourceSaver.save(_config, CONFIG_PATH)
	if err != OK:
		_set_status("配置保存失败：%s（%d）" % [CONFIG_PATH, err])
		return false
	return true


func _save_layout() -> bool:
	_ensure_dir(LAYOUT_PATH)
	var err := ResourceSaver.save(_layout, LAYOUT_PATH)
	if err != OK:
		_set_status("布局保存失败：%s（%d）" % [LAYOUT_PATH, err])
		return false
	return true


# ============================================================
#  UI 基础
# ============================================================
func _apply_theme() -> void:
	var t := Theme.new()
	t.set_font_size("font_size", "Button", FS)
	t.set_font_size("font_size", "Label", FS)
	t.set_font_size("font_size", "LineEdit", FS)
	t.set_font_size("font_size", "SpinBox", FS)
	t.set_font_size("font_size", "OptionButton", FS)
	t.set_font_size("font_size", "RichTextLabel", FS)
	t.set_font_size("font_size", "CheckBox", FS)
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
	l.custom_minimum_size = Vector2(96, 0)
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
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(bar)
	top.add_child(_mk_btn("✕ 退出", func(): get_tree().quit()))

	var names: Array = ["规则", "权重", "插槽", "拓扑生成", "预览", "节点布局"]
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
	_tab_panels.append(_build_layout_tab(body))

	_status = _mk_label("")
	root.add_child(_status)
	_switch_tab(0)


func _switch_tab(idx: int) -> void:
	for i in range(_tab_btns.size()):
		_tab_btns[i].button_pressed = (i == idx)
	for i in range(_tab_panels.size()):
		_tab_panels[i].visible = (i == idx)
	# 切到「节点布局」时按需加载/刷新内嵌的 MapLayoutEditor
	if idx == 5:
		_ensure_layout_editor()
	if _layout_editor_instance != null:
		_layout_editor_instance.set_process_unhandled_input(idx == 5)


func _build_layout_tab(parent: Control) -> Control:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(host)
	_layout_tab_host = host
	return host


func _ensure_layout_editor() -> void:
	if _layout_tab_host == null:
		return
	if _layout_editor_instance != null and is_instance_valid(_layout_editor_instance) and not _layout_editor_dirty:
		return
	if _layout_editor_instance != null and is_instance_valid(_layout_editor_instance):
		_layout_editor_instance.queue_free()
		_layout_editor_instance = null
	if not ResourceLoader.exists(LAYOUT_EDITOR_SCENE):
		_set_status("找不到 MapLayoutEditor 场景：" + LAYOUT_EDITOR_SCENE)
		return
	var packed := load(LAYOUT_EDITOR_SCENE) as PackedScene
	if packed == null:
		_set_status("MapLayoutEditor 场景加载失败")
		return
	var inst := packed.instantiate()
	_layout_tab_host.add_child(inst)
	if inst is Control:
		var c := inst as Control
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layout_editor_instance = inst
	_layout_editor_dirty = false
	_set_status("节点布局页已加载 MapLayoutEditor（生成后会自动刷新）")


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
#  规则页：类型 1-7 的配额 + 曲线 + 开关
# ============================================================
func _build_rules_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("类型配额（上限 / 下限，0 表示不限制 / 不保底）"))
	var header := HBoxContainer.new()
	box.add_child(header)
	var h1 := _mk_label("类型")
	h1.custom_minimum_size = Vector2(96, 0)
	header.add_child(h1)
	var h2 := _mk_label("上限")
	h2.custom_minimum_size = Vector2(48, 0)
	header.add_child(h2)
	var h3 := _mk_label("下限")
	h3.custom_minimum_size = Vector2(48, 0)
	header.add_child(h3)

	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		box.add_child(row)
		var l := _mk_label("%d %s" % [id, entry["name"]])
		l.custom_minimum_size = Vector2(96, 0)
		row.add_child(l)
		var mx := _mk_int_spin(_rules.max_count_for(id) if id != 4 else 1, 0, 9)
		mx.custom_minimum_size = Vector2(48, 0)
		row.add_child(mx)
		var mn := _mk_int_spin(_rules.min_count_for(id) if id != 4 else 1, 0, 9)
		mn.custom_minimum_size = Vector2(48, 0)
		row.add_child(mn)
		_max_spins[id] = mx
		_min_spins[id] = mn

	box.add_child(_mk_check("问号保底（当天至少一个问号）", _rules.question_guarantee))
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

	var save_btn := _mk_btn("保存规则到 " + _rules_path, func(): _on_save_rules_pressed())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)
	return box


func _on_save_rules_pressed() -> void:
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
	_rules.elite_min_layer = int(_find_row_spin(_rules, "精英最早层").value)
	_rules.min_noncombat_per_day = int(_find_row_spin(_rules, "全天非战斗下限").value)
	_rules.intensity_jitter = int(_find_row_spin(_rules, "强度抖动").value)
	_rules.intensity_by_layer = _parse_int_array(_find_row_line(_rules, "强度曲线(按层)").text, _rules.intensity_by_layer)
	_rules.wave_by_layer = _parse_int_array(_find_row_line(_rules, "波次曲线(按层)").text, _rules.wave_by_layer)
	_rules.reinforce_by_layer = _parse_int_array(_find_row_line(_rules, "增援曲线(按层)").text, _rules.reinforce_by_layer)
	_rules.reward_mult_pool = _parse_float_array(_find_row_line(_rules, "倍率池").text, _rules.reward_mult_pool)
	_collect_checks(_rules)
	if _save_rules():
		_set_status("规则已保存：%s" % _rules_path)


# 下面两个查找器通过遍历规则页容器实现，避免再维护一份控件引用表。
func _find_node_by_label_text(node: Node, wanted: String) -> Node:
	if node is Label and (node as Label).text == wanted:
		return node.get_parent()
	for child in node.get_children():
		var found := _find_node_by_label_text(child, wanted)
		if found != null:
			return found
	return null


func _find_row_spin(_unused: Variant, label: String) -> SpinBox:
	var row := _find_node_by_label_text(self, label)
	if row != null:
		for c in row.get_children():
			if c is SpinBox:
				return c as SpinBox
	return _mk_int_spin(0, 0, 9)


func _find_row_line(_unused: Variant, label: String) -> LineEdit:
	var row := _find_node_by_label_text(self, label)
	if row != null:
		for c in row.get_children():
			if c is LineEdit:
				return c as LineEdit
	return _mk_line("")


func _collect_checks(rules: MapGenRules) -> void:
	_collect_check_by_text(rules, "问号保底", "question_guarantee")
	_collect_check_by_text(rules, "每层非战斗保底", "noncombat_per_layer")
	_collect_check_by_text(rules, "精英不相邻", "elite_no_adjacent")
	_collect_check_by_text(rules, "倍率 >1 必须带强度", "reward_mult_requires_intensity")
	_collect_check_by_text(rules, "问号按流派标签加权", "tag_bias_enabled")


func _collect_check_by_text(rules: MapGenRules, text: String, field: String) -> void:
	var found := _find_check_by_text(self, text)
	if found != null:
		rules.set(field, found.button_pressed)


func _find_check_by_text(node: Node, wanted: String) -> CheckBox:
	if node is CheckBox and (node as CheckBox).text == wanted:
		return node as CheckBox
	for child in node.get_children():
		var found := _find_check_by_text(child, wanted)
		if found != null:
			return found
	return null


# ============================================================
#  权重页
# ============================================================
func _build_weights_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("全局类型权重（0=禁用；未列出的类型用默认权重 1.0）"))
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
	var save_btn := _mk_btn("保存权重到配置", func(): _on_save_weights_pressed())
	save_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(save_btn)
	box.add_child(_mk_label("逐节点覆盖在 MapLayoutDefault.tres 的 weight_overrides 中编辑。"))
	return box


func _on_save_weights_pressed() -> void:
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
	if _save_config():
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
	_salt_spin = _mk_int_spin(_config.seed_provider.salt if _config.seed_provider != null else 0, -99999, 99999)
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
	# 重建规则页以刷新数值
	var old: Node = _tab_panels[0]
	old.queue_free()
	_tab_panels[0] = _build_rules_tab(old.get_parent())
	_tab_panels[0].visible = false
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
	if _save_config():
		_set_status("配置已保存：%s" % CONFIG_PATH)


# ============================================================
#  拓扑生成页
# ============================================================
func _build_topology_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("自动生成节点树：写回 MapLayoutDefault.tres 后，可用 MapLayoutEditor 继续手改。"))
	_topo_day_opt = OptionButton.new()
	for d in ["Day 1", "Day 2", "Day 3"]:
		_topo_day_opt.add_item(d)
	_mk_row(box, "天", _topo_day_opt)
	_topo_variant_spin = _mk_int_spin(0, 0, 20)
	_mk_row(box, "变体索引", _topo_variant_spin)
	_topo_counts_edit = _mk_line("1, 2, 1")
	_mk_row(box, "各层节点数", _topo_counts_edit)
	_topo_branch_spin = _mk_int_spin(2, 1, 4)
	_mk_row(box, "分叉数", _topo_branch_spin)
	_topo_mode_opt = OptionButton.new()
	_topo_mode_opt.add_item("相邻连线")
	_topo_mode_opt.add_item("宽连线")
	_mk_row(box, "连线方式", _topo_mode_opt)
	_topo_pool_edit = _mk_line("1, 2, 3, 5, 7")
	_mk_row(box, "中间层随机池", _topo_pool_edit)

	var gen_btn := _mk_btn("生成并写回布局", func(): _on_generate_topology())
	gen_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(gen_btn)
	var edit_btn := _mk_btn("切换到「节点布局」页微调", func(): _switch_tab(5))
	edit_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(edit_btn)
	box.add_child(_mk_label("提示：重新生成会覆盖该变体的节点与连线；奖励/解锁/强度按层内序号继承。"))
	return box


func _variant_array(day: int) -> Array:
	match day:
		1: return _layout.day1_variants
		2: return _layout.day2_variants
		3: return _layout.day3_variants
	return []


func _on_generate_topology() -> void:
	if _layout == null:
		_set_status("没有布局资源")
		return
	var gen := MapTopologyGenerator.new()
	gen.layer_node_counts = _parse_int_array(_topo_counts_edit.text, [1, 2, 1])
	gen.branch_count = int(_topo_branch_spin.value)
	gen.link_mode = MapTopologyGenerator.LinkMode.WIDE if _topo_mode_opt.selected == 1 else MapTopologyGenerator.LinkMode.ADJACENT
	var pool_ids: Array[int] = _parse_int_array(_topo_pool_edit.text, [1, 2, 3, 5, 7])
	var pool: Array[MapNode.NodeType] = []
	for id in pool_ids:
		if id >= 1 and id <= 7 and id != 4:
			pool.append(id as MapNode.NodeType)
	gen.middle_random_pool = pool

	var day: int = _topo_day_opt.selected + 1
	var day_layout: MapLayoutDay = gen.generate(day)
	var variants: Array = _variant_array(day)
	var idx: int = int(_topo_variant_spin.value)
	if idx >= variants.size():
		_set_status("变体索引越界：%d / %d" % [idx, variants.size()])
		return
	# 覆盖拓扑时保留手工配过的奖励/解锁/强度，按层内序号继承
	var old_variant: MapLayoutDay = variants[idx] as MapLayoutDay
	if old_variant != null:
		_inherit_node_settings(day_layout, old_variant)
	match day:
		1: _layout.day1_variants[idx] = day_layout
		2: _layout.day2_variants[idx] = day_layout
		3: _layout.day3_variants[idx] = day_layout
	if _save_layout():
		_layout_editor_dirty = true
		_set_status("Day%d V%d 拓扑已生成并保存（%d 节点，已继承原有奖励/强度配置；切到「节点布局」页会刷新）" % [
			day, idx, day_layout.nodes.size()])


## 重新生成拓扑时，按 (层, 层内序号) 把旧节点的手工配置搬到新节点。
func _inherit_node_settings(new_day: MapLayoutDay, old_day: MapLayoutDay) -> void:
	var by_layer: Dictionary = {}
	for n in old_day.nodes:
		var old_node: MapLayoutNode = n as MapLayoutNode
		if old_node == null:
			continue
		if not by_layer.has(old_node.layer):
			by_layer[old_node.layer] = []
		by_layer[old_node.layer].append(old_node)
	var seen: Dictionary = {}
	for n in new_day.nodes:
		var new_node: MapLayoutNode = n as MapLayoutNode
		if new_node == null:
			continue
		var siblings: Array = by_layer.get(new_node.layer, [])
		var i: int = int(seen.get(new_node.layer, 0))
		seen[new_node.layer] = i + 1
		if i >= siblings.size():
			continue
		var old_node: MapLayoutNode = siblings[i] as MapLayoutNode
		if old_node == null:
			continue
		new_node.unlock_relics = old_node.unlock_relics.duplicate()
		new_node.unlock_units = old_node.unlock_units.duplicate()
		new_node.max_waves = old_node.max_waves
		new_node.reinforcement_count = old_node.reinforcement_count
		new_node.reward_multiplier = old_node.reward_multiplier
		new_node.intensity = old_node.intensity


# ============================================================
#  预览页
# ============================================================
func _build_preview_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	_preview_day_opt = OptionButton.new()
	for d in ["Day 1", "Day 2", "Day 3"]:
		_preview_day_opt.add_item(d)
	_mk_row(box, "天", _preview_day_opt)
	_preview_seed_spin = _mk_int_spin(0, 0, 2147483647)
	_mk_row(box, "run_seed", _preview_seed_spin)
	var btn := _mk_btn("生成预览", func(): _on_preview())
	btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(btn)
	_preview_out = RichTextLabel.new()
	_preview_out.fit_content = true
	_preview_out.custom_minimum_size = Vector2(0, 160)
	_preview_out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_preview_out)
	return box


func _on_preview() -> void:
	if _layout == null:
		return
	var day: int = _preview_day_opt.selected + 1
	var data: MapLevelData = MapGenerator.generate_day(
		day, _layout, [], _config, int(_preview_seed_spin.value))
	if data == null:
		_preview_out.text = "生成失败"
		return
	var lines: Array = []
	lines.append("Day%d · %d 节点" % [day, data.nodes.size()])
	for node in data.nodes:
		var real_type: int = node.node_type
		if real_type == MapNode.NodeType.QUESTION and node.hidden_node_type != -1:
			real_type = node.hidden_node_type
		lines.append("L%d  %s  I%d  W%d  M%.1f  →%d" % [
			node.layer,
			MapConst.get_node_display_name(real_type),
			node.map_data.intensity if node.map_data != null else 0,
			node.map_data.max_waves if node.map_data != null else 0,
			node.map_data.reward_multiplier if node.map_data != null else 1.0,
			node.connected_nodes.size(),
		])
	_preview_out.text = "\n".join(lines)
	_set_status("预览完成")
