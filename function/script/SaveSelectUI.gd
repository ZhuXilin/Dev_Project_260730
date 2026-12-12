extends CanvasLayer

@onready var slot_container = $Panel/SlotContainer
@onready var back_button = $Panel/BackButton

var _pending_delete_slot: int = -1

func _ready():
	_refresh_slots()
	back_button.pressed.connect(_on_back_pressed)


func _refresh_slots():
	for child in slot_container.get_children():
		child.queue_free()

	# ★ 单行UI在 SaveSlotRow.tscn 场景里配（字号/按钮皮肤/布局），这里只填数据。
	#   路径走 Config.PATHS，不硬编码 res:// 字符串。
	var row_scene: PackedScene = load(Config.PATHS.SAVE_SLOT_ROW)
	for i in range(SaveManager.SLOT_COUNT):
		var has_save: bool = SaveManager.has_save(i)
		var save_data: SaveData = SaveManager.load_save_data(i) if has_save else null
		var row = row_scene.instantiate()
		slot_container.add_child(row)
		row.load_requested.connect(_on_load_pressed)
		row.delete_requested.connect(_on_delete_pressed)
		row.setup(i, save_data, has_save)


# ============================================================
#  ★ 第八批：加载前先看 interrupt_state，战场上弹确认
# ============================================================
func _on_load_pressed(slot: int):
	# 先 dry-run 检查状态，不 apply
	var save_data : SaveData = SaveManager.load_save_data(slot)
	if not save_data:
		return

	if save_data.interrupt_state == GameState.InterruptState.BATTLEFIELD:
		Globals.show_confirm(
			self,
			"该存档在战斗中，无法恢复战斗进度。\n是否回到营地继续？\n（战场上的临时资源将丢失）",
			"回到营地", "取消",
			func(): SaveManager.load_and_enter(slot, "camp"),
			func(): pass
		)
		return

	# ★ 统一走 SaveManager：按 interrupt_state 路由营地/地图，空队伍兜底营地
	SaveManager.load_and_enter(slot, "auto")


func _on_delete_pressed(slot: int):
	_pending_delete_slot = slot
	Globals.show_confirm(
		self,
		"确定删除存档槽 %d 吗？" % (slot + 1),
		"删除",
		"取消",
		_on_delete_confirmed,
		_on_delete_canceled
	)


func _on_delete_confirmed():
	if _pending_delete_slot != -1:
		SaveManager.delete_save(_pending_delete_slot)
		_pending_delete_slot = -1
		_refresh_slots()


func _on_delete_canceled():
	_pending_delete_slot = -1


func _on_back_pressed():
	queue_free()
