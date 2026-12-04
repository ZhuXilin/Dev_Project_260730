extends Node
class_name AttackEffectCatalog

## 攻击特效注册表（纯数据解析层）
## 数据源：Config.PATHS.ATTACK_EFFECT_DATA -> content/data/attack_effects.json
## 设计要点：
##   1. 帧数不写死 —— 由「图片宽度 / frame_width」自动推断，换任意帧数的序列图都不用改代码。
##   2. 只负责「解析 + 缓存纹理」，不碰任何节点/动画，便于编辑器与战场共用同一口径。

const FALLBACK_FRAME_WIDTH : int = 16
const FALLBACK_FRAME_HEIGHT : int = 16
const FALLBACK_FRAME_DURATION : float = 0.045

static var _loaded : bool = false
static var _effects : Dictionary = {}
static var _default_effect_id : String = ""
static var _texture_cache : Dictionary = {}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var path : String = str(Config.PATHS.get("ATTACK_EFFECT_DATA", ""))
	if path == "" or not FileAccess.file_exists(path):
		push_warning("[AttackEffectCatalog] 找不到特效注册表：%s" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		_default_effect_id = str((parsed as Dictionary).get("_default", ""))
		var effects = (parsed as Dictionary).get("effects", {})
		if effects is Dictionary:
			_effects = (effects as Dictionary).duplicate(true)


## 强制重载（编辑器改完 attack_effects.json 后可调用）
static func reload() -> void:
	_loaded = false
	_effects.clear()
	_default_effect_id = ""
	_texture_cache.clear()
	_ensure_loaded()


## 单位没有单独配置 attack_effects 时使用的全局默认特效 id（注册表 _default 字段）。
static func get_default_effect_id() -> String:
	_ensure_loaded()
	return _default_effect_id


static func has_effect(effect_id: String) -> bool:
	if effect_id.is_empty():
		return false
	_ensure_loaded()
	return _effects.has(effect_id)


## 供 GameDataEditor 下拉框使用
static func list_effect_ids() -> Array[String]:
	_ensure_loaded()
	var ids : Array[String] = []
	for key in _effects.keys():
		ids.append(str(key))
	ids.sort()
	return ids


static func get_config(effect_id: String) -> Dictionary:
	_ensure_loaded()
	var cfg = _effects.get(effect_id, null)
	if cfg is Dictionary:
		return (cfg as Dictionary).duplicate(true)
	return {}


static func get_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _texture_cache.has(path):
		var cached = _texture_cache[path]
		if is_instance_valid(cached):
			return cached as Texture2D
	var tex := load(path) as Texture2D
	if tex != null:
		_texture_cache[path] = tex
	return tex


## 用 resolve() 的结果构建可播放的 SpriteFrames —— 攻击特效与地图循环特效共用这一套切帧逻辑。
## 动画名固定 "play"；是否 loop 由调用方决定（默认 false）。
static func build_sprite_frames(info: Dictionary) -> SpriteFrames:
	if info.is_empty():
		return null
	var tex : Texture2D = info["texture"]
	var fw : int = int(info["frame_width"])
	var fh : int = int(info["frame_height"])
	var frame_count : int = int(info["frame_count"])
	var frame_duration : float = float(info["frame_duration"])

	var frames := SpriteFrames.new()
	if frames.has_animation(&"default"):
		frames.remove_animation(&"default")
	frames.add_animation(&"play")
	frames.set_animation_loop(&"play", false)
	frames.set_animation_speed(&"play", 1.0 / frame_duration)
	for i in range(frame_count):
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(float(i * fw), 0.0, float(fw), float(fh))
		frames.add_frame(&"play", atlas)
	return frames


## 解析出可直接播放的参数字典；无效 id / 缺图时返回空字典。
## 返回：{ texture, frame_width, frame_height, frame_count, frame_duration, scale }
static func resolve(effect_id: String) -> Dictionary:
	var cfg := get_config(effect_id)
	if cfg.is_empty():
		return {}
	var tex := get_texture(str(cfg.get("path", "")))
	if tex == null:
		push_warning("[AttackEffectCatalog] 特效 %s 的图片加载失败" % effect_id)
		return {}

	var fw : int = maxi(1, int(cfg.get("frame_width", FALLBACK_FRAME_WIDTH)))
	var fh : int = maxi(1, int(cfg.get("frame_height", FALLBACK_FRAME_HEIGHT)))
	# ★ 帧数自动推断：横向序列图总宽 / 单帧宽；非整数倍时向上取整，避免漏掉最后一帧。
	var frame_count : int = maxi(1, ceili(float(tex.get_width()) / float(fw)))
	var frame_duration : float = float(cfg.get("frame_duration", FALLBACK_FRAME_DURATION))
	if frame_duration <= 0.0:
		frame_duration = FALLBACK_FRAME_DURATION
	var fx_scale : float = float(cfg.get("scale", 1.0))
	if fx_scale <= 0.0:
		fx_scale = 1.0

	return {
		"texture": tex,
		"frame_width": fw,
		"frame_height": fh,
		"frame_count": frame_count,
		"frame_duration": frame_duration,
		"scale": fx_scale,
	}
