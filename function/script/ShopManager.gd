extends Node

signal shop_updated

var shop_items: Array = []
var reset_count: int = 0
var _context : EquipContext = null

var SHOP_SIZE : int = 9
var BASE_RESET_COST : int = 100
var RESET_STEP : int = 50
var SHOP_MAX_LEVEL : int = 5
var SHOP_UPGRADE_COSTS : Array = [200, 500, 1200, 2500, 5000]
var QUALITY_WEIGHTS : Array = []
var RARE_GUARANTEE_LEVEL : int = 3
var EPIC_GUARANTEE_LEVEL : int = 5

const ARMOR_TAGS : Array = ["守护", "烈焰", "灰烬", "轮回", "献祭", "余烬"]

const TAG_SLOT_RATIO : float = 0.8
const TAG_PURCHASE_WEIGHT_CAP : int = 10   # ★ v4.2：单标签购买权重上限
# ★ v5.1：单页同标签上限。保留"押注标签多供货"，但避免一屏刷满同一 build。
# 6 格商店上限 3 件；9 格上限 4 件。
const SAME_TAG_RATIO_CAP : float = 0.45

func _ready():
	reload_config()


func reload_config():
	var cfg : Dictionary = GameConfigManager.get_value("economy_config.json", "shop", {})
	SHOP_SIZE = int(cfg.get("size", 9))
	BASE_RESET_COST = int(cfg.get("base_reset_cost", 100))
	RESET_STEP = int(cfg.get("reset_step", 50))
	SHOP_MAX_LEVEL = int(cfg.get("max_level", 5))
	SHOP_UPGRADE_COSTS = cfg.get("upgrade_costs", [200, 500, 1200, 2500, 5000]).duplicate()
	QUALITY_WEIGHTS = cfg.get("quality_weights", []).duplicate()
	if QUALITY_WEIGHTS.is_empty():
		QUALITY_WEIGHTS = [{"common": 60, "rare": 30, "epic": 10, "legendary": 0}]
	RARE_GUARANTEE_LEVEL = int(cfg.get("rare_guarantee_level", 3))
	EPIC_GUARANTEE_LEVEL = int(cfg.get("epic_guarantee_level", 5))


func set_context(ctx: EquipContext):
	_context = ctx


func _get_pool_ids() -> Array:
	if _context and _context.get_context_id() == "arena":
		return ItemManager.get_all_item_ids()
	var pool : Array = Globals.unlocked_items.duplicate()
	for recipe_id in GameState.unlocked_recipes:
		if recipe_id not in pool:
			pool.append(recipe_id)
	return pool


func _get_gold() -> int:
	if _context: return _context.get_gold()
	return EconomyManager.get_temp_gold()


func _subtract_gold(amount: int) -> bool:
	if _context: return _context.subtract_gold(amount)
	if EconomyManager.get_temp_gold() < amount: return false
	EconomyManager.subtract_temp_gold(amount)
	return true


func is_arena_context() -> bool:
	return _context != null and _context.get_context_id() == "arena"


func get_reset_cost() -> int:
	return BASE_RESET_COST + reset_count * RESET_STEP


func get_reset_cost_text() -> String:
	return "%dG" % get_reset_cost()


func reset_shop() -> int:
	var cost = get_reset_cost()
	if _get_gold() < cost: return -1
	if not _subtract_gold(cost): return -1
	reset_count += 1
	generate_shop_items()
	shop_updated.emit()
	return cost


func _get_team_tag_weights() -> Dictionary:
	var weights: Dictionary = {}
	# ★ v6.75：单位不再带流派标签，改从队伍防具统计（build 方向由装备驱动）
	var armor_tags : Dictionary = SetBonusManager.get_team_armor_tag_counts()
	for tag in armor_tags:
		if tag not in ARMOR_TAGS:
			continue
		weights[tag] = weights.get(tag, 0) + int(armor_tags[tag]) * 3
	for tag in GameState.tag_purchase_count:
		if tag not in ARMOR_TAGS:
			continue
		var cnt: int = min(int(GameState.tag_purchase_count[tag]), TAG_PURCHASE_WEIGHT_CAP)
		weights[tag] = weights.get(tag, 0) + cnt

	# v4.6：低语效果从 GameState 读
	for tag in ARMOR_TAGS:
		var boost: int = GameState.get_shop_tag_boost(tag)
		if boost > 0:
			weights[tag] = weights.get(tag, 0) + boost

	# 隐藏商人标签定向器
	var pin: String = GameState.active_tag_pin
	if pin != "" and pin in ARMOR_TAGS:
		weights[pin] = weights.get(pin, 0) + 200

	return weights


func _get_top_tags(weights : Dictionary, n : int = 2) -> Array:
	var arr : Array = []
	for k in weights:
		arr.append({"tag": k, "weight": weights[k]})
	arr.sort_custom(func(a, b): return a["weight"] > b["weight"])
	var result : Array = []
	for i in range(mini(n, arr.size())):
		result.append(arr[i]["tag"])
	return result


## v5.1：过滤掉本页已经达到同标签上限的防具；返回空数组表示整池都超限。
## 调用方需要继续尝试通用池 / 低品质池，最后才退回原池避免空格。
func _exclude_capped_tags(pool : Array, counts : Dictionary, cap : int) -> Array:
	var out : Array = []
	for p in pool:
		var capped : bool = false
		for tag in p.tags:
			if int(counts.get(tag, 0)) >= cap:
				capped = true
				break
		if not capped:
			out.append(p)
	return out


func generate_shop_items():
	shop_items.clear()
	var lv : int = _get_shop_level()
	var weights : Dictionary = QUALITY_WEIGHTS[clampi(lv, 0, SHOP_MAX_LEVEL)]

	var tag_weights : Dictionary = _get_team_tag_weights()
	var top_tags : Array = _get_top_tags(tag_weights, 2)

	var all_pools : Dictionary = {"common": [], "rare": [], "epic": [], "legendary": []}
	var tag_pools : Dictionary = {}
	for tag in top_tags:
		tag_pools[tag] = {"common": [], "rare": [], "epic": [], "legendary": []}

	for item_id in _get_pool_ids():
		var data : ItemData = ItemManager.get_item_data(item_id)
		if not data: continue
		if data.type != "armor": continue
		if data.price <= 0: continue
		var q : String = data.quality
		if not all_pools.has(q): continue
		all_pools[q].append(data)
		for tag in data.tags:
			if tag_pools.has(tag):
				tag_pools[tag][q].append(data)

	var tag_pool_usable : bool = false
	if not top_tags.is_empty():
		for tag in top_tags:
			for q in ["common", "rare", "epic", "legendary"]:
				if not (tag_pools[tag][q] as Array).is_empty():
					tag_pool_usable = true
					break
			if tag_pool_usable: break

	var tag_slot_count : int = 0
	if tag_pool_usable:
		tag_slot_count = int(round(float(SHOP_SIZE) * TAG_SLOT_RATIO))

	var total_weight : int = 0
	for q in weights:
		total_weight += int(weights[q])
	if total_weight <= 0:
		total_weight = 100

	var order : Array = ["common", "rare", "epic", "legendary"]
	var generated_ids : Dictionary = {} # ★ 记录本页已生成，防止刷出同款
	var generated_tag_counts : Dictionary = {}
	var same_tag_cap : int = maxi(2, int(ceil(float(SHOP_SIZE) * SAME_TAG_RATIO_CAP)))

	for i in range(SHOP_SIZE):
		var quality : String = "common"
		var roll : int = randi() % total_weight
		var acc : int = 0
		for q in order:
			acc += int(weights[q])
			if roll < acc:
				quality = q
				break

		if lv >= EPIC_GUARANTEE_LEVEL and quality == "common": quality = "epic"
		elif lv >= RARE_GUARANTEE_LEVEL and quality == "common": quality = "rare"

		var pool : Array = []
		if i < tag_slot_count:
			for tag in top_tags:
				pool.append_array(tag_pools[tag].get(quality, []))
		if pool.is_empty():
			pool = all_pools.get(quality, [])

		var target_idx : int = order.find(quality)
		while pool.is_empty() and target_idx > 0:
			target_idx -= 1
			pool = all_pools.get(order[target_idx], [])
		if pool.is_empty():
			shop_items.append(null)
			continue
			
		# ★ 先按同标签上限过滤；热门标签已刷满时改走通用池/低品质池，避免继续刷同款 build
		var tag_limited_pool : Array = _exclude_capped_tags(pool, generated_tag_counts, same_tag_cap)
		if tag_limited_pool.is_empty() and i < tag_slot_count:
			tag_limited_pool = _exclude_capped_tags(all_pools.get(quality, []), generated_tag_counts, same_tag_cap)
		if tag_limited_pool.is_empty():
			var fallback_idx : int = order.find(quality)
			while tag_limited_pool.is_empty() and fallback_idx > 0:
				fallback_idx -= 1
				tag_limited_pool = _exclude_capped_tags(all_pools.get(order[fallback_idx], []), generated_tag_counts, same_tag_cap)
		if not tag_limited_pool.is_empty():
			pool = tag_limited_pool

		# 再剔除当前页面已经刷出来的物品
		var valid_pool : Array = []
		for p in pool:
			if not generated_ids.has(p.id):
				valid_pool.append(p)

		# ★ v5.12：去重后为空时，跨品质降级补位（从当前品质往低一档品质池找还没刷过的），
		#   而不是直接 valid_pool = pool 允许同页重复同款。全品质都刷过才允许重复，避免空格。
		if valid_pool.is_empty():
			var q_idx : int = order.find(quality)
			while q_idx > 0 and valid_pool.is_empty():
				q_idx -= 1
				for p in all_pools.get(order[q_idx], []):
					if not generated_ids.has(p.id):
						valid_pool.append(p)
			if valid_pool.is_empty():
				valid_pool = pool

		var pick : ItemData = valid_pool[randi() % valid_pool.size()]
		generated_ids[pick.id] = true
		for tag in pick.tags:
			generated_tag_counts[tag] = int(generated_tag_counts.get(tag, 0)) + 1
		
		# ★ 生成带随机词条的装备实例
		var inst : ItemInstance = ItemManager.create_instance_with_affixes(pick.id)
		if inst == null:
			inst = ItemInstance.new()
			inst.item_id = pick.id
			inst.count = 1
			
		shop_items.append({"item_data": pick, "item_instance": inst, "price": pick.price})


func buy_shop_item(index: int) -> Dictionary:
	if index < 0 or index >= shop_items.size():
		return {"success": false, "reason": "invalid_index"}
	var entry = shop_items[index]
	if entry == null:
		return {"success": false, "reason": "empty_slot"}
	var item_data = entry["item_data"]
	var item_instance = entry["item_instance"]
	var price = entry["price"]
	if _get_gold() < price:
		return {"success": false, "reason": "not_enough_gold"}
	if not _subtract_gold(price):
		return {"success": false, "reason": "not_enough_gold"}

	for tag in item_data.tags:
		GameState.tag_purchase_count[tag] = GameState.tag_purchase_count.get(tag, 0) + 1

	shop_items[index] = null
	shop_updated.emit()
	return {"success": true, "item_data": item_data, "item_instance": item_instance, "price": price, "index": index}


func get_shop_items() -> Array: return shop_items.duplicate()

func is_shop_empty() -> bool:
	for entry in shop_items:
		if entry != null: return false
	return true


func get_shop_level() -> int: return _get_shop_level()

func get_upgrade_cost() -> int:
	var lv : int = _get_shop_level()
	if lv >= SHOP_MAX_LEVEL: return -1
	if lv >= SHOP_UPGRADE_COSTS.size(): return -1
	return SHOP_UPGRADE_COSTS[lv]

func can_upgrade_shop() -> bool:
	var cost : int = get_upgrade_cost()
	if cost < 0: return false
	return _get_gold() >= cost

func upgrade_shop() -> bool:
	if not can_upgrade_shop(): return false
	var cost : int = get_upgrade_cost()
	if not _subtract_gold(cost): return false
	_set_shop_level(_get_shop_level() + 1)
	generate_shop_items()
	shop_updated.emit()
	return true

func _get_shop_level() -> int:
	if _context: return _context.get_shop_level()
	return 0

func _set_shop_level(level: int) -> void:
	if _context: _context.set_shop_level(level)
