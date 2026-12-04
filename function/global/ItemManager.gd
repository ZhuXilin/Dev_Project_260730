extends Node

var _item_db : Dictionary = {}


func _ready():
	load_items()


func load_items():
	var path = Config.PATHS.ITEM_DATA
	if not FileAccess.file_exists(path):
		push_error("道具数据文件不存在: ", path)
		return
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()
	var data = JSON.parse_string(content)
	if data == null or not data is Dictionary:
		push_error("JSON 解析失败或格式错误")
		return
	_item_db.clear()
	for key in data:
		var dict = data[key]
		var item = ItemData.new()
		item.id = dict.get("id", key)
		item.name = dict.get("name", "")
		item.type = dict.get("type", "")
		item.use_type = dict.get("use_type", "equipment")

		# ★ 核心修改：统一走 IconManager
		item.icon = IconManager.get_icon(dict.get("icon", ""))

		item.description = dict.get("description", "")
		item.flavor = dict.get("flavor", "")
		item.category = dict.get("category", "")
		item.equipment_slot = dict.get("equipment_slot", "")
		item.price = dict.get("price", 0)
		item.quality = dict.get("quality", "common")
		item.attack_style = dict.get("attack_style", "standard")
		item.base_attack = dict.get("base_attack", 0)
		item.attack_range = dict.get("attack_range", 1)
		item.min_attack_range = dict.get("min_attack_range", 1)
		item.modifier = dict.get("modifier", {})

		item.physical_penetration = float(dict.get("physical_penetration", 0.0))
		item.magic_penetration = float(dict.get("magic_penetration", 0.0))

		item.armor_type = dict.get("armor_type", "medium")
		item.physical_defense = int(dict.get("physical_defense", 0))
		item.magic_defense = int(dict.get("magic_defense", 0))
		item.slot_count = dict.get("slot_count", 1)
		item.craft_cost = dict.get("craft_cost", 0)

		item.heavy_attack = dict.get("heavy_attack", {})
		item.magic_attack = dict.get("magic_attack", {})
		item.heal_effect = dict.get("heal_effect", {})

		item.legendary_effect = dict.get("legendary_effect", "")

		item.stats = dict.get("stats", {})
		item.use_effect = dict.get("use_effect", {})

		item.tags.clear()
		var tags_raw : Variant = dict.get("tags", [])
		if tags_raw is Array:
			for t in tags_raw:
				if t is String:
					item.tags.append(t)

		# ★ v7.31：固定效果体系——不再有随机词条池，效果由标签+稀有度唯一决定
		item.fixed_effect_id = str(dict.get("fixed_effect_id", ""))
		item.fixed_effect_desc = str(dict.get("fixed_effect_desc", ""))
		item.upgrade_tier = int(dict.get("upgrade_tier", 0))

		item.fusion_id = dict.get("fusion_id", "")
		item.fusion_effect = dict.get("fusion_effect", "")

		# ★ 步 2：熔铸防具字段
		item.no_affix = bool(dict.get("no_affix", false))
		item.no_fusion = bool(dict.get("no_fusion", false))
		item.no_sell = bool(dict.get("no_sell", false))

		# ★ 新增：读取熔铸防具效果
		item.melt_armor_effect = dict.get("melt_armor_effect", {})

		# ★ v5.0：读取方向开关（默认 true）
		item.enable_direction = bool(dict.get("enable_direction", true))

		_item_db[item.id] = item
	print("成功加载 ", _item_db.size(), " 个道具")

	# ★ v5.0：强制规则
	#   - 非防具：无方向
	#   - 熔铸防具 / 融合产物 / 无词条特殊装：无方向
	for item_id in _item_db:
		var item : ItemData = _item_db[item_id]
		if item == null: continue
		if item.type != "armor":
			item.enable_direction = false
			continue
		if item_id.begins_with("melt_") \
				or item.fusion_id != "" \
				or item.no_affix \
				or item.no_fusion:
			item.enable_direction = false


func get_item_data(item_id: String) -> ItemData:
	return _item_db.get(item_id)


func get_items_by_type(item_type: String) -> Array[ItemData]:
	var result = []
	for item_id in _item_db:
		var data = _item_db[item_id]
		if data.type == item_type and Globals.is_item_unlocked(item_id):
			result.append(data)
	return result


func get_armors() -> Array[ItemData]: return get_items_by_type("armor")
func get_all_item_ids() -> Array: return _item_db.keys()


func create_instance_with_affixes(item_id: String) -> ItemInstance:
	var data : ItemData = get_item_data(item_id)
	if not data:
		return null
	var inst := ItemInstance.new()
	inst.item_id = item_id
	inst.count = 1
	# ★ v7.31：升级层级（普通/金/钻）由防具定义注入实例，与稀有度解耦，只乘防御数值
	inst.upgrade_level = data.upgrade_tier
	if data.type == "armor":
		# ★ v7.31：固定效果——按 fixed_effect_id 取词条，值取该稀有度档位（完全确定性）
		if data.fixed_effect_id != "":
			var eff : Dictionary = AffixManager.get_affix(data.fixed_effect_id)
			if not eff.is_empty():
				var qvals : Dictionary = eff.get("quality_values", {})
				var val : int = int(qvals.get(data.quality, int(eff.get("value_max", 1))))
				inst.affixes = [{"id": data.fixed_effect_id, "value": val, "quality": data.quality}]
			else:
				inst.affixes = []
		elif data.no_affix:
			inst.affixes = []
		else:
			# 兼容旧数据（无固定效果字段）：不再随机，留空
			inst.affixes = []

		if data.enable_direction:
			inst.direction = Direction.roll_birth_direction(data.quality)
		else:
			inst.direction = Direction.Value.NONE
	return inst


func get_fusion_product(tag: String) -> ItemData:
	var mapping : Dictionary = {
		"暴击": "phoenix_feather",
		"吸血": "endless_cycle",
		"冰冻": "burning_core",
		"灼烧": "eternal_flame",
		"中毒": "undying_ember",
		"守护": "lava_bastion",
	}
	var pid : String = mapping.get(tag, "")
	if pid == "":
		return null
	return get_item_data(pid)
