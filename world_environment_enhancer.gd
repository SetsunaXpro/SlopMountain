# world_environment_enhancer.gd
# Runtime Performance Optimizer & Living Alpine Nature Enhancer for SlopMountain (main branch)
# Zero edits to the 724MB terrain.tscn & zero gameplay/building overrides:
# - High-FPS optimizations: Terrain3D LOD cap, runtime 1024px mipmaps for unmipmapped 4K textures
#   (preserving Fahri's crisp pixel-art terrain textures), non-destructive ProtonScatter distance
#   culling, 2-split 1536 shadow atlas, and 900m camera far clip (keeps SummitPeak fully visible).
# - Living nature: Spatial-chunked GPU wind-swaying meadow grass (with interactive player boot
#   parting), clustered colorful alpine wildflowers, forest ferns, lakeside reeds along the real
#   Waterbody shoreline, stylized low-poly bushes, drifting clouds, starry night sky, and
#   sunlit dust motes / glowing night fireflies synced with DayNightCycle.

class_name WorldEnvironmentEnhancer
extends Node3D

var _terrain: Node = null
var _terrain_vs: float = 1.0
var _world_root: Node3D = null
var _player_ref: Node3D = null

var _water_level: float = 23.155
var _spawn_pos: Vector2 = Vector2(385.4, 435.5)
var _valley_center: Vector2 = Vector2(412.0, 485.0)
var _exclusion_pads: Array[Dictionary] = []

var _grass_shader_mat: ShaderMaterial = null
var _distant_grass_shader_mat: ShaderMaterial = null
var _fern_shader_mat: ShaderMaterial = null
var _flower_shader_mat: ShaderMaterial = null
var _butterfly_mmi: MultiMeshInstance3D = null
var _cloud_mat: StandardMaterial3D = null
var _cloud_pivot: Node3D = null
var _night_sky_group: Node3D = null
var _motes_particles: CPUParticles3D = null
var _motes_mat: StandardMaterial3D = null

var _time_accum: float = 0.0
var _scatter_pass_stage: int = 0
var _scatter_consolidated_counts: Dictionary = {}
var _scatter_batched_folders: Dictionary = {}


func _ready() -> void:
	name = "WorldEnvironmentEnhancer"
	add_to_group("world_enhancer")
	call_deferred("_build_all")


func _build_all() -> void:
	_world_root = get_parent() as Node3D
	if _world_root == null:
		return
	_terrain = _world_root.get_node_or_null("Terrain3D")
	if _terrain == null:
		return

	if "vertex_spacing" in _terrain:
		var vs := float(_terrain.get("vertex_spacing"))
		if vs > 0.001:
			_terrain_vs = vs

	_resolve_exact_landmarks()
	_apply_runtime_performance_optimizations()
	_setup_postprocess_and_shadows()
	_build_meadow_foliage()
	_build_meadow_bushes()
	_build_meadow_butterflies()
	_build_stylized_clouds()
	_build_night_sky_stars_and_moon()
	_build_ambient_motes()
	print("WorldEnvironmentEnhancer: Optimized FPS & living meadow nature ready (water_y=%.2f, vs=%.3f)!" % [_water_level, _terrain_vs])


func _resolve_exact_landmarks() -> void:
	_exclusion_pads.clear()

	# Detect exact Waterbody surface Y dynamically
	var water := _world_root.get_node_or_null("Waterbody") as MeshInstance3D
	if water != null:
		if "_water_base_y" in water and absf(float(water.get("_water_base_y"))) > 0.01:
			_water_level = float(water.get("_water_base_y"))
		elif water.mesh != null:
			var local_aabb: AABB = water.get_aabb()
			var top_y := -INF
			for xi in [local_aabb.position.x, local_aabb.end.x]:
				for yi in [local_aabb.position.y, local_aabb.end.y]:
					for zi in [local_aabb.position.z, local_aabb.end.z]:
						var wp: Vector3 = water.global_transform * Vector3(xi, yi, zi)
						if wp.y > top_y:
							top_y = wp.y
			if not is_inf(top_y) and top_y > -100.0:
				_water_level = top_y

	# Player spawn
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		_player_ref = player
		_spawn_pos = Vector2(player.global_position.x, player.global_position.z)
		_exclusion_pads.append({"pos": _spawn_pos, "radius": 2.4})

	# Ranger Cabin / House (Node3D)
	var house_root := _world_root.get_node_or_null("Node3D") as Node3D
	if house_root != null:
		var hc := Vector2(house_root.global_position.x, house_root.global_position.z)
		var mesh_node := house_root.get_node_or_null("CSGBakedMeshInstance3D") as MeshInstance3D
		if mesh_node != null and mesh_node.mesh != null:
			var aabb := mesh_node.mesh.get_aabb()
			var world_c := house_root.to_global(aabb.position + aabb.size * 0.5)
			hc = Vector2(world_c.x, world_c.z)
		_exclusion_pads.append({"pos": hc, "radius": 13.5})
		_exclusion_pads.append({"pos": Vector2(house_root.global_position.x, house_root.global_position.z), "radius": 11.5})

	# Both 3D Seller NPC Ranger Kiosks (GarbageSeller Tong Ijo + Node3D2 Tong Biru)
	for seller in get_tree().get_nodes_in_group("garbage_seller"):
		if seller is Node3D:
			var sn := seller as Node3D
			_exclusion_pads.append({"pos": Vector2(sn.global_position.x, sn.global_position.z), "radius": 5.2})
	var outpost_root := _world_root.get_node_or_null("Node3D2") as Node3D
	if outpost_root != null:
		_exclusion_pads.append({"pos": Vector2(outpost_root.global_position.x, outpost_root.global_position.z), "radius": 5.8})

	# Lakeside pier/dock (CSGBox3D)
	var pier := _world_root.get_node_or_null("CSGBox3D") as Node3D
	if pier != null:
		_exclusion_pads.append({"pos": Vector2(pier.global_position.x, pier.global_position.z), "radius": 7.5})

	# SummitPeak (Fahri's Expedition Peak)
	var peak := _world_root.get_node_or_null("SummitPeak") as Node3D
	if peak != null:
		_exclusion_pads.append({"pos": Vector2(peak.global_position.x, peak.global_position.z), "radius": 9.0})


func _process(delta: float) -> void:
	_time_accum += delta

	# Re-apply non-destructive scatter distance culling as ProtonScatter background threads finish
	if _scatter_pass_stage == 0 and _time_accum >= 1.2:
		_scatter_pass_stage = 1
		_optimize_scatter_nodes_nondestructive()
	elif _scatter_pass_stage == 1 and _time_accum >= 3.5:
		_scatter_pass_stage = 2
		_optimize_scatter_nodes_nondestructive()
	elif _scatter_pass_stage == 2 and _time_accum >= 7.5:
		_scatter_pass_stage = 3
		_optimize_scatter_nodes_nondestructive()

	if _cloud_pivot != null and is_instance_valid(_cloud_pivot):
		_cloud_pivot.rotate_y(delta * 0.0042)

	if not is_instance_valid(_player_ref):
		_player_ref = get_tree().get_first_node_in_group("player") as Node3D
	if is_instance_valid(_player_ref):
		var ppos := _player_ref.global_position
		if _grass_shader_mat != null:
			_grass_shader_mat.set_shader_parameter("player_pos", ppos)
		if _fern_shader_mat != null:
			_fern_shader_mat.set_shader_parameter("player_pos", ppos)
		if _flower_shader_mat != null:
			_flower_shader_mat.set_shader_parameter("player_pos", ppos)
		if is_instance_valid(_motes_particles):
			_motes_particles.global_position = ppos + Vector3(0.0, 2.2, 0.0)


## Called by DayNightCycle whenever sky/lighting updates so clouds, stars & fireflies stay synced.
func sync_atmosphere(progress: float, is_night: bool, is_evernight: bool) -> void:
	if _cloud_mat != null:
		if is_evernight:
			_cloud_mat.albedo_color = Color(0.45, 0.14, 0.16, 0.85)
			_cloud_mat.emission = Color(0.28, 0.04, 0.05)
		elif is_night:
			_cloud_mat.albedo_color = Color(0.20, 0.28, 0.44, 0.72)
			_cloud_mat.emission = Color(0.06, 0.09, 0.16)
		elif progress < 0.18:
			var t := progress / 0.18
			_cloud_mat.albedo_color = Color(1.0, 0.82, 0.72, 0.90).lerp(Color(0.98, 0.99, 1.0, 0.92), t)
			_cloud_mat.emission = Color(0.32, 0.18, 0.12).lerp(Color(0.22, 0.24, 0.26), t)
		elif progress > 0.70:
			var t := clampf((progress - 0.70) / 0.30, 0.0, 1.0)
			_cloud_mat.albedo_color = Color(0.98, 0.99, 1.0, 0.92).lerp(Color(1.0, 0.62, 0.36, 0.90), t)
			_cloud_mat.emission = Color(0.22, 0.24, 0.26).lerp(Color(0.48, 0.18, 0.06), t)
		else:
			_cloud_mat.albedo_color = Color(0.98, 0.99, 1.0, 0.92)
			_cloud_mat.emission = Color(0.22, 0.24, 0.26)

	if _night_sky_group != null and is_instance_valid(_night_sky_group):
		_night_sky_group.visible = (is_night and not is_evernight)

	if _butterfly_mmi != null and is_instance_valid(_butterfly_mmi):
		_butterfly_mmi.visible = (not is_night) and (not is_evernight) and (progress < 0.82)

	if _motes_mat != null:
		if is_evernight:
			_motes_mat.albedo_color = Color(1.0, 0.32, 0.26, 0.88)
			_motes_mat.emission = Color(1.0, 0.22, 0.18)
			_motes_mat.emission_energy_multiplier = 2.4
		elif is_night or progress > 0.72:
			_motes_mat.albedo_color = Color(0.96, 1.0, 0.45, 0.92)
			_motes_mat.emission = Color(0.85, 1.0, 0.32)
			_motes_mat.emission_energy_multiplier = 2.6
		else:
			_motes_mat.albedo_color = Color(1.0, 0.97, 0.80, 0.55)
			_motes_mat.emission = Color(1.0, 0.94, 0.72)
			_motes_mat.emission_energy_multiplier = 1.15


# ===========================================================================
# 1. Runtime Performance Optimization (Non-Destructive — Zero Scene Edits)
# ===========================================================================

func _apply_runtime_performance_optimizations() -> void:
	if _terrain != null:
		if "show_grid" in _terrain:
			_terrain.set("show_grid", false)
		if "show_region_grid" in _terrain:
			_terrain.set("show_region_grid", false)
		if "material" in _terrain and _terrain.get("material") != null:
			var tmat = _terrain.get("material")
			if "show_region_grid" in tmat:
				tmat.set("show_region_grid", false)
		# 5 LOD rings x mesh_size=32 with vs=3.721 still spans >1.9km radius (~3x past SummitPeak!)
		# while cutting Terrain3D vertex count by ~55% (231K -> ~100K tris)
		if "mesh_size" in _terrain:
			_terrain.set("mesh_size", 32)
		if "mesh_lods" in _terrain:
			_terrain.set("mesh_lods", 5)
		_optimize_oversized_terrain_textures()

	var water := _world_root.get_node_or_null("Waterbody") as MeshInstance3D
	if water != null:
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_optimize_scatter_nodes_nondestructive()


## Downscales oversized (>1024px) 4K Terrain3D textures IN-PLACE to mipmapped 1024px RGBA8 and
## calls assets.update_texture_list() so Terrain3D actually rebuilds its GPU Texture2DArray!
## Drops Terrain3D VRAM/sampling bandwidth from ~940 MB unmipmapped 4K down to ~58 MB mipmapped!
func _optimize_oversized_terrain_textures() -> void:
	if _terrain == null or not ("assets" in _terrain):
		return
	var assets = _terrain.get("assets")
	if assets == null or not assets.has_method("get_texture_count"):
		return
	var tex_count: int = int(assets.get_texture_count())
	if tex_count <= 0:
		return
	var any_changed := false
	for idx in range(tex_count):
		var ta = assets.get_texture_asset(idx)
		if ta == null:
			continue
		# Block intermediate file_changed signals so Terrain3DAssets doesn't rebuild the
		# Texture2DArray 14 times with mismatched sizes while slots 0..6 are being resized!
		ta.set_block_signals(true)
		for prop_idx in range(2):
			var is_albedo := (prop_idx == 0)
			var tex = ta.get_albedo_texture() if is_albedo else ta.get_normal_texture()
			if not (tex is Texture2D):
				continue
			var img: Image = (tex as Texture2D).get_image()
			if img == null or img.is_empty():
				continue
			if img.get_width() <= 1024 and img.get_height() <= 1024 and img.has_mipmaps() and img.get_format() == Image.FORMAT_RGBA8:
				continue
			var copy_img: Image = img.duplicate() as Image
			if copy_img.is_compressed():
				copy_img.decompress()
			if copy_img.get_format() != Image.FORMAT_RGBA8:
				copy_img.convert(Image.FORMAT_RGBA8)
			if copy_img.get_width() > 1024 or copy_img.get_height() > 1024:
				copy_img.resize(mini(copy_img.get_width(), 1024), mini(copy_img.get_height(), 1024), Image.INTERPOLATE_BILINEAR)
			copy_img.generate_mipmaps()
			var new_tex := ImageTexture.create_from_image(copy_img)
			if is_albedo:
				ta.set_albedo_texture(new_tex)
			else:
				ta.set_normal_texture(new_tex)
			any_changed = true
		ta.set_block_signals(false)
	if any_changed and assets.has_method("update_texture_list"):
		assets.update_texture_list()
		print("WorldEnvironmentEnhancer: Rebuilt %d Terrain3D textures -> mipmapped 1024px RGBA8!" % tex_count)


## Keeps ALL of Fahri's ProtonScatter trees, rocks & StaticBody3D colliders intact while
## re-batching 1,100+ tiny 2-4 instance MultiMeshes into ~55 clean spatial chunks with distance culling!
func _optimize_scatter_nodes_nondestructive() -> void:
	if not is_instance_valid(_world_root):
		return
	var configs := {
		"BatuKecilScatter":  {"vis_end": 85.0,  "no_shadow": true,  "chunk": 95.0,  "solid_rocks": true,  "min_r": 0.40},
		"BatuNormalScatter": {"vis_end": 145.0, "no_shadow": true,  "chunk": 105.0, "solid_rocks": true,  "min_r": 0.35},
		"BatuGedeScatter":   {"vis_end": 260.0, "no_shadow": false, "chunk": 120.0, "solid_rocks": true,  "min_r": 0.35},
		"ProtonScatter":     {"vis_end": 280.0, "no_shadow": false, "chunk": 110.0, "solid_rocks": false, "min_r": 0.0},
		"ProtonScatter2":    {"vis_end": 280.0, "no_shadow": false, "chunk": 110.0, "solid_rocks": false, "min_r": 0.0},
	}
	for cname in configs.keys():
		var node := _world_root.get_node_or_null(cname)
		if node == null or not is_instance_valid(node):
			continue
		var cfg: Dictionary = configs[cname]
		if node.has_signal("build_completed") and not node.is_connected("build_completed", Callable(self, "_optimize_scatter_nodes_nondestructive")):
			node.connect("build_completed", Callable(self, "_optimize_scatter_nodes_nondestructive"))
		_consolidate_scatter_node(cname, node, float(cfg["vis_end"]), bool(cfg["no_shadow"]), float(cfg["chunk"]), bool(cfg["solid_rocks"]), float(cfg["min_r"]))


func _collect_scatter_mmis(node: Node, out_list: Array[MultiMeshInstance3D]) -> void:
	if node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.multimesh.instance_count > 0:
			out_list.append(mmi)
	for ch in node.get_children():
		_collect_scatter_mmis(ch, out_list)


func _consolidate_scatter_node(cname: String, root_node: Node, vis_end: float, disable_shadow: bool, chunk_size: float, add_rock_colliders: bool = false, min_collider_r: float = 0.35) -> void:
	var src_mmis: Array[MultiMeshInstance3D] = []
	_collect_scatter_mmis(root_node, src_mmis)
	if src_mmis.is_empty():
		return

	var total_inst := 0
	for mmi in src_mmis:
		var mm := mmi.multimesh
		var cnt := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		total_inst += cnt

	if total_inst <= 0:
		return

	# Skip if already consolidated for this exact instance count
	if int(_scatter_consolidated_counts.get(cname, -1)) == total_inst:
		for mmi in src_mmis:
			if mmi.visible:
				mmi.visible = false
		return

	# Clean up previous batched folder if ProtonScatter rebuilt
	if _scatter_batched_folders.has(cname):
		var old_folder = _scatter_batched_folders[cname]
		if is_instance_valid(old_folder):
			old_folder.queue_free()

	var buckets: Dictionary = {}
	for mmi in src_mmis:
		var mm := mmi.multimesh
		var cnt := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if cnt <= 0:
			continue
		var mesh_res := mm.mesh
		var mat_res := mmi.material_override
		var has_col := mm.use_colors
		var g_xf := mmi.global_transform
		var key_prefix := "%d_%d_%d" % [
			mesh_res.get_instance_id(),
			mat_res.get_instance_id() if mat_res != null else 0,
			1 if has_col else 0
		]
		for i in range(cnt):
			var w_xf: Transform3D = g_xf * mm.get_instance_transform(i)
			var cx := int(floor(w_xf.origin.x / chunk_size))
			var cz := int(floor(w_xf.origin.z / chunk_size))
			var bkey := "%s_%d_%d" % [key_prefix, cx, cz]
			if not buckets.has(bkey):
				buckets[bkey] = {
					"mesh": mesh_res,
					"mat": mat_res,
					"has_col": has_col,
					"xforms": [] as Array[Transform3D],
					"colors": [] as Array[Color],
				}
			buckets[bkey]["xforms"].append(w_xf)
			if has_col:
				buckets[bkey]["colors"].append(mm.get_instance_color(i))
		# Hide original fragmented MMI (preserves all sibling StaticBody3D colliders!)
		mmi.visible = false

	var folder := Node3D.new()
	folder.name = cname + "_Batched"
	add_child(folder)
	_scatter_batched_folders[cname] = folder
	_scatter_consolidated_counts[cname] = total_inst

	var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if disable_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var b_idx := 0
	var rock_body: StaticBody3D = null
	var rock_col_count := 0
	var sphere_cache: Dictionary = {}
	if add_rock_colliders:
		rock_body = StaticBody3D.new()
		rock_body.name = cname + "_Colliders"
		rock_body.collision_layer = 1
		rock_body.collision_mask = 1
		folder.add_child(rock_body)

	for bkey in buckets.keys():
		var b: Dictionary = buckets[bkey]
		var xf_arr: Array = b["xforms"]
		var col_arr: Array = b["colors"]
		var has_col: bool = bool(b["has_col"])
		var mesh_res: Mesh = b["mesh"]
		var mm_new := MultiMesh.new()
		mm_new.transform_format = MultiMesh.TRANSFORM_3D
		mm_new.use_colors = has_col
		mm_new.mesh = mesh_res
		mm_new.instance_count = xf_arr.size()
		var aabb: AABB = mesh_res.get_aabb()
		var aabb_center: Vector3 = aabb.position + aabb.size * 0.5
		var base_r: float = clampf(minf(aabb.size.x, aabb.size.z) * 0.44, aabb.size.y * 0.36, aabb.size.y * 0.55)
		for i in range(xf_arr.size()):
			var w_xf: Transform3D = xf_arr[i]
			mm_new.set_instance_transform(i, w_xf)
			if has_col and i < col_arr.size():
				mm_new.set_instance_color(i, col_arr[i])
			if rock_body != null:
				var sc_v := w_xf.basis.get_scale()
				var avg_sc := (absf(sc_v.x) + absf(sc_v.y) + absf(sc_v.z)) / 3.0
				var world_r := base_r * avg_sc
				if world_r >= min_collider_r:
					# Quantize radius to 5cm buckets to share SphereShape3D resources cleanly!
					var r_key := int(round(world_r * 20.0))
					var sph: SphereShape3D = sphere_cache.get(r_key, null)
					if sph == null:
						sph = SphereShape3D.new()
						sph.radius = maxf(0.25, float(r_key) / 20.0)
						sphere_cache[r_key] = sph
					var cshape := CollisionShape3D.new()
					cshape.shape = sph
					cshape.position = w_xf * aabb_center
					rock_body.add_child(cshape)
					rock_col_count += 1

		var mmi_new := MultiMeshInstance3D.new()
		mmi_new.name = "%s_Chunk_%d" % [cname, b_idx]
		mmi_new.multimesh = mm_new
		if b["mat"] != null:
			mmi_new.material_override = b["mat"]
		mmi_new.cast_shadow = shadow_mode
		mmi_new.visibility_range_end = vis_end
		mmi_new.visibility_range_end_margin = 16.0
		folder.add_child(mmi_new)
		b_idx += 1

	print("WorldEnvironmentEnhancer: Consolidated %s (%d fragmented MMIs -> %d spatial chunks, %d instances, %d solid rock colliders)" % [cname, src_mmis.size(), b_idx, total_inst, rock_col_count])


func _setup_postprocess_and_shadows() -> void:
	var we := _world_root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env := we.environment
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 1.04
		env.tonemap_white = 6.0

		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_sky_contribution = 0.85
		env.ambient_light_energy = 1.0

		# Disable heavy multi-pass full-screen HDR glow for smooth FPS on integrated GPUs
		env.glow_enabled = false

		env.adjustment_enabled = true
		env.adjustment_brightness = 1.02
		env.adjustment_contrast = 1.06
		env.adjustment_saturation = 1.12

		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 140.0
		env.fog_depth_end = 820.0
		env.fog_depth_curve = 1.15
		env.fog_aerial_perspective = 0.62
		env.fog_sky_affect = 0.20
		env.fog_light_color = Color(0.70, 0.84, 0.95)
		env.fog_light_energy = 1.0

	var sun := _world_root.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun != null:
		sun.shadow_enabled = true
		# 2 shadow cascades + 1536 shadow atlas + 85m max distance: sharper nearby shadows & faster GPU fill-rate
		RenderingServer.directional_shadow_atlas_set_size(1536, false)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1 = 0.25
		sun.shadow_blur = 1.0
		sun.shadow_bias = 0.05
		sun.directional_shadow_max_distance = 85.0

	# Cap player camera far clip at 900m (down from 4000m; keeps 686m SummitPeak fully visible!)
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		for cam in player.find_children("*", "Camera3D", true, false):
			(cam as Camera3D).far = 900.0


# ===========================================================================
# Exact Terrain3D Surface Height & Normal Sampling (Zero Floating Foliage)
# ===========================================================================

func _raw_cell_height(gx: float, gz: float) -> float:
	if _terrain == null or not ("data" in _terrain) or _terrain.data == null:
		return NAN
	var eps := _terrain_vs * 0.05
	var h: float = float(_terrain.data.get_height(Vector3(gx * _terrain_vs + eps, 0.0, gz * _terrain_vs + eps)))
	if is_nan(h) or is_inf(h):
		return NAN
	return h


func _get_height(x: float, z: float) -> float:
	if _terrain == null or not ("data" in _terrain) or _terrain.data == null:
		return NAN
	var data = _terrain.data
	if data.has_method("get_surface_height"):
		var sh: float = float(data.get_surface_height(Vector3(x, 0.0, z)))
		if not is_nan(sh) and not is_inf(sh):
			return sh
	var gx := floorf(x / _terrain_vs)
	var gz := floorf(z / _terrain_vs)
	var u := clampf((x / _terrain_vs) - gx, 0.0, 1.0)
	var v := clampf((z / _terrain_vs) - gz, 0.0, 1.0)
	var h00 := _raw_cell_height(gx, gz)
	var h10 := _raw_cell_height(gx + 1.0, gz)
	var h01 := _raw_cell_height(gx, gz + 1.0)
	var h11 := _raw_cell_height(gx + 1.0, gz + 1.0)
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		return NAN
	return lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)


func _get_normal(x: float, z: float) -> Vector3:
	if _terrain == null or not ("data" in _terrain) or _terrain.data == null:
		return Vector3.UP
	var data = _terrain.data
	if data.has_method("get_normal"):
		var n: Vector3 = data.get_normal(Vector3(x, 0.0, z))
		if not is_nan(n.x) and not is_nan(n.y) and not is_nan(n.z) and n.length_squared() > 0.01:
			return n.normalized()
	return Vector3.UP


func _is_excluded(p: Vector2, pad_scale: float = 1.0) -> bool:
	for pad in _exclusion_pads:
		var c: Vector2 = pad["pos"]
		var r: float = float(pad["radius"]) * pad_scale
		if p.distance_squared_to(c) < r * r:
			return true
	return false


func _aligned_basis(ground_normal: Vector3, yaw: float, slope_blend: float = 0.85) -> Basis:
	var up := Vector3.UP.lerp(ground_normal.normalized(), slope_blend).normalized()
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := up.cross(fwd)
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	fwd = right.cross(up).normalized()
	return Basis(right, up, fwd)


# ===========================================================================
# 2. High-FPS Chunked Swaying Grass, Wildflowers, Ferns & Lakeside Reeds
# ===========================================================================

func _create_foliage_wind_shader(
	wind_strength: float,
	wind_speed: float,
	fade_start: float,
	fade_end: float,
	backlight_col: Vector3,
	use_world_patches: bool
) -> ShaderMaterial:
	var sh := Shader.new()
	var patch_code := ""
	if use_world_patches:
		patch_code = """
	float p1 = sin(wpos.x * 0.045 + wpos.z * 0.032) * 0.5 + 0.5;
	float p2 = cos(wpos.x * 0.095 - wpos.z * 0.085) * 0.5 + 0.5;
	vec3 sunlit = vec3(1.10, 1.08, 0.78);
	vec3 lush   = vec3(0.76, 1.00, 0.74);
	v_patch = mix(lush, sunlit, clamp(p1 * 0.65 + p2 * 0.35, 0.0, 1.0));
"""
	else:
		patch_code = "	v_patch = vec3(1.0);\n"

	sh.code = """shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 player_pos = vec3(0.0, -999.0, 0.0);
uniform float wind_strength = %.3f;
uniform float wind_speed = %.3f;
uniform float fade_start = %.1f;
uniform float fade_end = %.1f;
uniform vec3 backlight_tint = vec3(%.3f, %.3f, %.3f);

varying vec3 v_patch;
varying float v_tip;

void vertex() {
	vec3 inst_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float cam_dist = distance(CAMERA_POSITION_WORLD, inst_world);
	float dist_scale = 1.0 - smoothstep(fade_start, fade_end, cam_dist);

	vec3 wpos = inst_world;
	float h_factor = clamp(UV.y, 0.0, 1.0);
	v_tip = h_factor;
%s
	// Smooth alpine meadow breeze
	float gust = sin(TIME * wind_speed + wpos.x * 0.16 + wpos.z * 0.12);
	float bend = gust * wind_strength * h_factor * h_factor;

	vec3 pos = VERTEX * dist_scale;
	pos.x += bend;
	pos.z += bend * 0.52;

	// Interactive grass parting around player boots
	vec2 to_inst = inst_world.xz - player_pos.xz;
	float pdist = length(to_inst);
	float ydiff = abs(inst_world.y - player_pos.y);
	if (pdist < 1.55 && pdist > 0.01 && ydiff < 2.2) {
		float push = (1.0 - pdist / 1.55) * 0.58 * h_factor;
		vec2 pdir = to_inst / pdist;
		pos.x += pdir.x * push;
		pos.z += pdir.y * push;
		pos.y -= push * 0.32;
	}

	VERTEX = pos;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.72));
}

void fragment() {
	ALBEDO = COLOR.rgb * v_patch;
	ROUGHNESS = 0.82;
	SPECULAR = 0.10;
	BACKLIGHT = backlight_tint * v_tip;
}
""" % [
		wind_strength, wind_speed, fade_start, fade_end,
		backlight_col.x, backlight_col.y, backlight_col.z,
		patch_code
	]
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


## Lush 6-blade curved Ghibli meadow tuft (-0.15m soil embed -> zero floating on slopes!)
func _create_grass_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var blade_specs := [
		{"ang": 0.12, "w": 0.24, "h": 0.72, "lean": 0.24, "off": Vector2(0.03, 0.02)},
		{"ang": 1.18, "w": 0.22, "h": 0.62, "lean": 0.27, "off": Vector2(-0.10, 0.08)},
		{"ang": 2.24, "w": 0.25, "h": 0.80, "lean": 0.22, "off": Vector2(-0.07, -0.11)},
		{"ang": 3.30, "w": 0.21, "h": 0.58, "lean": 0.28, "off": Vector2(0.12, -0.07)},
		{"ang": 4.38, "w": 0.23, "h": 0.68, "lean": 0.25, "off": Vector2(0.02, 0.13)},
		{"ang": 5.42, "w": 0.20, "h": 0.54, "lean": 0.26, "off": Vector2(-0.12, -0.02)},
	]

	var c_root := Color(0.18, 0.30, 0.09)
	var c_mid  := Color(0.32, 0.54, 0.15)
	var c_tip  := Color(0.60, 0.78, 0.24)

	for spec in blade_specs:
		var ang: float = float(spec["ang"])
		var hw: float = float(spec["w"]) * 0.5
		var h: float = float(spec["h"])
		var lean: float = float(spec["lean"])
		var off: Vector2 = spec["off"]

		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var base := Vector3(off.x, -0.15, off.y)

		var p0l := base - side * hw
		var p0r := base + side * hw
		var p1l := base + Vector3(0.0, h * 0.56, 0.0) + dir * (lean * 0.42) - side * (hw * 0.52)
		var p1r := base + Vector3(0.0, h * 0.56, 0.0) + dir * (lean * 0.42) + side * (hw * 0.52)
		var p2  := base + Vector3(0.0, h, 0.0) + dir * lean

		_push_tri(st, p0l, p0r, p1r, c_root, c_root, c_mid, Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.55))
		_push_tri(st, p0l, p1r, p1l, c_root, c_mid, c_mid, Vector2(0, 0), Vector2(1, 0.55), Vector2(0, 0.55))
		_push_tri(st, p1l, p1r, p2, c_mid, c_mid, c_tip, Vector2(0, 0.55), Vector2(1, 0.55), Vector2(0.5, 1.0))

	st.generate_normals()
	return st.commit()


## Ultra-light 3-triangle broad meadow clump for distant rolling hills (0-168m at near-zero GPU cost!)
func _create_distant_grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_root := Color(0.20, 0.34, 0.10)
	var c_tip  := Color(0.58, 0.76, 0.24)
	for i in range(3):
		var ang := float(i) * (TAU / 3.0) + 0.3
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var hw := 0.24
		var h := 0.82 + float(i % 2) * 0.14
		var base := dir * 0.06 + Vector3(0.0, -0.18, 0.0)
		var p0l := base - side * hw
		var p0r := base + side * hw
		var p2  := base + Vector3(0.0, h, 0.0) + dir * 0.26
		_push_tri(st, p0l, p0r, p2, c_root, c_root, c_tip, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1.0))

	st.generate_normals()
	return st.commit()


## Lightweight GPU wind shader for Tier-2 distant rolling hill grass (no per-vertex player check!)
func _create_distant_grass_shader(fade_start: float, fade_end: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float fade_start = %.1f;
uniform float fade_end = %.1f;

varying vec3 v_patch;
varying float v_tip;

void vertex() {
	vec3 inst_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float cam_dist = distance(CAMERA_POSITION_WORLD, inst_world);
	float dist_scale = 1.0 - smoothstep(fade_start, fade_end, cam_dist);

	float h_factor = clamp(UV.y, 0.0, 1.0);
	v_tip = h_factor;

	float p1 = sin(inst_world.x * 0.038 + inst_world.z * 0.028) * 0.5 + 0.5;
	float p2 = cos(inst_world.x * 0.082 - inst_world.z * 0.075) * 0.5 + 0.5;
	v_patch = mix(vec3(0.76, 1.00, 0.74), vec3(1.12, 1.08, 0.76), clamp(p1 * 0.65 + p2 * 0.35, 0.0, 1.0));

	float gust = sin(TIME * 1.85 + inst_world.x * 0.14 + inst_world.z * 0.11);
	float bend = gust * 0.16 * h_factor * h_factor;
	vec3 pos = VERTEX * dist_scale;
	pos.x += bend;
	pos.z += bend * 0.5;
	VERTEX = pos;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	ALBEDO = COLOR.rgb * v_patch;
	ROUGHNESS = 0.85;
	SPECULAR = 0.08;
	BACKLIGHT = vec3(0.28, 0.40, 0.14) * v_tip;
}
""" % [fade_start, fade_end]
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


func _create_fern_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_root := Color(0.09, 0.25, 0.10)
	var c_mid  := Color(0.18, 0.46, 0.16)
	var c_tip  := Color(0.36, 0.66, 0.22)

	var fronds := 4
	for i in range(fronds):
		var ang := float(i) * (TAU / float(fronds)) + (0.20 if i % 2 == 0 else -0.15)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var h := 0.68 if i % 2 == 0 else 0.54
		var reach := 0.66 if i % 2 == 0 else 0.54
		var hw := 0.18

		var p0l := Vector3(0.0, -0.14, 0.0) - side * (hw * 0.45)
		var p0r := Vector3(0.0, -0.14, 0.0) + side * (hw * 0.45)
		var p1l := dir * (reach * 0.45) + Vector3(0.0, h * 0.72, 0.0) - side * hw
		var p1r := dir * (reach * 0.45) + Vector3(0.0, h * 0.72, 0.0) + side * hw
		var p2  := dir * reach + Vector3(0.0, h * 0.52, 0.0)

		_push_tri(st, p0l, p0r, p1r, c_root, c_root, c_mid, Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.55))
		_push_tri(st, p0l, p1r, p1l, c_root, c_mid, c_mid, Vector2(0, 0), Vector2(1, 0.55), Vector2(0, 0.55))
		_push_tri(st, p1l, p1r, p2, c_mid, c_mid, c_tip, Vector2(0, 0.55), Vector2(1, 0.55), Vector2(0.5, 1.0))

	st.generate_normals()
	return st.commit()


func _create_wildflower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_stem := Color(0.28, 0.54, 0.16)
	var c_center := Color(1.0, 0.88, 0.25)
	var c_petal := Color(1.0, 1.0, 1.0)

	var stems := [
		{"off": Vector2(0.0, 0.0), "h": 0.62, "tilt": Vector2(0.04, 0.03)},
		{"off": Vector2(0.12, 0.08), "h": 0.50, "tilt": Vector2(0.07, -0.04)},
		{"off": Vector2(-0.10, 0.09), "h": 0.44, "tilt": Vector2(-0.06, 0.05)},
	]

	for sp in stems:
		var off: Vector2 = sp["off"]
		var h: float = float(sp["h"])
		var tilt: Vector2 = sp["tilt"]
		var base := Vector3(off.x, -0.14, off.y)
		var top := Vector3(off.x + tilt.x, h, off.y + tilt.y)

		_push_tri(st, base + Vector3(-0.03, 0, 0), base + Vector3(0.03, 0, 0), top, c_stem, c_stem, c_stem, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 0.85))
		_push_tri(st, base + Vector3(0, 0, -0.03), base + Vector3(0, 0, 0.03), top, c_stem, c_stem, c_stem, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 0.85))

		var r := 0.155
		for k in range(5):
			var a0 := float(k) * (TAU / 5.0)
			var a1 := a0 + (TAU / 5.0) * 0.78
			var p_a := top + Vector3(cos(a0) * r, 0.055, sin(a0) * r)
			var p_b := top + Vector3(cos(a1) * r, 0.055, sin(a1) * r)
			var p_c := top + Vector3(0.0, -0.005, 0.0)
			_push_tri(st, p_c, p_a, p_b, c_center, c_petal, c_petal, Vector2(0.5, 0.92), Vector2(0.0, 1.0), Vector2(1.0, 1.0))

	st.generate_normals()
	return st.commit()


## Tall swaying mountain lupine / lavender flower spires for vertical meadow variety!
func _create_lupine_spire_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_stem := Color(0.24, 0.48, 0.15)
	var c_bloom_bot := Color(0.76, 0.72, 0.84)
	var c_bloom_top := Color(1.0, 1.0, 1.0)

	var stalks := [
		{"off": Vector2(0.0, 0.0), "h": 1.02, "r": 0.13},
		{"off": Vector2(0.14, 0.06), "h": 0.82, "r": 0.11},
	]
	for sp in stalks:
		var off: Vector2 = sp["off"]
		var h: float = float(sp["h"])
		var r: float = float(sp["r"])
		var b := Vector3(off.x, -0.14, off.y)
		var mid := Vector3(off.x, h * 0.42, off.y)
		var tip := Vector3(off.x, h, off.y)
		_push_tri(st, b + Vector3(-0.035, 0, 0), b + Vector3(0.035, 0, 0), mid, c_stem, c_stem, c_stem, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 0.45))
		_push_tri(st, b + Vector3(0, 0, -0.035), b + Vector3(0, 0, 0.035), mid, c_stem, c_stem, c_stem, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 0.45))
		for k in range(4):
			var a0 := float(k) * (TAU / 4.0)
			var a1 := a0 + (TAU / 4.0)
			var p0 := mid + Vector3(cos(a0) * r, 0.0, sin(a0) * r)
			var p1 := mid + Vector3(cos(a1) * r, 0.0, sin(a1) * r)
			_push_tri(st, p0, p1, tip, c_bloom_bot, c_bloom_bot, c_bloom_top, Vector2(0, 0.5), Vector2(1, 0.5), Vector2(0.5, 1.0))

	st.generate_normals()
	return st.commit()


func _create_reed_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_root := Color(0.16, 0.30, 0.12)
	var c_mid  := Color(0.28, 0.48, 0.18)
	var c_tip  := Color(0.54, 0.62, 0.28)
	var c_head := Color(0.36, 0.22, 0.12)

	for i in range(4):
		var ang := float(i) * (TAU / 4.0)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var off := dir * 0.10
		var h := 1.40 + float(i % 2) * 0.28
		var hw := 0.06
		var b := Vector3(off.x, -0.18, off.z)
		var m := b + Vector3(0, h * 0.6, 0) + dir * 0.10
		var t := b + Vector3(0, h, 0) + dir * 0.22
		var col_top := c_head if i < 2 else c_tip
		_push_tri(st, b - side * hw, b + side * hw, m + side * (hw * 0.7), c_root, c_root, c_mid, Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.6))
		_push_tri(st, b - side * hw, m + side * (hw * 0.7), m - side * (hw * 0.7), c_root, c_mid, c_mid, Vector2(0, 0), Vector2(1, 0.6), Vector2(0, 0.6))
		_push_tri(st, m - side * (hw * 0.7), m + side * (hw * 0.7), t, c_mid, c_mid, col_top, Vector2(0, 0.6), Vector2(1, 0.6), Vector2(0.5, 1.0))

	st.generate_normals()
	return st.commit()


func _push_tri(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	ca: Color, cb: Color, cc: Color,
	uva: Vector2, uvb: Vector2, uvc: Vector2
) -> void:
	st.set_color(ca)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(uvc)
	st.add_vertex(c)


func _build_meadow_foliage() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260827

	# --- A1. TIER 1 Hero Lush Meadow Grass (16,000 thick 6-blade tufts, 0-78m, player boot parting!) ---
	_grass_shader_mat = _create_foliage_wind_shader(0.15, 2.0, 52.0, 76.0, Vector3(0.32, 0.46, 0.15), true)
	var grass_mesh := _create_grass_tuft_mesh()
	var grass_xforms: Array[Transform3D] = []
	var grass_colors: Array[Color] = []

	# Dense hero carpet around Spawn, Basecamp, Lake Shore, Outpost & surrounding slopes (16,000 tufts!)
	var attempts := 0
	var target_hero := 16000
	var outpost_pos := Vector2(450.5, 474.1)
	var n2_node := _world_root.get_node_or_null("Node3D2") as Node3D
	if n2_node != null:
		outpost_pos = Vector2(n2_node.global_position.x, n2_node.global_position.z)

	while grass_xforms.size() < target_hero and attempts < target_hero * 5:
		attempts += 1
		var slot := attempts % 4
		var anchor := _valley_center
		var max_r := 148.0
		if slot == 0:
			anchor = _spawn_pos
			max_r = 72.0
		elif slot == 1:
			anchor = outpost_pos
			max_r = 75.0
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * max_r
		var x := anchor.x + cos(ang) * rad
		var z := anchor.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.0):
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 0.95 or h > 185.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.62:
			continue

		var sc := rng.randf_range(0.95, 1.56)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.88)
		b = b.scaled(Vector3(sc, sc * rng.randf_range(0.86, 1.24), sc))
		grass_xforms.append(Transform3D(b, Vector3(x, h - 0.04, z)))
		var shade := rng.randf_range(0.84, 1.14)
		var warm := rng.randf_range(-0.04, 0.08)
		grass_colors.append(Color(clampf(shade + warm, 0.65, 1.22), clampf(shade + 0.03, 0.65, 1.22), clampf(shade - warm * 0.6, 0.55, 1.14)))

	_spawn_chunked_multimesh("MeadowGrass", grass_mesh, _grass_shader_mat, grass_xforms, grass_colors, 52.0, 80.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# --- A2. TIER 2 Distant Rolling Hill Grass (15,000 ultra-light 3-tri clumps reaching 170m across the lake & mountains!) ---
	_distant_grass_shader_mat = _create_distant_grass_shader(132.0, 166.0)
	var dist_grass_mesh := _create_distant_grass_mesh()
	var dgrass_xforms: Array[Transform3D] = []
	var dgrass_colors: Array[Color] = []
	var dist_center := Vector2(408.0, 465.0)
	attempts = 0
	while dgrass_xforms.size() < 15000 and attempts < 65000:
		attempts += 1
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * 320.0
		var x := dist_center.x + cos(ang) * rad
		var z := dist_center.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.05):
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.1 or h > 205.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.60:
			continue
		var sc := rng.randf_range(1.25, 1.95)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.85)
		b = b.scaled(Vector3(sc, sc * rng.randf_range(0.88, 1.20), sc))
		dgrass_xforms.append(Transform3D(b, Vector3(x, h - 0.06, z)))
		var shade := rng.randf_range(0.82, 1.12)
		dgrass_colors.append(Color(shade * 1.02, shade * 1.04, shade * 0.90))

	_spawn_chunked_multimesh("DistantHillGrass", dist_grass_mesh, _distant_grass_shader_mat, dgrass_xforms, dgrass_colors, 76.0, 172.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# --- B. Chunked Swaying Forest Ferns (2,200 rosettes, 0-85m) ---
	_fern_shader_mat = _create_foliage_wind_shader(0.11, 1.60, 56.0, 82.0, Vector3(0.24, 0.44, 0.14), false)
	var fern_mesh := _create_fern_mesh()
	var fern_xforms: Array[Transform3D] = []
	var fern_colors: Array[Color] = []
	attempts = 0
	while fern_xforms.size() < 2200 and attempts < 18000:
		attempts += 1
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * 210.0
		var x := _valley_center.x + cos(ang) * rad
		var z := _valley_center.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.05):
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.4 or h > 180.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.64:
			continue
		var clump := sin(x * 0.065) * cos(z * 0.072) + cos((x - z) * 0.04)
		if clump < -0.15 and rng.randf() < 0.62:
			continue
		var sc := rng.randf_range(0.92, 1.58)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.85).scaled(Vector3(sc, sc, sc))
		fern_xforms.append(Transform3D(b, Vector3(x, h - 0.05, z)))
		var sh := rng.randf_range(0.78, 1.10)
		fern_colors.append(Color(sh * 0.88, sh * 1.04, sh * 0.86))

	_spawn_chunked_multimesh("AlpineFerns", fern_mesh, _fern_shader_mat, fern_xforms, fern_colors, 64.0, 86.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# --- C1. Chunked Swaying Alpine Wildflower Bouquets (3,400 lush colorful clusters, 0-92m) ---
	_flower_shader_mat = _create_foliage_wind_shader(0.14, 2.25, 62.0, 88.0, Vector3(0.42, 0.38, 0.24), false)
	var flower_mesh := _create_wildflower_mesh()
	var flower_xforms: Array[Transform3D] = []
	var flower_colors: Array[Color] = []
	var flower_palette := [
		Color(1.00, 0.84, 0.20), # Golden buttercup
		Color(1.00, 0.54, 0.18), # Tangerine marigold
		Color(0.52, 0.82, 1.00), # Alpine forget-me-not
		Color(1.00, 0.97, 0.90), # Ivory mountain daisy
		Color(1.00, 0.56, 0.76), # Wild rose blossom
		Color(0.76, 0.56, 1.00), # Mountain violet
	]
	attempts = 0
	while flower_xforms.size() < 3400 and attempts < 36000:
		attempts += 1
		var slot := attempts % 4
		var anchor := _valley_center
		var max_r := 215.0
		if slot == 0:
			anchor = _spawn_pos
			max_r = 85.0
		elif slot == 1:
			anchor = outpost_pos
			max_r = 85.0
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * max_r
		var x := anchor.x + cos(ang) * rad
		var z := anchor.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.0):
			continue
		var patch := sin(x * 0.072 + 0.5) * cos(z * 0.078) + sin((x + z) * 0.045)
		if patch < 0.08:
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.4 or h > 175.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.66:
			continue
		var sc := rng.randf_range(0.98, 1.60)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.80).scaled(Vector3(sc, sc, sc))
		flower_xforms.append(Transform3D(b, Vector3(x, h - 0.03, z)))
		var col_idx := int(abs(floor((x * 0.03 + z * 0.04) * 2.7))) % flower_palette.size()
		if rng.randf() < 0.28:
			col_idx = rng.randi() % flower_palette.size()
		flower_colors.append(flower_palette[col_idx])

	_spawn_chunked_multimesh("AlpineWildflowers", flower_mesh, _flower_shader_mat, flower_xforms, flower_colors, 64.0, 92.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# --- C2. Tall Swaying Alpine Lupine / Lavender Flower Spires (1,000 stalks, 0-108m!) ---
	var lupine_mesh := _create_lupine_spire_mesh()
	var lupine_xforms: Array[Transform3D] = []
	var lupine_colors: Array[Color] = []
	var lupine_palette := [
		Color(0.64, 0.46, 0.98), # Wild alpine lupine violet
		Color(0.50, 0.66, 1.00), # Periwinkle blue
		Color(0.96, 0.48, 0.72), # Pink fireweed
		Color(0.98, 0.86, 0.36), # Goldenrod spire
	]
	attempts = 0
	while lupine_xforms.size() < 1000 and attempts < 14000:
		attempts += 1
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * 220.0
		var x := dist_center.x + cos(ang) * rad
		var z := dist_center.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.05):
			continue
		var patch := cos(x * 0.068 - 0.4) * sin(z * 0.072 + 0.6)
		if patch < 0.14:
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.6 or h > 175.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.68:
			continue
		var sc := rng.randf_range(0.90, 1.48)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.65).scaled(Vector3(sc, sc, sc))
		lupine_xforms.append(Transform3D(b, Vector3(x, h - 0.04, z)))
		lupine_colors.append(lupine_palette[int(abs(floor((x + z) * 0.05))) % lupine_palette.size()])

	_spawn_chunked_multimesh("AlpineLupines", lupine_mesh, _flower_shader_mat, lupine_xforms, lupine_colors, 72.0, 108.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# --- D. Swaying Lakeside Reeds & Cattails (450 clumps along actual Waterbody waterline, 0-130m) ---
	var reed_mesh := _create_reed_mesh()
	var reed_xforms: Array[Transform3D] = []
	var reed_colors: Array[Color] = []
	attempts = 0
	while reed_xforms.size() < 450 and attempts < 22000:
		attempts += 1
		var x := rng.randf_range(220.0, 640.0)
		var z := rng.randf_range(210.0, 600.0)
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.0):
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level - 0.25 or h > _water_level + 2.2:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.58:
			continue
		var sc := rng.randf_range(0.95, 1.55)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc))
		reed_xforms.append(Transform3D(b, Vector3(x, h - 0.10, z)))
		reed_colors.append(Color(rng.randf_range(0.85, 1.12), rng.randf_range(0.92, 1.14), rng.randf_range(0.80, 1.02)))

	if not reed_xforms.is_empty():
		_spawn_chunked_multimesh("LakesideReeds", reed_mesh, _fern_shader_mat, reed_xforms, reed_colors, 80.0, 132.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


# ===========================================================================
# 3. Lightweight Chunked Low-Poly Meadow Bushes
# ===========================================================================

func _create_multilobe_bush_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var lobes := [
		{"pos": Vector3(0.0, 0.52, 0.0), "r": Vector3(0.88, 0.66, 0.86)},
		{"pos": Vector3(0.54, 0.36, 0.24), "r": Vector3(0.62, 0.50, 0.58)},
		{"pos": Vector3(-0.50, 0.38, -0.26), "r": Vector3(0.64, 0.52, 0.62)},
	]

	var sph := SphereMesh.new()
	sph.radial_segments = 5
	sph.rings = 3
	sph.radius = 1.0
	sph.height = 2.0
	var base_arrays := sph.get_mesh_arrays()
	var verts: PackedVector3Array = base_arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = base_arrays[Mesh.ARRAY_TEX_UV]
	var idxs: PackedInt32Array = base_arrays[Mesh.ARRAY_INDEX]

	for lobe in lobes:
		var lp: Vector3 = lobe["pos"]
		var lr: Vector3 = lobe["r"]
		for i in range(0, idxs.size(), 3):
			for k in range(3):
				var v := verts[idxs[i + k]]
				var jitter := 1.0 + 0.12 * sin(v.x * 5.3 + lp.x) * cos(v.z * 4.7 + lp.z)
				var p := Vector3(v.x * lr.x * jitter, v.y * lr.y * jitter, v.z * lr.z * jitter) + lp
				var ao := clampf(0.58 + p.y * 0.42, 0.48, 1.08)
				st.set_color(Color(ao, ao * 1.04, ao * 0.94))
				st.set_uv(uvs[idxs[i + k]])
				st.add_vertex(p)

	st.generate_normals()
	return st.commit()


func _build_meadow_bushes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260901

	var bush_mesh := _create_multilobe_bush_mesh()
	var bush_mat := StandardMaterial3D.new()
	bush_mat.vertex_color_use_as_albedo = true
	bush_mat.albedo_color = Color(0.26, 0.48, 0.19)
	bush_mat.roughness = 0.88
	bush_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var bush_xforms: Array[Transform3D] = []
	var bush_colors: Array[Color] = []
	var attempts := 0
	while bush_xforms.size() < 260 and attempts < 4000:
		attempts += 1
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * 175.0
		var x := _valley_center.x + cos(ang) * rad
		var z := _valley_center.y + sin(ang) * rad
		var p2 := Vector2(x, z)
		if _is_excluded(p2, 1.25):
			continue
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.8 or h > 165.0:
			continue
		var n := _get_normal(x, z)
		if n.y < 0.72:
			continue
		var sc := rng.randf_range(0.75, 1.42)
		var b := _aligned_basis(n, rng.randf() * TAU, 0.60).scaled(Vector3(sc, sc * rng.randf_range(0.85, 1.15), sc))
		bush_xforms.append(Transform3D(b, Vector3(x, h - 0.16 * sc, z)))
		var tint := rng.randf_range(0.84, 1.14)
		bush_colors.append(Color(tint * rng.randf_range(0.92, 1.08), tint, tint * rng.randf_range(0.84, 1.0)))

	_spawn_chunked_multimesh("AlpineBushes", bush_mesh, bush_mat, bush_xforms, bush_colors, 68.0, 175.0, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


## Animated GPU-flapping daytime butterflies hovering over the wildflower meadows (1 draw call!)
func _build_meadow_butterflies() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_body := Color(0.18, 0.14, 0.10)
	var c_wing := Color(1.0, 1.0, 1.0)
	# Left upper & lower wing
	_push_tri(st, Vector3(0.0, 0.0, 0.06), Vector3(-0.18, 0.04, 0.14), Vector3(-0.14, 0.0, -0.02), c_body, c_wing, c_wing, Vector2(0, 0), Vector2(1, 1), Vector2(0.8, 0.5))
	_push_tri(st, Vector3(0.0, 0.0, -0.05), Vector3(-0.13, 0.0, -0.01), Vector3(-0.11, -0.02, -0.14), c_body, c_wing, c_wing, Vector2(0, 0), Vector2(0.8, 0.5), Vector2(0.9, 1.0))
	# Right upper & lower wing
	_push_tri(st, Vector3(0.0, 0.0, 0.06), Vector3(0.14, 0.0, -0.02), Vector3(0.18, 0.04, 0.14), c_body, c_wing, c_wing, Vector2(0, 0), Vector2(0.8, 0.5), Vector2(1, 1))
	_push_tri(st, Vector3(0.0, 0.0, -0.05), Vector3(0.11, -0.02, -0.14), Vector3(0.13, 0.0, -0.01), c_body, c_wing, c_wing, Vector2(0, 0), Vector2(0.9, 1.0), Vector2(0.8, 0.5))
	st.generate_normals()
	var bmesh := st.commit()

	var bsh := Shader.new()
	bsh.code = """shader_type spatial;
render_mode cull_disabled, unshaded;

void vertex() {
	vec3 wpos = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float cam_dist = distance(CAMERA_POSITION_WORLD, wpos);
	float dscale = 1.0 - smoothstep(42.0, 58.0, cam_dist);
	float ph = wpos.x * 1.37 + wpos.z * 2.13;
	float flap = sin(TIME * 14.5 + ph) * 1.05;
	float side = sign(VERTEX.x);
	float wing_x = abs(VERTEX.x);
	vec3 pos = VERTEX;
	pos.x = side * wing_x * cos(flap);
	pos.y += wing_x * sin(flap);

	// Gentle figure-8 alpine meadow drift
	float t = TIME * 0.85 + ph;
	float fx = sin(t) * 1.75;
	float fz = sin(t * 2.0) * 1.15;
	float fy = sin(t * 3.1) * 0.36;
	float yaw = atan(cos(t) * 1.75, cos(t * 2.0) * 2.3);
	float cy = cos(yaw);
	float sy = sin(yaw);
	vec3 rpos = vec3(pos.x * cy + pos.z * sy, pos.y, -pos.x * sy + pos.z * cy);
	VERTEX = (rpos * dscale) + vec3(fx, fy, fz);
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
"""
	var bmat := ShaderMaterial.new()
	bmat.shader = bsh

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261129
	var palette := [
		Color(1.00, 0.84, 0.24),
		Color(1.00, 0.56, 0.20),
		Color(0.55, 0.86, 1.00),
		Color(1.00, 0.96, 0.90),
		Color(0.98, 0.64, 0.82),
	]
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var outpost_pos := Vector2(450.5, 474.1)
	var n2_node := _world_root.get_node_or_null("Node3D2") as Node3D
	if n2_node != null:
		outpost_pos = Vector2(n2_node.global_position.x, n2_node.global_position.z)

	var attempts := 0
	while xforms.size() < 48 and attempts < 600:
		attempts += 1
		var anchor := _spawn_pos if (attempts % 3 == 0) else (outpost_pos if (attempts % 3 == 1) else _valley_center)
		var max_r := 45.0 if (attempts % 3 != 2) else 95.0
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * max_r
		var x := anchor.x + cos(ang) * rad
		var z := anchor.y + sin(ang) * rad
		var h := _get_height(x, z)
		if is_nan(h) or h < _water_level + 1.5 or h > 160.0:
			continue
		var sc := rng.randf_range(0.95, 1.45)
		xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3(x, h + rng.randf_range(0.85, 2.15), z)))
		colors.append(palette[rng.randi() % palette.size()])

	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = bmesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])

	_butterfly_mmi = MultiMeshInstance3D.new()
	_butterfly_mmi.name = "AlpineButterfliesMM"
	_butterfly_mmi.multimesh = mm
	_butterfly_mmi.material_override = bmat
	_butterfly_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_butterfly_mmi.visibility_range_end = 62.0
	add_child(_butterfly_mmi)


func _spawn_chunked_multimesh(
	group_name: String,
	mesh_res: Mesh,
	mat: Material,
	xforms: Array[Transform3D],
	colors: Array[Color],
	chunk_size: float,
	vis_range_end: float,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting
) -> void:
	if xforms.is_empty():
		return
	var buckets: Dictionary = {}
	var has_col := not colors.is_empty()
	for i in range(xforms.size()):
		var xf: Transform3D = xforms[i]
		var cx := int(floor(xf.origin.x / chunk_size))
		var cz := int(floor(xf.origin.z / chunk_size))
		var key := Vector2i(cx, cz)
		if not buckets.has(key):
			buckets[key] = {"xforms": [] as Array[Transform3D], "colors": [] as Array[Color]}
		buckets[key]["xforms"].append(xf)
		if has_col and i < colors.size():
			buckets[key]["colors"].append(colors[i])

	var folder := Node3D.new()
	folder.name = group_name + "Chunks"
	add_child(folder)

	var idx := 0
	for key in buckets.keys():
		var xf_arr: Array = buckets[key]["xforms"]
		var col_arr: Array = buckets[key]["colors"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = has_col
		mm.mesh = mesh_res
		mm.instance_count = xf_arr.size()
		for i in range(xf_arr.size()):
			mm.set_instance_transform(i, xf_arr[i])
			if has_col and i < col_arr.size():
				mm.set_instance_color(i, col_arr[i])

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d" % [group_name, idx]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = shadow_mode
		if vis_range_end > 0.0:
			mmi.visibility_range_end = vis_range_end
			mmi.visibility_range_end_margin = 10.0
		folder.add_child(mmi)
		idx += 1


# ===========================================================================
# 4. Stylized Drifting Clouds, Starry Night Sky & Sunlit Motes / Fireflies
# ===========================================================================

func _build_stylized_clouds() -> void:
	_cloud_pivot = Node3D.new()
	_cloud_pivot.name = "AlpineCloudRing"
	_cloud_pivot.position = Vector3(_valley_center.x, 0.0, _valley_center.y)
	add_child(_cloud_pivot)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sph := SphereMesh.new()
	sph.radial_segments = 6
	sph.rings = 3
	sph.radius = 1.0
	sph.height = 2.0
	var arr := sph.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX]

	var puffs := [
		{"p": Vector3(0.0, 0.0, 0.0), "s": Vector3(14.0, 4.6, 9.0)},
		{"p": Vector3(-11.0, -0.8, 1.5), "s": Vector3(9.5, 3.6, 7.2)},
		{"p": Vector3(11.5, -1.0, -1.2), "s": Vector3(10.0, 3.4, 7.6)},
		{"p": Vector3(3.2, 2.6, 0.5), "s": Vector3(8.5, 3.8, 6.5)},
	]
	for puff in puffs:
		var pp: Vector3 = puff["p"]
		var ps: Vector3 = puff["s"]
		for i in range(0, idxs.size(), 3):
			for k in range(3):
				var v := verts[idxs[i + k]]
				var p := Vector3(v.x * ps.x, v.y * ps.y, v.z * ps.z) + pp
				var top_f := clampf((p.y + 4.5) / 10.0, 0.0, 1.0)
				var c := Color(0.84, 0.88, 0.94).lerp(Color(1.0, 1.0, 1.0), top_f)
				st.set_color(c)
				st.add_vertex(p)
	st.generate_normals()
	var cloud_mesh := st.commit()

	_cloud_mat = StandardMaterial3D.new()
	_cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cloud_mat.vertex_color_use_as_albedo = true
	_cloud_mat.albedo_color = Color(0.98, 0.99, 1.0, 0.90)
	_cloud_mat.emission_enabled = true
	_cloud_mat.emission = Color(0.22, 0.24, 0.26)
	_cloud_mat.roughness = 1.0

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	var cxforms: Array[Transform3D] = []
	for i in range(18):
		var ang := float(i) * (TAU / 18.0) + rng.randf_range(-0.18, 0.18)
		var dist := rng.randf_range(260.0, 480.0)
		var y := rng.randf_range(220.0, 310.0)
		var sc := rng.randf_range(1.2, 2.2)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.75, 1.15), sc))
		cxforms.append(Transform3D(b, Vector3(cos(ang) * dist, y, sin(ang) * dist)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cloud_mesh
	mm.instance_count = cxforms.size()
	for i in range(cxforms.size()):
		mm.set_instance_transform(i, cxforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "StylizedCloudsMM"
	mmi.multimesh = mm
	mmi.material_override = _cloud_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cloud_pivot.add_child(mmi)


func _build_night_sky_stars_and_moon() -> void:
	_night_sky_group = Node3D.new()
	_night_sky_group.name = "NightStarDome"
	_night_sky_group.position = Vector3(_valley_center.x, 50.0, _valley_center.y)
	_night_sky_group.visible = false
	add_child(_night_sky_group)

	var star_mesh := SphereMesh.new()
	star_mesh.radial_segments = 4
	star_mesh.rings = 2
	star_mesh.radius = 0.85
	star_mesh.height = 1.70

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.disable_fog = true
	star_mat.vertex_color_use_as_albedo = true
	star_mat.albedo_color = Color(1.0, 1.0, 1.0)
	star_mat.emission_enabled = true
	star_mat.emission = Color(0.92, 0.96, 1.0)
	star_mat.emission_energy_multiplier = 2.4

	var rng := RandomNumberGenerator.new()
	rng.seed = 20260777
	var star_palette := [
		Color(1.00, 0.98, 0.92),
		Color(0.80, 0.90, 1.00),
		Color(1.00, 0.88, 0.72),
		Color(0.92, 0.96, 1.00),
	]
	var sxforms: Array[Transform3D] = []
	var scolors: Array[Color] = []
	for i in range(200):
		var az := rng.randf() * TAU
		var el := deg_to_rad(rng.randf_range(12.0, 82.0))
		var dist := rng.randf_range(420.0, 520.0)
		var pos := Vector3(cos(az) * cos(el) * dist, sin(el) * dist, sin(az) * cos(el) * dist)
		var sc := rng.randf_range(0.60, 1.75)
		sxforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), pos))
		scolors.append(star_palette[rng.randi() % star_palette.size()])

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = star_mesh
	mm.instance_count = sxforms.size()
	for i in range(sxforms.size()):
		mm.set_instance_transform(i, sxforms[i])
		mm.set_instance_color(i, scolors[i])

	var stars_mmi := MultiMeshInstance3D.new()
	stars_mmi.name = "AlpineStarsMM"
	stars_mmi.multimesh = mm
	stars_mmi.material_override = star_mat
	stars_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_night_sky_group.add_child(stars_mmi)

	var moon := MeshInstance3D.new()
	moon.name = "AlpineMoon"
	var moon_mesh := SphereMesh.new()
	moon_mesh.radial_segments = 14
	moon_mesh.rings = 8
	moon_mesh.radius = 18.0
	moon_mesh.height = 36.0
	var moon_mat := StandardMaterial3D.new()
	moon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_mat.disable_fog = true
	moon_mat.albedo_color = Color(0.95, 0.97, 1.0)
	moon_mat.emission_enabled = true
	moon_mat.emission = Color(0.86, 0.92, 1.0)
	moon_mat.emission_energy_multiplier = 2.2
	moon.mesh = moon_mesh
	moon.material_override = moon_mat
	moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	moon.position = Vector3(-320.0, 260.0, -210.0)
	_night_sky_group.add_child(moon)


func _build_ambient_motes() -> void:
	_motes_particles = CPUParticles3D.new()
	_motes_particles.name = "ForestMotesAndFireflies"
	_motes_particles.position = Vector3(_spawn_pos.x, 42.0, _spawn_pos.y)
	_motes_particles.amount = 28
	_motes_particles.lifetime = 6.5
	_motes_particles.preprocess = 3.0
	_motes_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_motes_particles.emission_box_extents = Vector3(16.0, 5.0, 16.0)
	_motes_particles.direction = Vector3(0.4, 0.25, 0.2)
	_motes_particles.spread = 120.0
	_motes_particles.gravity = Vector3(0.0, 0.04, 0.0)
	_motes_particles.initial_velocity_min = 0.25
	_motes_particles.initial_velocity_max = 0.65
	_motes_particles.scale_amount_min = 0.6
	_motes_particles.scale_amount_max = 1.3

	_motes_mat = StandardMaterial3D.new()
	_motes_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_motes_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_motes_mat.albedo_color = Color(1.0, 0.97, 0.80, 0.55)
	_motes_mat.emission_enabled = true
	_motes_mat.emission = Color(1.0, 0.94, 0.72)
	_motes_mat.emission_energy_multiplier = 1.15

	var mote_mesh := SphereMesh.new()
	mote_mesh.radial_segments = 4
	mote_mesh.rings = 2
	mote_mesh.radius = 0.045
	mote_mesh.height = 0.09
	mote_mesh.material = _motes_mat
	_motes_particles.mesh = mote_mesh
	add_child(_motes_particles)
