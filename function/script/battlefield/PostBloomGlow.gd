extends ColorRect
## 战场 bloom 后处理（PostEffect/Bloom）：把「1 个逻辑像素在 UV 空间的大小」写进 shader。
##
## post_bloom.gdshader 的采样网格是按逻辑像素步长走的（魂火标记在 spritesheet 里只有 1px，
## 采样步长必须 ≤ 1 个逻辑像素才能保证命中它），所以 pixel_step 必须跟视口逻辑尺寸保持一致；
## 窗口缩放 / 视口尺寸变化时重新写入。

func _ready() -> void:
	_sync_pixel_step()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_sync_pixel_step):
		vp.size_changed.connect(_sync_pixel_step)

func _sync_pixel_step() -> void:
	var mat := material as ShaderMaterial
	if mat == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var sz := vp.get_visible_rect().size
	if sz.x > 0.0 and sz.y > 0.0:
		mat.set_shader_parameter("pixel_step", Vector2(1.0 / sz.x, 1.0 / sz.y))
