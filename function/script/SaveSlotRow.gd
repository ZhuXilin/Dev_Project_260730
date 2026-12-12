extends HBoxContainer
class_name SaveSlotRow

## 存档列表的单行（场景：SaveSlotRow.tscn）。
## ★ 行内布局 / 按钮皮肤写在 .tscn 里，不在代码里 new 控件；
##   这里只负责把存档数据填进场景节点，并抛出「加载 / 删除」请求。

signal load_requested(slot: int)
signal delete_requested(slot: int)

@onready var info_label: Label = $InfoLabel
@onready var load_button: Button = $LoadButton
@onready var delete_button: Button = $DeleteButton

var slot_index: int = -1


func _ready() -> void:
	load_button.pressed.connect(_on_load_button_pressed)
	delete_button.pressed.connect(_on_delete_button_pressed)


## ★ 必须在 add_child 之后调用（@onready 节点此时才就绪）
func setup(index: int, save_data: SaveData, has_save: bool) -> void:
	slot_index = index
	info_label.text = _build_info_text(index, save_data, has_save)
	# 空槽只显示"空"：不提供加载 / 删除按钮（新建统一走主菜单）
	load_button.visible = has_save
	delete_button.visible = has_save


func _build_info_text(index: int, save_data: SaveData, has_save: bool) -> String:
	if not has_save or save_data == null:
		return "存档%d：空" % (index + 1)

	var time_str := Time.get_datetime_string_from_unix_time(save_data.save_time)
	if not save_data.party_data.is_empty() and save_data.current_day > 0:
		var unit_names = []
		for party_info in save_data.party_data:
			var unit_name = party_info.get("display_name", party_info.get("unit_name", "未知"))
			unit_names.append(unit_name)
		var day_str := "第%d天" % save_data.current_day
		var state_suffix := ""
		# 战斗中存档标注状态，让玩家有预期
		if save_data.interrupt_state == GameState.InterruptState.BATTLEFIELD:
			state_suffix = " [战斗中]"
		return "存档%d：%s %s  %s%s" % [index + 1, "、".join(unit_names), day_str, time_str, state_suffix]
	return "存档%d：营地休息中  %s" % [index + 1, time_str]


func _on_load_button_pressed() -> void:
	load_requested.emit(slot_index)


func _on_delete_button_pressed() -> void:
	delete_requested.emit(slot_index)
