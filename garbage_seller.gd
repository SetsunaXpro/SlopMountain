# garbage_seller.gd
# Machine: Garbage Seller
# Sells all trash from the player's inventory in exchange for SlopCredit.

class_name GarbageSeller
extends Area3D

const CritterSpriteHelper = preload("res://critter_sprite_helper.gd")

signal garbage_sold(total_items: int, total_sc: float)

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
@export_group("Sell Prices")
## Base price per generic trash item
@export var base_price: float = 1.0
## Price multiplier for metal items
@export var metal_multiplier: float = 1.5
## Price multiplier for plastic items
@export var plastic_multiplier: float = 1.2
## Price multiplier for organic items
@export var organic_multiplier: float = 0.8
## Price multiplier for glass/bottle items
@export var glass_multiplier: float = 1.3
## Price for compacted metal cubes
@export var compacted_metal_price: float = 8.0
## Price for compacted plastic cubes
@export var compacted_plastic_price: float = 6.0
## Price for compost bags
@export var compost_price: float = 3.0

@export_group("Interaction")
@export var interact_distance: float = 4.6
@export var input_interact: String = "interact"

# ---------------------------------------------------------------------------
# Internal State
# ---------------------------------------------------------------------------
var _player_ref: Node = null
var _player_nearby: bool = false
var _prompt_label: Label3D = null
var _sell_cooldown: float = 0.0
var _npc_pivot: Node3D = null
var _npc_anim: AnimationPlayer = null
var _npc_idle_anim: String = ""
var _npc_interact_anim: String = ""
var _npc_base_rot_y: float = 0.0


func _ready() -> void:
	add_to_group("machines")
	add_to_group("garbage_seller")

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	_setup_prompt()
	call_deferred("_setup_npc_animation")
	call_deferred("_snap_to_terrain_surface")


func _sample_terrain_footprint(center: Vector3, radius_x: float, radius_z: float) -> Dictionary:
	var center_y := CritterSpriteHelper.get_terrain_height(self, center)
	if is_nan(center_y):
		return {"valid": false}
	var min_y := center_y
	var max_y := center_y
	var offsets := [
		Vector3(radius_x, 0.0, 0.0),
		Vector3(-radius_x, 0.0, 0.0),
		Vector3(0.0, 0.0, radius_z),
		Vector3(0.0, 0.0, -radius_z),
		Vector3(radius_x, 0.0, radius_z),
		Vector3(-radius_x, 0.0, radius_z),
		Vector3(radius_x, 0.0, -radius_z),
		Vector3(-radius_x, 0.0, -radius_z),
	]
	for off in offsets:
		var h := CritterSpriteHelper.get_terrain_height(self, center + off)
		if not is_nan(h):
			if h < min_y:
				min_y = h
			if h > max_y:
				max_y = h
	return {"valid": true, "center_y": center_y, "min_y": min_y, "max_y": max_y}


func _snap_to_terrain_surface() -> void:
	# Determine owning outpost root (seller.tscn wraps GarbageSeller inside Seller/Node3D2;
	# garbage_seller.tscn has GarbageSeller itself as the root).
	var target_root: Node3D = self
	var parent_node := get_parent()
	if parent_node is Node3D and parent_node.get_node_or_null("NpcPivot") != null and get_node_or_null("NpcPivot") == null:
		target_root = parent_node as Node3D

	var sample := {"valid": false}
	for _attempt in range(8):
		if not is_inside_tree() or not is_instance_valid(target_root):
			return
		sample = _sample_terrain_footprint(target_root.global_position, 1.5, 1.0)
		if sample.get("valid", false):
			break
		await get_tree().process_frame

	if not sample.get("valid", false):
		return

	var is_biru := target_root.get_node_or_null("NpcPivot/NpcTongBiru") != null

	# 1. Orient the entire kiosk & NPC away from the hillside toward the valley/lake/spawn!
	var pos2 := Vector2(target_root.global_position.x, target_root.global_position.z)
	var spawn_ref := Vector2(385.4, 435.5)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if is_instance_valid(player):
		spawn_ref = Vector2(player.global_position.x, player.global_position.z)

	var face_dir2: Vector2
	if is_biru:
		# Blend downhill Terrain3D normal with direction toward Spawn/Lake so NPC faces the valley!
		var norm := CritterSpriteHelper.get_terrain_normal(self, target_root.global_position)
		var downhill := Vector2(norm.x, norm.z)
		downhill = downhill.normalized() if downhill.length_squared() > 0.002 else Vector2(-0.22, -0.97)
		var to_spawn := (spawn_ref - pos2).normalized()
		face_dir2 = (downhill * 0.58 + to_spawn * 0.42).normalized()
	else:
		# Basecamp NPC Tong Ijo greets players walking in from Spawn & the lakeside
		face_dir2 = (spawn_ref - pos2).normalized()

	var target_yaw := atan2(face_dir2.x, face_dir2.y)
	target_root.rotation = Vector3(0.0, target_yaw, 0.0)

	# 2. Sample rotated 4-corner deck footprint on Terrain3D so the timber deck is 100% level & dirt-free
	var basis_y := Basis(Vector3.UP, target_yaw)
	var half_w := 1.80
	var z_back := -0.85
	var z_front := 1.25
	var local_pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(-half_w, 0.0, z_back),
		Vector3(half_w, 0.0, z_back),
		Vector3(-half_w, 0.0, z_front),
		Vector3(half_w, 0.0, z_front),
		Vector3(0.0, 0.0, z_back),
		Vector3(0.0, 0.0, z_front),
	]
	var min_gy := INF
	var max_gy := -INF
	var center_gy: float = sample["center_y"]
	for lp: Vector3 in local_pts:
		var wp: Vector3 = target_root.global_position + (basis_y * lp)
		var h := CritterSpriteHelper.get_terrain_height(self, wp)
		if not is_nan(h):
			min_gy = minf(min_gy, h)
			max_gy = maxf(max_gy, h)
	if is_inf(min_gy) or is_inf(max_gy):
		min_gy = center_gy
		max_gy = center_gy

	var slope_drop := max_gy - min_gy
	var is_hillside := slope_drop >= 0.30
	# Seat timber deck flush above highest uphill corner (zero dirt poking through wooden floor!)
	var deck_y := max_gy + (0.06 if is_hillside else 0.09)
	target_root.global_position.y = deck_y

	# Seat NPC pivot cleanly on the right-center of the level deck facing +Z out the kiosk front
	var pivot := target_root.get_node_or_null("NpcPivot") as Node3D
	if is_instance_valid(pivot):
		pivot.position = Vector3(0.45, 0.0, -0.05)
		pivot.rotation = Vector3.ZERO
		_npc_base_rot_y = 0.0

	if is_instance_valid(_prompt_label):
		_prompt_label.position = Vector3(0.45, 2.08, 0.15)

	# Hide plain legacy counter box (replaced by handcrafted Ranger Kiosk station below)
	for crate_name in ["KioskBase", "DropCrate"]:
		var crate := target_root.get_node_or_null(crate_name)
		if is_instance_valid(crate):
			if crate is CSGPrimitive3D:
				(crate as CSGPrimitive3D).use_collision = false
			if crate is Node3D:
				(crate as Node3D).visible = false

	# Compute front-stair drop depth so stairs descend cleanly into the hillside grass
	var front_stair_wp := target_root.global_position + (basis_y * Vector3(-0.35, 0.0, 2.35))
	var front_stair_gy := CritterSpriteHelper.get_terrain_height(self, front_stair_wp)
	if is_nan(front_stair_gy):
		front_stair_gy = min_gy
	var front_drop := maxf(0.0, deck_y - front_stair_gy)
	var foundation_depth := maxf(0.65, (deck_y - min_gy) + 1.25)

	_build_ranger_kiosk_station(target_root, is_biru, is_hillside, foundation_depth, front_drop)


func _make_kiosk_mat(col: Color, rough: float = 0.86, metallic: float = 0.0, emit: Color = Color.BLACK, emit_e: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metallic
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	return m


func _add_kiosk_box(
	parent: Node3D,
	box_name: String,
	sz: Vector3,
	pos: Vector3,
	mat: Material,
	rot_deg: Vector3 = Vector3.ZERO,
	add_collider: bool = false,
	cast_sh: bool = true
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = box_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if rot_deg != Vector3.ZERO:
		mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if add_collider:
		var sb := StaticBody3D.new()
		sb.name = box_name + "_Body"
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


func _build_ranger_kiosk_station(
	target_root: Node3D,
	is_biru: bool,
	is_hillside: bool,
	foundation_depth: float,
	front_drop: float
) -> void:
	var old := target_root.get_node_or_null("RangerKioskStation")
	if is_instance_valid(old):
		old.queue_free()

	var station := Node3D.new()
	station.name = "RangerKioskStation"
	target_root.add_child(station)

	var mat_stone := _make_kiosk_mat(Color(0.36, 0.35, 0.33), 0.94)
	var mat_dark_wood := _make_kiosk_mat(Color(0.24, 0.16, 0.10), 0.88)
	var mat_plank := _make_kiosk_mat(Color(0.45, 0.31, 0.19), 0.85)
	var mat_plank_alt := _make_kiosk_mat(Color(0.40, 0.27, 0.16), 0.87)
	var mat_counter_top := _make_kiosk_mat(Color(0.76, 0.54, 0.22), 0.55, 0.10)
	var mat_brass := _make_kiosk_mat(Color(0.84, 0.66, 0.24), 0.35, 0.65)
	var mat_iron := _make_kiosk_mat(Color(0.18, 0.19, 0.21), 0.50, 0.55)
	var mat_roof := _make_kiosk_mat(Color(0.16, 0.34, 0.54) if is_biru else Color(0.16, 0.39, 0.22), 0.72, 0.08)
	var mat_roof_rib := _make_kiosk_mat(Color(0.11, 0.24, 0.40) if is_biru else Color(0.11, 0.28, 0.15), 0.76, 0.12)
	var mat_lantern_glow := _make_kiosk_mat(Color(1.0, 0.88, 0.56), 0.25, 0.0, Color(1.0, 0.76, 0.32), 2.8)

	# 1. Deep Stone-and-Timber Retaining Base (anchors 100% into sloped hillsides — ZERO floating!)
	_add_kiosk_box(
		station, "StoneFoundation",
		Vector3(3.68, foundation_depth, 2.18),
		Vector3(0.0, -0.14 - foundation_depth * 0.5, 0.20),
		mat_stone, Vector3.ZERO, true, true
	)
	if is_hillside:
		# Architectural timber corner pilings & horizontal crossbeam framing the stone retaining base
		for fx in [-1.74, 1.74]:
			for fz in [-0.80, 1.20]:
				_add_kiosk_box(
					station, "BasePiling",
					Vector3(0.18, foundation_depth, 0.18),
					Vector3(fx, -0.14 - foundation_depth * 0.5, fz),
					mat_dark_wood, Vector3.ZERO, false, false
				)
		_add_kiosk_box(
			station, "BaseFrontBand",
			Vector3(3.74, 0.14, 0.12),
			Vector3(0.0, -0.78, 1.26),
			mat_dark_wood, Vector3.ZERO, false, false
		)

	# 2. Timber Deck Frame & Individual Planks (walkable top at exact y = 0.0)
	_add_kiosk_box(
		station, "DeckRim",
		Vector3(3.84, 0.16, 2.34),
		Vector3(0.0, -0.09, 0.20),
		mat_dark_wood, Vector3.ZERO, true, true
	)
	for i in range(6):
		var pz := -0.78 + float(i) * 0.39
		_add_kiosk_box(
			station, "DeckPlank_%d" % i,
			Vector3(3.68, 0.05, 0.34),
			Vector3(0.0, -0.025, pz),
			mat_plank if i % 2 == 0 else mat_plank_alt,
			Vector3.ZERO, false, false
		)

	# 3. Hillside Access Steps + Smooth Walkable Ramp & Side Safety Railings
	if is_hillside:
		# Side wooden railings only (front stays 100% open & unobstructed so NPC Tong Biru shines!)
		for side_x in [-1.72, 1.72]:
			_add_kiosk_box(station, "SideRailTop", Vector3(0.08, 0.08, 1.85), Vector3(side_x, 0.86, 0.18), mat_dark_wood, Vector3.ZERO, false, false)
			_add_kiosk_box(station, "SideRailMid", Vector3(0.06, 0.06, 1.85), Vector3(side_x, 0.48, 0.18), mat_plank, Vector3.ZERO, false, false)

		# Wide centered timber staircase marching step-by-step until it intersects the real hillside!
		var step_depth := 0.28
		var step_drop := 0.34
		var step_w := 1.92
		var step_x := 0.0
		var deck_front_z := 1.37
		var n_steps := 0
		var max_steps := 12
		var last_local_gy := -front_drop
		for s in range(max_steps):
			var top_y := -float(s + 1) * step_drop
			var sz_pos := deck_front_z + float(s) * step_depth + step_depth * 0.5
			var probe_wp := target_root.to_global(Vector3(step_x, 0.0, sz_pos + step_depth * 0.5))
			var gy := CritterSpriteHelper.get_terrain_height(self, probe_wp)
			var local_gy := (gy - target_root.global_position.y) if not is_nan(gy) else -front_drop
			last_local_gy = local_gy
			var block_h := maxf(0.35, (top_y - local_gy) + 0.85)
			_add_kiosk_box(
				station, "StepTread_%d" % s,
				Vector3(step_w, 0.07, step_depth + 0.06),
				Vector3(step_x, top_y - 0.035, sz_pos),
				mat_plank, Vector3.ZERO, false, false
			)
			_add_kiosk_box(
				station, "StepRiser_%d" % s,
				Vector3(step_w - 0.10, block_h, step_depth - 0.02),
				Vector3(step_x, top_y - 0.07 - block_h * 0.5, sz_pos),
				mat_stone, Vector3.ZERO, false, false
			)
			n_steps = s + 1
			if top_y <= local_gy + 0.05:
				break

		# Sturdy diagonal timber stair stringers flanking both sides of the staircase
		var vis_run := float(n_steps) * step_depth
		var vis_rise := float(n_steps) * step_drop
		var ramp_pitch_rad := atan2(step_drop, step_depth)
		var ramp_pitch := rad_to_deg(ramp_pitch_rad)
		var vis_len := sqrt(vis_run * vis_run + vis_rise * vis_rise)
		for str_x in [step_x - step_w * 0.5 - 0.04, step_x + step_w * 0.5 + 0.04]:
			_add_kiosk_box(
				station, "StairStringer",
				Vector3(0.09, 0.24, vis_len + 0.25),
				Vector3(str_x, -vis_rise * 0.5 - 0.10, deck_front_z + vis_run * 0.5),
				mat_dark_wood, Vector3(ramp_pitch, 0.0, 0.0), false, true
			)

		# Continuous zero-lip invisible walkable ramp flush with DeckRim (z=1.37, y=-0.01) at top
		# and extending 1.2m UNDERGROUND past the bottom step -> 0.00m lip at BOTH top & bottom (ZERO JUMP!).
		var ramp_extra := 1.20
		var total_len := vis_len + ramp_extra
		var top_start := Vector3(step_x, -0.01, deck_front_z)
		var dir_down := Vector3(0.0, -sin(ramp_pitch_rad), cos(ramp_pitch_rad))
		var normal_up := Vector3(0.0, cos(ramp_pitch_rad), sin(ramp_pitch_rad))
		var ramp_thick := 0.24
		var ramp_center := top_start + dir_down * (total_len * 0.5) - normal_up * (ramp_thick * 0.5)

		var ramp_body := StaticBody3D.new()
		ramp_body.name = "StairWalkRamp"
		ramp_body.position = ramp_center
		ramp_body.rotation_degrees = Vector3(ramp_pitch, 0.0, 0.0)
		var ramp_col := CollisionShape3D.new()
		var ramp_box := BoxShape3D.new()
		ramp_box.size = Vector3(step_w + 0.16, ramp_thick, total_len)
		ramp_col.shape = ramp_box
		ramp_body.add_child(ramp_col)
		station.add_child(ramp_body)

	# 4. 4 Sturdy Timber Posts & Sloped Ranger Canopy Roof
	var post_specs := [
		{"pos": Vector3(-1.64, 0.0, -0.72), "h": 2.30},
		{"pos": Vector3(1.64, 0.0, -0.72),  "h": 2.30},
		{"pos": Vector3(-1.64, 0.0, 1.10),  "h": 2.66},
		{"pos": Vector3(1.64, 0.0, 1.10),   "h": 2.66},
	]
	for idx in range(post_specs.size()):
		var ps: Dictionary = post_specs[idx]
		var ph: float = float(ps["h"])
		var pp: Vector3 = ps["pos"]
		_add_kiosk_box(station, "Post_%d" % idx, Vector3(0.13, ph, 0.13), Vector3(pp.x, ph * 0.5, pp.z), mat_dark_wood, Vector3.ZERO, true, true)
		_add_kiosk_box(station, "PostFoot_%d" % idx, Vector3(0.20, 0.12, 0.20), Vector3(pp.x, 0.06, pp.z), mat_iron, Vector3.ZERO, false, false)

	# Cross beams
	_add_kiosk_box(station, "FrontBeam", Vector3(3.46, 0.14, 0.14), Vector3(0.0, 2.58, 1.10), mat_dark_wood, Vector3.ZERO, false, false)
	_add_kiosk_box(station, "BackBeam", Vector3(3.46, 0.14, 0.14), Vector3(0.0, 2.24, -0.72), mat_dark_wood, Vector3.ZERO, false, false)
	# Rear knee-wall timber backdrop behind NPC so kiosk feels cozy & grounded
	_add_kiosk_box(station, "BackHalfWall", Vector3(3.24, 0.92, 0.10), Vector3(0.0, 0.46, -0.72), mat_plank_alt, Vector3.ZERO, true, true)
	_add_kiosk_box(station, "BackWallCap", Vector3(3.36, 0.08, 0.16), Vector3(0.0, 0.95, -0.72), mat_dark_wood, Vector3.ZERO, false, false)

	# Sloped Roof Canopy (-11 deg tilt sloping gently toward the back)
	var roof_pivot := Node3D.new()
	roof_pivot.name = "CanopyRoof"
	roof_pivot.position = Vector3(0.0, 2.50, 0.20)
	roof_pivot.rotation_degrees = Vector3(-11.0, 0.0, 0.0)
	station.add_child(roof_pivot)

	_add_kiosk_box(roof_pivot, "RoofDeck", Vector3(4.08, 0.11, 2.48), Vector3(0.0, 0.0, 0.0), mat_roof, Vector3.ZERO, false, true)
	_add_kiosk_box(roof_pivot, "RoofFasciaFront", Vector3(4.14, 0.15, 0.08), Vector3(0.0, -0.02, 1.24), mat_dark_wood, Vector3.ZERO, false, false)
	_add_kiosk_box(roof_pivot, "RoofFasciaBack", Vector3(4.14, 0.15, 0.08), Vector3(0.0, -0.02, -1.24), mat_dark_wood, Vector3.ZERO, false, false)
	for rx in [-1.60, -0.80, 0.0, 0.80, 1.60]:
		_add_kiosk_box(roof_pivot, "RoofRib", Vector3(0.08, 0.05, 2.44), Vector3(rx, 0.075, 0.0), mat_roof_rib, Vector3.ZERO, false, false)

	# 5. Handcrafted Selling Counter + Brass Cash Box (stepped back cleanly for open front walkway)
	var counter := Node3D.new()
	counter.name = "SellingCounter"
	counter.position = Vector3(-0.88, 0.0, 0.16)
	station.add_child(counter)

	_add_kiosk_box(counter, "CounterBody", Vector3(1.26, 0.84, 0.72), Vector3(0.0, 0.42, 0.0), mat_plank, Vector3.ZERO, true, true)
	_add_kiosk_box(counter, "CounterSlatTop", Vector3(1.30, 0.07, 0.76), Vector3(0.0, 0.64, 0.0), mat_dark_wood, Vector3.ZERO, false, false)
	_add_kiosk_box(counter, "CounterSlatBot", Vector3(1.30, 0.09, 0.76), Vector3(0.0, 0.12, 0.0), mat_dark_wood, Vector3.ZERO, false, false)
	_add_kiosk_box(counter, "CounterTop", Vector3(1.42, 0.09, 0.86), Vector3(0.0, 0.885, 0.0), mat_counter_top, Vector3.ZERO, false, true)
	# Mini Cash Tin & Ledger on counter
	_add_kiosk_box(counter, "CashTin", Vector3(0.32, 0.14, 0.22), Vector3(-0.34, 1.00, 0.02), mat_iron, Vector3(0.0, 12.0, 0.0), false, false)
	_add_kiosk_box(counter, "CashTinLatch", Vector3(0.08, 0.05, 0.04), Vector3(-0.34, 1.00, 0.13), mat_brass, Vector3(0.0, 12.0, 0.0), false, false)
	_add_kiosk_box(counter, "LedgerBoard", Vector3(0.28, 0.03, 0.34), Vector3(0.24, 0.945, 0.06), mat_dark_wood, Vector3(0.0, -18.0, 0.0), false, false)
	_add_kiosk_box(counter, "LedgerPaper", Vector3(0.22, 0.015, 0.28), Vector3(0.24, 0.962, 0.06), _make_kiosk_mat(Color(0.95, 0.91, 0.80), 0.95), Vector3(0.0, -18.0, 0.0), false, false)

	# 6. Carved Header Signboard under front eaves
	_add_kiosk_box(station, "SignPlank", Vector3(2.10, 0.34, 0.08), Vector3(0.0, 2.40, 1.18), mat_dark_wood, Vector3.ZERO, false, false)
	for bx in [-0.95, 0.95]:
		_add_kiosk_box(station, "SignBolt", Vector3(0.06, 0.06, 0.10), Vector3(bx, 2.40, 1.19), mat_brass, Vector3.ZERO, false, false)

	var sign_lbl := Label3D.new()
	sign_lbl.name = "KioskHeaderSign"
	sign_lbl.text = "HILLSIDE DROP-OFF" if is_biru else "BASECAMP RECYCLER"
	sign_lbl.font_size = 34
	sign_lbl.pixel_size = 0.0046
	sign_lbl.position = Vector3(0.0, 2.40, 1.23)
	sign_lbl.modulate = Color(1.0, 0.94, 0.78)
	sign_lbl.outline_size = 6
	sign_lbl.outline_modulate = Color(0.09, 0.06, 0.03, 0.95)
	station.add_child(sign_lbl)

	# 7. Warm Hanging Brass Lantern (shadowless OmniLight3D -> zero shadow GPU overhead!)
	var lan_pos := Vector3(1.36, 2.18, 1.04)
	_add_kiosk_box(station, "LanternChain", Vector3(0.03, 0.32, 0.03), Vector3(lan_pos.x, lan_pos.y + 0.24, lan_pos.z), mat_iron, Vector3.ZERO, false, false)
	_add_kiosk_box(station, "LanternCap", Vector3(0.20, 0.06, 0.20), Vector3(lan_pos.x, lan_pos.y + 0.09, lan_pos.z), mat_brass, Vector3.ZERO, false, false)
	_add_kiosk_box(station, "LanternGlass", Vector3(0.14, 0.20, 0.14), Vector3(lan_pos.x, lan_pos.y - 0.03, lan_pos.z), mat_lantern_glow, Vector3.ZERO, false, false)
	_add_kiosk_box(station, "LanternBase", Vector3(0.19, 0.05, 0.19), Vector3(lan_pos.x, lan_pos.y - 0.15, lan_pos.z), mat_brass, Vector3.ZERO, false, false)

	var lamp := OmniLight3D.new()
	lamp.name = "KioskWarmLight"
	lamp.position = Vector3(lan_pos.x, lan_pos.y - 0.05, lan_pos.z + 0.10)
	lamp.light_color = Color(1.0, 0.78, 0.42)
	lamp.light_energy = 0.85
	lamp.omni_range = 6.5
	lamp.shadow_enabled = false
	station.add_child(lamp)


func _setup_npc_animation() -> void:
	_npc_pivot = get_node_or_null("NpcPivot") as Node3D
	if _npc_pivot == null and get_parent() != null:
		_npc_pivot = get_parent().get_node_or_null("NpcPivot") as Node3D
	if _npc_pivot == null:
		return

	_npc_base_rot_y = _npc_pivot.rotation.y
	_npc_anim = _find_animation_player(_npc_pivot)
	if _npc_anim == null:
		return

	var is_biru := _npc_pivot.get_node_or_null("NpcTongBiru") != null
	var idle_candidates := ["idle", "idle1", "idleijo"] if is_biru else ["idleijo", "idle", "idle1"]
	for cand in idle_candidates:
		if _npc_anim.has_animation(cand):
			_npc_idle_anim = cand
			var anim := _npc_anim.get_animation(cand)
			if anim:
				anim.loop_mode = Animation.LOOP_LINEAR
			break

	for cand in ["interactijo", "interact", "wave"]:
		if _npc_anim.has_animation(cand):
			_npc_interact_anim = cand
			var anim := _npc_anim.get_animation(cand)
			if anim:
				anim.loop_mode = Animation.LOOP_NONE
			break

	if not _npc_anim.animation_finished.is_connected(_on_npc_anim_finished):
		_npc_anim.animation_finished.connect(_on_npc_anim_finished)

	if not _npc_idle_anim.is_empty():
		_npc_anim.play(_npc_idle_anim)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _play_npc_interact() -> void:
	if is_instance_valid(_npc_anim) and not _npc_interact_anim.is_empty():
		_npc_anim.play(_npc_interact_anim, 0.15)


func _on_npc_anim_finished(anim_name: StringName) -> void:
	if str(anim_name) == _npc_interact_anim and is_instance_valid(_npc_anim) and not _npc_idle_anim.is_empty():
		_npc_anim.play(_npc_idle_anim, 0.2)


func _setup_prompt() -> void:
	_prompt_label = get_node_or_null("PromptLabel3D") as Label3D
	if not _prompt_label:
		_prompt_label = Label3D.new()
		_prompt_label.name = "PromptLabel3D"
		_prompt_label.font_size = 36
		_prompt_label.outline_size = 6
		_prompt_label.outline_modulate = Color(0.08, 0.06, 0.04, 0.92)
		_prompt_label.modulate = Color(1.0, 0.88, 0.28, 1.0)
		_prompt_label.position = Vector3(0, 2.55, 0)
		_prompt_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_prompt_label.no_depth_test = true
		_prompt_label.visible = false
		add_child(_prompt_label)


func _process(delta: float) -> void:
	_check_player_proximity()
	_update_prompt()
	_update_npc_facing(delta)

	if _sell_cooldown > 0.0:
		_sell_cooldown = maxf(0.0, _sell_cooldown - delta)


func _update_npc_facing(delta: float) -> void:
	if not is_instance_valid(_npc_pivot):
		return
	var target_yaw := _npc_base_rot_y
	if is_instance_valid(_player_ref) and _player_ref is Node3D:
		var to_player: Vector3 = (_player_ref as Node3D).global_position - _npc_pivot.global_position
		to_player.y = 0.0
		if to_player.length() <= 11.0 and to_player.length_squared() > 0.04:
			var parent_rot_y: float = 0.0
			if _npc_pivot.get_parent() is Node3D:
				parent_rot_y = (_npc_pivot.get_parent() as Node3D).global_rotation.y
			# Both NPC GLB models face +Z locally; clamp yaw within +/-80 deg of booth front
			# so the NPC never turns its back into the kiosk wall when player walks behind it
			var desired_local := wrapf(atan2(to_player.x, to_player.z) - parent_rot_y - _npc_base_rot_y, -PI, PI)
			if absf(desired_local) <= deg_to_rad(105.0):
				target_yaw = _npc_base_rot_y + clampf(desired_local, -deg_to_rad(78.0), deg_to_rad(78.0))
	_npc_pivot.rotation.y = lerp_angle(_npc_pivot.rotation.y, target_yaw, clampf(delta * 4.5, 0.0, 1.0))


func _check_player_proximity() -> void:
	if not is_instance_valid(_player_ref):
		_player_ref = get_tree().get_first_node_in_group("player")
		if not _player_ref:
			_player_nearby = false
			return

	var dist := global_position.distance_to(_player_ref.global_position)
	_player_nearby = (dist <= interact_distance)


func _unhandled_input(event: InputEvent) -> void:
	if not _player_nearby or not is_instance_valid(_player_ref) or _sell_cooldown > 0.0:
		return
	if _player_ref.has_method("is_any_menu_open") and _player_ref.is_any_menu_open():
		return

	var pressed := false
	if InputMap.has_action(input_interact) and event.is_action_pressed(input_interact):
		pressed = true
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E or event.physical_keycode == KEY_E:
			pressed = true

	if pressed:
		get_viewport().set_input_as_handled()
		_sell_all_garbage()


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") or body.name == "ProtoController":
		_player_ref = body
		_player_nearby = true


func _on_body_exited(body: Node3D) -> void:
	if body == _player_ref:
		_check_player_proximity()


# ---------------------------------------------------------------------------
# Sell Pricing & Logic
# ---------------------------------------------------------------------------

func _classify_trash_category(id_str: String) -> String:
	var low := id_str.to_lower()
	if low.contains("compacted_"):
		return "compacted"
	if low.contains("compost") or _is_organic(low):
		return "organic"
	if low.contains("can") or low.contains("metal") or low.contains("kaleng") or low.contains("besi") or low.contains("tin"):
		return "metal"
	if low.contains("plastic") or low.contains("plastik"):
		return "plastic"
	if low.contains("bottle") or low.contains("glass") or low.contains("botol"):
		return "glass"
	return "general"


func _get_item_price(id_str: String, weight: float = 1.0) -> float:
	var low := id_str.to_lower()
	var metal_perk := 1.0
	var landfill_tax := false
	var golden_grabber := false
	if is_instance_valid(_player_ref):
		if "metal_weight_multiplier" in _player_ref:
			metal_perk = maxf(1.0, float(_player_ref.metal_weight_multiplier))
		if "landfill_tax_active" in _player_ref:
			landfill_tax = bool(_player_ref.landfill_tax_active)
		if "golden_grabber_active" in _player_ref:
			golden_grabber = bool(_player_ref.golden_grabber_active)

	var bulky_mult := 3.0 if (golden_grabber and (weight >= 2.0 or low.contains("compacted_"))) else 1.0

	if low.contains("compacted_metal"):
		return compacted_metal_price * metal_perk * bulky_mult
	if low.contains("compacted_plastic"):
		return compacted_plastic_price * bulky_mult
	if low.contains("compost"):
		return compost_price * bulky_mult

	if low.contains("can") or low.contains("metal") or low.contains("kaleng") or low.contains("besi") or low.contains("tin"):
		return base_price * metal_multiplier * metal_perk * bulky_mult
	if low.contains("plastic") or low.contains("plastik"):
		return base_price * plastic_multiplier * (2.0 if landfill_tax else 1.0) * bulky_mult
	if low.contains("bottle") or low.contains("glass") or low.contains("botol"):
		return base_price * glass_multiplier * (2.0 if landfill_tax else 1.0) * bulky_mult
	if _is_organic(low):
		return base_price * organic_multiplier * bulky_mult

	return base_price * (2.0 if landfill_tax else 1.0) * bulky_mult


func _is_organic(id_str: String) -> bool:
	var keywords := [
		"kulit_pisang", "pisang", "banana", "organic", "organik",
		"food", "makanan", "leaf", "daun", "fruit", "buah", "bananapeel"
	]
	for kw in keywords:
		if id_str.contains(kw):
			return true
	return false


func _sell_all_garbage() -> void:
	if not is_instance_valid(_player_ref):
		return

	if not "trash_inventory_items" in _player_ref:
		_notify_player("No inventory found on player!")
		return

	var items: Array = _player_ref.trash_inventory_items
	if items.is_empty():
		_play_npc_interact()
		_notify_player("💼 Trash bag is empty! (Hold L-Click on trash to collect first)")
		return

	var total_sc: float = 0.0
	var total_items: int = items.size()
	var compost_bonus_count: int = 0
	var savant_hits: int = 0
	var rainbow_hits: int = 0

	var has_compost_heap := "compost_heap_active" in _player_ref and bool(_player_ref.compost_heap_active)
	var has_savant := "sorting_savant_active" in _player_ref and bool(_player_ref.sorting_savant_active)
	var has_rainbow := "rainbow_run_active" in _player_ref and bool(_player_ref.rainbow_run_active)

	for item in items:
		var id: String = str(item.get("id", "trash"))
		var wt: float = float(item.get("weight", 1.0))
		var item_sc: float = _get_item_price(id, wt)
		var cat := _classify_trash_category(id)

		if has_compost_heap and cat == "organic":
			compost_bonus_count += 1

		if has_savant and "sorted_items_streak_count" in _player_ref:
			_player_ref.sorted_items_streak_count += 1
			if _player_ref.sorted_items_streak_count % 5 == 0:
				item_sc *= 3.0
				savant_hits += 1

		if has_rainbow and "rainbow_recent_types" in _player_ref:
			var rec: Array = _player_ref.rainbow_recent_types
			if cat not in rec:
				rec.append(cat)
				if rec.size() >= 4:
					item_sc *= 4.0
					rainbow_hits += 1
					rec.clear()
			else:
				rec.clear()
				rec.append(cat)

		total_sc += item_sc

	var game_hud = get_tree().get_first_node_in_group("game_hud")
	if compost_bonus_count > 0 and "daily_bonus_mult" in _player_ref:
		_player_ref.daily_bonus_mult += 0.2 * float(compost_bonus_count)
		if game_hud and game_hud.has_method("update_streak"):
			game_hud.update_streak(game_hud.current_streak)

	var mult: float = 1.0
	if game_hud and "current_mult" in game_hud:
		mult = game_hud.current_mult
	total_sc *= mult

	_player_ref.slop_credit += total_sc
	if "daily_sc_earned" in _player_ref:
		_player_ref.daily_sc_earned += total_sc

	_player_ref.trash_bag.clear()
	_player_ref.trash_inventory_items.clear()
	_player_ref.total_items_in_bag = 0

	if _player_ref.has_signal("slop_credit_changed"):
		_player_ref.slop_credit_changed.emit(_player_ref.slop_credit, total_sc)

	if _player_ref.has_method("_update_hud"):
		_player_ref._update_hud()

	NetworkManager.broadcast_team_sc(total_sc)

	var msg := "Sold %d item(s) for +%.1f SC!" % [total_items, total_sc]
	if mult > 1.0:
		msg += " (×%.1f mult)" % mult
	var bonus_icon := ""
	if rainbow_hits > 0:
		msg += " [RAINBOW ×4!]"
		bonus_icon = "rainbow_run"
	elif savant_hits > 0:
		msg += " [SAVANT ×3!]"
		bonus_icon = "sorting_savant"
	elif compost_bonus_count > 0:
		msg += " [+%.1f Organic Mult]" % (0.2 * float(compost_bonus_count))
		bonus_icon = "compost_heap"
	_play_npc_interact()
	if bonus_icon != "" and _player_ref.has_method("_show_feedback"):
		_player_ref._show_feedback(msg, bonus_icon)
	else:
		_notify_player("💰 " + msg)
	garbage_sold.emit(total_items, total_sc)

	_sell_cooldown = 0.5


func _update_prompt() -> void:
	if not _prompt_label:
		return

	var bin_guide := false
	if is_instance_valid(_player_ref) and "bin_labels_active" in _player_ref and bool(_player_ref.bin_labels_active):
		var has_bag_items: bool = ("total_items_in_bag" in _player_ref and int(_player_ref.total_items_in_bag) > 0) or ("held_object" in _player_ref and _player_ref.held_object != null)
		if has_bag_items and global_position.distance_to(_player_ref.global_position) <= 24.0:
			bin_guide = true

	if _player_nearby or bin_guide:
		_prompt_label.visible = true
		var item_count: int = 0
		var est_sc: float = 0.0

		if is_instance_valid(_player_ref) and "trash_inventory_items" in _player_ref:
			var items: Array = _player_ref.trash_inventory_items
			item_count = items.size()
			for item in items:
				var id: String = str(item.get("id", "trash"))
				est_sc += _get_item_price(id, float(item.get("weight", 1.0)))
			var mult: float = 1.0
			var game_hud = get_tree().get_first_node_in_group("game_hud")
			if game_hud and "current_mult" in game_hud:
				mult = game_hud.current_mult
			est_sc *= mult

		if _player_nearby:
			_prompt_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
			if item_count > 0:
				_prompt_label.text = "[E] Sell %d Trash (+%.1f SC)" % [item_count, est_sc]
			else:
				_prompt_label.text = "[E] Seller (Bag Empty)"
		else:
			_prompt_label.modulate = Color(0.98, 0.92, 0.32, 1.0)
			_prompt_label.text = "BIN GUIDE • Sell %d Trash (+%.1f SC)" % [item_count, est_sc]
	else:
		_prompt_label.visible = false


func _notify_player(msg: String) -> void:
	if is_instance_valid(_player_ref) and _player_ref.has_method("_show_feedback"):
		_player_ref._show_feedback(msg)
	print("GarbageSeller: %s" % msg)
