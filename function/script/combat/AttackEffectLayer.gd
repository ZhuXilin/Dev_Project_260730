extends CanvasLayer
class_name AttackEffectLayer

## 战场攻击特效层：CanvasLayer layer=0（在单位 Node2D 之上、HUD layer>=5 之下）。
## 作为独立入口，Battlefield 只持有一个实例； CombatManager 通过 SignalBus 触发，
## 不直接依赖本类，方便以后替换表现层。

@export var max_perform_duration : float = 0.38   # PRE_DAMAGE_DELAY + POST_DAMAGE_DELAY，见 CombatManager

var _scene : PackedScene = null


func initialize() -> void:
	_scene = load(Config.PATHS.ATTACK_EFFECT_SCENE) as PackedScene


## 在受击格播放一次特效；tint_color 为流派染色（alpha<=0 = 不染色，保留原黄色）。
func play(effect_id : String, world_pos : Vector2, tint_color : Color = Color(0, 0, 0, 0)) -> bool:
	if effect_id.is_empty():
		return false
	if _scene == null:
		initialize()
	if _scene == null:
		push_warning("[AttackEffectLayer] 找不到特效场景：%s" % Config.PATHS.ATTACK_EFFECT_SCENE)
		return false
	var fx := _scene.instantiate() as AttackEffectPlayer
	if fx == null:
		return false
	add_child(fx)
	fx.setup(effect_id, world_pos, max_perform_duration, tint_color)
	return true
