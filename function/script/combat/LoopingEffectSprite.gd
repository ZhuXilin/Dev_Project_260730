extends AnimatedSprite2D
class_name LoopingEffectSprite

## 循环序列图特效（地图灰烬地块常驻火焰等）。
## 与 AttackEffectPlayer 共用 AttackEffectCatalog 的注册表/切帧逻辑，
## 区别：loop=true、节点常驻由调用方管理生命周期、直接用世界坐标（挂 Node2D 层）。

## 循环偏移：让相邻地块的火焰不同步，避免整片地块像同一个动画复制粘贴。
@export var random_start_frame : bool = true


func setup(effect_id : String) -> bool:
	var info : Dictionary = AttackEffectCatalog.resolve(effect_id)
	if info.is_empty():
		visible = false
		return false

	var frames := AttackEffectCatalog.build_sprite_frames(info)
	if frames == null:
		visible = false
		return false

	# 循环播放：与一次性攻击特效共用帧数据，只把 loop 打开。
	frames.set_animation_loop(&"play", true)
	sprite_frames = frames
	var fx_scale : float = float(info["scale"])
	scale = Vector2(fx_scale, fx_scale)

	if random_start_frame and frames.get_frame_count(&"play") > 1:
		frame = randi() % frames.get_frame_count(&"play")
	play(&"play")
	return true
