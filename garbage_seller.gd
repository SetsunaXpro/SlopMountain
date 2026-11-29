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
@export var interact_distance: float = 3.5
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
		sample = _sample_terrain_footprint(target_root.global_position, 0.34, 0.34)
		if sample.get("valid", false):
			break
		await get_tree().process_frame

	if not sample.get("valid", false):
		return

	# Snap outpost root onto Terrain3D surface; on sloped hillsides lower slightly toward
	# the downhill rim so the bin's bottom/wheels never hover above the slope.
	var center_y: float = sample["center_y"]
	var min_y: float = sample["min_y"]
	var target_y := minf(center_y, maxf(min_y + 0.03, center_y - 0.25))
	target_root.global_position.y = target_y

	# Ground the wooden counter/crate independently and extend its plinth into slopes
	# so all four corners stay planted with zero floating gap.
	for crate_name in ["KioskBase", "DropCrate"]:
		var crate := target_root.get_node_or_null(crate_name) as Node3D
		if is_instance_valid(crate):
			var cs := _sample_terrain_footprint(crate.global_position, 0.58, 0.48)
			if cs.get("valid", false):
				var c_center_y: float = cs["center_y"]
				var c_min_y: float = cs["min_y"]
				var c_max_y: float = cs["max_y"]
				var top_y := maxf(c_center_y + 0.85, c_max_y + 0.35)
				var bottom_y := c_min_y - 0.10
				if crate is CSGBox3D:
					var box := crate as CSGBox3D
					var new_h := maxf(0.90, top_y - bottom_y)
					box.size.y = new_h
					box.global_position.y = bottom_y + new_h * 0.5
					for trim_name in ["CounterTop", "CrateTrim"]:
						var trim := box.get_node_or_null(trim_name) as Node3D
						if is_instance_valid(trim):
							trim.position.y = new_h * 0.5 + 0.03
				else:
					crate.global_position.y = c_min_y + 0.40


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
			# Both NPC GLB models face +Z locally
			target_yaw = atan2(to_player.x, to_player.z) - parent_rot_y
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

func _get_item_price(id_str: String) -> float:
	id_str = id_str.to_lower()

	if id_str.contains("compacted_metal"):
		return compacted_metal_price
	if id_str.contains("compacted_plastic"):
		return compacted_plastic_price
	if id_str.contains("compost"):
		return compost_price

	if id_str.contains("can") or id_str.contains("metal") or id_str.contains("kaleng"):
		return base_price * metal_multiplier
	if id_str.contains("plastic") or id_str.contains("plastik"):
		return base_price * plastic_multiplier
	if id_str.contains("bottle") or id_str.contains("glass") or id_str.contains("botol"):
		return base_price * glass_multiplier
	if _is_organic(id_str):
		return base_price * organic_multiplier

	return base_price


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

	for item in items:
		var id: String = str(item.get("id", "trash"))
		total_sc += _get_item_price(id)

	var mult: float = 1.0
	var game_hud = get_tree().get_first_node_in_group("game_hud")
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

	var msg := "💰 Sold %d item(s) for +%.1f SC!" % [total_items, total_sc]
	if mult > 1.0:
		msg += " (×%.1f streak bonus)" % mult
	_play_npc_interact()
	_notify_player(msg)
	garbage_sold.emit(total_items, total_sc)

	_sell_cooldown = 0.5


func _update_prompt() -> void:
	if not _prompt_label:
		return

	if _player_nearby:
		_prompt_label.visible = true
		var item_count: int = 0
		var est_sc: float = 0.0

		if is_instance_valid(_player_ref) and "trash_inventory_items" in _player_ref:
			var items: Array = _player_ref.trash_inventory_items
			item_count = items.size()
			for item in items:
				var id: String = str(item.get("id", "trash"))
				est_sc += _get_item_price(id)

		if item_count > 0:
			_prompt_label.text = "[E] Sell %d Trash (+%.1f SC)" % [item_count, est_sc]
		else:
			_prompt_label.text = "[E] Seller (Bag Empty)"
	else:
		_prompt_label.visible = false


func _notify_player(msg: String) -> void:
	if is_instance_valid(_player_ref) and _player_ref.has_method("_show_feedback"):
		_player_ref._show_feedback(msg)
	print("GarbageSeller: %s" % msg)
