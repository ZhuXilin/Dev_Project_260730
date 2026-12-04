extends Node2D
class_name AttackEffectPlayer

## 单次攻击特效播放器（挂在 content/scenes/combat/AttackEffect.tscn 根节点）
## 职责：拿一个 effect_id → 播一次横向序列图 → 结束自动 queue_free。
## 不 loop、不常驻；总时长可被外部 max_duration 压缩，保证收敛在受击表演窗口内。

@onready var sprite : AnimatedSprite2D = $Sprite

## 相对受击格中心的屏幕像素偏移（在场景 Inspector 调整，代码不覆盖）
@export var center_offset : Vector2 = Vector2.ZERO
## 是否每帧跟随相机（受击时常伴随震屏，跟随可避免特效脱格）
@export var follow_camera : bool = true

var _world_pos : Vector2 = Vector2.ZERO
var _playing : bool = false


## effect_id：注册表 id；world_pos：受击单位的世界坐标；
## max_duration：>0 时把整段动画压缩到该时长内（0 = 用配置原速）。
func setup(effect_id : String, world_pos : Vector2, max_duration : float = 0.0) -> bool:
	if sprite == null:
		queue_free()
		return false

	var info : Dictionary = AttackEffectCatalog.resolve(effect_id)
	if info.is_empty():
		queue_free()
		return false

	var tex : Texture2D = info["texture"]
	var fw : int = int(info["frame_width"])
	var fh : int = int(info["frame_height"])
	var frame_count : int = int(info["frame_count"])
	var frame_duration : float = float(info["frame_duration"])
	var fx_scale : float = float(info["scale"])

	# 动态切帧：AtlasTexture 按列取 region，帧数完全由配置/图片决定。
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

	sprite.sprite_frames = frames
	sprite.scale = Vector2(fx_scale, fx_scale)
	sprite.centered = true

	# 总时长收敛：配置帧长算出原始时长，若超过表演窗口就整体加速。
	var total : float = frame_count * frame_duration
	var play_duration : float = total
	if max_duration > 0.0 and total > max_duration:
		play_duration = max_duration
	sprite.speed_scale = total / play_duration if play_duration > 0.0 else 1.0

	_world_pos = world_pos
	_update_screen_position()
	sprite.play(&"play")
	_playing = true

	# 播放完消失（不 loop）；用真实时间计时，不受倍速/暂停影响。
	await get_tree().create_timer(play_duration, true, false, true).timeout
	if is_instance_valid(self):
		_playing = false
		queue_free()
	return true


func _process(_delta : float) -> void:
	if _playing and follow_camera:
		_update_screen_position()


## CanvasLayer 下节点用屏幕坐标；世界坐标经 canvas transform 换算（与 DamagePopup 同口径）。
func _update_screen_position() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var canvas := vp.get_canvas_transform()
	position = canvas * _world_pos + center_offset
