# critter_sprite_helper.gd
# Shared helper for loading critter sprite frames, building Doom/Daggerfall-style
# Y-billboard AnimatedSprite3D nodes, X-ray wallhack overlays, and Terrain3D floor sampling.

static var _tex_cache: Dictionary = {}
static var _cached_terrain: Node = null


## Loads a Texture2D from res://, using ResourceLoader when imported or Image fallback before editor import.
static func load_sprite_texture(res_path: String) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path]

	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var res = load(res_path)
		if res is Texture2D:
			tex = res

	if tex == null:
		var global_p := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(global_p):
			var img := Image.load_from_file(global_p)
			if img and not img.is_empty():
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_tex_cache[res_path] = tex
	return tex


## Builds a SpriteFrames resource with a looping "default" animation.
static func _build_sprite_frames(frame_paths: PackedStringArray, fps: float, use_xray: bool = false) -> SpriteFrames:
	var frames := SpriteFrames.new()
	if not frames.has_animation(&"default"):
		frames.add_animation(&"default")
	frames.set_animation_loop(&"default", true)
	frames.set_animation_speed(&"default", fps)

	for path in frame_paths:
		var tex: Texture2D = null
		if use_xray:
			tex = load_sprite_texture(path.replace(".png", "_xray.png"))
		if tex == null:
			tex = load_sprite_texture(path)
		if tex != null:
			frames.add_frame(&"default", tex)
	return frames


## Builds a Y-axis billboarded AnimatedSprite3D alternating continuously between the supplied frames.
static func create_billboard_sprite(
	frame_paths: PackedStringArray,
	fps: float,
	pixel_size: float,
	base_y: float
) -> AnimatedSprite3D:
	var sprite := AnimatedSprite3D.new()
	sprite.name = "CritterSprite"
	sprite.sprite_frames = _build_sprite_frames(frame_paths, fps, false)
	sprite.animation = &"default"
	sprite.autoplay = "default"
	sprite.centered = true
	sprite.pixel_size = pixel_size
	sprite.position = Vector3(0.0, base_y, 0.0)
	# Cylindrical Y-billboard keeps the 2D cutout upright on terrain while facing the camera like Daggerfall/Doom.
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.shaded = true
	sprite.transparent = true
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	sprite.double_sided = true
	sprite.render_priority = 11
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return sprite


## Builds an unshaded no-depth-test X-ray silhouette AnimatedSprite3D for the Tracker Compass wallhack.
static func create_wallhack_sprite(
	frame_paths: PackedStringArray,
	fps: float,
	pixel_size: float,
	base_y: float
) -> AnimatedSprite3D:
	var xray := AnimatedSprite3D.new()
	xray.name = "WallhackSprite"
	xray.sprite_frames = _build_sprite_frames(frame_paths, fps, true)
	xray.animation = &"default"
	xray.speed_scale = 0.0
	xray.centered = true
	xray.pixel_size = pixel_size * 1.05
	xray.position = Vector3(0.0, base_y, 0.0)
	xray.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	xray.shaded = false
	xray.no_depth_test = true
	xray.transparent = true
	xray.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	xray.double_sided = true
	xray.render_priority = 10
	xray.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	xray.visible = false
	return xray


## Adjusts animation playback speed based on horizontal travel speed and keeps the X-ray frame synced.
static func update_walk_anim_speed(
	sprite: AnimatedSprite3D,
	wallhack_sprite: AnimatedSprite3D,
	prev_pos: Vector3,
	curr_pos: Vector3,
	delta: float,
	is_stunned: bool = false
) -> Vector3:
	if is_instance_valid(sprite) and delta > 0.0:
		if is_stunned:
			sprite.speed_scale = 0.35
		else:
			var dx := curr_pos.x - prev_pos.x
			var dz := curr_pos.z - prev_pos.z
			var speed_xz := sqrt(dx * dx + dz * dz) / delta
			sprite.speed_scale = 1.45 if speed_xz > 0.4 else 1.0
		if is_instance_valid(wallhack_sprite):
			wallhack_sprite.frame = sprite.frame
			wallhack_sprite.position.y = sprite.position.y
			wallhack_sprite.pixel_size = sprite.pixel_size * 1.05
	return curr_pos


## Finds and caches the active Terrain3D node in the current scene.
static func find_terrain_node(context: Node) -> Node:
	if is_instance_valid(_cached_terrain) and _cached_terrain.is_inside_tree():
		return _cached_terrain
	_cached_terrain = null
	if not is_instance_valid(context) or not context.is_inside_tree():
		return null
	var scene := context.get_tree().current_scene
	if not is_instance_valid(scene):
		return null
	var direct := scene.get_node_or_null("Terrain3D")
	if is_instance_valid(direct) and direct.get_class() == "Terrain3D":
		_cached_terrain = direct
		return _cached_terrain
	for child in scene.get_children():
		if child.get_class() == "Terrain3D":
			_cached_terrain = child
			return _cached_terrain
	return null


## Queries Terrain3D surface height directly at world XZ (returns NAN if unavailable/outside regions).
static func get_terrain_height(context: Node, world_pos: Vector3) -> float:
	var terrain := find_terrain_node(context)
	if terrain != null:
		var data = terrain.get("data")
		if data != null and data.has_method("get_surface_height"):
			var h: float = data.get_surface_height(world_pos)
			return h
	return NAN


## Queries Terrain3D surface normal at world XZ (returns Vector3.UP if unavailable).
static func get_terrain_normal(context: Node, world_pos: Vector3) -> Vector3:
	var terrain := find_terrain_node(context)
	if terrain != null:
		var data = terrain.get("data")
		if data != null and data.has_method("get_normal"):
			var n: Vector3 = data.get_normal(world_pos)
			if not is_nan(n.x) and not is_nan(n.y) and not is_nan(n.z):
				return n
	return Vector3.UP


## Resolves ground Y at (x, z) via Terrain3D first, falling back to a tall physics raycast.
static func get_ground_height(context: Node, x: float, z: float, fallback_y: float = NAN) -> float:
	var th := get_terrain_height(context, Vector3(x, 0.0, z))
	if not is_nan(th):
		return th
	if is_instance_valid(context) and context is Node3D and (context as Node3D).is_inside_tree():
		var space := (context as Node3D).get_world_3d().direct_space_state
		if space:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 600.0, z), Vector3(x, -200.0, z))
			q.collision_mask = 1
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				return hit.position.y
	return fallback_y


## Prevents CharacterBody3D mobs from falling through Terrain3D when outside dynamic collision radius.
static func clamp_character_to_terrain(body: CharacterBody3D, foot_offset: float = 0.0) -> void:
	var ground_y := get_terrain_height(body, body.global_position)
	if not is_nan(ground_y):
		var min_y := ground_y - foot_offset
		if body.global_position.y < min_y:
			body.global_position.y = min_y
			body.velocity.y = maxf(0.0, body.velocity.y)
	elif body.global_position.y < -150.0 and body.is_inside_tree():
		var player := body.get_tree().get_first_node_in_group("player") as Node3D
		if is_instance_valid(player):
			body.global_position = player.global_position + Vector3(12.0, 2.0, 12.0)
			body.velocity = Vector3.ZERO
