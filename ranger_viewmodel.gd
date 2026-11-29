# ranger_viewmodel.gd
# Stylized First-Person Park Ranger Grabber Claw Viewmodel, Magnetic Trash Suction VFX,
# and 3rd-Person Park Ranger Character Upgrade (replacing default prototype capsule).

class_name RangerViewmodel
extends Node3D

var _rig_root: Node3D = null
var _claw_pivot: Node3D = null
var _throw_hand_pivot: Node3D = null
var _jaw_left: Node3D = null
var _jaw_right: Node3D = null
var _trigger_lever: MeshInstance3D = null
var _led_mat: StandardMaterial3D = null
var _claw_tip_marker: Marker3D = null
var _build_clipboard: Node3D = null

# Procedural motion state
var _bob_phase: float = 0.0
var _look_sway: Vector2 = Vector2.ZERO
var _recoil_kick: float = 0.0
var _throw_swing: float = 0.0
var _swap_to_hand: float = 0.0
var _flag_tuck: float = 0.0
var _land_dip: float = 0.0
var _time_accum: float = 0.0

# State fed from ProtoController
var aim_state: int = 0 # 0=idle, 1=trash, 2=interact(seller/machine), 3=bag_full
var grab_progress: float = 0.0
var is_build_mode: bool = false
var is_grenade_out: bool = false
var is_flag_out: bool = false

# 3rd-person Ranger props (for shadow & co-op)
var _backpack_node: Node3D = null
var _hivis_node: MeshInstance3D = null


func _ready() -> void:
	name = "RangerViewmodel"
	_build_first_person_grabber()


func _build_first_person_grabber() -> void:
	_rig_root = Node3D.new()
	_rig_root.name = "FirstPersonRig"
	# Lower-right ergonomic FPS tool placement
	_rig_root.position = Vector3(0.245, -0.245, -0.40)
	_rig_root.rotation_degrees = Vector3(6.0, -7.5, 3.0)
	add_child(_rig_root)

	_claw_pivot = Node3D.new()
	_claw_pivot.name = "GrabberPivot"
	_rig_root.add_child(_claw_pivot)

	var mat_sleeve := _make_mat(Color(0.18, 0.36, 0.22), 0.85, 0.0) # Forest Ranger green sleeve
	var mat_glove  := _make_mat(Color(0.52, 0.34, 0.19), 0.82, 0.0) # Tan leather work glove
	var mat_orange := _make_mat(Color(0.94, 0.48, 0.14), 0.45, 0.15) # Safety Ranger orange grip
	var mat_metal  := _make_mat(Color(0.74, 0.78, 0.82), 0.32, 0.78) # Brushed aluminum shaft
	var mat_dark   := _make_mat(Color(0.15, 0.17, 0.20), 0.55, 0.35) # Dark rubberized hardware
	var mat_rubber := _make_mat(Color(0.20, 0.78, 0.42), 0.65, 0.10) # Grippy emerald claw pads

	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = Color(0.95, 0.74, 0.22)
	_led_mat.emission_enabled = true
	_led_mat.emission = Color(0.95, 0.68, 0.18)
	_led_mat.emission_energy_multiplier = 1.6

	# 1. Forearm Sleeve & Gloved Hand Grip
	var sleeve := _add_cyl(_claw_pivot, 0.052, 0.062, 0.26, Vector3(0.03, -0.09, 0.17), Vector3(deg_to_rad(72.0), deg_to_rad(-8.0), 0.0), mat_sleeve)
	sleeve.name = "RangerSleeve"
	_add_cyl(_claw_pivot, 0.056, 0.056, 0.04, Vector3(0.015, -0.045, 0.055), Vector3(deg_to_rad(72.0), deg_to_rad(-8.0), 0.0), mat_glove)
	_add_box(_claw_pivot, Vector3(0.075, 0.078, 0.095), Vector3(0.0, -0.03, 0.0), Vector3.ZERO, mat_glove)

	# 2. Ergonomic Ranger Pistol-Grip Handle & Squeeze Trigger
	_add_box(_claw_pivot, Vector3(0.044, 0.12, 0.055), Vector3(0.0, -0.055, -0.01), Vector3(deg_to_rad(16.0), 0.0, 0.0), mat_orange)
	_add_box(_claw_pivot, Vector3(0.052, 0.048, 0.11), Vector3(0.0, 0.015, -0.03), Vector3.ZERO, mat_orange)
	_trigger_lever = _add_box(_claw_pivot, Vector3(0.022, 0.065, 0.024), Vector3(0.0, -0.035, -0.065), Vector3(deg_to_rad(-18.0), 0.0, 0.0), mat_dark)

	# 3. Brushed Aluminum Grabber Boom & Status LED Collar
	var boom_m := _add_cyl(_claw_pivot, 0.016, 0.019, 0.38, Vector3(0.0, 0.022, -0.24), Vector3(deg_to_rad(90.0), 0.0, 0.0), mat_metal)
	boom_m.name = "GrabberBoom"
	var collar_m := _add_cyl(_claw_pivot, 0.024, 0.024, 0.045, Vector3(0.0, 0.022, -0.14), Vector3(deg_to_rad(90.0), 0.0, 0.0), mat_orange)
	collar_m.name = "GrabberCollar"
	_add_box(_claw_pivot, Vector3(0.068, 0.040, 0.056), Vector3(0.0, 0.022, -0.43), Vector3.ZERO, mat_dark)
	# Glowing Status LED strip on top of claw housing
	_add_box(_claw_pivot, Vector3(0.036, 0.014, 0.032), Vector3(0.0, 0.046, -0.425), Vector3.ZERO, _led_mat)

	# 4. Dual Articulated Pincer Jaws
	_jaw_left = Node3D.new()
	_jaw_left.name = "JawLeft"
	_jaw_left.position = Vector3(-0.026, 0.022, -0.45)
	_claw_pivot.add_child(_jaw_left)
	_add_box(_jaw_left, Vector3(0.016, 0.026, 0.095), Vector3(-0.014, 0.0, -0.042), Vector3(0.0, deg_to_rad(18.0), 0.0), mat_metal)
	_add_box(_jaw_left, Vector3(0.018, 0.030, 0.062), Vector3(-0.018, 0.0, -0.105), Vector3(0.0, deg_to_rad(-24.0), 0.0), mat_orange)
	_add_box(_jaw_left, Vector3(0.014, 0.032, 0.042), Vector3(-0.006, 0.0, -0.118), Vector3(0.0, deg_to_rad(-24.0), 0.0), mat_rubber)

	_jaw_right = Node3D.new()
	_jaw_right.name = "JawRight"
	_jaw_right.position = Vector3(0.026, 0.022, -0.45)
	_claw_pivot.add_child(_jaw_right)
	_add_box(_jaw_right, Vector3(0.016, 0.026, 0.095), Vector3(0.014, 0.0, -0.042), Vector3(0.0, deg_to_rad(-18.0), 0.0), mat_metal)
	_add_box(_jaw_right, Vector3(0.018, 0.030, 0.062), Vector3(0.018, 0.0, -0.105), Vector3(0.0, deg_to_rad(24.0), 0.0), mat_orange)
	_add_box(_jaw_right, Vector3(0.014, 0.032, 0.042), Vector3(0.006, 0.0, -0.118), Vector3(0.0, deg_to_rad(24.0), 0.0), mat_rubber)

	_claw_tip_marker = Marker3D.new()
	_claw_tip_marker.position = Vector3(0.0, 0.022, -0.56)
	_claw_pivot.add_child(_claw_tip_marker)

	# 5. Left-Hand Build Mode Blueprint Clipboard (shown when is_building == true)
	_build_clipboard = Node3D.new()
	_build_clipboard.name = "BuildBlueprintBoard"
	_build_clipboard.position = Vector3(-0.54, 0.02, -0.04)
	_build_clipboard.rotation_degrees = Vector3(18.0, 24.0, -10.0)
	_build_clipboard.visible = false
	_rig_root.add_child(_build_clipboard)
	var mat_board := _make_mat(Color(0.56, 0.38, 0.22), 0.84, 0.0)
	var mat_bp := StandardMaterial3D.new()
	mat_bp.albedo_color = Color(0.16, 0.52, 0.88)
	mat_bp.emission_enabled = true
	mat_bp.emission = Color(0.12, 0.44, 0.82)
	mat_bp.emission_energy_multiplier = 0.65
	_add_box(_build_clipboard, Vector3(0.22, 0.28, 0.016), Vector3.ZERO, Vector3.ZERO, mat_board)
	_add_box(_build_clipboard, Vector3(0.19, 0.24, 0.020), Vector3(0.0, -0.005, 0.002), Vector3.ZERO, mat_bp)
	_add_box(_build_clipboard, Vector3(0.08, 0.028, 0.028), Vector3(0.0, 0.13, 0.006), Vector3.ZERO, mat_metal)

	# 6. Gloved Park Ranger Throwing Hand (swaps in cleanly when holding trash on [G], replacing Grabber Claw!)
	_throw_hand_pivot = Node3D.new()
	_throw_hand_pivot.name = "ThrowingHandPivot"
	_throw_hand_pivot.position = Vector3(0.26, -0.205, -0.52)
	_throw_hand_pivot.visible = false
	add_child(_throw_hand_pivot)

	# Ranger green sleeve & cuff reaching from lower-right into palm
	_add_cyl(_throw_hand_pivot, 0.050, 0.062, 0.30, Vector3(0.08, -0.13, 0.21), Vector3(deg_to_rad(58.0), deg_to_rad(-16.0), deg_to_rad(10.0)), mat_sleeve)
	_add_cyl(_throw_hand_pivot, 0.054, 0.054, 0.044, Vector3(0.03, -0.050, 0.092), Vector3(deg_to_rad(58.0), deg_to_rad(-16.0), deg_to_rad(10.0)), mat_glove)
	# Cupped work-glove palm + curled thumb & cradling fingers beneath held trash
	_add_box(_throw_hand_pivot, Vector3(0.115, 0.040, 0.125), Vector3(0.0, -0.012, 0.0), Vector3(deg_to_rad(12.0), deg_to_rad(-10.0), 0.0), mat_glove)
	_add_box(_throw_hand_pivot, Vector3(0.036, 0.062, 0.072), Vector3(-0.064, 0.028, 0.008), Vector3(deg_to_rad(10.0), deg_to_rad(14.0), deg_to_rad(-24.0)), mat_glove)
	_add_box(_throw_hand_pivot, Vector3(0.034, 0.058, 0.068), Vector3(0.062, 0.025, -0.014), Vector3(deg_to_rad(16.0), deg_to_rad(-14.0), deg_to_rad(24.0)), mat_glove)
	_add_box(_throw_hand_pivot, Vector3(0.095, 0.046, 0.036), Vector3(0.004, 0.020, -0.070), Vector3(deg_to_rad(40.0), deg_to_rad(-10.0), 0.0), mat_glove)


func on_mouse_look(relative: Vector2) -> void:
	_look_sway.x = clampf(_look_sway.x - relative.x * 0.00065, -0.045, 0.045)
	_look_sway.y = clampf(_look_sway.y + relative.y * 0.00065, -0.045, 0.045)


func trigger_grab_punch() -> void:
	_recoil_kick = 1.0


func trigger_throw_punch() -> void:
	_recoil_kick = -0.85
	_throw_swing = 1.0


func trigger_land_bump(strength: float = 1.0) -> void:
	_land_dip = clampf(strength, 0.3, 1.4)


func update_viewmodel(
	delta: float,
	horiz_speed: float,
	is_on_floor_now: bool,
	vel_y: float,
	sprinting: bool,
	menu_open: bool
) -> void:
	if _rig_root == null:
		return
	_rig_root.visible = not menu_open
	if menu_open:
		if _throw_hand_pivot != null:
			_throw_hand_pivot.visible = false
		return

	_time_accum += delta
	_look_sway = _look_sway.lerp(Vector2.ZERO, clampf(delta * 12.0, 0.0, 1.0))
	_recoil_kick = move_toward(_recoil_kick, 0.0, delta * 6.5)
	_throw_swing = move_toward(_throw_swing, 0.0, delta * 5.2)
	_land_dip = move_toward(_land_dip, 0.0, delta * 5.5)

	# Smoothly swap between Grabber Claw (0.0) and Gloved Trash-Throwing Hand (1.0) when pressing [G]!
	var target_swap := 1.0 if (is_grenade_out and not is_build_mode) else 0.0
	_swap_to_hand = move_toward(_swap_to_hand, target_swap, delta * 8.5)
	var target_flag_tuck := 1.0 if (is_flag_out and not is_grenade_out and not is_build_mode) else 0.0
	_flag_tuck = move_toward(_flag_tuck, target_flag_tuck, delta * 8.0)

	# Walk & sprint bobbing
	var bob_offset := Vector3.ZERO
	var bob_rot := Vector3.ZERO
	if is_on_floor_now and horiz_speed > 0.35:
		var freq := 13.5 if sprinting else 9.2
		var amp := 0.018 if sprinting else 0.010
		_bob_phase += delta * freq
		bob_offset.x = cos(_bob_phase * 0.5) * amp
		bob_offset.y = absf(sin(_bob_phase)) * amp * 1.15 - amp * 0.5
		bob_rot.z = cos(_bob_phase * 0.5) * (0.045 if sprinting else 0.024)
		bob_rot.x = sin(_bob_phase) * (0.035 if sprinting else 0.018)
	else:
		# Subtle idle breathing sway
		bob_offset.y = sin(_time_accum * 2.1) * 0.0035
		bob_offset.x = cos(_time_accum * 1.4) * 0.0020

	# Airborne lift / fall tilt
	var air_y := clampf(-vel_y * 0.0045, -0.028, 0.032) if not is_on_floor_now else 0.0
	var dip_y := -sin(_land_dip * PI * 0.5) * 0.032

	var claw_tuck := maxf(maxf(_swap_to_hand, _throw_swing), _flag_tuck)
	var target_pos := Vector3(
		0.245 + bob_offset.x + _look_sway.x,
		-0.245 + bob_offset.y + _look_sway.y + air_y + dip_y,
		-0.40 + _recoil_kick * 0.075
	)
	_rig_root.position = _rig_root.position.lerp(target_pos, clampf(delta * 18.0, 0.0, 1.0))

	var target_rot := Vector3(
		deg_to_rad(6.0) + bob_rot.x + _recoil_kick * 0.16 + (_look_sway.y * 1.4),
		deg_to_rad(-7.5) + (_look_sway.x * 1.6),
		deg_to_rad(3.0) + bob_rot.z
	)
	if grab_progress > 0.01 and claw_tuck < 0.1:
		# Subtle energetic micro-vibration while vacuuming/clamping trash!
		target_pos.x += sin(_time_accum * 55.0) * 0.0025 * grab_progress
		_rig_root.position.x = target_pos.x
	_rig_root.rotation = _rig_root.rotation.lerp(target_rot, clampf(delta * 16.0, 0.0, 1.0))

	# Smoothly retract & hide the Grabber Claw whenever the gloved hand is holding trash (or flag)!
	if _claw_pivot != null:
		_claw_pivot.visible = (claw_tuck < 0.92)
		_claw_pivot.position.y = lerpf(0.0, -0.48, claw_tuck)
		_claw_pivot.rotation.x = lerpf(0.0, -0.95, claw_tuck)

	# Smoothly raise & animate the Gloved Throwing Hand cradling the held trash item!
	if _throw_hand_pivot != null:
		var hand_vis := (_swap_to_hand > 0.05) or (_throw_swing > 0.05)
		_throw_hand_pivot.visible = hand_vis
		if hand_vis:
			var raise_y := -0.32 * (1.0 - maxf(_swap_to_hand, _throw_swing))
			var swing_fwd := -sin(_throw_swing * PI) * 0.14
			var swing_pitch := -sin(_throw_swing * PI) * 0.55
			_throw_hand_pivot.position = Vector3(
				0.26 + bob_offset.x * 0.85 + _look_sway.x * 0.85,
				-0.205 + bob_offset.y * 0.85 + _look_sway.y * 0.85 + air_y + dip_y + raise_y,
				-0.52 + swing_fwd
			)
			_throw_hand_pivot.rotation = Vector3(
				deg_to_rad(6.0) + bob_rot.x + swing_pitch + _look_sway.y * 1.1,
				deg_to_rad(-12.0) + _look_sway.x * 1.2,
				deg_to_rad(8.0) + bob_rot.z
			)

	# Update pincer jaw angle & trigger squeeze
	var target_jaw_deg := 6.0 # Relaxed half-open
	if _recoil_kick > 0.25:
		target_jaw_deg = -14.0 # Snapped shut!
	elif grab_progress > 0.01:
		target_jaw_deg = lerpf(20.0, -12.0, grab_progress)
	elif aim_state == 1:
		target_jaw_deg = 18.0 # Eager wide open on trash!

	if _jaw_left and _jaw_right:
		_jaw_left.rotation.y = lerpf(_jaw_left.rotation.y, deg_to_rad(target_jaw_deg), clampf(delta * 18.0, 0.0, 1.0))
		_jaw_right.rotation.y = lerpf(_jaw_right.rotation.y, deg_to_rad(-target_jaw_deg), clampf(delta * 18.0, 0.0, 1.0))
	if _trigger_lever:
		var trig_deg := lerpf(-18.0, 10.0, clampf(grab_progress + maxf(0.0, _recoil_kick), 0.0, 1.0))
		_trigger_lever.rotation.x = lerpf(_trigger_lever.rotation.x, deg_to_rad(trig_deg), clampf(delta * 20.0, 0.0, 1.0))

	# Status LED color feedback
	if _led_mat:
		var want_c := Color(0.95, 0.74, 0.22)
		if aim_state == 1:
			want_c = Color(0.22, 0.98, 0.48)
		elif aim_state == 2:
			want_c = Color(1.0, 0.84, 0.20)
		elif aim_state == 3:
			want_c = Color(1.0, 0.28, 0.24)
		_led_mat.albedo_color = want_c
		_led_mat.emission = want_c

	if _build_clipboard and _build_clipboard.visible != is_build_mode:
		_build_clipboard.visible = is_build_mode


## Spawns a snappy 0.15s magnetic suction visual flying from the picked-up trash straight into the Grabber Claw!
func play_pickup_suction(from_world_pos: Vector3, item_id: String) -> void:
	if not is_inside_tree() or _claw_tip_marker == null:
		return
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return

	var col := Color(0.45, 0.85, 0.98)
	var low := item_id.to_lower()
	if low.contains("can") or low.contains("metal") or low.contains("kaleng"):
		col = Color(0.94, 0.36, 0.26)
	elif low.contains("banana") or low.contains("pisang") or low.contains("organic") or low.contains("compost"):
		col = Color(0.98, 0.86, 0.24)
	elif low.contains("glass") or low.contains("botol") and not low.contains("plastik"):
		col = Color(0.36, 0.88, 0.52)

	var orb := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.24, 0.24, 0.24)
	orb.mesh = bm
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.albedo_color = col
	orb.material_override = omat
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene_root.add_child(orb)
	orb.global_position = from_world_pos

	var target_tip := _claw_tip_marker.global_position
	var mid_pt := from_world_pos.lerp(target_tip, 0.5) + Vector3(0.0, 0.22, 0.0)
	var tw := orb.create_tween()
	tw.tween_method(func(t: float):
		if is_instance_valid(orb) and is_instance_valid(_claw_tip_marker):
			var end_now := _claw_tip_marker.global_position
			var p0 := from_world_pos.lerp(mid_pt, t)
			var p1 := mid_pt.lerp(end_now, t)
			orb.global_position = p0.lerp(p1, t)
			orb.rotate_y(0.35)
			orb.scale = Vector3.ONE * lerpf(1.0, 0.18, t)
	, 0.0, 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		if is_instance_valid(orb):
			orb.queue_free()
	)


## Upgrades ProtoController's naked orange prototype capsule into a Stylized Park Ranger Character!
func setup_third_person_ranger(player: Node3D, is_local: bool) -> void:
	var body_mesh := player.get_node_or_null("Mesh") as MeshInstance3D
	if body_mesh != null:
		var tunic_mat := _make_mat(Color(0.20, 0.42, 0.25), 0.85, 0.0)
		body_mesh.material_override = tunic_mat
		if is_local:
			# Cast realistic Ranger shadow on the ground without blocking first-person camera!
			body_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

		if body_mesh.get_node_or_null("RangerGear3P") == null:
			var gear := Node3D.new()
			gear.name = "RangerGear3P"
			body_mesh.add_child(gear)

			var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if is_local else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

			# Leather Ranger Utility Belt + Brass Buckle + Cool Aviator Shades (-Z front)
			var belt_mat := _make_mat(Color(0.32, 0.20, 0.11), 0.80, 0.0)
			var gold_mat := _make_mat(Color(0.95, 0.78, 0.22), 0.30, 0.75)
			var visor_mat := _make_mat(Color(0.08, 0.11, 0.14), 0.22, 0.65)
			_add_cyl(gear, 0.415, 0.415, 0.10, Vector3(0.0, -0.08, 0.0), Vector3.ZERO, belt_mat, shadow_mode)
			_add_box(gear, Vector3(0.14, 0.11, 0.06), Vector3(0.0, -0.08, -0.40), Vector3.ZERO, gold_mat, shadow_mode)
			_add_box(gear, Vector3(0.46, 0.12, 0.10), Vector3(0.0, 0.56, -0.35), Vector3.ZERO, visor_mat, shadow_mode)

			# Canvas Trash Backpack on back (+Z in Godot CharacterBody3D)
			_backpack_node = Node3D.new()
			_backpack_node.name = "RangerBackpack"
			_backpack_node.position = Vector3(0.0, 0.12, 0.34)
			gear.add_child(_backpack_node)
			var pack_mat := _make_mat(Color(0.48, 0.32, 0.18), 0.86, 0.0)
			var flap_mat := _make_mat(Color(0.34, 0.22, 0.12), 0.88, 0.0)
			var p_main := _add_box(_backpack_node, Vector3(0.52, 0.62, 0.32), Vector3.ZERO, Vector3.ZERO, pack_mat, shadow_mode)
			p_main.name = "PackBody"
			_add_box(_backpack_node, Vector3(0.54, 0.16, 0.34), Vector3(0.0, 0.26, 0.0), Vector3.ZERO, flap_mat, shadow_mode)

			# Hi-Vis Reflective Vest (shown when Hi-Vis perk owned!)
			var vest_mat := StandardMaterial3D.new()
			vest_mat.albedo_color = Color(0.88, 0.98, 0.18)
			vest_mat.emission_enabled = true
			vest_mat.emission = Color(0.55, 0.65, 0.08)
			vest_mat.emission_energy_multiplier = 0.35
			_hivis_node = _add_cyl(gear, 0.43, 0.43, 0.48, Vector3(0.0, 0.18, 0.0), Vector3.ZERO, vest_mat, shadow_mode)
			_hivis_node.visible = false

			# Iconic Wide-Brim Park Ranger Campaign Hat!
			var hat := Node3D.new()
			hat.name = "RangerHat"
			hat.position = Vector3(0.0, 0.86, 0.0)
			gear.add_child(hat)
			var hat_mat := _make_mat(Color(0.42, 0.30, 0.17), 0.82, 0.0)
			var band_mat := _make_mat(Color(0.16, 0.35, 0.20), 0.75, 0.0)
			_add_cyl(hat, 0.52, 0.54, 0.04, Vector3.ZERO, Vector3.ZERO, hat_mat, shadow_mode)
			_add_cyl(hat, 0.24, 0.30, 0.22, Vector3(0.0, 0.12, 0.0), Vector3.ZERO, hat_mat, shadow_mode)
			_add_cyl(hat, 0.305, 0.308, 0.045, Vector3(0.0, 0.04, 0.0), Vector3.ZERO, band_mat, shadow_mode)
			_add_box(hat, Vector3(0.09, 0.09, 0.03), Vector3(0.0, 0.11, -0.29), Vector3.ZERO, gold_mat, shadow_mode)


func sync_ranger_gear(bag_count: int, max_cap: int, has_hivis: bool) -> void:
	if is_instance_valid(_backpack_node):
		var fill_t := clampf(float(bag_count) / float(maxi(1, max_cap)), 0.0, 1.0)
		var s := lerpf(0.88, 1.38, fill_t)
		_backpack_node.scale = Vector3(lerpf(0.92, 1.22, fill_t), s, lerpf(0.85, 1.45, fill_t))
	if is_instance_valid(_hivis_node):
		_hivis_node.visible = has_hivis


# ===========================================================================
# Primitive Helpers
# ===========================================================================

func _make_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(
	parent: Node3D,
	sz: Vector3,
	pos: Vector3,
	rot: Vector3,
	mat: Material,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = shadow_mode
	parent.add_child(mi)
	return mi


func _add_cyl(
	parent: Node3D,
	r_top: float,
	r_bot: float,
	h: float,
	pos: Vector3,
	rot: Vector3,
	mat: Material,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = shadow_mode
	parent.add_child(mi)
	return mi
