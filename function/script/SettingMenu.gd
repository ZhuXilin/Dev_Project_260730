extends Panel
class_name SettingMenu

@onready var music_volume_slider : HSlider = $SettingMenuContainer/MusicVolumeSlider
@onready var sound_volume_slider : HSlider = $SettingMenuContainer/SoundVolumeSlider
@onready var speed_slider : HSlider = $SettingMenuContainer/SpeedSlider
@onready var speed_label : Label = $SettingMenuContainer/SpeedLabel
@onready var screen_size_option : OptionButton = $SettingMenuContainer/ScreenSizeOption

const BASE_WIDTH : int = Globals.BASE_WIDTH
const BASE_HEIGHT : int = Globals.BASE_HEIGHT


func _ready():
	speed_slider.focus_mode = Control.FOCUS_NONE

	# ---- 音量 ----
	music_volume_slider.value = Globals.music_volume
	sound_volume_slider.value = Globals.sound_volume
	_on_music_volume_changed(Globals.music_volume)
	_on_sound_volume_changed(Globals.sound_volume)

	# ---- 速度 ----
	speed_slider.min_value = -2
	speed_slider.max_value = 4
	speed_slider.step = 1
	speed_slider.value = Globals.game_speed
	_update_speed_label(Globals.game_speed)

	# ---- 分辨率 ----
	screen_size_option.clear()
	screen_size_option.add_item("1倍 (%dx%d)" % [BASE_WIDTH * 1, BASE_HEIGHT * 1])
	screen_size_option.add_item("2倍 (%dx%d)" % [BASE_WIDTH * 2, BASE_HEIGHT * 2])
	screen_size_option.add_item("3倍 (%dx%d)" % [BASE_WIDTH * 3, BASE_HEIGHT * 3])
	screen_size_option.add_item("4倍 (%dx%d)" % [BASE_WIDTH * 4, BASE_HEIGHT * 4])
	screen_size_option.add_item("5倍 (%dx%d)" % [BASE_WIDTH * 5, BASE_HEIGHT * 5])
	screen_size_option.add_item("全屏")

	var current_mode = DisplayServer.window_get_mode()
	if current_mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		screen_size_option.selected = 5
	else:
		# ★ 只进行尺寸匹配，如果玩家是手动拖拽的任意尺寸，不再强行改回默认大小！
		var current_size = DisplayServer.window_get_size()
		var found = false
		for i in range(5):
			var expected = Vector2i(BASE_WIDTH * (i + 1), BASE_HEIGHT * (i + 1))
			if abs(current_size.x - expected.x) <= 2 and abs(current_size.y - expected.y) <= 2:
				screen_size_option.selected = i
				found = true
				break
		if not found:
			# 如果不是标准的倍数，默认选中 4 倍（仅 UI 显示，不改变实际窗口）
			screen_size_option.selected = Globals.DEFAULT_SCALE - 1

	# ---- 画面尺寸下拉弹窗样式 ----
	# OptionButton 本体是纯文字（写在 .tscn）；点击后弹出的 PopupMenu 是运行时内部节点，
	# 只能在代码里给它挂主题。样式全部取自项目已有 .tres，不在代码里硬编码样式数值。
	_apply_screen_size_popup_theme()

	# ---- 信号连接 ----
	if not music_volume_slider.value_changed.is_connected(_on_music_volume_changed):
		music_volume_slider.value_changed.connect(_on_music_volume_changed)
	if not sound_volume_slider.value_changed.is_connected(_on_sound_volume_changed):
		sound_volume_slider.value_changed.connect(_on_sound_volume_changed)
	if not speed_slider.value_changed.is_connected(_on_speed_changed):
		speed_slider.value_changed.connect(_on_speed_changed)
	if not screen_size_option.item_selected.is_connected(_on_screen_size_selected):
		screen_size_option.item_selected.connect(_on_screen_size_selected)
	if not SignalBus.speed_changed.is_connected(_on_speed_changed_from_global):
		SignalBus.speed_changed.connect(_on_speed_changed_from_global)

	visible = false


# ============================================================
#  音量
# ============================================================
func _on_music_volume_changed(value: float):
	MusicManager.set_music_volume(value)


func _on_sound_volume_changed(value: float):
	SoundManager.set_sound_volume(value)


# ============================================================
#  速度
# ============================================================
func _on_speed_changed(value: float):
	var int_val = int(value)
	Globals.set_game_speed(int_val)


func _on_speed_changed_from_global(new_speed: int):
	if speed_slider.value != new_speed:
		speed_slider.value = new_speed
	_update_speed_label(new_speed)


func _update_speed_label(val: int):
	speed_label.text = "速度偏移: " + str(val) + "X"


# ============================================================
#  分辨率
# ============================================================
## 给画面尺寸 OptionButton 的内部 PopupMenu 套项目样式：
##   弹窗底板 = 8bit 窗口框；菜单项 hover = 8bit 按钮 hover 皮肤；
##   字号 / 字色与 SettingBar 的纯文字菜单保持一致。
## 注意 PopupMenu 没有 pressed / font_pressed_color 主题项，别写无效键。
func _apply_screen_size_popup_theme() -> void:
	var popup : PopupMenu = screen_size_option.get_popup()
	if popup == null:
		return
	var t := Theme.new()
	var panel_sb : StyleBox = load(Config.PATHS.STYLEBOX_8BIT) as StyleBox
	var hover_sb : StyleBox = load(Config.PATHS.STYLEBOX_8BIT_BUTTON_HOVER) as StyleBox
	if panel_sb != null:
		t.set_stylebox("panel", "PopupMenu", panel_sb)
	if hover_sb != null:
		t.set_stylebox("hover", "PopupMenu", hover_sb)
	t.set_font_size("font_size", "PopupMenu", UIConst.BUTTON_FONT_SIZE)
	t.set_color("font_color", "PopupMenu", Color(0.78, 0.78, 0.8, 1))
	t.set_color("font_hover_color", "PopupMenu", Color(0.98, 0.98, 1.0, 1))
	t.set_color("font_disabled_color", "PopupMenu", Color(0.45, 0.45, 0.48, 1))
	popup.theme = t

	# ★ v6.98：右键关闭下拉弹窗——与战场攻击菜单/PopupMenu 统一口径（window_input 捕获右键）。
	if not popup.window_input.is_connected(_on_screen_size_popup_window_input):
		popup.window_input.connect(_on_screen_size_popup_window_input)


func _on_screen_size_popup_window_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		screen_size_option.get_popup().hide()
		get_viewport().set_input_as_handled()


func _on_screen_size_selected(index: int):
	_apply_window_size(index)
	# ★ v7.15：选完画面尺寸关闭全部菜单（设置栏 + 设置菜单窗口），
	#   PopupMenu 自身由 Godot 自动关闭，这里关闭其上级菜单层。
	SignalBus.request_hide_setting.emit()
	# ★ 同时重置 InputManager 的 SETTING 阶段——否则卡在 SETTING，点击地图无法再打开菜单。
	InputManager.clear_setting_phase()


func _apply_window_size(index: int):
	if index == 5:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		var multiplier = index + 1
		var width = BASE_WIDTH * multiplier
		var height = BASE_HEIGHT * multiplier
		DisplayServer.window_set_size(Vector2i(width, height))
	
	# ★ 核心：玩家手动修改完尺寸后，立刻保存到本地配置文件
	# 这样切场景、退出游戏再进，都会维持这个设置
	Globals.save_display_settings()
