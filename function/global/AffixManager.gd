extends Node

# ============================================================
#  AffixManager — 装备词条
# ============================================================

# ★ v7.68：部位化 Build 固定「每件防具 1 个词条槽」；
# 品质只决定词条取值档（quality_values），不再决定词条数量。
const QUALITY_AFFIX_COUNT : Dictionary = {
	"common": 1,
	"rare": 1,
	"epic": 1,
	"legendary": 1,
}

var _affixes : Dictionary = {}
var _by_type : Dictionary = {}


func _ready():
	load_affixes()


func load_affixes():
	var path : String = Config.PATHS.AFFIX_DATA
	if not FileAccess.file_exists(path):
		push_error("词条数据不存在: " + path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not (data is Dictionary):
		return
	_affixes = data
	_by_type.clear()
	for aid in _affixes:
		var d : Dictionary = _affixes[aid]
		var t : String = d.get("type", "")
		if not _by_type.has(t):
			_by_type[t] = []
		_by_type[t].append(aid)
	print("[AffixManager] 加载 %d 个词条" % _affixes.size())


func get_affix(affix_id: String) -> Dictionary:
	return _affixes.get(affix_id, {})


func get_affix_count_for_quality(quality: String) -> int:
	return int(QUALITY_AFFIX_COUNT.get(quality, 0))


## ★ v8.x：按防具流派标签返回「可能抽到」的词条 id 列表（与 roll_affixes 的标签池口径一致）。
## 图鉴/防具详情展示用：只列标签与防具 tags 有交集的词条；空标签词条为通用池，不在此列出。
func get_affix_ids_for_tags(item_tags: Array) -> Array:
	var result : Array = []
	for aid in _affixes:
		var d : Dictionary = _affixes[aid]
		var affix_tags : Array = d.get("tags", [])
		if affix_tags.is_empty():
			continue
		for t in affix_tags:
			if t in item_tags:
				result.append(aid)
				break
	return result


## ★ v8.x（第20条）：词条整行文案——「名称［精良 ×1.25］：描述（含实际生效值）」。
##   装备详情、roll 结果、落位确认共用；每条词条自带自己的倍率档（普通 ×1.0 也标出档名）。
func format_affix_line(affix: Dictionary, unit = null) -> String:
	var aid : String = str(affix.get("id", ""))
	var d : Dictionary = get_affix(aid)
	var label : String = str(d.get("name", aid if aid != "" else "?"))
	var mult : float = BuildManager.get_affix_mult(affix)
	var tier : String = BuildManager.get_affix_mult_name(mult)
	var tag : String = "［%s ×%s］" % [tier, BuildManager.fmt_multiplier(mult) if mult > 1.0 else "1.0"]
	return "%s%s：%s" % [label, tag, format_description(aid, int(affix.get("value", 0)), unit, mult)]


## ★ v8.x：词条描述。
##   unit 为空 → 静态描述（数值为档位原值，文案自带「（随X放大）」提示依赖属性）；
##   unit 非空 → 按该单位有效属性把 {v} 换算成实际生效值，并写出依赖关系：
##     · 带 {v} 的词条： 「吸血 +7.5%（信仰 5：15×5÷10×1.25）」
##     · 无 {v} 的施加/消费词条：「攻击施加灼烧（智力 12：×1.2×1.25 → 67）」
##   mult = 该词条自己的独立倍率（普通 1.0 / 精良 1.25 / 卓越 1.5 / 完美 2.0，旧存档缺省 1.0）。
func format_description(affix_id: String, value: int, unit = null, mult: float = 1.0) -> String:
	var d : Dictionary = get_affix(affix_id)
	if d.is_empty():
		return affix_id
	mult = clampf(mult, BuildManager.AFFIX_MULT_MIN, BuildManager.AFFIX_MULT_MAX)
	var desc : String = str(d.get("description", ""))
	var mult_txt : String = "" if mult <= 1.0 else "×%s" % BuildManager.fmt_multiplier(mult)
	var scale_attr : bool = bool(d.get("scale_by_attr", false))
	if unit == null:
		return desc.replace("{v}", str(value))
	if not scale_attr:
		# 不随属性放大的词条：倍率直接乘在词条值上
		var eff_v : float = float(value) * mult
		return desc.replace("{v}", _fmt_scaled(eff_v))
	var attr : String = str(d.get("attr", ""))
	var ud : UnitData = BuildManager._unit_data_of(unit)
	if attr == "" or ud == null:
		return desc.replace("{v}", str(value))
	var attr_val : int = ud.get_effective_attr(attr)
	var attr_cn : String = str(UIConst.ATTR_LABELS.get(attr, attr))
	# ★ v8.x（第20条）：每条词条按自己的倍率放大，这里把乘后实际值算给玩家看
	var scaled : float = float(value) * float(attr_val) / 10.0 * mult
	var eff_txt : String = _fmt_scaled(scaled)
	# 去掉静态文案里的「（随X放大）」，换成实际的属性值与换算
	desc = desc.replace("（随%s放大）" % attr_cn, "")
	if desc.contains("{v}"):
		desc = desc.replace("{v}", eff_txt)
		return "%s（%s %d：%d×%d÷10%s）" % [desc, attr_cn, attr_val, value, attr_val, mult_txt]
	return "%s（%s %d：×%.1f%s → %s）" % [desc, attr_cn, attr_val, float(attr_val) / 10.0, mult_txt, eff_txt]


func _fmt_scaled(v: float) -> String:
	if is_equal_approx(v, round(v)):
		return str(int(round(v)))
	return "%.1f" % v


## v5.1：两阶段抽取——先「标签专属池」，再用「通用池」补满。
## 目的：带标签的防具一眼能看出流派基因（烈焰必出攻击/暴击/穿透），
## 同时低品质/冷门标签不会因为专属池不足而开天窗。
## ★ v6.54：allowed_schools 非空时，只允许这些流派的词条（专精防具锁定池）；
##   否则回退用 item_tags 匹配。空 tag 词条仍作通用池补位。
## ★ v8.x：exclude_ids——单位已拥有的同 id 词条排除出池（避免同流派多件重复浪费）；
##   排除后池为空则退回原池，保证不会开天窗。
## ★ v8.x（第20条）：quality_level = roll 品质等级(0..5)，决定每条词条独立倍率的权重；
##   默认 0（非 roll 路径：商店/奖励/开局装备等）。
func roll_affixes(quality: String, item_tags: Array, allowed_schools: Array = [], exclude_ids: Array = [], quality_level: int = 0) -> Array:
	var count : int = get_affix_count_for_quality(quality)
	if count <= 0:
		return []

	var tagged_pool : Array = []
	var universal_pool : Array = []
	var pool_tags : Array = allowed_schools if not allowed_schools.is_empty() else item_tags

	for aid in _affixes:
		var d : Dictionary = _affixes[aid]
		var min_q : String = d.get("min_quality", "rare")
		if not _quality_ok(quality, min_q):
			continue
		var affix_tags : Array = d.get("tags", [])
		var is_tagged : bool = false
		if not affix_tags.is_empty():
			for t in affix_tags:
				if t in pool_tags:
					is_tagged = true
					break
			# 有标签限制但都不匹配 → 跳过（专属词条不进通用池）
			if not is_tagged:
				continue
		if is_tagged:
			tagged_pool.append(aid)
		else:
			universal_pool.append(aid)

	tagged_pool.shuffle()
	universal_pool.shuffle()

	# ★ v8.x：排除单位已拥有的同 id 词条（池被排空时保留原池，避免开天窗）
	if not exclude_ids.is_empty():
		var blocked : Dictionary = {}
		for e in exclude_ids:
			blocked[str(e)] = true
		var ft : Array = []
		for aid in tagged_pool:
			if not blocked.has(aid):
				ft.append(aid)
		var fu : Array = []
		for aid in universal_pool:
			if not blocked.has(aid):
				fu.append(aid)
		if not ft.is_empty():
			tagged_pool = ft
		if not fu.is_empty():
			universal_pool = fu

	# ★ v7.68：每件防具只抽 1 条词条；有标签防具优先吃本流派词条池，
	#   空标签词条（tags=[]）作为通用池补位。
	if not allowed_schools.is_empty():
		var priority : Array = []
		var rest : Array = []
		for aid in tagged_pool:
			if _affixes[aid].has("abnormal"):
				priority.append(aid)
			else:
				rest.append(aid)
		tagged_pool = priority + rest

	var result : Array = []
	var used_types : Dictionary = {}

	# 第一阶段：优先吃标签专属词条
	for aid in tagged_pool:
		if result.size() >= count:
			break
		_try_append_affix(aid, used_types, result, quality, quality_level)

	# 第二阶段：通用池补满
	for aid in universal_pool:
		if result.size() >= count:
			break
		_try_append_affix(aid, used_types, result, quality, quality_level)

	return result


func _try_append_affix(aid: String, used_types: Dictionary, result: Array, quality: String = "", quality_level: int = 0) -> void:
	var d : Dictionary = _affixes[aid]
	var t : String = d.get("type", "")
	if used_types.has(t):
		return
	used_types[t] = true
	var value : int = 1
	# ★ v6.62x：异常词条按品质取分档数值（quality_values），实现"品质决定上限与变体"
	var qv : Variant = d.get("quality_values", null)
	if qv is Dictionary and quality != "":
		value = int((qv as Dictionary).get(quality, (qv as Dictionary).get("common", 1)))
	else:
		var vmin : int = int(d.get("value_min", 1))
		var vmax : int = int(d.get("value_max", 1))
		value = vmin if vmin == vmax else (randi() % (vmax - vmin + 1) + vmin)
	# ★ v8.x（第20条）：每条词条独立 roll 倍率档（普通×1.0 / 精良×1.25 / 卓越×1.5 / 完美×2.0），
	#   权重由防具品质 × roll 品质等级决定；tier/mult 写入词条字典，随存档/复制/并入一起保留。
	var mt : Dictionary = BuildManager.roll_affix_mult(quality, quality_level)
	# ★ v6.62y：写入 quality，供异常品质变体（禁疗/减速/免耗层/额外治疗）直接读取；
	#   同时保留 value 供数值显示与旧存档兼容。
	result.append({
		"id": aid,
		"value": value,
		"quality": quality,
		"tier": str(mt.get("tier", "normal")),
		"mult": float(mt.get("mult", 1.0)),
	})


func _quality_ok(q : String, min_q : String) -> bool:
	var order : Array = ["common", "rare", "epic", "legendary"]
	return order.find(q) >= order.find(min_q)
