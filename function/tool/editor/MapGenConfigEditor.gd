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
const RULES_DIR : String = "res://content/scenes/levels/rules/"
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

## 拓扑语义控件 → 底层数字的映射表（用户不必再填 1,2,3,5,7 这类 ID 串）
const TOPO_LEN_LABELS: Array = ["短（4~5层）", "中（5~6层）", "长（6~7层）", "决战（2层·魂栈→BOSS）"]
const TOPO_WIDTH_LABELS: Array = ["单线（1点）", "双线（2点）", "三线（2~3点）"]
const TOPO_WEAVE_LABELS: Array = ["简单（直连）", "适中（随机分叉）", "复杂（宽覆盖）"]
const TOPO_BOSS_LABELS: Array = ["普通", "偏难 +1", "决战 +2", "终局 +3"]
const TOPO_PRESET_NAMES: Array = ["新手友好", "标准节奏", "高压硬核", "探索多变"]
const TOPO_POS_LABELS: Array = ["靠前", "中段", "靠后", "任意"]
## 路线骨架模式：[显示名, route_pattern 整数]。
const ROUTE_PATTERN_OPTIONS: Array = [
	["随机抽（推荐）", 0], ["三岔汇合", 1], ["瓶颈二选一", 2], ["风险双线", 3],
]

## 起点类型下拉：[显示名, NodeType 整数]，排除 START(废弃) 与 BOSS(末层专用)。
const START_TYPE_OPTIONS: Array = [
	["普通", 1], ["精英", 2], ["宝箱", 3],
	["魂栈", 5], ["英灵殿", 6], ["未知", 7],
]
const RELIC_LABELS: Dictionary = {
	"relic_attack": "攻击", "relic_defense": "防御", "relic_health": "生命",
	"relic_strength": "力量", "relic_faith": "信念", "relic_phoenix": "不死鸟",
}

const FS : int = 7
const COL_BG : Color = Color(0.08, 0.08, 0.10)

var _config: MapGenConfig = null
## 当前正在编辑的配置路径（切换配置时改变；所有保存都写这里）
var _config_path: String = CONFIG_PATH
var _config_paths: Array = []
var _config_opt: OptionButton = null
## 右上角保存栏：保存全部 + 另存（配置/规则/拓扑）
var _save_as_opt: OptionButton = null
var _save_as_edit: LineEdit = null
var _faction_opt: OptionButton = null
var _faction_entries: Array = []
## UnitLevelMap.tres 编辑：关卡列表候选 + 当前选中阵营的字段控件
var _unit_map: UnitLevelMapConfig = null
var _level_list_paths: Array = []
var _faction_name_edit: LineEdit = null
var _day_list_opts: Array = []
var _rules: MapGenRules = null
var _rules_path: String = ""
## 刷新控件值期间为 true，避免控件的 value_changed/text_changed 反向写回内存
var _refreshing: bool = false
var _policy: MapTopologyPolicy = null
var _policy_path: String = ""

var _max_spins: Dictionary = {}
var _min_spins: Dictionary = {}
var _weight_spins: Dictionary = {}

var _status: Label = null
var _tab_btns: Array = []
var _tab_panels: Array = []
## 每个页签在 body 下的根容器（规则等页是 ScrollContainer，测试页是固定 VBox）。
## 页签可见性统一切这里，避免依赖具体内部结构。
var _tab_roots: Array = []

var _preset_opt: OptionButton = null
var _cfg_name_edit: LineEdit = null
var _salt_spin: SpinBox = null
var _resolver_opt: OptionButton = null

## 语义控件：day -> {"len":OptionButton,"width":...,"weave":...,"boss":...,"recipe":{id:{min,max}},"relics":{name:CheckBox},"summary":Label}
var _topo_simple: Dictionary = {}

## 页签索引（测试页放第一位，打开即用）
const TAB_PREVIEW: int = 0
const TAB_TOPO: int = 1
const TAB_RULES: int = 2
const TAB_WEIGHTS: int = 3
const TAB_SLOTS: int = 4

var _preview_faction_opt: OptionButton = null
var _preview_source_label: Label = null
var _preview_config: MapGenConfig = null
var _preview_day_opt: OptionButton = null
var _preview_seed_spin: SpinBox = null
var _preview_out: Label = null
var _preview_canvas: Control = null
var _preview_line_layer: Node2D = null
var _preview_node_layer: Node2D = null
var _preview_last_data: MapLevelData = null
var _preview_last_day: int = 1
var _preview_hint: Label = null


func _ready():
	_scan_config_paths()
	_scan_factions()
	_scan_level_lists()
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
	_unit_map = umc
	if umc.default_entry != null:
		_faction_entries.append({"name": "默认条目", "entry": umc.default_entry, "is_default": true})
	for e in umc.entries:
		if e != null:
			var label: String = e.faction if e.faction != "" else "（未命名阵营）"
			_faction_entries.append({"name": label, "entry": e, "is_default": false})


## 扫描可装配到 Day1~3 槽位的关卡列表资源。
func _scan_level_lists() -> void:
	_level_list_paths.clear()
	var dir := DirAccess.open("res://content/scenes/levels/levellists")
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".tres"):
			var path: String = "res://content/scenes/levels/levellists/" + fname
			if load(path) is LevelListResource:
				_level_list_paths.append(path)
		fname = dir.get_next()
	dir.list_dir_end()
	_level_list_paths.sort()


func _on_select_config(idx: int) -> void:
	if idx < 0 or idx >= _config_paths.size():
		return
	_config_path = _config_paths[idx]
	_load_data()
	call_deferred("_rebuild_ui")
	_set_status("已切换配置：" + _config_path)


## 以当前配置为模板复制一份新配置。内联插槽（权重/种子/解析器）深拷贝，
## 改新配置不会污染原配置；外部预设（规则/拓扑策略）保留引用以便统一调整。
func _on_new_config(n: String = "") -> void:
	if n == "" and _save_as_edit != null:
		n = _save_as_edit.text.strip_edges()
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
		call_deferred("_rebuild_ui")
		_set_status("已创建并切换到：" + path)


## 右上角「保存全部」：把四份内存资源一次性落盘。
## 编辑已在各控件回调里实时写回内存，这里只负责保存。
func _on_save_all() -> void:
	_sync_slots_from_ui()
	_sync_weights_from_ui()
	_sync_rules_from_ui()
	_sync_topology_from_ui()
	_sync_faction_from_ui()
	var ok: bool = true
	if not _save_resource(_config, _config_path, "配置"):
		ok = false
	if _rules != null and _rules_path != "" and not _save_resource(_rules, _rules_path, "规则"):
		ok = false
	if _policy != null and _policy_path != "" and not _save_resource(_policy, _policy_path, "拓扑策略"):
		ok = false
	if _unit_map != null and not _save_resource(_unit_map, UNIT_MAP_PATH, "阵营表"):
		ok = false
	if ok:
		_set_status("已保存全部：配置 / 规则 / 拓扑 / 阵营表")


## 右上角另存下拉：选中项后显示名称输入框，回车提交。
func _on_save_as(idx: int) -> void:
	if _save_as_edit == null:
		return
	if idx < 0:
		return
	_save_as_edit.visible = true
	_save_as_edit.text = ""
	_save_as_edit.grab_focus()
	# 断开旧回调，避免重复连接（显式列出，避免 Array[Callable] 推断问题）
	if _save_as_edit.text_submitted.is_connected(_on_save_as_config):
		_save_as_edit.text_submitted.disconnect(_on_save_as_config)
	if _save_as_edit.text_submitted.is_connected(_on_save_as_rules):
		_save_as_edit.text_submitted.disconnect(_on_save_as_rules)
	if _save_as_edit.text_submitted.is_connected(_on_save_as_topo):
		_save_as_edit.text_submitted.disconnect(_on_save_as_topo)
	match idx:
		0: _save_as_edit.text_submitted.connect(_on_save_as_config)
		1: _save_as_edit.text_submitted.connect(_on_save_as_rules)
		2: _save_as_edit.text_submitted.connect(_on_save_as_topo)
	_save_as_edit.set_meta("save_as_idx", idx)


func _on_save_as_config(_text: String) -> void:
	_on_new_config(_save_as_edit.text.strip_edges())
	_hide_save_as()


func _on_save_as_rules(_text: String) -> void:
	_sync_rules_from_ui()
	_on_save_rules(_save_as_edit.text.strip_edges())
	_hide_save_as()


func _on_save_as_topo(_text: String) -> void:
	_sync_topology_from_ui()
	_on_save_topology(_save_as_edit.text.strip_edges())
	_hide_save_as()


func _hide_save_as() -> void:
	if _save_as_edit != null:
		_save_as_edit.visible = false
		_save_as_edit.text = ""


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


## 切换编辑阵营时，把该 entry 的名字与三天关卡列表填进控件。
## 用 _refreshing 包住，避免填控件的信号反向写回刚选中的 entry。
func _on_faction_selected(idx: int) -> void:
	if _faction_name_edit == null or _day_list_opts.size() < 3:
		return
	_refreshing = true
	if idx < 0 or idx >= _faction_entries.size():
		_faction_name_edit.text = ""
		for opt in _day_list_opts:
			(opt as OptionButton).selected = 0
		_refreshing = false
		return
	var info: Dictionary = _faction_entries[idx]
	var entry: UnitLevelMapEntry = info["entry"] as UnitLevelMapEntry
	if entry != null:
		_faction_name_edit.text = entry.faction
		var lists: Array = [entry.day1, entry.day2, entry.day3]
		for day in range(3):
			var opt: OptionButton = _day_list_opts[day]
			var cur: LevelListResource = lists[day] as LevelListResource
			var sel: int = 0
			if cur != null and cur.resource_path != "":
				sel = _level_list_paths.find(cur.resource_path)
				if sel < 0:
					# 关卡列表不在当前目录候选里（外部资源），补进下拉避免误保存成（无）
					_level_list_paths.append(cur.resource_path)
					opt.add_item(cur.resource_path.get_file())
					sel = _level_list_paths.size() - 1
			opt.selected = sel + 1  # 第 0 项是（无）
	_refreshing = false


## 阵营页控件改动 → 立即写回内存里的 entry（不落盘）。
func _on_faction_ctrl_changed(_v: Variant = null) -> void:
	if _refreshing or _unit_map == null:
		return
	_sync_faction_from_ui()


func _current_faction_entry() -> UnitLevelMapEntry:
	if _faction_opt == null or _faction_opt.selected < 0 or _faction_opt.selected >= _faction_entries.size():
		return null
	var info: Dictionary = _faction_entries[_faction_opt.selected]
	return info["entry"] as UnitLevelMapEntry


func _sync_faction_from_ui() -> void:
	if _unit_map == null or _faction_name_edit == null or _day_list_opts.size() < 3:
		return
	var entry: UnitLevelMapEntry = _current_faction_entry()
	if entry == null:
		return
	entry.faction = _faction_name_edit.text.strip_edges()
	var day_fields: Array = ["day1", "day2", "day3"]
	for day in range(3):
		var opt: OptionButton = _day_list_opts[day]
		var path: String = ""
		if opt.selected > 0 and opt.selected - 1 < _level_list_paths.size():
			path = str(_level_list_paths[opt.selected - 1])
		var res: LevelListResource = null
		if path != "" and ResourceLoader.exists(path):
			res = load(path) as LevelListResource
		match day_fields[day]:
			"day1": entry.day1 = res
			"day2": entry.day2 = res
			"day3": entry.day3 = res


## 保存当前选中阵营的名字 + 三天关卡列表到 UnitLevelMap.tres。
func _on_save_faction() -> void:
	if _unit_map == null:
		_set_status("阵营表未加载")
		return
	_sync_faction_from_ui()
	var entry: UnitLevelMapEntry = _current_faction_entry()
	if entry == null:
		_set_status("没有可编辑的阵营")
		return
	if _save_resource(_unit_map, UNIT_MAP_PATH, "阵营表"):
		_set_status("阵营表已保存：" + entry.faction)


## 新增一个阵营条目：默认条目复制一份，改名字后挂空配置。
func _on_add_faction(name_text: String) -> void:
	var n: String = name_text.strip_edges()
	if n == "":
		_set_status("请先输入新阵营名")
		return
	if _unit_map == null:
		_set_status("阵营表未加载")
		return
	for f in _faction_entries:
		if str(f["name"]) == n:
			_set_status("阵营已存在：" + n)
			return
	var entry: UnitLevelMapEntry = null
	if _unit_map.default_entry != null:
		entry = _unit_map.default_entry.duplicate(true) as UnitLevelMapEntry
	if entry == null:
		entry = UnitLevelMapEntry.new()
	entry.faction = n
	entry.gen_config = null  # 新阵营默认不挂配置，需手动挂载
	_unit_map.entries.append(entry)
	if _save_resource(_unit_map, UNIT_MAP_PATH, "阵营表"):
		_set_status("已新增阵营：" + n)
		call_deferred("_rebuild_ui")


## 删除当前选中的非默认阵营（默认条目不可删）。
func _on_delete_faction() -> void:
	if _faction_opt == null or _faction_opt.selected < 0 or _faction_opt.selected >= _faction_entries.size():
		_set_status("没有可删除的阵营")
		return
	var info: Dictionary = _faction_entries[_faction_opt.selected]
	if bool(info.get("is_default", false)):
		_set_status("默认条目不可删除")
		return
	if _unit_map == null:
		return
	var entry: UnitLevelMapEntry = info["entry"] as UnitLevelMapEntry
	var idx: int = _unit_map.entries.find(entry)
	if idx >= 0:
		_unit_map.entries.remove_at(idx)
		if _save_resource(_unit_map, UNIT_MAP_PATH, "阵营表"):
			_set_status("已删除阵营：" + str(info["name"]))
			call_deferred("_rebuild_ui")


## 切换配置 / 新建配置后重建整窗，避免页签控件仍指向旧资源。
## ★ 必须从信号回调里 call_deferred 调用：直接调用会在按钮/OptionButton 的
##   signal 发射过程中释放该对象，触发 "freed while a signal is being emitted" 崩溃。
##   释放用 queue_free（延迟到帧末），但先 remove_child 让树立即干净，
##   否则 _build_ui 取「最后一个子节点」当页根时会拿到旧节点。
func _rebuild_ui() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_tab_btns.clear()
	_tab_panels.clear()
	_tab_roots.clear()
	_max_spins.clear()
	_min_spins.clear()
	_weight_spins.clear()
	_scan_config_paths()
	_scan_factions()
	_scan_level_lists()
	_build_ui()
	# 重建后预览页的阵营下拉是全新的，按当前 _preview_config 恢复选中项
	if _preview_faction_opt != null and _preview_config != null:
		for i in range(_faction_entries.size()):
			var e: UnitLevelMapEntry = _faction_entries[i]["entry"] as UnitLevelMapEntry
			if e != null and e.gen_config == _preview_config:
				_preview_faction_opt.selected = i
				break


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
	l.custom_minimum_size = Vector2(84, 0)
	l.clip_text = true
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

	# 第一行：配置选择（左，自适应伸缩） + 退出（右）
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	root.add_child(top)
	top.add_child(_mk_label("配置"))

	_config_opt = OptionButton.new()
	_config_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_config_opt.custom_minimum_size = Vector2(90, 0)
	for p in _config_paths:
		_config_opt.add_item(str(p).get_file())
	var sel: int = _config_paths.find(_config_path)
	_config_opt.selected = max(sel, 0)
	_config_opt.item_selected.connect(_on_select_config)
	top.add_child(_config_opt)

	top.add_child(_mk_btn("✕", func(): get_tree().quit()))

	# 第二行：页签（左） + 保存 / 另存（右，常驻右上角）
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(bar)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 2)
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(tabs)
	var names: Array = ["测试", "拓扑", "规则", "权重", "阵营"]
	for i in range(names.size()):
		# 用 bind 显式固定页签索引，避免 lambda 捕获循环变量
		var b := _mk_btn(names[i], _switch_tab.bind(i))
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(38, 16)
		tabs.add_child(b)
		_tab_btns.append(b)

	# 右上角保存组：保存全部 + 三个另存；另存名输入框放在其下方隐藏区，
	# 这里用一个紧凑下拉选择另存对象，避免再占一行。
	var save_group := HBoxContainer.new()
	save_group.add_theme_constant_override("separation", 2)
	bar.add_child(save_group)
	save_group.add_child(_mk_btn("保存全部", func(): _on_save_all()))
	_save_as_opt = OptionButton.new()
	_save_as_opt.add_item("另存配置…")
	_save_as_opt.add_item("另存规则…")
	_save_as_opt.add_item("另存拓扑…")
	_save_as_opt.item_selected.connect(_on_save_as)
	_save_as_opt.custom_minimum_size = Vector2(76, 0)
	save_group.add_child(_save_as_opt)

	# 另存名输入（默认隐藏，点另存项时显示并聚焦）
	_save_as_edit = _mk_line("")
	_save_as_edit.placeholder_text = "另存名称"
	_save_as_edit.custom_minimum_size = Vector2(120, 0)
	_save_as_edit.visible = false
	top.add_child(_save_as_edit)

	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# 顺序与 TAB_* 常量一致：测试 → 拓扑 → 规则 → 权重 → 插槽
	# 每个 _build_*_tab 都会往 body 加一个根容器（ScrollContainer 或 VBox），
	# 记录该根容器供切页使用。
	_add_tab(body, _build_preview_tab(body))
	_add_tab(body, _build_topology_tab(body))
	_add_tab(body, _build_rules_tab(body))
	_add_tab(body, _build_weights_tab(body))
	_add_tab(body, _build_slots_tab(body))

	_status = _mk_label("")
	root.add_child(_status)
	_switch_tab(TAB_PREVIEW)


## 构建函数把内容 VBox 加进 parent 的某个根容器里；取 parent 最后一个子节点作为页根。
func _add_tab(parent: Node, panel: Control) -> void:
	_tab_panels.append(panel)
	var root_node: Node = parent.get_child(parent.get_child_count() - 1)
	_tab_roots.append(root_node)


func _switch_tab(idx: int) -> void:
	for i in range(_tab_btns.size()):
		_tab_btns[i].button_pressed = (i == idx)
	for i in range(_tab_roots.size()):
		var root_node: Node = _tab_roots[i]
		if root_node != null and is_instance_valid(root_node):
			root_node.visible = (i == idx)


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
		l.custom_minimum_size = Vector2(92, 0)
		row.add_child(l)
		var mx := _mk_int_spin(_rules.max_count_for(id) if id != 4 else 1, 0, 9)
		mx.value_changed.connect(_on_rules_ctrl_changed)
		row.add_child(mx)
		var mn := _mk_int_spin(_rules.min_count_for(id) if id != 4 else 1, 0, 9)
		mn.value_changed.connect(_on_rules_ctrl_changed)
		row.add_child(mn)
		_max_spins[id] = mx
		_min_spins[id] = mn

	for spec in [
		["问号保底", _rules.question_guarantee],
		["每层非战斗保底", _rules.noncombat_per_layer],
		["精英不相邻", _rules.elite_no_adjacent],
		["倍率 >1 必须带强度", _rules.reward_mult_requires_intensity],
		["问号按流派标签加权", _rules.tag_bias_enabled],
	]:
		var cb := _mk_check(str(spec[0]), bool(spec[1]))
		cb.toggled.connect(_on_rules_ctrl_changed)
		box.add_child(cb)

	for spec in [
		["精英最早层", _mk_int_spin(_rules.elite_min_layer, 0, 5)],
		["全天非战斗下限", _mk_int_spin(_rules.min_noncombat_per_day, 0, 5)],
		["强度抖动", _mk_int_spin(_rules.intensity_jitter, 0, 2)],
		["强度曲线(按层)", _mk_line(_array_to_text(_rules.intensity_by_layer))],
		["波次上限(按层)", _mk_line(_array_to_text(_rules.wave_by_layer))],
		["强度→启用波次", _mk_line(_array_to_text(_rules.wave_by_intensity))],
		["增援曲线(按层)", _mk_line(_array_to_text(_rules.reinforce_by_layer))],
		["倍率池", _mk_line(_array_to_text(_rules.reward_mult_pool))],
	]:
		var ctl: Control = spec[1]
		if ctl is SpinBox:
			(ctl as SpinBox).value_changed.connect(_on_rules_ctrl_changed)
		elif ctl is LineEdit:
			(ctl as LineEdit).text_changed.connect(_on_rules_ctrl_changed)
		_mk_row(box, str(spec[0]), ctl)
	return box


## 规则页任意控件改动 → 立即写回内存里的 _rules（不落盘）。
## 这样切页/重建都从已更新的内存对象读值，未保存编辑不会丢。
func _on_rules_ctrl_changed(_v: Variant = null) -> void:
	if _rules == null or _refreshing:
		return
	_sync_rules_from_ui()


func _sync_rules_from_ui() -> void:
	if _rules == null:
		return
	var new_max: Dictionary = {}
	var new_min: Dictionary = {}
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		if _max_spins.has(id):
			new_max[id] = int((_max_spins[id] as SpinBox).value)
		if _min_spins.has(id):
			new_min[id] = int((_min_spins[id] as SpinBox).value)
	if not new_max.is_empty():
		_rules.max_per_type = new_max
	if not new_min.is_empty():
		_rules.min_per_type = new_min
	var el: Control = _find_row_control("精英最早层", "SpinBox")
	if el != null:
		_rules.elite_min_layer = int((el as SpinBox).value)
	var nc: Control = _find_row_control("全天非战斗下限", "SpinBox")
	if nc != null:
		_rules.min_noncombat_per_day = int((nc as SpinBox).value)
	var jt: Control = _find_row_control("强度抖动", "SpinBox")
	if jt != null:
		_rules.intensity_jitter = int((jt as SpinBox).value)
	var ib: Control = _find_row_control("强度曲线(按层)", "LineEdit")
	if ib != null:
		_rules.intensity_by_layer = _parse_int_array((ib as LineEdit).text, _rules.intensity_by_layer)
	var wb: Control = _find_row_control("波次上限(按层)", "LineEdit")
	if wb != null:
		_rules.wave_by_layer = _parse_int_array((wb as LineEdit).text, _rules.wave_by_layer)
	var wi: Control = _find_row_control("强度→启用波次", "LineEdit")
	if wi != null:
		_rules.wave_by_intensity = _parse_int_array((wi as LineEdit).text, _rules.wave_by_intensity)
	var rb: Control = _find_row_control("增援曲线(按层)", "LineEdit")
	if rb != null:
		_rules.reinforce_by_layer = _parse_int_array((rb as LineEdit).text, _rules.reinforce_by_layer)
	var mp: Control = _find_row_control("倍率池", "LineEdit")
	if mp != null:
		_rules.reward_mult_pool = _parse_float_array((mp as LineEdit).text, _rules.reward_mult_pool)
	var c1 := _find_check_by_text(self, "问号保底")
	if c1 != null:
		_rules.question_guarantee = c1.button_pressed
	var c2 := _find_check_by_text(self, "每层非战斗保底")
	if c2 != null:
		_rules.noncombat_per_layer = c2.button_pressed
	var c3 := _find_check_by_text(self, "精英不相邻")
	if c3 != null:
		_rules.elite_no_adjacent = c3.button_pressed
	var c4 := _find_check_by_text(self, "倍率 >1 必须带强度")
	if c4 != null:
		_rules.reward_mult_requires_intensity = c4.button_pressed
	var c5 := _find_check_by_text(self, "问号按流派标签加权")
	if c5 != null:
		_rules.tag_bias_enabled = c5.button_pressed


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
	# 编辑已实时写回内存对象；这里只做一次兜底同步再落盘。
	_sync_rules_from_ui()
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
		spin.value_changed.connect(_on_weight_ctrl_changed)
		_mk_row(box, "%d %s 权重" % [id, entry["name"]], spin)
		_weight_spins[id] = spin
	return box


## 权重控件改动 → 立即写回内存里的 weight_provider（不落盘）。
func _on_weight_ctrl_changed(_v: float = 0.0) -> void:
	if _config == null or _refreshing:
		return
	_sync_weights_from_ui()


func _sync_weights_from_ui() -> void:
	if _config == null:
		return
	var provider: MapStaticWeightProvider = _config.weight_provider as MapStaticWeightProvider
	if provider == null:
		provider = MapStaticWeightProvider.new()
		_config.weight_provider = provider
	var entries: Array[MapWeightEntry] = []
	for entry in TYPE_ENTRIES:
		var id: int = int(entry["id"])
		if not _weight_spins.has(id):
			continue
		var w: float = float((_weight_spins[id] as SpinBox).value)
		if w <= 0.0:
			continue
		var we := MapWeightEntry.new()
		we.node_type = id as MapNode.NodeType
		we.weight = w
		entries.append(we)
	provider.entries = entries


func _on_save_weights() -> void:
	_sync_weights_from_ui()
	if _save_resource(_config, _config_path, "配置"):
		_set_status("权重已保存")


# ============================================================
#  插槽页
# ============================================================
func _build_slots_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	box.add_child(_mk_label("规则预设 = 一套可复用的「类型配额 + 强度/波次曲线 + 保底开关」。切换它只换规则表，不动拓扑与关卡。"))
	_preset_opt = OptionButton.new()
	for p in ["默认线", "高压线", "探索线"]:
		_preset_opt.add_item(p)
	_mk_row(box, "规则预设", _preset_opt)
	var load_btn := _mk_btn("载入该预设到规则页", func(): _on_load_preset())
	load_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(load_btn)

	_cfg_name_edit = _mk_line(_config.config_name)
	_cfg_name_edit.text_changed.connect(_on_slots_ctrl_changed)
	_mk_row(box, "配置名", _cfg_name_edit)
	_salt_spin = _mk_int_spin(
		_config.seed_provider.salt if _config.seed_provider != null else 0, -99999, 99999)
	_salt_spin.value_changed.connect(_on_slots_ctrl_changed)
	_mk_row(box, "种子 salt", _salt_spin)

	_resolver_opt = OptionButton.new()
	_resolver_opt.add_item("MapQuotaResolver（规则配额）")
	_resolver_opt.add_item("MapDedupResolver（整天去重）")
	_resolver_opt.selected = 0 if _config.node_resolver is MapQuotaResolver else 1
	_resolver_opt.item_selected.connect(_on_slots_ctrl_changed)
	_mk_row(box, "节点逻辑", _resolver_opt)

	box.add_child(_mk_label("── 阵营与关卡表（UnitLevelMap.tres）──"))
	box.add_child(_mk_label("当前生成配置：" + _config_path))

	_faction_opt = OptionButton.new()
	if _faction_entries.is_empty():
		_faction_opt.add_item("（无阵营数据）")
	else:
		for f in _faction_entries:
			_faction_opt.add_item(str(f["name"]))
		# 默认选中挂了当前配置的阵营，方便确认
		for i in range(_faction_entries.size()):
			var e: UnitLevelMapEntry = _faction_entries[i]["entry"] as UnitLevelMapEntry
			if e != null and e.gen_config != null and e.gen_config.resource_path == _config_path:
				_faction_opt.selected = i
				break
	_faction_opt.item_selected.connect(_on_faction_selected)
	_mk_row(box, "编辑阵营", _faction_opt)

	_faction_name_edit = _mk_line("")
	_faction_name_edit.text_changed.connect(_on_faction_ctrl_changed)
	_mk_row(box, "阵营名字", _faction_name_edit)

	# 三天的关卡列表下拉
	_day_list_opts.clear()
	for day in range(1, 4):
		var opt := OptionButton.new()
		opt.add_item("（无）")
		for p in _level_list_paths:
			opt.add_item(str(p).get_file())
		opt.item_selected.connect(_on_faction_ctrl_changed)
		_day_list_opts.append(opt)
		_mk_row(box, "Day%d 关卡列表" % day, opt)

	var attach_btn := _mk_btn("把当前生成配置挂到该阵营", func(): _on_attach_faction())
	attach_btn.custom_minimum_size = Vector2(0, 18)
	box.add_child(attach_btn)

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 4)
	var new_fac_edit := _mk_line("")
	new_fac_edit.placeholder_text = "新阵营名"
	new_fac_edit.custom_minimum_size = Vector2(100, 0)
	add_row.add_child(new_fac_edit)
	add_row.add_child(_mk_btn("新增阵营", func(): _on_add_faction(new_fac_edit.text)))
	add_row.add_child(_mk_btn("删除选中阵营", func(): _on_delete_faction()))
	box.add_child(add_row)
	box.add_child(_mk_label("关卡列表来自 content/scenes/levels/levellists/；保存后运行期按阵营装配对应战场。"))

	# 初始化字段为当前选中阵营的值
	_on_faction_selected(_faction_opt.selected)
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
	# ★ 不要在这里手动 free ScrollContainer：旧代码 free 后没更新 _tab_roots[]，
	#   切页时访问已释放节点 → "Trying to assign invalid previously freed instance"。
	#   统一走 deferred 整窗重建，保证 _tab_roots / _tab_panels 与真实节点一致。
	call_deferred("_rebuild_ui")
	call_deferred("_switch_tab", TAB_RULES)


## 插槽页控件改动 → 立即写回内存里的 _config（不落盘）。
func _on_slots_ctrl_changed(_v: Variant = null) -> void:
	if _refreshing:
		return
	_sync_slots_from_ui()


func _sync_slots_from_ui() -> void:
	if _config == null or _cfg_name_edit == null:
		return
	_config.config_name = _cfg_name_edit.text
	if _config.seed_provider == null:
		_config.seed_provider = MapSeedProvider.new()
	if _salt_spin != null:
		_config.seed_provider.salt = int(_salt_spin.value)
	if _resolver_opt != null:
		if _resolver_opt.selected == 0:
			if not (_config.node_resolver is MapQuotaResolver):
				_config.node_resolver = MapQuotaResolver.new()
		else:
			if not (_config.node_resolver is MapDedupResolver):
				_config.node_resolver = MapDedupResolver.new()
	_config.rules = _rules
	_config.topology_policy = _policy


func _on_save_slots() -> void:
	_sync_slots_from_ui()
	if _save_resource(_config, _config_path, "配置"):
		_set_status("配置已保存：" + _config_path)


# ============================================================
#  拓扑规则页（语义化：风格预设 + 中文选项，数字映射在后台）
# ============================================================

func _mk_opt(items: Array, selected: int) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.selected = selected
	return o


## 起点类型整数 → 下拉索引；找不到时回退到"普通"(索引0)。
func _start_type_index(t: int) -> int:
	for i in range(START_TYPE_OPTIONS.size()):
		if int(START_TYPE_OPTIONS[i][1]) == t:
			return i
	return 0


## 起点类型下拉索引 → NodeType 整数。
func _start_type_value(idx: int) -> int:
	if idx < 0 or idx >= START_TYPE_OPTIONS.size():
		return 1
	return int(START_TYPE_OPTIONS[idx][1])


## 把一天的语义选项翻译成底层 rule 数字。
func _topo_sel(day: int, key: String, fallback: int) -> int:
	var d: Dictionary = _topo_simple.get(day, {})
	var ctl = d.get(key, null)
	if ctl is OptionButton:
		return (ctl as OptionButton).selected
	return int(d.get(key, fallback))


func _topo_values(day: int) -> Dictionary:
	var d: Dictionary = _topo_simple.get(day, {})
	var len_idx: int = _topo_sel(day, "len", 0)
	var width_idx: int = _topo_sel(day, "width", 1)
	var weave_idx: int = _topo_sel(day, "weave", 0)
	var boss_idx: int = _topo_sel(day, "boss", 0)
	var min_l: int = 4
	var max_l: int = 5
	match len_idx:
		0: min_l = 4; max_l = 5   # Day1：起点+2~3中间+BOSS = 走 4~5 个节点
		1: min_l = 5; max_l = 6   # Day2：走 5~6 个节点
		2: min_l = 6; max_l = 7
		3: min_l = 2; max_l = 2   # Day3：魂栈起点→BOSS = 走 2 个节点
	var nmin: int = 3
	var nmax: int = 3
	match width_idx:
		0: nmin = 2; nmax = 2
		1: nmin = 3; nmax = 3
		2: nmin = 4; nmax = 4   # 宽档=4（更挤，谨慎用）；标准=3 最易读
	var branch: int = 1
	var link_mode: int = 0
	var vary: bool = false
	match weave_idx:
		0: branch = 1; link_mode = 0; vary = false
		1: branch = 2; link_mode = 0; vary = true   # 适中=随机分叉，每次不同
		2: branch = 2; link_mode = 1; vary = false  # 宽覆盖固定全连
	# 决战日（len_idx==3）：2 层，魂栈起点直连 BOSS，无中间层
	if len_idx == 3:
		nmin = 1; nmax = 1; branch = 1; link_mode = 0; vary = false
	var recipe: Dictionary = {}
	var recipe_spins: Dictionary = d.get("recipe", {})
	var recipe_pos: Dictionary = {}
	for id in recipe_spins:
		var pair: Dictionary = recipe_spins[id]
		var mn: int = int((pair["min"] as SpinBox).value)
		var mx: int = int((pair["max"] as SpinBox).value)
		recipe[int(id)] = Vector2i(mn, maxi(mx, mn))
		recipe_pos[int(id)] = int((pair["pos"] as OptionButton).selected)
	var relics: Array[String] = []
	var relic_cbs: Dictionary = d.get("relics", {})
	for relic_name in relic_cbs:
		var cb: CheckBox = relic_cbs[relic_name]
		if cb != null and cb.button_pressed:
			relics.append(str(relic_name))
	return {
		"min_layers": min_l, "max_layers": max_l,
		"nmin": nmin, "nmax": nmax,
		"branch": branch, "link_mode": link_mode, "vary_links": vary,
		"bonus": boss_idx, "intensity": _topo_sel(day, "intensity", 0),
		"pattern": _topo_sel(day, "pattern", 0),
		"start": _start_type_value(_topo_sel(day, "start", 0)),
		"recipe": recipe, "recipe_pos": recipe_pos, "relics": relics,
	}


func _topo_summary(day: int) -> String:
	var v: Dictionary = _topo_values(day)
	var len_idx: int = _topo_sel(day, "len", 0)
	var weave_idx: int = _topo_sel(day, "weave", 0)
	var parts: Array = []
	if len_idx == 3:
		parts.append("决战2层 魂栈→BOSS")
	else:
		parts.append("L%d~%d" % [v["min_layers"], v["max_layers"]])
		parts.append("每层%d~%d点" % [v["nmin"], v["nmax"]])
		parts.append(str(TOPO_WEAVE_LABELS[weave_idx]))
		var recipe: Dictionary = v["recipe"]
		var bits: Array = []
		for id in recipe:
			var q: Vector2i = recipe[id]
			if q.y <= 0:
				continue
			var nm: String = ""
			for entry in TYPE_ENTRIES:
				if int(entry["id"]) == int(id):
					nm = str(entry["name"])
					break
			bits.append("%s%d~%d" % [nm, q.x, q.y])
		if not bits.is_empty():
			parts.append("配方 " + " ".join(bits))
	parts.append(str(TOPO_BOSS_LABELS[int(v["bonus"])]))
	return "  →  " + " · ".join(parts)


func _on_topo_simple_changed(day: int, _key: String, _value: int) -> void:
	if not _topo_simple.has(day):
		return
	# 控件本身保存选中项，字典里存的是控件引用，不要再覆盖成整数
	var lbl: Label = _topo_simple[day].get("summary") as Label
	if lbl != null:
		lbl.text = _topo_summary(day)
	_sync_topology_from_ui()


## 拓扑语义控件改动 → 立即写回内存里的 _policy（不落盘）。
func _sync_topology_from_ui() -> void:
	if _policy == null or _refreshing:
		return
	for day in range(1, 4):
		var rule: MapTopologyDayRule = _policy.get_rule(day)
		if rule == null:
			continue
		var v: Dictionary = _topo_values(day)
		rule.min_layers = int(v["min_layers"])
		rule.max_layers = int(v["max_layers"])
		rule.middle_nodes_min = int(v["nmin"])
		rule.middle_nodes_max = int(v["nmax"])
		rule.branch_count = int(v["branch"])
		rule.link_mode = int(v["link_mode"])
		rule.vary_links = bool(v["vary_links"])
		rule.boss_intensity_bonus = int(v["bonus"])
		rule.intensity_bonus = int(v["intensity"])
		rule.route_pattern = int(v["pattern"])
		rule.start_node_type = int(v["start"]) as MapNode.NodeType
		var recipe: Dictionary = v["recipe"]
		rule.quota_normal = recipe.get(MapNode.NodeType.NORMAL, Vector2i.ZERO)
		rule.quota_elite = recipe.get(MapNode.NodeType.ELITE, Vector2i.ZERO)
		rule.quota_treasure = recipe.get(MapNode.NodeType.TREASURE, Vector2i.ZERO)
		rule.quota_forge = recipe.get(MapNode.NodeType.FORGE, Vector2i.ZERO)
		rule.quota_chapel = recipe.get(MapNode.NodeType.CHAPEL, Vector2i.ZERO)
		rule.quota_question = recipe.get(MapNode.NodeType.QUESTION, Vector2i.ZERO)
		var rpos: Dictionary = v["recipe_pos"]
		rule.pos_normal = rpos.get(MapNode.NodeType.NORMAL, 0)
		rule.pos_elite = rpos.get(MapNode.NodeType.ELITE, 2)
		rule.pos_treasure = rpos.get(MapNode.NodeType.TREASURE, 1)
		rule.pos_forge = rpos.get(MapNode.NodeType.FORGE, 1)
		rule.pos_chapel = rpos.get(MapNode.NodeType.CHAPEL, 1)
		rule.pos_question = rpos.get(MapNode.NodeType.QUESTION, 3)
		rule.boss_unlock_relics = v["relics"]


func _apply_topo_preset(idx: int) -> void:
	# 四套预设 = 三天的「骨架档位 + 节点配方」，比逐个填数字直观得多。
	# 配方 key 是类型 ID（1普通 2精英 3宝箱 5魂栈 6英灵殿 7未知），value=[最少,最多]。
	var presets: Array = [
		# 新手友好：节点少、精英少、宝箱和未知多
		[
			{"len":0,"width":1,"weave":1,"boss":0,"recipe":{1:[2,3],2:[0,1],3:[1,2],7:[1,1]}},
			{"len":0,"width":1,"weave":0,"boss":0,"recipe":{1:[2,3],2:[1,1],3:[1,2],7:[1,1]}},
			{"len":3,"width":0,"weave":0,"boss":1,"start":5,"recipe":{}},
		],
		# 标准节奏：精英稳定 1~2 个，问号点缀
		[
			{"len":0,"width":1,"weave":1,"boss":0,"recipe":{1:[2,3],2:[1,1],3:[1,1],7:[1,2]}},
			{"len":1,"width":1,"weave":1,"boss":0,"recipe":{1:[2,3],2:[1,2],3:[1,1],5:[0,1],7:[1,1]}},
			{"len":3,"width":0,"weave":0,"boss":2,"start":5,"recipe":{}},
		],
		# 高压硬核：精英多、未知多、非战斗少
		[
			{"len":1,"width":1,"weave":2,"boss":1,"recipe":{1:[2,3],2:[2,3],3:[0,1],7:[1,2]}},
			{"len":2,"width":1,"weave":2,"boss":1,"recipe":{1:[2,4],2:[2,3],5:[1,1],7:[1,2]}},
			{"len":3,"width":0,"weave":0,"boss":3,"start":5,"recipe":{}},
		],
		# 探索多变：魂栈 / 英灵殿 / 宝箱多，战斗少
		[
			{"len":0,"width":1,"weave":1,"boss":0,"recipe":{1:[1,2],3:[2,2],5:[1,1],6:[1,1],7:[1,2]}},
			{"len":2,"width":1,"weave":2,"boss":1,"recipe":{1:[1,2],3:[1,2],5:[1,2],6:[1,1],7:[2,2]}},
			{"len":3,"width":0,"weave":0,"boss":1,"start":5,"recipe":{}},
		],
	]
	if idx < 0 or idx >= presets.size():
		return
	var days: Array = presets[idx]
	for day in range(1, 4):
		if not _topo_simple.has(day):
			continue
		var cfg: Dictionary = days[day - 1]
		for k in ["len", "width", "weave", "boss"]:
			var opt: OptionButton = _topo_simple[day].get(k) as OptionButton
			if opt != null:
				opt.selected = int(cfg[k])
		# 路线模式：预设没写时回退 0（随机抽）
		var pat_opt: OptionButton = (_topo_simple[day] as Dictionary).get("pattern") as OptionButton
		if pat_opt != null:
			pat_opt.selected = clampi(int(cfg.get("pattern", 0)), 0, 3)
		# 起点类型：预设没写时回退普通(1)
		var start_opt: OptionButton = (_topo_simple[day] as Dictionary).get("start") as OptionButton
		if start_opt != null:
			start_opt.selected = _start_type_index(int(cfg.get("start", 1)))
		var recipe_spins: Dictionary = (_topo_simple[day] as Dictionary).get("recipe", {})
		var cfg_recipe: Dictionary = cfg.get("recipe", {})
		# 默认位置倾向：普通靠前、精英靠后、补给中段、未知任意
		var default_pos: Dictionary = {
			MapNode.NodeType.NORMAL: 0, MapNode.NodeType.ELITE: 2,
			MapNode.NodeType.TREASURE: 1, MapNode.NodeType.FORGE: 1,
			MapNode.NodeType.CHAPEL: 1, MapNode.NodeType.QUESTION: 3,
		}
		for id in recipe_spins:
			var pair: Dictionary = recipe_spins[id]
			var q: Array = cfg_recipe.get(int(id), [0, 0])
			(pair["min"] as SpinBox).value = int(q[0])
			(pair["max"] as SpinBox).value = int(q[1])
			var pos_opt: OptionButton = pair["pos"] as OptionButton
			pos_opt.selected = int(q[2]) if q.size() > 2 else int(default_pos.get(int(id), 3))
		var lbl: Label = _topo_simple[day].get("summary") as Label
		if lbl != null:
			lbl.text = _topo_summary(day)
	_sync_topology_from_ui()
	_set_status("已套用风格：" + TOPO_PRESET_NAMES[idx] + "（记得点保存拓扑策略）")


func _build_topology_tab(parent: Control) -> Control:
	var box := _make_scroll_tab(parent)
	_topo_simple.clear()
	box.add_child(_mk_label("选一种风格一键套用，再按天微调。保存后到「测试预览」验证。"))

	var preset := _mk_opt(TOPO_PRESET_NAMES, 1)
	preset.item_selected.connect(_apply_topo_preset)
	_mk_row(box, "地图风格", preset)

	if _policy == null:
		box.add_child(_mk_label("没有拓扑策略，请先在「插槽与阵营」页配置。"))
		return box

	for day in range(1, 4):
		box.add_child(_mk_label("── 第 %d 天 ──" % day))
		var rule: MapTopologyDayRule = _policy.get_rule(day)
		if rule == null:
			rule = MapTopologyDayRule.new()
			match day:
				1: _policy.day1_rule = rule
				2: _policy.day2_rule = rule
				3: _policy.day3_rule = rule

		# 由底层数字反推语义选项的初始选中项
		var len_idx: int = 0
		if rule.min_layers == 2 and rule.max_layers == 2: len_idx = 3
		elif rule.min_layers >= 6: len_idx = 2
		elif rule.min_layers >= 5: len_idx = 1
		var width_idx: int = 1
		if rule.middle_nodes_max <= 1: width_idx = 0
		elif rule.middle_nodes_max >= 3: width_idx = 2
		var weave_idx: int = 0
		if rule.link_mode == 1: weave_idx = 2
		elif rule.branch_count >= 2: weave_idx = 1
		var boss_idx: int = clampi(rule.boss_intensity_bonus, 0, 3)

		var d: Dictionary = {"len": len_idx, "width": width_idx, "weave": weave_idx, "boss": boss_idx}
		_topo_simple[day] = d

		# 路线骨架模式
		var pat_labels: Array = []
		for opt_pair in ROUTE_PATTERN_OPTIONS:
			pat_labels.append(str(opt_pair[0]))
		var pat_idx: int = clampi(rule.route_pattern, 0, 3)
		var pat_opt := _mk_opt(pat_labels, pat_idx)
		pat_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "pattern"))
		_mk_row(box, "路线模式", pat_opt)
		d["pattern"] = pat_opt

		var start_labels: Array = []
		for opt_pair in START_TYPE_OPTIONS:
			start_labels.append(str(opt_pair[0]))
		var start_opt := _mk_opt(start_labels, _start_type_index(int(rule.start_node_type)))
		start_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "start"))
		_mk_row(box, "起点类型", start_opt)
		d["start"] = start_opt

		var len_opt := _mk_opt(TOPO_LEN_LABELS, len_idx)
		len_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "len"))
		_mk_row(box, "路线长度", len_opt)
		d["len"] = len_opt
		var width_opt := _mk_opt(TOPO_WIDTH_LABELS, width_idx)
		width_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "width"))
		_mk_row(box, "路线宽度", width_opt)
		d["width"] = width_opt
		var weave_opt := _mk_opt(TOPO_WEAVE_LABELS, weave_idx)
		weave_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "weave"))
		_mk_row(box, "分岔程度", weave_opt)
		d["weave"] = weave_opt
		var boss_opt := _mk_opt(TOPO_BOSS_LABELS, boss_idx)
		boss_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "boss"))
		_mk_row(box, "守关难度", boss_opt)
		d["boss"] = boss_opt
		var intensity_opt := _mk_opt(["正常", "全天 +1", "全天 +2"], clampi(rule.intensity_bonus, 0, 2))
		intensity_opt.item_selected.connect(_on_topo_simple_changed.bind(day, "intensity"))
		_mk_row(box, "全场强度", intensity_opt)
		d["intensity"] = intensity_opt

		# ★ 节点配方：每种类型直接填 (最少, 最多)，seed 决定实际数量、位置洗牌。
		#   取代旧的 middle_pool + rules 配额 + 权重那套间接链路。
		box.add_child(_mk_label("── 节点配方（填 0~0 表示不要这种节点）──"))
		var recipe_spins: Dictionary = {}
		var recipe_specs: Array = [
			[MapNode.NodeType.NORMAL, "普通", rule.quota_normal, rule.pos_normal],
			[MapNode.NodeType.ELITE, "精英", rule.quota_elite, rule.pos_elite],
			[MapNode.NodeType.TREASURE, "宝箱", rule.quota_treasure, rule.pos_treasure],
			[MapNode.NodeType.FORGE, "魂栈", rule.quota_forge, rule.pos_forge],
			[MapNode.NodeType.CHAPEL, "英灵殿", rule.quota_chapel, rule.pos_chapel],
			[MapNode.NodeType.QUESTION, "未知", rule.quota_question, rule.pos_question],
		]
		for spec in recipe_specs:
			var tid: int = int(spec[0])
			var tname: String = str(spec[1])
			var q: Vector2i = spec[2]
			var pos_idx: int = int(spec[3])
			var min_spin := _mk_int_spin(q.x, 0, 12)
			min_spin.custom_minimum_size = Vector2(46, 0)
			min_spin.value_changed.connect(_on_topo_recipe_changed.bind(day))
			var max_spin := _mk_int_spin(q.y, 0, 12)
			max_spin.custom_minimum_size = Vector2(46, 0)
			max_spin.value_changed.connect(_on_topo_recipe_changed.bind(day))
			var pos_opt := _mk_opt(TOPO_POS_LABELS, pos_idx)
			pos_opt.item_selected.connect(_on_topo_recipe_changed.bind(day))
			var rr := HBoxContainer.new()
			rr.add_child(_mk_label("  %s" % tname))
			rr.add_child(min_spin)
			rr.add_child(_mk_label("~"))
			rr.add_child(max_spin)
			rr.add_child(pos_opt)
			box.add_child(rr)
			recipe_spins[tid] = {"min": min_spin, "max": max_spin, "pos": pos_opt}
		d["recipe"] = recipe_spins
		box.add_child(_mk_label("数量 最少~最多；位置：靠前=开局、中段=补给、靠后=精英。种子决定段内落点。"))

		# BOSS 遗物：中文复选，替代 relic_attack 这类字符串
		var relic_row := HBoxContainer.new()
		var relic_cbs: Dictionary = {}
		for rid in RELIC_LABELS:
			var cb := _mk_check(str(RELIC_LABELS[rid]), rule.boss_unlock_relics.has(str(rid)))
			cb.toggled.connect(_on_topo_relic_toggled.bind(day, str(rid)))
			relic_row.add_child(cb)
			relic_cbs[str(rid)] = cb
		_mk_row(box, "守关奖励", relic_row)
		d["relics"] = relic_cbs

		var summary := _mk_label("")
		d["summary"] = summary
		box.add_child(summary)
		summary.text = _topo_summary(day)

	return box


func _on_topo_recipe_changed(day: int, _value: float = 0.0) -> void:
	var lbl: Label = _topo_simple.get(day, {}).get("summary") as Label
	if lbl != null:
		lbl.text = _topo_summary(day)
	_sync_topology_from_ui()


func _on_topo_relic_toggled(_day: int, _rid: String, _on: bool) -> void:
	_sync_topology_from_ui()


func _on_save_topology(save_as: String = "") -> void:
	if _policy == null:
		return
	_sync_topology_from_ui()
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
	# 固定布局：页眉（阵营/天数/seed）和页脚（悬停信息）常驻，只有画布区滚动。
	# 这样信息条永远贴在标签组下方，不会随滚轮滚到 UI 底下看不见。
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 2)
	parent.add_child(box)

	# 页眉合并成一行，尽量给 400×240 画布留空间
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	box.add_child(header)
	_preview_faction_opt = OptionButton.new()
	for f in _faction_entries:
		_preview_faction_opt.add_item(str(f["name"]))
	if _preview_faction_opt.item_count == 0:
		_preview_faction_opt.add_item("（无阵营数据）")
	_preview_faction_opt.item_selected.connect(_on_preview_faction_changed)
	header.add_child(_preview_faction_opt)

	_preview_day_opt = OptionButton.new()
	for d in ["Day 1", "Day 2", "Day 3"]:
		_preview_day_opt.add_item(d)
	header.add_child(_preview_day_opt)

	_preview_seed_spin = _mk_int_spin(0, 0, 2147483647)
	_preview_seed_spin.custom_minimum_size = Vector2(90, 0)
	header.add_child(_preview_seed_spin)
	header.add_child(_mk_btn("生成", func(): _on_preview()))
	# ★ 读入存档 seed：填成游戏存档的 run_seed 后，预览拓扑/类型与实机 1:1 一致。
	var seed_slot := _mk_int_spin(1, 1, 8)
	seed_slot.custom_minimum_size = Vector2(46, 0)
	seed_slot.tooltip_text = "要读取的存档槽位"
	header.add_child(seed_slot)
	header.add_child(_mk_btn("复现存档地图", func(): _on_load_save_seed(int(seed_slot.value))))
	_preview_source_label = _mk_label("")
	_preview_source_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_preview_source_label)

	# 只有画布区可滚动：页眉页脚不进滚动容器，永远可见。
	var canvas_scroll := ScrollContainer.new()
	canvas_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(canvas_scroll)

	# 画布：与局内 MapScene 的逻辑视口严格一致 —— 400×240（project.godot 的
	# viewport_width/height，背景图 mapui_scene_*.png 也是原生 400×240）。
	# 用居中壳包住，画布本身绝不被拉宽，否则节点会溢出、背景被放大。
	var canvas_holder := CenterContainer.new()
	canvas_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_scroll.add_child(canvas_holder)
	_preview_canvas = Control.new()
	_preview_canvas.custom_minimum_size = Vector2(400, 240)
	_preview_canvas.size_flags_horizontal = 0
	_preview_canvas.size_flags_vertical = 0
	canvas_holder.add_child(_preview_canvas)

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

	# 用普通 Label，直接继承工具紧凑主题的 7px 字号。
	# RichTextLabel 的 bbcode 会用自带默认字号，覆盖 override 也压不下来，
	# 曾把页脚撑成几行、把 400×240 画布挤成窄条。
	_preview_out = _mk_label("")
	_preview_out.custom_minimum_size = Vector2(0, 18)
	_preview_out.size_flags_vertical = 0
	_preview_out.clip_text = true
	box.add_child(_preview_out)
	_clear_preview_node_info()
	return box


func _auto_preview() -> void:
	# 默认选中第一阵营（通常是默认条目），用它挂的配置生成
	if _preview_faction_opt != null and _preview_faction_opt.item_count > 0:
		_preview_faction_opt.selected = 0
		_on_preview_faction_changed(0)
	else:
		_on_preview()


## 选阵营 → 取该阵营 entry 挂的 gen_config → 用它生成预览。
func _on_preview_faction_changed(idx: int) -> void:
	_preview_config = null
	if idx >= 0 and idx < _faction_entries.size():
		var entry: UnitLevelMapEntry = _faction_entries[idx]["entry"] as UnitLevelMapEntry
		if entry != null:
			_preview_config = entry.gen_config
	var cfg_name: String = "无配置"
	if _preview_config != null:
		cfg_name = _preview_config.config_name
		if _preview_config.resource_path != "":
			cfg_name += "（" + _preview_config.resource_path.get_file() + "）"
	if _preview_source_label != null:
		_preview_source_label.text = "使用配置：" + cfg_name
	_on_preview()


## 从 user://saves/slot_N.tres 读入 run_seed，让预览与实机地图 1:1 对齐。
func _on_load_save_seed(slot: int) -> void:
	var path: String = "user://saves/slot_%d.tres" % slot
	if not ResourceLoader.exists(path):
		_set_status("存档不存在：" + path)
		return
	var save_res: Resource = load(path)
	if save_res == null or not ("run_seed" in save_res):
		_set_status("存档无 run_seed 字段：" + path)
		return
	var seed_val: int = int(save_res.get("run_seed"))
	if _preview_seed_spin != null:
		_preview_seed_spin.value = seed_val
	_on_preview()
	_set_status("已读入存档 slot %d 的 run_seed=%d，预览与实机一致" % [slot, seed_val])


func _on_preview() -> void:
	# 优先用阵营挂的配置；没挂就回退到顶部当前编辑的配置
	var cfg: MapGenConfig = _preview_config if _preview_config != null else _config
	if cfg == null or cfg.topology_policy == null:
		_preview_out.text = "该阵营未挂配置或缺少拓扑策略（请到「插槽与阵营」页挂载）"
		if _preview_hint != null:
			_preview_hint.text = "该阵营未挂配置"
		return
	var day: int = _preview_day_opt.selected + 1
	var data: MapLevelData = MapGenerator.generate_day(
		day, [], cfg, int(_preview_seed_spin.value))
	if data == null:
		_preview_out.text = "生成失败"
		if _preview_hint != null:
			_preview_hint.text = "生成失败"
		return
	_preview_last_data = data
	_preview_last_day = day
	_draw_preview(data, day)
	_set_status("预览完成：%s · Day%d · %d 节点" % [
		cfg.config_name, day, data.nodes.size()])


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
			# ★ 长斜线修正：与局内 MapScene 同源叠加横向微调
			px += n.display_offset_x
			var py: float = MapConst.compute_layer_node_y(
				n.layer, max_layer, top_offset, layer_height)
			# ★ 个体随机抖动：与局内同源，保证预览和实机一致
			pos_map[n] = Vector2(px, py) + n.display_jitter

	for n in data.nodes:
		var from_pos: Vector2 = pos_map.get(n, n.position)
		for conn in n.connected_nodes:
			var to_pos: Vector2 = pos_map.get(conn, conn.position)
			# 端点内缩到节点边缘，虚线不插进图标
			var dir: Vector2 = (to_pos - from_pos).normalized()
			var gap: float = MapConst.MAP_NODE_SIZE.x * 0.5 + 2.0
			var start: Vector2 = from_pos + dir * gap
			var end: Vector2 = to_pos - dir * gap
			if start.distance_to(end) > 1.0:
				# ★ 与局内同源的柔和虚线曲线（自绘节点）。预览全是未经过节点 → 统一白色
				var line := MapDashedLine.new()
				line.setup(start, end, MapConst.MAP_LINE_COLOR, MapConst.MAP_LINE_WIDTH)
				line.dash_on = MapConst.MAP_LINE_DASH_ON
				line.dash_off = MapConst.MAP_LINE_DASH_OFF
				# ★ 与局内同源：弧度按水平位置左右对称外凸
				line.curve = MapConst.compute_line_curve(start, end, canvas_width - 80.0)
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
	var head: String = "%s  L%d  出边 %d" % [
		MapConst.get_node_display_name(n.node_type), n.layer, n.connected_nodes.size()]
	if n.node_type == MapNode.NodeType.QUESTION:
		head += "  （实际：%s）" % MapConst.get_node_display_name(real_type)
	var detail: String = ""
	if md != null:
		detail = "强度 I%d · 波次 %d · 增援 %d · 倍率 ×%.1f · 目标 %s" % [
			md.intensity, md.max_waves, md.reinforcement_count,
			md.reward_multiplier, _preview_objective_name(n.objective_type)]
	_preview_out.text = head + "   " + detail


func _clear_preview_node_info() -> void:
	if _preview_out == null:
		return
	_preview_out.text = "悬停节点查看强度 / 波次 / 倍率；图标、连线、布局均与局内 MapScene 一致。"


func _preview_objective_name(t: int) -> String:
	match t:
		MapData.ObjectiveType.CAPTURE: return "占领"
		MapData.ObjectiveType.FLAG: return "夺旗"
		MapData.ObjectiveType.ASSAULT: return "突进"
		_: return "全灭"