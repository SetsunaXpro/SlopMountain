# title_screen.gd
# SlopMountain Main Menu Overlay (CanvasLayer, layer = 100)
# Preserves 100% of Co-op Multiplayer (Steam / Noray / LAN), Challenge Mode,
# and DayNightCycle launch hooks while matching the unified Ranger Corkboard & Painted Wood UI.

class_name TitleScreen
extends CanvasLayer

signal start_shift_pressed(mode: int)

const UIAssets = preload("res://ui_assets.gd")
const UIModals = preload("res://ui_modals.gd")

const DEFAULT_COOP_HINT := "Online (Noray / Steam)  •  LAN Offline"

var _root: Control = null
var _content: Control = null
var _logo_tex: TextureRect = null
var _logo_base_y: float = 16.0
var _anim_time: float = 0.0

var _modal_overlay: Control = null
var _modal_canvas: Control = null
var _active_popup: CanvasLayer = null
var _active_modal_kind: String = "" # "host_lobby" | "client_waiting" | "challenge"

# Co-op Multiplayer Widgets
var _coop_ip_input: LineEdit = null
var _coop_status_label: Label = null
var _lobby_code_label: Label = null
var _lobby_copy_btn: Button = null
var _lobby_players_label: Label = null
var _lobby_start_btn: Button = null


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("title_screen")
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	UIAssets.load_and_apply_settings()
	_build_ui()
	_connect_network_signals()
	UIAssets.sync_bgm()


func _exit_tree() -> void:
	_disconnect_network_signals()
	UIAssets.sync_bgm()


func _process(delta: float) -> void:
	_anim_time += delta
	if is_instance_valid(_logo_tex):
		_logo_tex.position.y = _logo_base_y + sin(_anim_time * 1.65) * 4.5


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and is_instance_valid(_modal_overlay) and _modal_overlay.visible:
			if _active_modal_kind == "host_lobby" or _active_modal_kind == "client_waiting":
				if NetworkManager != null:
					NetworkManager.leave_game()
			_close_modal()
			get_viewport().set_input_as_handled()


# ===========================================================================
# UI Construction
# ===========================================================================

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "TitleRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	# Full-bleed dark backdrop for non-16:9 monitors
	var outer_bg := ColorRect.new()
	outer_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer_bg.color = Color(0.05, 0.08, 0.11, 1.0)
	_root.add_child(outer_bg)

	# 1280 x 720 centered canvas container
	_content = Control.new()
	_content.name = "Content"
	_content.set_anchors_preset(Control.PRESET_CENTER)
	_content.offset_left = -640
	_content.offset_right = 640
	_content.offset_top = -360
	_content.offset_bottom = 360
	_content.custom_minimum_size = Vector2(1280, 720)
	_content.size = Vector2(1280, 720)
	_root.add_child(_content)

	# 1. Fullscreen Key Art Background (1280 x 720)
	var bg_tex := UIAssets.create_texture_rect("res://UI/04_title/title_bg_full.png")
	bg_tex.position = Vector2.ZERO
	bg_tex.size = Vector2(1280, 720)
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(bg_tex)

	# 2. SlopMountain Logo (Top-Left, gentle bobbing — scaled to clear START SHIFT plank)
	_logo_tex = UIAssets.create_texture_rect("res://UI/04_title/title_logo_slopmountain.png", true)
	_logo_tex.position = Vector2(46, _logo_base_y)
	_logo_tex.custom_minimum_size = Vector2(460, 193)
	_logo_tex.size = Vector2(460, 193)
	_logo_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_logo_tex)

	# 3. Main Menu Wood Plank Buttons (Dark weathered wood resting state; lights up to sunlit amber on hover)
	var start_btn := _create_title_plank_btn(
		"res://UI/04_title/title_btn_primary_normal.png",
		"res://UI/04_title/title_btn_primary_hover.png",
		"START SHIFT  ➔",
		19,
		UIAssets.COL_CREAM,
		Color(0.20, 0.12, 0.05),
		Vector2(346, 80),
		Vector2(48, 224),
		5
	)
	start_btn.pressed.connect(_on_start_shift_pressed)
	_content.add_child(start_btn)

	var challenge_btn := _create_title_plank_btn(
		"res://UI/04_title/title_btn_secondary_normal.png",
		"res://UI/04_title/title_btn_secondary_hover.png",
		"CHALLENGE MODE",
		15,
		UIAssets.COL_CREAM,
		Color(0.20, 0.12, 0.05),
		Vector2(314, 70),
		Vector2(52, 300),
		4
	)
	challenge_btn.pressed.connect(_on_challenge_mode_pressed)
	_content.add_child(challenge_btn)

	var htp_btn := _create_title_plank_btn(
		"res://UI/04_title/title_btn_secondary_normal.png",
		"res://UI/04_title/title_btn_secondary_hover.png",
		"HOW TO PLAY",
		15,
		UIAssets.COL_CREAM,
		Color(0.20, 0.12, 0.05),
		Vector2(314, 70),
		Vector2(52, 364),
		4
	)
	htp_btn.pressed.connect(_on_how_to_play_pressed)
	_content.add_child(htp_btn)

	var settings_btn := _create_title_plank_btn(
		"res://UI/04_title/title_btn_secondary_normal.png",
		"res://UI/04_title/title_btn_secondary_hover.png",
		"SETTINGS",
		15,
		UIAssets.COL_CREAM,
		Color(0.20, 0.12, 0.05),
		Vector2(314, 70),
		Vector2(52, 428),
		4
	)
	settings_btn.pressed.connect(_on_settings_pressed)
	_content.add_child(settings_btn)

	var credits_btn := _create_title_plank_btn(
		"res://UI/04_title/title_btn_secondary_normal.png",
		"res://UI/04_title/title_btn_secondary_hover.png",
		"CREDITS",
		15,
		UIAssets.COL_CREAM,
		Color(0.20, 0.12, 0.05),
		Vector2(314, 70),
		Vector2(52, 492),
		4
	)
	credits_btn.pressed.connect(_on_credits_pressed)
	_content.add_child(credits_btn)

	var quit_btn := UIAssets.create_wood_button(
		"res://UI/04_title/title_btn_quit_normal.png",
		"QUIT GAME",
		14,
		Color(0.95, 0.72, 0.68),
		"res://UI/04_title/title_btn_quit_hover_red.png",
		"black",
		4
	)
	quit_btn.position = Vector2(52, 560)
	quit_btn.custom_minimum_size = Vector2(246, 66)
	quit_btn.size = Vector2(246, 66)
	quit_btn.pressed.connect(_on_quit_pressed)
	_content.add_child(quit_btn)

	# 4. Co-op Multiplayer Board (Bottom-Right Ranger Corkboard + Painted Wood Planks)
	_build_coop_panel()

	# 5. Single subtle version tag (bottom-left only)
	var footer_left := UIAssets.create_label(
		"gimersia alpha 0.2.0",
		12, Color(0.84, 0.82, 0.78, 0.56), "semibold",
		HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, 0.4
	)
	footer_left.position = Vector2(68, 678)
	footer_left.size = Vector2(320, 22)
	_content.add_child(footer_left)

	# 6. Modal Overlay for Challenge Mode & Co-op Lobby Dialogs
	_modal_overlay = Control.new()
	_modal_overlay.name = "ModalOverlay"
	_modal_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_overlay.visible = false
	_root.add_child(_modal_overlay)

	var modal_dim := ColorRect.new()
	modal_dim.name = "ModalDim"
	modal_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_dim.color = Color(0.04, 0.06, 0.09, 0.76)
	_modal_overlay.add_child(modal_dim)

	_modal_canvas = Control.new()
	_modal_canvas.name = "ModalCanvas"
	_modal_canvas.set_anchors_preset(Control.PRESET_CENTER)
	_modal_canvas.offset_left = -640
	_modal_canvas.offset_right = 640
	_modal_canvas.offset_top = -360
	_modal_canvas.offset_bottom = 360
	_modal_canvas.custom_minimum_size = Vector2(1280, 720)
	_modal_canvas.size = Vector2(1280, 720)
	_modal_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_overlay.add_child(_modal_canvas)


func _create_title_plank_btn(
	normal_path: String,
	hover_path: String,
	title_text: String,
	font_size: int,
	normal_col: Color,
	hover_col: Color,
	btn_size: Vector2,
	btn_pos: Vector2,
	bottom_inset: int
) -> Button:
	var btn := UIAssets.create_wood_button(
		normal_path, title_text, font_size, normal_col, hover_path, "black", bottom_inset
	)
	btn.position = btn_pos
	btn.custom_minimum_size = btn_size
	btn.size = btn_size
	btn.add_theme_color_override("font_hover_color", hover_col)
	btn.add_theme_color_override("font_pressed_color", hover_col)
	btn.mouse_entered.connect(func():
		btn.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.0))
	)
	btn.mouse_exited.connect(func():
		btn.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.50))
	)
	return btn


# ===========================================================================
# Shared Ranger Corkboard, Riveted Plate & 9-Sliced Wood Button Builders
# ===========================================================================

func _create_corkboard_shell(
	parent: Control,
	board_pos: Vector2,
	board_size: Vector2,
	header_text: String,
	header_tex_path: String = "res://UI/05_modals/header_slab_modal_small.png",
	header_size: Vector2 = Vector2(292, 46),
	header_font_size: int = 16,
	header_margin_x: int = 46
) -> Control:
	# modal_corkboard_compact.png is 508x524 with solid_bbox (24, 12, 482, 487).
	# NinePatch margins keep all 4 riveted iron corner brackets & dark timber frame crisp.
	var bg := NinePatchRect.new()
	bg.name = "CorkboardFrame"
	bg.texture = UIAssets.get_tex("res://UI/05_modals/modal_corkboard_compact.png")
	bg.position = board_pos - Vector2(24, 12)
	bg.size = board_size + Vector2(50, 49)
	bg.patch_margin_left = 76
	bg.patch_margin_right = 76
	bg.patch_margin_top = 64
	bg.patch_margin_bottom = 84
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)

	var board := Control.new()
	board.name = "BoardContent"
	board.position = board_pos
	board.size = board_size
	board.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(board)

	var hdr := NinePatchRect.new()
	hdr.name = "HeaderSlab"
	hdr.texture = UIAssets.get_tex(header_tex_path)
	hdr.size = header_size
	hdr.position = Vector2((board_size.x - header_size.x) * 0.5, -header_size.y * 0.48)
	hdr.patch_margin_left = header_margin_x
	hdr.patch_margin_right = header_margin_x
	hdr.patch_margin_top = 8
	hdr.patch_margin_bottom = 8
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(hdr)

	var hdr_lbl := UIAssets.create_label(
		header_text, header_font_size, UIAssets.COL_CREAM, "black",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, 0.55
	)
	hdr_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr.add_child(hdr_lbl)

	return board


func _create_iron_plate(parent: Control, pos: Vector2, plate_size: Vector2) -> NinePatchRect:
	var plate := NinePatchRect.new()
	plate.texture = UIAssets.get_tex("res://UI/05_modals/plate_pause_status_bg.png")
	plate.position = pos
	plate.size = plate_size
	plate.patch_margin_left = 20
	plate.patch_margin_right = 20
	plate.patch_margin_top = 12
	plate.patch_margin_bottom = 12
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(plate)
	return plate


func _create_sliced_wood_button(
	normal_path: String,
	title_text: String,
	font_size: int,
	font_col: Color,
	btn_size: Vector2,
	bottom_inset: int = 4
) -> Button:
	var btn := Button.new()
	btn.text = title_text
	btn.custom_minimum_size = btn_size
	btn.size = btn_size
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", UIAssets.get_font("black"))
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", font_col)
	btn.add_theme_color_override("font_hover_color", Color.WHITE if font_col.get_luminance() > 0.35 else font_col)
	btn.add_theme_color_override("font_pressed_color", font_col.darkened(0.12))
	btn.add_theme_color_override("font_disabled_color", Color(0.66, 0.62, 0.55, 0.85))
	btn.add_theme_color_override("font_focus_color", font_col)

	if font_col.get_luminance() > 0.35:
		btn.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.50))
		btn.add_theme_constant_override("shadow_offset_x", 0)
		btn.add_theme_constant_override("shadow_offset_y", 2)

	var tex := UIAssets.get_tex(normal_path)
	if tex:
		var m_x := 40
		var m_top := 18
		var m_bot := 20
		for state in ["normal", "hover", "pressed", "disabled"]:
			var sb := StyleBoxTexture.new()
			sb.texture = tex
			sb.texture_margin_left = m_x
			sb.texture_margin_right = m_x
			sb.texture_margin_top = m_top
			sb.texture_margin_bottom = m_bot
			# Explicitly set symmetrical vertical content margins so text stays dead-center
			# inside the solid painted wood plank (ignoring bottom drop-shadow padding).
			sb.content_margin_left = 16
			sb.content_margin_right = 16
			sb.content_margin_top = 15
			sb.content_margin_bottom = 15 + bottom_inset
			if state == "hover":
				sb.modulate_color = Color(1.10, 1.08, 1.04, 1.0)
			elif state == "pressed":
				sb.modulate_color = Color(0.86, 0.84, 0.82, 1.0)
				sb.content_margin_top = 17
				sb.content_margin_bottom = 13 + bottom_inset
			elif state == "disabled":
				sb.modulate_color = Color(0.60, 0.58, 0.56, 0.84)
			btn.add_theme_stylebox_override(state, sb)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	btn.mouse_entered.connect(func():
		if not btn.disabled:
			UIAssets.play_sfx("hover", 0.05)
	)
	btn.pressed.connect(func():
		if not btn.get_meta("suppress_default_click_sfx", false):
			UIAssets.play_sfx("click", 0.04)
	)
	return btn


func _add_dashed_divider(parent: Control, x_start: float, y: float, total_w: float) -> void:
	var x := x_start
	var x_end := x_start + total_w
	while x < x_end:
		var dash := ColorRect.new()
		dash.position = Vector2(x, y)
		dash.size = Vector2(minf(8.0, x_end - x), 2.0)
		dash.color = Color(0.75, 0.69, 0.58, 0.85)
		dash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(dash)
		x += 14.0


# ===========================================================================
# Bottom-Right Co-op Multiplayer Ranger Corkboard
# ===========================================================================

func _build_coop_panel() -> void:
	var board := _create_corkboard_shell(
		_content,
		Vector2(852, 372),
		Vector2(376, 306),
		"CO-OP MULTIPLAYER",
		"res://UI/05_modals/header_slab_modal_small.png",
		Vector2(296, 46),
		16,
		46
	)
	board.name = "CoopPanel"

	# 1. Primary Action: HOST ONLINE (Sunlit Amber Painted Wood Plank)
	var host_btn := _create_sliced_wood_button(
		"res://UI/05_modals/btn_ending_blue_wood.png",
		"HOST ONLINE",
		16,
		Color(0.20, 0.12, 0.05),
		Vector2(316, 76),
		4
	)
	host_btn.position = Vector2(30, 32)
	host_btn.pressed.connect(_on_host_coop_pressed)
	board.add_child(host_btn)

	# 2. Secondary Action: HOST LAN (Weathered Dark Oak Wood Plank)
	var host_lan_btn := _create_sliced_wood_button(
		"res://UI/05_modals/btn_ending_brown_wood.png",
		"HOST LAN  •  PORT 7777",
		13,
		UIAssets.COL_CREAM,
		Vector2(316, 74),
		4
	)
	host_lan_btn.position = Vector2(30, 108)
	host_lan_btn.pressed.connect(_on_host_lan_pressed)
	board.add_child(host_lan_btn)

	# 3. Join Row: Riveted Iron Input Plate + Forest-Green Painted Wood JOIN Plank
	var ip_plate := _create_iron_plate(board, Vector2(38, 196), Vector2(180, 44))
	ip_plate.name = "IpInputPlate"

	_coop_ip_input = LineEdit.new()
	_coop_ip_input.name = "CoopIpInput"
	_coop_ip_input.text = "127.0.0.1"
	_coop_ip_input.placeholder_text = "Room Code / IP"
	_coop_ip_input.position = Vector2(38, 196)
	_coop_ip_input.size = Vector2(180, 44)
	_coop_ip_input.add_theme_font_override("font", UIAssets.get_font("bold"))
	_coop_ip_input.add_theme_font_size_override("font_size", 13)
	_coop_ip_input.add_theme_color_override("font_color", UIAssets.COL_GOLD)
	_coop_ip_input.add_theme_color_override("font_placeholder_color", Color(0.70, 0.66, 0.58, 0.72))
	_coop_ip_input.add_theme_color_override("caret_color", UIAssets.COL_AMBER)

	var ip_norm := StyleBoxEmpty.new()
	ip_norm.content_margin_left = 18
	ip_norm.content_margin_right = 14
	_coop_ip_input.add_theme_stylebox_override("normal", ip_norm)

	var ip_focus := StyleBoxFlat.new()
	ip_focus.bg_color = Color(0.06, 0.08, 0.10, 0.35)
	ip_focus.border_color = UIAssets.COL_AMBER
	ip_focus.set_border_width_all(2)
	ip_focus.set_corner_radius_all(3)
	ip_focus.content_margin_left = 18
	ip_focus.content_margin_right = 14
	_coop_ip_input.add_theme_stylebox_override("focus", ip_focus)
	_coop_ip_input.text_submitted.connect(func(_new_text: String):
		_on_join_coop_pressed()
	)
	board.add_child(_coop_ip_input)

	var join_btn := _create_sliced_wood_button(
		"res://UI/02_shop/btn_reroll_green_wood.png",
		"JOIN",
		15,
		Color.WHITE,
		Vector2(126, 72),
		4
	)
	join_btn.position = Vector2(220, 183)
	join_btn.pressed.connect(_on_join_coop_pressed)
	board.add_child(join_btn)

	# 4. Status / Footer Hint on Corkboard
	_coop_status_label = UIAssets.create_label(
		DEFAULT_COOP_HINT, 11, Color(0.95, 0.88, 0.76, 0.88), "semibold",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, 0.5
	)
	_coop_status_label.position = Vector2(24, 258)
	_coop_status_label.size = Vector2(328, 26)
	board.add_child(_coop_status_label)


func _set_coop_status(msg: String, col: Color = UIAssets.COL_GOLD) -> void:
	if is_instance_valid(_coop_status_label):
		_coop_status_label.text = msg if not msg.is_empty() else DEFAULT_COOP_HINT
		_coop_status_label.add_theme_color_override("font_color", col if not msg.is_empty() else Color(0.95, 0.88, 0.76, 0.88))


# ===========================================================================
# Network Signal Wiring (Safe even if NetworkManager is absent in preview)
# ===========================================================================

func _connect_network_signals() -> void:
	if NetworkManager == null:
		return
	if not NetworkManager.connection_succeeded.is_connected(_on_coop_connected):
		NetworkManager.connection_succeeded.connect(_on_coop_connected)
	if not NetworkManager.connection_failed.is_connected(_on_coop_failed):
		NetworkManager.connection_failed.connect(_on_coop_failed)
	if not NetworkManager.noray_room_ready.is_connected(_on_noray_room_ready):
		NetworkManager.noray_room_ready.connect(_on_noray_room_ready)
	if not NetworkManager.player_connected.is_connected(_on_lobby_players_changed):
		NetworkManager.player_connected.connect(_on_lobby_players_changed)
	if not NetworkManager.player_disconnected.is_connected(_on_lobby_players_changed):
		NetworkManager.player_disconnected.connect(_on_lobby_players_changed)
	if not NetworkManager.coop_match_started.is_connected(_on_coop_match_started):
		NetworkManager.coop_match_started.connect(_on_coop_match_started)


func _disconnect_network_signals() -> void:
	if NetworkManager == null:
		return
	if NetworkManager.connection_succeeded.is_connected(_on_coop_connected):
		NetworkManager.connection_succeeded.disconnect(_on_coop_connected)
	if NetworkManager.connection_failed.is_connected(_on_coop_failed):
		NetworkManager.connection_failed.disconnect(_on_coop_failed)
	if NetworkManager.noray_room_ready.is_connected(_on_noray_room_ready):
		NetworkManager.noray_room_ready.disconnect(_on_noray_room_ready)
	if NetworkManager.player_connected.is_connected(_on_lobby_players_changed):
		NetworkManager.player_connected.disconnect(_on_lobby_players_changed)
	if NetworkManager.player_disconnected.is_connected(_on_lobby_players_changed):
		NetworkManager.player_disconnected.disconnect(_on_lobby_players_changed)
	if NetworkManager.coop_match_started.is_connected(_on_coop_match_started):
		NetworkManager.coop_match_started.disconnect(_on_coop_match_started)


# ===========================================================================
# Button Handlers & Co-op Lobby Modals
# ===========================================================================

func _on_start_shift_pressed() -> void:
	_launch_game(0)


func _on_challenge_mode_pressed() -> void:
	_show_challenge_modal()


func _on_how_to_play_pressed() -> void:
	if is_instance_valid(_active_popup):
		_active_popup.queue_free()
	_active_popup = UIModals.open_how_to_play(get_tree().root)


func _on_settings_pressed() -> void:
	if is_instance_valid(_active_popup):
		_active_popup.queue_free()
	_active_popup = UIModals.open_settings(get_tree().root)


func _on_credits_pressed() -> void:
	if is_instance_valid(_active_popup):
		_active_popup.queue_free()
	_active_popup = UIModals.open_credits(get_tree().root)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_host_coop_pressed() -> void:
	if NetworkManager == null:
		return
	var err := NetworkManager.host_game()
	if err != OK:
		_set_coop_status("Gagal host (port sedang dipakai?)", UIAssets.COL_CRIMSON_HI)
		return
	_show_host_lobby_modal()


func _on_host_lan_pressed() -> void:
	if NetworkManager == null:
		return
	var err := NetworkManager.host_lan_game()
	if err != OK:
		_set_coop_status("Gagal host LAN (port 7777 dipakai?)", UIAssets.COL_CRIMSON_HI)
		return
	_show_host_lobby_modal("LAN / VPN Mode — Join via 127.0.0.1 or LAN IP (Port 7777)")


func _on_join_coop_pressed() -> void:
	if NetworkManager == null:
		return
	var target := "127.0.0.1"
	if is_instance_valid(_coop_ip_input) and not _coop_ip_input.text.strip_edges().is_empty():
		target = _coop_ip_input.text.strip_edges()
	var err := NetworkManager.join_by_code_or_ip(target)
	if err != OK:
		_set_coop_status("Kode tidak valid / gagal connect", UIAssets.COL_CRIMSON_HI)
		return
	_set_coop_status("Menghubungkan ke Host...", UIAssets.COL_GOLD)


func _on_coop_connected() -> void:
	_set_coop_status("Terhubung ke Host!", UIAssets.COL_GREEN_LIGHT)
	_show_client_waiting_modal()


func _on_coop_failed() -> void:
	_set_coop_status("Koneksi gagal! Cek IP / Room Code.", UIAssets.COL_CRIMSON_HI)


func _on_coop_match_started(mode: int) -> void:
	_close_modal()
	_launch_game(mode)


func _show_host_lobby_modal(initial_status: String = "") -> void:
	_clear_modal()
	_active_modal_kind = "host_lobby"
	_modal_overlay.visible = true
	UIAssets.play_sfx("open", 0.03)

	var shell := UIModals._build_wide_modal_shell(_modal_canvas, "CO-OP LOBBY")
	var board: Control = shell["board"]
	var paper: Control = shell["paper"]

	# Section 1: Room Invite Code on Riveted Iron Plate + Amber Wood Copy Button
	var sec_conn := UIAssets.create_label("ROOM CONNECTION & INVITE CODE", 13, UIAssets.COL_INK, "black")
	sec_conn.position = Vector2(36, 26)
	sec_conn.size = Vector2(460, 20)
	paper.add_child(sec_conn)

	var sub_conn := UIAssets.create_label(
		"Bagikan Room ID ke teman (Online Noray / Steam) atau gunakan IP lokal di jaringan LAN.",
		11, UIAssets.COL_INK_MUTED, "semibold"
	)
	sub_conn.position = Vector2(36, 48)
	sub_conn.size = Vector2(620, 18)
	paper.add_child(sub_conn)

	var code_plate := _create_iron_plate(paper, Vector2(36, 78), Vector2(462, 52))
	code_plate.name = "LobbyCodePlate"

	_lobby_code_label = UIAssets.create_label("", 13, UIAssets.COL_GOLD, "bold", HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, 0.35)
	_lobby_code_label.position = Vector2(22, 0)
	_lobby_code_label.size = Vector2(422, 52)
	_lobby_code_label.clip_text = true
	if not initial_status.is_empty():
		_lobby_code_label.text = initial_status
	elif NetworkManager != null and not NetworkManager.room_code.is_empty():
		_lobby_code_label.text = "Room ID: %s" % NetworkManager.room_code
	else:
		_lobby_code_label.text = "Room ID: Connecting to Noray..."
	code_plate.add_child(_lobby_code_label)

	_lobby_copy_btn = _create_sliced_wood_button(
		"res://UI/02_shop/btn_buy_amber_wood.png",
		"COPY CODE",
		13,
		Color(0.20, 0.12, 0.05),
		Vector2(160, 74),
		4
	)
	_lobby_copy_btn.position = Vector2(504, 67)
	_lobby_copy_btn.disabled = (NetworkManager == null or NetworkManager.room_code.is_empty())
	_lobby_copy_btn.pressed.connect(func():
		if NetworkManager != null and not NetworkManager.room_code.is_empty():
			DisplayServer.clipboard_set(NetworkManager.room_code)
			_lobby_copy_btn.text = "COPIED! ✓"
	)
	paper.add_child(_lobby_copy_btn)

	var lan_hint := UIAssets.create_wrapped_label(
		"LAN / VPN: Pemain dalam 1 jaringan dapat langsung join lewat IPv4 lokal di Port 7777 (lokal: 127.0.0.1).",
		Vector2(36, 142), Vector2(624, 28), 11, UIAssets.COL_INK_MUTED, "semibold"
	)
	paper.add_child(lan_hint)

	_add_dashed_divider(paper, 36.0, 184.0, 624.0)

	# Section 2: Ranger Squad Roster Plate
	var sec_squad := UIAssets.create_label("RANGER SQUAD STATUS", 13, UIAssets.COL_INK, "black")
	sec_squad.position = Vector2(36, 202)
	sec_squad.size = Vector2(360, 20)
	paper.add_child(sec_squad)

	var squad_plate := _create_iron_plate(paper, Vector2(36, 232), Vector2(624, 54))
	squad_plate.name = "SquadStatusPlate"

	_lobby_players_label = UIAssets.create_label(
		"", 15, UIAssets.COL_GOLD, "black",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, 0.4
	)
	_lobby_players_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	squad_plate.add_child(_lobby_players_label)

	var coop_note := UIAssets.create_wrapped_label(
		"• Kuota harian, voting kontrak pagi, penempatan mesin 3D, pendapatan tim, & HP Boss otomatis tersinkronisasi untuk semua Ranger.",
		Vector2(36, 304), Vector2(624, 48), 12, UIAssets.COL_INK_MUTED, "semibold"
	)
	paper.add_child(coop_note)

	# Bottom Wood Plank Buttons on Corkboard
	var cancel_btn := _create_sliced_wood_button(
		"res://UI/05_modals/btn_ending_red_wood.png",
		"CLOSE ROOM",
		15,
		Color.WHITE,
		Vector2(262, 82),
		4
	)
	cancel_btn.position = Vector2(48, 444)
	cancel_btn.pressed.connect(func():
		if NetworkManager != null:
			NetworkManager.leave_game()
		_close_modal()
	)
	board.add_child(cancel_btn)

	_lobby_start_btn = _create_sliced_wood_button(
		"res://UI/02_shop/btn_reroll_green_wood.png",
		"WAITING FOR PLAYER...",
		14,
		Color.WHITE,
		Vector2(326, 82),
		4
	)
	_lobby_start_btn.position = Vector2(406, 444)
	_lobby_start_btn.pressed.connect(func():
		if NetworkManager != null:
			NetworkManager.start_coop_match(0)
	)
	board.add_child(_lobby_start_btn)

	_refresh_lobby_state()


func _show_client_waiting_modal() -> void:
	_clear_modal()
	_active_modal_kind = "client_waiting"
	_modal_overlay.visible = true
	UIAssets.play_sfx("open", 0.03)

	var board := _create_corkboard_shell(
		_modal_canvas,
		Vector2(390, 200),
		Vector2(500, 320),
		"CO-OP LOBBY",
		"res://UI/05_modals/header_slab_modal_small.png",
		Vector2(300, 50),
		18,
		46
	)

	var status_plate := _create_iron_plate(board, Vector2(44, 58), Vector2(412, 48))
	var conn_lbl := UIAssets.create_label(
		"✓  CONNECTED TO HOST", 15, UIAssets.COL_GREEN_LIGHT, "black",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, 0.4
	)
	conn_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	status_plate.add_child(conn_lbl)

	var wait_lbl := UIAssets.create_wrapped_label(
		"Menunggu Host memulai shift...\nPapan kontrak harian akan terbuka otomatis saat Host menekan Start Shift.",
		Vector2(44, 124), Vector2(412, 58), 13, UIAssets.COL_CREAM, "semibold",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER
	)
	wait_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
	wait_lbl.add_theme_constant_override("shadow_offset_y", 2)
	board.add_child(wait_lbl)

	var leave_btn := _create_sliced_wood_button(
		"res://UI/05_modals/btn_ending_red_wood.png",
		"LEAVE ROOM",
		15,
		Color.WHITE,
		Vector2(268, 82),
		4
	)
	leave_btn.position = Vector2(116, 204)
	leave_btn.pressed.connect(func():
		if NetworkManager != null:
			NetworkManager.leave_game()
		_close_modal()
	)
	board.add_child(leave_btn)


func _on_noray_room_ready(success: bool, room_id: String, status_msg: String) -> void:
	if is_instance_valid(_lobby_code_label):
		if success:
			if status_msg.contains("Steam"):
				_lobby_code_label.text = "Steam Lobby ID: %s  (%s)" % [room_id, status_msg]
			else:
				_lobby_code_label.text = "Room ID: %s  (Local: 127.0.0.1:%d)" % [room_id, Noray.local_port]
		else:
			_lobby_code_label.text = status_msg
	if is_instance_valid(_lobby_copy_btn):
		_lobby_copy_btn.disabled = room_id.is_empty()


func _on_lobby_players_changed(_peer_id: int) -> void:
	_refresh_lobby_state()


func _refresh_lobby_state() -> void:
	if NetworkManager == null:
		return
	var guest_count := NetworkManager.spawned_players.size()
	var total := 1 + guest_count
	if is_instance_valid(_lobby_players_label):
		if guest_count == 0:
			_lobby_players_label.text = "Players in room: 1 / 5  (Waiting for another Ranger...)"
			_lobby_players_label.add_theme_color_override("font_color", UIAssets.COL_GOLD)
		else:
			_lobby_players_label.text = "Players in room: %d / 5  (Ready to Start!)" % total
			_lobby_players_label.add_theme_color_override("font_color", UIAssets.COL_GREEN_LIGHT)
	if is_instance_valid(_lobby_start_btn):
		_lobby_start_btn.disabled = (guest_count == 0)
		_lobby_start_btn.text = "WAITING FOR PLAYER..." if guest_count == 0 else "START SHIFT  ➔"


func _show_challenge_modal() -> void:
	_clear_modal()
	_active_modal_kind = "challenge"
	_modal_overlay.visible = true
	UIAssets.play_sfx("open", 0.03)

	# Wide Corkboard Shell with Crimson Hazard Boss Header Slab
	var board_tex := UIAssets.create_texture_rect("res://UI/05_modals/modal_corkboard_wide.png")
	board_tex.position = Vector2(226, 86)
	board_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_canvas.add_child(board_tex)

	var board := Control.new()
	board.position = Vector2(250, 98)
	board.size = Vector2(780, 540)
	_modal_canvas.add_child(board)

	var hdr := UIAssets.create_texture_rect("res://UI/02_shop/header_slab_boss_bg.png")
	hdr.position = Vector2(170, -28)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(hdr)

	var hdr_lbl := UIAssets.create_label(
		"CHALLENGE MODE", 22, UIAssets.COL_CREAM, "black",
		HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, 0.55
	)
	hdr_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr.add_child(hdr_lbl)

	var paper_tex := UIAssets.create_texture_rect("res://UI/05_modals/paper_modal_wide_empty.png")
	paper_tex.position = Vector2(21, 42)
	paper_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(paper_tex)

	var paper := Control.new()
	paper.position = Vector2(40, 54)
	paper.size = Vector2(695, 384)
	board.add_child(paper)

	var title := UIAssets.create_label(
		"DAILY EVENT RUSH  —  UJIAN RANGER EKSTREM", 15, UIAssets.COL_CRIMSON, "black"
	)
	title.position = Vector2(36, 22)
	title.size = Vector2(624, 22)
	paper.add_child(title)

	var subtitle := UIAssets.create_label(
		"Kontrak harian standar dinonaktifkan. Bersiap menghadapi event darurat setiap hari!",
		12, UIAssets.COL_INK_MUTED, "semibold"
	)
	subtitle.position = Vector2(36, 48)
	subtitle.size = Vector2(624, 20)
	paper.add_child(subtitle)

	_add_dashed_divider(paper, 36.0, 78.0, 624.0)

	var rules := [
		["01", "EVENT DARURAT SETIAP HARI", "Setiap hari dari Day 1 sampai Day 7 langsung memicu event acak wajib tanpa jeda."],
		["02", "SEMUA TANTANGAN BERUNTUN", "Hadapi Expedition, Make Peace, Open Season, Gold Rush, & Surprise Audit secara berurutan."],
		["03", "DAY 8 FINALE: EVERNIGHT COLOSSUS", "Klimaks pertarungan Boss raksasa sampah menanti di akhir minggu kerja."],
		["04", "MURNI SURVIVAL & MASTERY", "Tanpa kontrak santai — maksimalkan mesin daur ulang, perangkap, & kompas X-Ray!"],
	]
	var ry: float = 96.0
	for r in rules:
		var badge := PanelContainer.new()
		badge.position = Vector2(36, ry + 2)
		badge.size = Vector2(38, 30)
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = UIAssets.COL_CRIMSON
		bsb.set_corner_radius_all(5)
		badge.add_theme_stylebox_override("panel", bsb)
		paper.add_child(badge)

		var num_lbl := UIAssets.create_label(
			r[0], 13, UIAssets.COL_CREAM, "black",
			HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER
		)
		badge.add_child(num_lbl)

		var r_title := UIAssets.create_label(r[1], 13, UIAssets.COL_INK, "black")
		r_title.position = Vector2(88, ry)
		r_title.size = Vector2(560, 18)
		paper.add_child(r_title)

		var r_desc := UIAssets.create_wrapped_label(
			r[2], Vector2(88, ry + 19), Vector2(568, 36), 12, UIAssets.COL_INK_MUTED, "semibold"
		)
		paper.add_child(r_desc)
		ry += 66.0

	var cancel_btn := UIAssets.create_wood_button(
		"res://UI/05_modals/btn_modal_brown_wood.png",
		"CANCEL",
		15,
		UIAssets.COL_CREAM,
		"",
		"black",
		5
	)
	cancel_btn.position = Vector2(52, 446)
	cancel_btn.pressed.connect(func():
		_close_modal()
	)
	board.add_child(cancel_btn)

	var start_chal_btn := UIAssets.create_wood_button(
		"res://UI/02_shop/btn_audit_red_wood.png",
		"START CHALLENGE  ➔",
		15,
		Color.WHITE,
		"",
		"black",
		5
	)
	start_chal_btn.position = Vector2(428, 446)
	start_chal_btn.pressed.connect(func():
		_close_modal()
		_launch_game(1)
	)
	board.add_child(start_chal_btn)


func _close_modal() -> void:
	_active_modal_kind = ""
	if is_instance_valid(_modal_overlay):
		_modal_overlay.visible = false
	_clear_modal()


func _launch_game(mode: int) -> void:
	emit_signal("start_shift_pressed", mode)
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.28)
	tw.tween_callback(func():
		var dnc = get_tree().get_first_node_in_group("day_night_cycle")
		if dnc:
			if dnc.has_method("reset_for_new_run"):
				dnc.reset_for_new_run(mode)
			elif "event_system" in dnc and dnc.event_system and dnc.event_system.has_method("set_game_mode"):
				dnc.event_system.set_game_mode(mode)
			elif dnc.has_method("set_game_mode"):
				dnc.set_game_mode(mode)
			if dnc.has_method("open_quota_selection"):
				dnc.open_quota_selection()
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		queue_free()
	)


func _clear_modal() -> void:
	if not is_instance_valid(_modal_canvas):
		return
	for child in _modal_canvas.get_children():
		child.queue_free()
