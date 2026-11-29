extends Node3D

@export_group("Trash Settings")
@export var TrashScenes: Array[PackedScene] = []
@export var TrashCount: int = 70

@export_group("Pile Shape")
@export var PileRadius: float = 0.5
@export var PileHeight: float = 10.0
@export var SpawnHeight: float = 10.0

@export_group("Randomization")
@export var MinScale: float = 0.0
@export var MaxScale: float = 0.0

const MAX_ACTIVE_TRASH: int = 180

var _rng := RandomNumberGenerator.new()
var _pile_seed: int = -1
var _generated: bool = false
var _spawn_seq: int = 0


func _ready() -> void:
	add_to_group("trash_pile_generator")
	# In multiplayer, only the host/server picks the seed and generates immediately;
	# clients receive the seed from the host so both have identical trash piles.
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	_rng.randomize()
	_pile_seed = _rng.randi()
	print("Trash generator started! (seed=%d)" % _pile_seed)
	GeneratePile(_pile_seed)

	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		if not NetworkManager.player_connected.is_connected(_on_peer_connected):
			NetworkManager.player_connected.connect(_on_peer_connected)


func _on_peer_connected(peer_id: int) -> void:
	if _pile_seed >= 0:
		_rpc_generate_with_seed.rpc_id(peer_id, _pile_seed)


@rpc("authority", "call_remote", "reliable")
func _rpc_generate_with_seed(seed_value: int) -> void:
	if _generated:
		return
	GeneratePile(seed_value)


func GeneratePile(seed_value: int = -1) -> void:
	if _generated:
		return
	_generated = true
	if seed_value >= 0:
		_rng.seed = seed_value

	print("GeneratePile() called!")

	if TrashScenes == null or TrashScenes.is_empty():
		push_warning("No trash scenes assigned in Inspector!")
		return

	var effective_scenes: Array[PackedScene] = []
	for sc in TrashScenes:
		if sc != null:
			effective_scenes.append(sc)
	if effective_scenes.is_empty():
		push_warning("No valid trash scenes assigned in Inspector!")
		return

	var effective_count: int = mini(TrashCount, MAX_ACTIVE_TRASH)
	print("Trash scenes assigned: %d (spawning %d optimized items, capped from %d)" % [effective_scenes.size(), effective_count, TrashCount])
	_spawn_trash_batch(effective_scenes, effective_count)
	print("Successfully spawned %d trash objects!" % effective_count)


func replenish_if_low(target_min: int = 120) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var current := get_tree().get_nodes_in_group("trash").size()
	if current >= target_min:
		return
	var to_add := mini(MAX_ACTIVE_TRASH - current, target_min - current)
	if to_add <= 0:
		return
	var effective_scenes: Array[PackedScene] = []
	for sc in TrashScenes:
		if sc != null:
			effective_scenes.append(sc)
	if effective_scenes.is_empty():
		return
	_spawn_trash_batch(effective_scenes, to_add)


func _sample_ground_y(wx: float, wz: float, fallback_y: float) -> float:
	var parent_n := get_parent()
	var terrain = parent_n.get_node_or_null("Terrain3D") if parent_n != null else null
	if terrain != null and "data" in terrain and terrain.data != null:
		var vs: float = float(terrain.get("vertex_spacing")) if "vertex_spacing" in terrain else 1.0
		if vs <= 0.001:
			vs = 1.0
		var gx := floorf(wx / vs)
		var gz := floorf(wz / vs)
		var u := clampf((wx / vs) - gx, 0.0, 1.0)
		var v := clampf((wz / vs) - gz, 0.0, 1.0)
		var eps := vs * 0.05
		var h00: float = float(terrain.data.get_height(Vector3(gx * vs + eps, 0.0, gz * vs + eps)))
		var h10: float = float(terrain.data.get_height(Vector3((gx + 1.0) * vs + eps, 0.0, gz * vs + eps)))
		var h01: float = float(terrain.data.get_height(Vector3(gx * vs + eps, 0.0, (gz + 1.0) * vs + eps)))
		var h11: float = float(terrain.data.get_height(Vector3((gx + 1.0) * vs + eps, 0.0, (gz + 1.0) * vs + eps)))
		if not (is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11)):
			return lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)
	return fallback_y


func _spawn_trash_batch(effective_scenes: Array[PackedScene], count: int) -> void:
	var n_types := effective_scenes.size()
	if n_types <= 0:
		return

	# Stratified balanced deck shuffled deterministically with _rng for fair trash variety & Co-op sync
	var deck: Array[int] = []
	deck.resize(count)
	for i in range(count):
		deck[i] = i % n_types
	for i in range(count - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: int = deck[i]
		deck[i] = deck[j]
		deck[j] = tmp

	var spread_radius: float = maxf(PileRadius, 1.0)
	var base_origin: Vector3 = global_position

	# Gather seller outpost positions so trash never spawns inside NPC kiosks!
	var seller_pads: Array[Vector2] = []
	for s in get_tree().get_nodes_in_group("garbage_seller"):
		if s is Node3D:
			var sn := s as Node3D
			seller_pads.append(Vector2(sn.global_position.x, sn.global_position.z))
	var parent_world := get_parent()
	if parent_world != null:
		var n2 := parent_world.get_node_or_null("Node3D2") as Node3D
		if n2 != null:
			seller_pads.append(Vector2(n2.global_position.x, n2.global_position.z))

	for i in range(count):
		var random_index: int = deck[i]
		var selected_scene: PackedScene = effective_scenes[random_index]

		if selected_scene == null:
			push_warning("Trash scene at index %d is NULL!" % random_index)
			continue

		var trash := selected_scene.instantiate() as Node3D
		if trash == null:
			push_warning("Trash scene root must inherit Node3D!")
			continue

		# Disable expensive real-time shadows & cap draw distance on small trash items for high FPS
		for mi in trash.find_children("*", "GeometryInstance3D", true, false):
			var gi := mi as GeometryInstance3D
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gi.visibility_range_end = 110.0
		if trash is GeometryInstance3D:
			var tgi := trash as GeometryInstance3D
			tgi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tgi.visibility_range_end = 110.0

		# Gentle damping + sleeping so trash settles smoothly instead of burning physics CPU forever
		if trash is RigidBody3D:
			var rb := trash as RigidBody3D
			rb.linear_damp = 1.6
			rb.angular_damp = 2.2
			rb.can_sleep = true

		_spawn_seq += 1
		trash.name = "Trash_%d" % _spawn_seq
		trash.top_level = true
		add_child(trash)

		var wx: float = base_origin.x
		var wz: float = base_origin.z
		for _try in range(8):
			var angle: float = _rng.randf_range(0.0, TAU)
			var distance: float = sqrt(_rng.randf()) * spread_radius
			wx = base_origin.x + cos(angle) * distance
			wz = base_origin.z + sin(angle) * distance
			var p2 := Vector2(wx, wz)
			var too_close := false
			for sp in seller_pads:
				if p2.distance_squared_to(sp) < 64.0: # 8.0m clear radius around NPC kiosks
					too_close = true
					break
			if not too_close:
				break
		var ground_y: float = _sample_ground_y(wx, wz, base_origin.y)
		var wy: float = ground_y + _rng.randf_range(0.35, 1.85)

		trash.global_position = Vector3(wx, wy, wz)
		trash.global_rotation = Vector3(
			_rng.randf_range(-PI, PI),
			_rng.randf_range(-PI, PI),
			_rng.randf_range(-PI, PI)
		)

		var s: float = _rng.randf_range(MinScale, MaxScale)
		if s > 0.0:
			trash.scale = Vector3.ONE * s
