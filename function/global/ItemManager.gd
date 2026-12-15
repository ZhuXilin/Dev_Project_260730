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
		# ★ v7.68：部位化防具
		item.equipment_part = str(dict.get("equipment_part", ""))
		# ★ v7.90：防具属性统一为 attrs 字典（不再分主/副）。兼容旧 JSON 的三个历史字段。
		var merged_attrs : Dictionary = {}
		for field in ["main_attr", "sub_attr", "modifier"]:
			var m = dict.get(field, {})
			if m is Dictionary:
				for ak in m:
					merged_attrs[ak] = int(merged_attrs.get(ak, 0)) + int(m[ak])
		var new_attrs = dict.get("attrs", {})
		if new_attrs is Dictionary and not (new_attrs as Dictionary).is_empty():
			for ak in new_attrs:
				merged_attrs[ak] = int(merged_attrs.get(ak, 0)) + int(new_attrs[ak])
		item.attrs = merged_attrs
		item.price = dict.get("price", 0)
		item.quality = dict.get("quality", "common")
		item.attack_style = dict.get("attack_style", "standard")
		item.base_attack = dict.get("base_attack", 0)
		item.attack_range = dict.get("attack_range", 1)
		item.min_attack_range = dict.get("min_attack_range", 1)
		item.modifier = dict.get("modifier", {})

		# ★ v8.x：旧 ItemData.physical_penetration / magic_penetration 字段已删除
		#   （防具模板从未使用，穿透概念已由「真实伤害」词条取代）。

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

		# ★ v7.66：固定效果/融合字段已移除，防具只保留基础数值与标签
		item.upgrade_tier = int(dict.get("upgrade_tier", 0))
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
		if item_id.begins_with("melt_"):
			item.enable_direction = false


func get_item_data(item_id: String) -> ItemData:
	return _item_db.get(item_id)


func get_items_by_type(item_type: String) -> Array[ItemData]:
	# ★ v8.x：返回类型是 Array[ItemData]，未声明类型的 result 会在运行时抛
	#   「Trying to return a value of type "Array" from a function whose return type is "Array[ItemData]"」。
	var result: Array[ItemData] = []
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
	# ★ v8.x：实例品质跟随模板品质（商店/奖励路径不经过 roll 曲线时以模板为准）
	inst.quality = data.quality
	if data.type == "armor":
		# ★ v7.68：每件防具 1 个词条槽；商店/奖励/落位实例都从这里取同一组词条。
		inst.affixes = AffixManager.roll_affixes(data.quality, data.tags)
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
