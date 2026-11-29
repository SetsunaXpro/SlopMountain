# ProtoController v1.0 by Brackeys (Modified for Gimrsia)
# CC0 License
# Intended for rapid prototyping of first-person games.

extends CharacterBody3D

const UIAssets = preload("res://ui_assets.gd")
const UIModals = preload("res://ui_modals.gd")

## Can we move around?
@export var can_move : bool = true
## Are we affected by gravity?
@export var has_gravity : bool = true
## Can we press to jump?
@export var can_jump : bool = true
## Can we hold to run?
@export var can_sprint : bool = false
## Can we press to enter freefly mode (noclip)?
@export var can_freefly : bool = false

@export_group("Speeds")
## Look around rotation speed.
@export var look_speed : float = 0.002
## Normal speed.
@export var base_speed : float = 7.0
## Speed of jump.
@export var jump_velocity : float = 4.5
## How fast do we run?
@export var sprint_speed : float = 10.0
## How fast do we freefly?
@export var freefly_speed : float = 25.0

@export_group("Input Actions")
## Name of Input Action to move Left.
@export var input_left : String = "move_left"
## Name of Input Action to move Right.
@export var input_right : String = "move_right"
## Name of Input Action to move Forward.
@export var input_forward : String = "move_front"
## Name of Input Action to move Backward.
@export var input_back : String = "move_back"
## Name of Input Action to Jump.
@export var input_jump : String = "ui_accept"
## Name of Input Action to Sprint.
@export var input_sprint : String = "sprint"
## Name of Input Action to toggle freefly mode.
@export var input_freefly : String = "freefly"

var mouse_captured : bool = false
var look_rotation : Vector2
var move_speed : float = 0.0
var freeflying : bool = false

## IMPORTANT REFERENCES
@onready var head: Node3D = $Head
@onready var collider: CollisionShape3D = $Collider

@export_group("Pickup Settings")
@export var pickup_distance: float = 5.0
@export var throw_force: float = 15.0

var held_object: RigidBody3D = null

@onready var pickup_ray: RayCast3D = $Head/PickupRay
@onready var hold_position: Marker3D = $Head/HoldPosition

# ===========================================================================
# Trash Bag / Inventory & SlopCredit (SC)
# ===========================================================================
@export_group("Trash Bag & Inventory")
## Total SlopCredit (SC) score/currency collected
@export var slop_credit: float = 15.0
## Max items the trash bag can hold (0 = unlimited)
@export var max_bag_capacity: int = 0
## Whether to generate the built-in HUD
@export var show_hud: bool = true

## Inventory counts: { item_id (String): count (int) }
var trash_bag: Dictionary = {}
## Detailed list of items collected: Array of { "id": String, "value": float, "weight": float, "scene_path": String }
var trash_inventory_items: Array[Dictionary] = []
var total_items_in_bag: int = 0

## Daily stats tracked for Day/Night summary
var daily_sc_earned: float = 0.0
var daily_items_bagged: int = 0
var day_start_slop_credit: float = 0.0

# ===========================================================================
# Perk / Mod variables  (set by BuyMenu when player purchases upgrades)
# ===========================================================================
## Extra score multiplier bonus added per item correctly sorted (HI-VIS VEST)
var extra_mult_per_item: float = 0.0
## Weight multiplier for metal/can items toward quota (CAN CRUSHER)
var metal_weight_multiplier: float = 1.0
## Whether Piggy Jar end-of-day interest is active
var piggy_jar_active: bool = false
## Bonus pickup range added on top of base (MAGNET GLOVE)
var pickup_range_bonus: float = 0.0
## Tracks which perks have been purchased (prevents duplicate buys)
var owned_perks: Array[String] = []
## Tracks which machines have been purchased / deployed
var owned_machines: Array[String] = []

# ===========================================================================
# Machine Placement & Selection System (Keys 1-3 to select, C to build/place)
# ===========================================================================
const BUILDABLE_MACHINES: Array[Dictionary] = [
	{
		"id": "metal_crusher",
		"name": "Metal Crusher",
		"short_name": "Crusher",
		"icon": "⚙️",
		"scene_path": "res://metal_crusher.tscn",
		"key": "1"
	},
	{
		"id": "plastic_burner",
		"name": "Plastic Burner",
		"short_name": "Burner",
		"icon": "🔥",
		"scene_path": "res://plastic_burner.tscn",
		"key": "2"
	},
	{
		"id": "composter",
		"name": "Composter",
		"short_name": "Compost",
		"icon": "🌱",
		"scene_path": "res://composter.tscn",
		"key": "3"
	},
	{
		"id": "trap_hostile",
		"name": "Hostile Trap",
		"short_name": "H-Trap",
		"icon": "🪤",
		"scene_path": "res://trap_hostile.tscn",
		"key": "4"
	},
	{
		"id": "trap_peaceful",
		"name": "Peaceful Trap",
		"short_name": "P-Trap",
		"icon": "🌿",
		"scene_path": "res://trap_peaceful.tscn",
		"key": "5"
	}
]

const HOTBAR_GRID_SLOTS: int = 6
var selected_hotbar_slot: int = 0
var has_compass: bool = false
var _compass_label: Label = null
var _last_compass_text: String = ""
var _last_compass_col: Color = Color(-1, -1, -1)
var _wallhack_timer: float = 0.0
var _wallhack_pulse_active: bool = false
var _wallhack_overlays_active: bool = false
var _wallhack_overridden: Array = []
var has_summit_flag: bool = false
var _held_flag_node: Node3D = null

var placed_machines: Dictionary = {}
var selected_machine_index: int = 0
var is_building: bool = false
var build_preview_node: Node3D = null
var build_rotation_deg: float = 0.0
var is_placement_valid: bool = false
var build_target_position: Vector3 = Vector3.ZERO
var _build_mat_valid: StandardMaterial3D = null
var _build_mat_invalid: StandardMaterial3D = null

# Hotbar UI references
var _build_hotbar_container: HBoxContainer = null
var _build_slot_panels: Array[PanelContainer] = []
var _build_slot_labels: Array[Label] = []
var _build_indicator_panel: PanelContainer = null
var _build_indicator_lbl: Label = null

# Buy Menu reference (Items / Mods)
var buy_menu: BuyMenu = null
# Machine Buy Menu reference (Machinery)
var machine_menu: CanvasLayer = null
# Quota Menu reference
var quota_menu_instance: CanvasLayer = null
# Pause Menu reference
var pause_menu: CanvasLayer = null

signal slop_credit_changed(total_sc: float, added_sc: float)
signal item_bagged(item_id: String, value: float, total_sc: float)

# ===========================================================================
# Trash Grenade / Haul Settings
# ===========================================================================
@export_group("Trash Grenade & Haul")
## Action name or fallback key (G) to equip trash as a grenade
@export var input_equip_trash: String = "equip_trash"
## Velocity when hauled like a grenade
@export var grenade_throw_force: float = 22.0
## Upward arc bias for grenade trajectory (higher = more arced lob)
@export var grenade_arc_pitch: float = 0.25
## Angular spin speed on grenade release
@export var grenade_spin_speed: float = 14.0
## Offset relative to head for the ready position (bottom-right grenade hand pose)
@export var ready_offset: Vector3 = Vector3(0.35, -0.28, -0.65)
## If true, throwing an equipped item deducts its value from SlopCredit (false: SC is only earned on NPC sale)
@export var throw_costs_credit: bool = false

var is_trash_grenade_equipped: bool = false
var equipped_trash_data: Dictionary = {}

const TRASH_SCENE_FALLBACKS: Dictionary = {
	"plastic": "res://plastic.tscn",
	"can": "res://Trash_can.tscn",
	"bottle": "res://bottle.tscn",
	"trash": "res://trash_object.tscn"
}

# ===========================================================================
# Interaction & Weight-Based Cooldowns (Minecraft-style)
# ===========================================================================
@export_group("Interaction & Cooldowns")
## Base time in seconds required to pick up trash
@export var base_pickup_time: float = 0.3
## Additional pickup time in seconds per unit of object weight
@export var pickup_time_per_weight: float = 0.4
## Base cooldown in seconds after throwing
@export var base_throw_cooldown: float = 0.35
## Additional throw cooldown in seconds per unit of object weight
@export var throw_cooldown_per_weight: float = 0.35

# Hold-to-pickup state
var _current_pickup_target: Object = null
var _pickup_hold_timer: float = 0.0

# End-day hold state (Hold [N] to end day early)
var _end_day_hold_timer: float = 0.0
const END_DAY_HOLD_DURATION: float = 1.0

# Throw cooldown state
var throw_cooldown_timer: float = 0.0
var throw_cooldown_duration: float = 0.5

# HUD References
var game_hud: GameHUD = null
var _hud_layer: CanvasLayer = null
var _hud_sc_label: Label = null
var _hud_bag_label: Label = null
var _hud_equipped_label: Label = null
var _hud_prompt_label: Label = null
var _last_prompt_text: String = ""
var _last_prompt_col: Color = Color(-1, -1, -1)
var _hud_toast_label: Label = null
var _hud_toast_tween: Tween = null
var _action_bar: ProgressBar = null
var _action_bar_style_fill: StyleBoxFlat = null

# ===========================================================================
# Co-op Multiplayer State
# ===========================================================================
var _net_pos: Vector3 = Vector3.ZERO
var _net_rot_y: float = 0.0
var _net_head_x: float = 0.0
var _net_sync_timer: float = 0.0
var _remote_name_label: Label3D = null


func _is_local_player() -> bool:
	return not multiplayer.has_multiplayer_peer() or is_multiplayer_authority()


func _refresh_multiplayer_authority() -> void:
	var is_local := _is_local_player()
	var cam := head.get_node_or_null("Camera3D") as Camera3D
	if cam:
		cam.current = is_local
	if pickup_ray:
		pickup_ray.enabled = is_local

	if is_local:
		if not is_in_group("player"):
			add_to_group("player")
		if is_instance_valid(_remote_name_label):
			_remote_name_label.visible = false
		var local_visor := head.get_node_or_null("RemoteVisor")
		if is_instance_valid(local_visor):
			local_visor.visible = false
	else:
		if is_in_group("player"):
			remove_from_group("player")
		if is_instance_valid(game_hud):
			game_hud.queue_free()
			game_hud = null
		if not is_instance_valid(_remote_name_label):
			_remote_name_label = Label3D.new()
			_remote_name_label.name = "RemoteNameLabel"
			_remote_name_label.position = Vector3(0, 2.15, 0)
			_remote_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			_remote_name_label.font_size = 36
			_remote_name_label.outline_size = 8
			add_child(_remote_name_label)
		_remote_name_label.text = "Player %d" % get_multiplayer_authority()
		_remote_name_label.visible = true

		# Distinct body color & facing visor for remote co-op players
		var body_mesh := get_node_or_null("Mesh") as MeshInstance3D
		if body_mesh:
			var peer_palette := [
				Color(0.25, 0.72, 0.95),
				Color(0.35, 0.88, 0.45),
				Color(0.95, 0.55, 0.25),
				Color(0.82, 0.42, 0.95),
			]
			var mat := StandardMaterial3D.new()
			mat.albedo_color = peer_palette[abs(get_multiplayer_authority()) % peer_palette.size()]
			body_mesh.material_override = mat

		var visor := head.get_node_or_null("RemoteVisor") as MeshInstance3D
		if not is_instance_valid(visor):
			visor = MeshInstance3D.new()
			visor.name = "RemoteVisor"
			var v_mesh := BoxMesh.new()
			v_mesh.size = Vector3(0.46, 0.16, 0.16)
			visor.mesh = v_mesh
			visor.position = Vector3(0, 0.0, -0.36)
			var v_mat := StandardMaterial3D.new()
			v_mat.albedo_color = Color(0.1, 0.14, 0.2)
			visor.material_override = v_mat
			head.add_child(visor)
		visor.visible = true


func _ready() -> void:
	floor_max_angle = deg_to_rad(68.0)
	floor_snap_length = 0.35
	floor_stop_on_slope = true
	_net_pos = global_position
	_net_rot_y = rotation.y
	_net_head_x = head.rotation.x
	add_to_group("players")
	_refresh_multiplayer_authority()
	if not _is_local_player():
		return
	check_input_mappings()
	look_rotation.y = rotation.y
	look_rotation.x = head.rotation.x
	pickup_ray.target_position = Vector3(0, 0, -pickup_distance)
	day_start_slop_credit = slop_credit
	add_to_group("player")  # Waterbody script uses this group for water physics
	_ensure_day_night_cycle()
	_setup_hud()


func _input(event: InputEvent) -> void:
	if not _is_local_player():
		return
	var menu_open := is_any_menu_open()
	if not menu_open and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		mouse_captured = true
	# Smooth camera look in _input so moving/clicking never stalls rotation
	if mouse_captured and event is InputEventMouseMotion and not menu_open:
		rotate_look(event.relative)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_local_player():
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return

	var blocking_overlay := _is_blocking_overlay_open()
	var shop_or_contract_open := _is_shop_or_contract_open()

	# Mouse controls (blocked whenever any menu/overlay is open)
	if event is InputEventMouseButton and event.pressed:
		if blocking_overlay or shop_or_contract_open:
			return
		# Build mode interactions take precedence
		if is_building:
			if event.button_index == MOUSE_BUTTON_LEFT:
				confirm_build_placement()
				get_viewport().set_input_as_handled()
				return
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				cancel_build_mode()
				get_viewport().set_input_as_handled()
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
				build_rotation_deg += deg_to_rad(15.0)
				get_viewport().set_input_as_handled()
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				build_rotation_deg -= deg_to_rad(15.0)
				get_viewport().set_input_as_handled()
				return

		# Left click: Capture mouse or handle non-hold interactions
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not mouse_captured:
				if is_any_menu_open():
					return
				capture_mouse()
			else:
				# If holding an equipped grenade, holster it back to bag
				if is_trash_grenade_equipped:
					holster_equipped_grenade()
				# If holding a normal physics object, drop it
				elif held_object:
					drop_object()
				else:
					# If aiming at a non-trash RigidBody3D, pick it up directly
					pickup_ray.force_raycast_update()
					if pickup_ray.is_colliding():
						var object = pickup_ray.get_collider()
						if object is RigidBody3D and not is_trash_object(object):
							held_object = object
							held_object.freeze = true
							held_object.global_position = hold_position.global_position

		# Right click: Haul grenade or throw held object
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if mouse_captured:
				throw_object()

	# Key controls
	if event is InputEventKey and event.pressed and not event.echo:
		if not blocking_overlay:
			if event.keycode == KEY_B:
				toggle_buy_menu()
				get_viewport().set_input_as_handled()
				return
			elif event.keycode == KEY_M:
				toggle_machine_menu()
				get_viewport().set_input_as_handled()
				return
			elif event.keycode == KEY_Q:
				toggle_quota_menu()
				get_viewport().set_input_as_handled()
				return

		if not blocking_overlay and not shop_or_contract_open:
			if event.keycode == KEY_1 or event.keycode == KEY_KP_1:
				_select_hotbar_slot(0)
			elif event.keycode == KEY_2 or event.keycode == KEY_KP_2:
				_select_hotbar_slot(1)
			elif event.keycode == KEY_3 or event.keycode == KEY_KP_3:
				_select_hotbar_slot(2)
			elif event.keycode == KEY_4 or event.keycode == KEY_KP_4:
				_select_hotbar_slot(3)
			elif event.keycode == KEY_5 or event.keycode == KEY_KP_5:
				_select_hotbar_slot(4)
			elif event.keycode == KEY_6 or event.keycode == KEY_KP_6:
				_select_hotbar_slot(5)
			elif event.keycode == KEY_C:
				toggle_build_mode()
			elif event.keycode == KEY_R and is_building:
				build_rotation_deg += deg_to_rad(45.0)
			elif event.keycode == KEY_G:
				toggle_equip_trash_grenade()
			elif event.keycode == KEY_N:
				var dnc = get_tree().get_first_node_in_group("day_night_cycle")
				if dnc and not dnc.is_night and not dnc.is_waiting_for_day_start:
					var es = dnc.get("event_system")
					if es != null and es.is_event_active and not es.is_event_completed:
						if es.active_event_id == "expedition":
							_show_feedback("🚩 Plant the Ranger Flag at the Summit Peak first!")
						else:
							_show_feedback("⚠️ Complete the active event first!")
					else:
						_show_feedback("🌅 Hold [N] to End Day Early")

	if not blocking_overlay and not shop_or_contract_open and InputMap.has_action(input_equip_trash) and event.is_action_pressed(input_equip_trash):
		toggle_equip_trash_grenade()

	# Escape releases mouse, cancels build mode, closes shops, or toggles pause menu
	if event.is_action_pressed("ui_cancel"):
		if is_building:
			cancel_build_mode()
			get_viewport().set_input_as_handled()
			return
		elif is_instance_valid(buy_menu) and not buy_menu.is_queued_for_deletion():
			toggle_buy_menu()
			get_viewport().set_input_as_handled()
			return
		elif is_instance_valid(machine_menu) and not machine_menu.is_queued_for_deletion():
			toggle_machine_menu()
			get_viewport().set_input_as_handled()
			return
		elif is_instance_valid(quota_menu_instance) and not quota_menu_instance.is_queued_for_deletion():
			toggle_quota_menu()
			get_viewport().set_input_as_handled()
			return
		elif is_instance_valid(pause_menu) and not pause_menu.is_queued_for_deletion():
			toggle_pause_menu()
			get_viewport().set_input_as_handled()
			return
		elif not is_any_menu_open():
			toggle_pause_menu()
			get_viewport().set_input_as_handled()
			return
		else:
			release_mouse()

	# Toggle freefly mode (only during active gameplay)
	if not blocking_overlay and not shop_or_contract_open and can_freefly and Input.is_action_just_pressed(input_freefly):
		if not freeflying:
			enable_freefly()
		else:
			disable_freefly()


func _process(delta: float) -> void:
	if not _is_local_player():
		return
	var menu_open := is_any_menu_open()
	if is_instance_valid(_hud_layer):
		var want_hud := not menu_open
		if _hud_layer.visible != want_hud:
			_hud_layer.visible = want_hud
	if is_building and not menu_open:
		_update_build_preview(delta)
	if not menu_open:
		_update_compass_hud()
	_update_compass_wallhack(delta)


func _physics_process(delta: float) -> void:
	if not _is_local_player():
		var t := clampf(delta * 15.0, 0.0, 1.0)
		global_position = global_position.lerp(_net_pos, t)
		rotation.y = lerp_angle(rotation.y, _net_rot_y, t)
		head.rotation.x = lerp_angle(head.rotation.x, _net_head_x, t)
		return

	if is_any_menu_open():
		if _pickup_hold_timer > 0.0:
			_reset_pickup_hold()
		if _end_day_hold_timer > 0.0:
			_end_day_hold_timer = 0.0
			_hide_action_bar()
		if is_instance_valid(_hud_prompt_label):
			_hud_prompt_label.visible = false
		if has_gravity and not is_on_floor():
			velocity += get_gravity() * delta
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	update_held_object()
	_process_action_cooldown(delta)
	_process_hold_pickup(delta)
	_process_end_day_hold(delta)
	_update_aim_prompt()

	if NetworkManager.is_multiplayer_active():
		_net_sync_timer += delta
		if _net_sync_timer >= 0.033:
			_net_sync_timer = 0.0
			_rpc_sync_state.rpc(global_position, rotation.y, head.rotation.x)

	# If freeflying, handle freefly and nothing else
	if can_freefly and freeflying:
		var input_dir := Input.get_vector(input_left, input_right, input_forward, input_back)
		var motion := (head.global_basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
		motion *= freefly_speed * delta
		move_and_collide(motion)
		return
	
	# Apply gravity to velocity
	if has_gravity:
		if not is_on_floor():
			velocity += get_gravity() * delta

	# Apply jumping
	if can_jump:
		if Input.is_action_just_pressed(input_jump) and is_on_floor():
			velocity.y = jump_velocity

	# Modify speed based on sprinting
	if can_sprint and Input.is_action_pressed(input_sprint):
		move_speed = sprint_speed
	else:
		move_speed = base_speed

	# Apply desired movement to velocity
	if can_move:
		var input_dir := Input.get_vector(input_left, input_right, input_forward, input_back)
		var move_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
		if move_dir:
			velocity.x = move_dir.x * move_speed
			velocity.z = move_dir.z * move_speed
		else:
			velocity.x = move_toward(velocity.x, 0, move_speed)
			velocity.z = move_toward(velocity.z, 0, move_speed)
	else:
		velocity.x = 0
		velocity.y = 0
	
	# Use velocity to actually move
	move_and_slide()


## Rotate us to look around.
func rotate_look(rot_input : Vector2):
	look_rotation.x -= rot_input.y * look_speed
	look_rotation.x = clamp(look_rotation.x, deg_to_rad(-85), deg_to_rad(85))
	look_rotation.y -= rot_input.x * look_speed
	transform.basis = Basis()
	rotate_y(look_rotation.y)
	head.transform.basis = Basis()
	head.rotate_x(look_rotation.x)


func enable_freefly():
	collider.disabled = true
	freeflying = true
	velocity = Vector3.ZERO


func disable_freefly():
	collider.disabled = false
	freeflying = false


func capture_mouse():
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	mouse_captured = true


func release_mouse():
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	mouse_captured = false


## Checks if some Input Actions haven't been created.
func check_input_mappings():
	if can_move and not InputMap.has_action(input_left):
		push_error("Movement disabled. No InputAction found for input_left: " + input_left)
		can_move = false
	if can_move and not InputMap.has_action(input_right):
		push_error("Movement disabled. No InputAction found for input_right: " + input_right)
		can_move = false
	if can_move and not InputMap.has_action(input_forward):
		push_error("Movement disabled. No InputAction found for input_forward: " + input_forward)
		can_move = false
	if can_move and not InputMap.has_action(input_back):
		push_error("Movement disabled. No InputAction found for input_back: " + input_back)
		can_move = false
	if can_jump and not InputMap.has_action(input_jump):
		push_error("Jumping disabled. No InputAction found for input_jump: " + input_jump)
		can_jump = false
	if can_sprint and not InputMap.has_action(input_sprint):
		push_error("Sprinting disabled. No InputAction found for input_sprint: " + input_sprint)
		can_sprint = false
	if can_freefly and not InputMap.has_action(input_freefly):
		push_error("Freefly disabled. No InputAction found for input_freefly: " + input_freefly)
		can_freefly = false


# ===========================================================================
# Collection & Interaction Mechanics
# ===========================================================================

## Helper to determine if an object is collectible trash
func is_trash_object(object: Object) -> bool:
	if not is_instance_valid(object):
		return false
	return object is TrashObject or object.is_in_group("trash") or object.has_method("collect")


## Safely reads an object's weight (from weight property or RigidBody3D mass)
func _get_object_weight(object: Object) -> float:
	if not is_instance_valid(object):
		return 1.0
	if "weight" in object:
		return maxf(0.1, float(object.weight))
	elif object is RigidBody3D:
		return maxf(0.1, float((object as RigidBody3D).mass))
	return 1.0


## Collects the given object into the player's trash bag and adds its value to SlopCredit
func bag_object(object: Node) -> void:
	if not is_instance_valid(object):
		return

	if max_bag_capacity > 0 and total_items_in_bag >= max_bag_capacity:
		_show_feedback("Trash bag is full! (%d/%d)" % [total_items_in_bag, max_bag_capacity])
		return

	var id: String = "trash"
	var val: float = 1.0
	var w: float = _get_object_weight(object)
	var scene_path: String = ""

	if "item_id" in object:
		id = str(object.item_id)
	if "collection_value" in object:
		val = float(object.collection_value)
	if object.scene_file_path != "":
		scene_path = object.scene_file_path
	elif TRASH_SCENE_FALLBACKS.has(id):
		scene_path = TRASH_SCENE_FALLBACKS[id]
	else:
		scene_path = "res://plastic.tscn"

	# If currently holding this object, clear reference
	if held_object == object:
		held_object = null
		is_trash_grenade_equipped = false
		equipped_trash_data = {}

	# Add to trash bag inventory only — SlopCredit & Daily Quota are awarded when sold at an NPC Kiosk ([E])!
	trash_bag[id] = trash_bag.get(id, 0) + 1
	trash_inventory_items.append({
		"id": id,
		"value": val,
		"weight": w,
		"scene_path": scene_path
	})
	total_items_in_bag += 1
	daily_items_bagged += 1

	item_bagged.emit(id, 0.0, slop_credit)

	if max_bag_capacity > 0:
		_show_feedback("🎒 Bagged %s (%.1fkg | %d/%d) — Sell at NPC [E]" % [id.capitalize(), w, total_items_in_bag, max_bag_capacity])
	else:
		_show_feedback("🎒 Bagged %s (%.1fkg | %d in bag) — Sell at NPC [E]" % [id.capitalize(), w, total_items_in_bag])
	_update_hud()

	# Remove from world
	if object.has_method("collect"):
		object.collect()
	else:
		object.queue_free()


# ===========================================================================
# Hold-to-Pickup & Cooldown Processors (Minecraft-Style)
# ===========================================================================

## Handles holding the Left Mouse Button to pick up trash objects over time
func _process_hold_pickup(delta: float) -> void:
	if not mouse_captured:
		_reset_pickup_hold()
		return

	# If holding an item or grenade, hold-to-pickup is inactive
	if held_object:
		_reset_pickup_hold()
		return

	# Check if Left Mouse Button is actively held down
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		pickup_ray.force_raycast_update()
		if pickup_ray.is_colliding():
			var target = pickup_ray.get_collider()
			if is_trash_object(target):
				if _current_pickup_target != target:
					_current_pickup_target = target
					_pickup_hold_timer = 0.0

				var w: float = _get_object_weight(target)
				var required_time: float = maxf(0.1, base_pickup_time + w * pickup_time_per_weight)

				_pickup_hold_timer += delta
				var progress: float = clampf(_pickup_hold_timer / required_time, 0.0, 1.0)

				# Green progress bar filling up like breaking a block in Minecraft
				_show_action_bar(progress, Color(0.25, 0.95, 0.45, 0.95))

				if progress >= 1.0:
					bag_object(target)
					_reset_pickup_hold()
				return

	# Reset if mouse button released or no longer looking at trash
	if _pickup_hold_timer > 0.0:
		_reset_pickup_hold()


func _reset_pickup_hold() -> void:
	_pickup_hold_timer = 0.0
	_current_pickup_target = null
	if throw_cooldown_timer <= 0.0:
		_hide_action_bar()


## Handles action cooldown (e.g. after throwing)
func _process_action_cooldown(delta: float) -> void:
	if throw_cooldown_timer > 0.0:
		throw_cooldown_timer = maxf(0.0, throw_cooldown_timer - delta)
		# Only show cooldown bar if not actively holding to pick up trash
		if _pickup_hold_timer <= 0.0:
			var recovery: float = 1.0 - (throw_cooldown_timer / throw_cooldown_duration)
			_show_action_bar(recovery, Color(0.9, 0.92, 0.98, 0.9))
			if throw_cooldown_timer <= 0.0:
				_hide_action_bar()


## Handles holding [N] key to end the day early (calls sunset)
func _process_end_day_hold(delta: float) -> void:
	var dnc := get_tree().get_first_node_in_group("day_night_cycle")
	if not dnc or dnc.is_night or dnc.get("is_waiting_for_day_start"):
		if _end_day_hold_timer > 0.0:
			_end_day_hold_timer = 0.0
			_hide_action_bar()
		return

	var es = dnc.get("event_system")
	if es != null and es.is_event_active and not es.is_event_completed:
		if _end_day_hold_timer > 0.0:
			_end_day_hold_timer = 0.0
			_hide_action_bar()
		return

	# Check if player is holding the N key
	if Input.is_key_pressed(KEY_N):
		# Avoid conflicting if player is actively holding mouse to pickup trash
		if _pickup_hold_timer > 0.0:
			return

		_end_day_hold_timer += delta
		var progress: float = clampf(_end_day_hold_timer / END_DAY_HOLD_DURATION, 0.0, 1.0)
		# Golden-orange hazard action bar for calling sunset
		_show_action_bar(progress, Color(1.0, 0.65, 0.15, 0.95))

		if is_instance_valid(_hud_prompt_label):
			_hud_prompt_label.text = "🌅 Ending Day Early... (%.0f%%)" % (progress * 100.0)
			_hud_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.2, 1.0))
			_hud_prompt_label.visible = true

		if _end_day_hold_timer >= END_DAY_HOLD_DURATION:
			_end_day_hold_timer = 0.0
			_hide_action_bar()
			if is_instance_valid(_hud_prompt_label):
				_hud_prompt_label.visible = false
			_show_feedback("🌅 Ending day early... Calling sunset!")
			if dnc.has_method("end_day_early"):
				dnc.end_day_early()
	else:
		if _end_day_hold_timer > 0.0:
			_end_day_hold_timer = 0.0
			if _pickup_hold_timer <= 0.0 and throw_cooldown_timer <= 0.0:
				_hide_action_bar()
			if is_instance_valid(_hud_prompt_label):
				_hud_prompt_label.visible = false


# ===========================================================================
# Grenade Equip & Throw System
# ===========================================================================

## Equips a random item from the trash bag into the ready position, or holsters if already equipped
func toggle_equip_trash_grenade() -> void:
	# If an equipped grenade is already out, holster it back into the bag
	if is_trash_grenade_equipped and held_object:
		holster_equipped_grenade()
		return

	# If currently carrying a normal physics object, drop it first
	if held_object:
		drop_object()

	# Check if we have anything in the trash bag
	if trash_inventory_items.is_empty():
		_show_feedback("Trash bag is empty! Pick up trash first.")
		return

	# Pick a random item from the bag
	var rand_index: int = randi() % trash_inventory_items.size()
	var item_data: Dictionary = trash_inventory_items.pop_at(rand_index)

	# Decrement aggregate count
	var id: String = item_data.get("id", "trash")
	if trash_bag.has(id):
		trash_bag[id] -= 1
		if trash_bag[id] <= 0:
			trash_bag.erase(id)
	total_items_in_bag = max(0, total_items_in_bag - 1)

	# Instantiate the scene (or procedural compacted/compost cube so boss/critter critical hits work!)
	var instance: Node = null
	var id_low := id.to_lower()
	var is_procedural_compacted := (id_low == "compacted_metal" or id_low == "compacted_plastic" or id_low == "compost")
	if is_procedural_compacted:
		instance = _create_compacted_throw_cube(id_low, float(item_data.get("value", 5.0)), float(item_data.get("weight", 2.0)))
	else:
		var scene_path: String = item_data.get("scene_path", "")
		var scene: PackedScene = null
		if scene_path != "" and ResourceLoader.exists(scene_path):
			scene = load(scene_path)
		elif ResourceLoader.exists("res://plastic.tscn"):
			scene = load("res://plastic.tscn")
		elif ResourceLoader.exists("res://trash_object.tscn"):
			scene = load("res://trash_object.tscn")
		if scene:
			instance = scene.instantiate()

	if not instance:
		_show_feedback("Could not load trash scene!")
		trash_inventory_items.append(item_data)
		trash_bag[id] = trash_bag.get(id, 0) + 1
		total_items_in_bag += 1
		_update_hud()
		return

	if not instance is RigidBody3D:
		instance.queue_free()
		return

	# Add to current scene
	get_tree().current_scene.add_child(instance)

	held_object = instance as RigidBody3D
	is_trash_grenade_equipped = true
	equipped_trash_data = item_data

	_position_ready_object()
	var w: float = item_data.get("weight", 1.0)
	_show_feedback("Equipped %s (%.1fkg) - Grenade ready!" % [id.capitalize(), w])
	_update_hud()


## Returns the currently equipped grenade back into the trash bag
func holster_equipped_grenade() -> void:
	if not is_trash_grenade_equipped:
		return

	if held_object and is_instance_valid(held_object):
		held_object.queue_free()
		held_object = null

	if not equipped_trash_data.is_empty():
		var id: String = equipped_trash_data.get("id", "trash")
		trash_inventory_items.append(equipped_trash_data)
		trash_bag[id] = trash_bag.get(id, 0) + 1
		total_items_in_bag += 1
		_show_feedback("Holstered %s back into bag" % id.capitalize())
		equipped_trash_data = {}

	is_trash_grenade_equipped = false
	_update_hud()


## Positions the equipped grenade in the first-person ready pose (bottom-right of view)
func _position_ready_object() -> void:
	if not held_object or not is_instance_valid(held_object):
		return

	held_object.freeze = true
	held_object.collision_layer = 0
	held_object.collision_mask = 0

	var target_tf := head.global_transform
	target_tf.origin = head.global_transform * ready_offset

	# Angled posture like holding a grenade
	target_tf.basis = target_tf.basis.rotated(target_tf.basis.x, deg_to_rad(20))
	target_tf.basis = target_tf.basis.rotated(target_tf.basis.y, deg_to_rad(-25))

	held_object.global_transform = target_tf


# Keep the object in front of the player or in ready position
func update_held_object():
	if held_object:
		if not is_instance_valid(held_object):
			held_object = null
			is_trash_grenade_equipped = false
			equipped_trash_data = {}
			_update_hud()
			return

		if is_trash_grenade_equipped:
			_position_ready_object()
		else:
			held_object.global_transform = hold_position.global_transform
			held_object.freeze = true
			held_object.collision_layer = 0
			held_object.collision_mask = 0


# Drop the object
func drop_object():
	if held_object:
		if is_trash_grenade_equipped:
			holster_equipped_grenade()
			return
		held_object.freeze = false
		held_object.collision_layer = 1
		held_object.collision_mask = 1
		held_object = null


# Throw the object (Right-Click)
func throw_object():
	if not held_object:
		return

	# Cannot throw while on cooldown
	if throw_cooldown_timer > 0.0:
		return

	var object = held_object
	held_object = null

	# Spawn slightly in front of head so it doesn't collide with player
	var spawn_pos: Vector3 = head.global_position - head.global_basis.z * 0.85 + head.global_basis.y * -0.15
	object.global_position = spawn_pos

	object.freeze = false
	object.collision_layer = 1
	object.collision_mask = 1
	object.add_collision_exception_with(self)

	# Ensure it can float in water and be re-collected
	object.add_to_group("floatable")
	object.add_to_group("trash")

	# Calculate weight-based throw cooldown
	var w: float = 1.0
	if is_trash_grenade_equipped and not equipped_trash_data.is_empty():
		w = equipped_trash_data.get("weight", 1.0)
	else:
		w = _get_object_weight(object)

	throw_cooldown_duration = maxf(0.15, base_throw_cooldown + w * throw_cooldown_per_weight)
	throw_cooldown_timer = throw_cooldown_duration

	if is_trash_grenade_equipped:
		# GRENADE HAUL: Upward arc + high velocity + spinning tumble
		var throw_direction = (-head.global_basis.z + Vector3.UP * grenade_arc_pitch).normalized()
		object.linear_velocity = throw_direction * grenade_throw_force

		# Intense grenade tumble spin
		var spin_axis = (-head.global_basis.x + Vector3(randf_range(-0.3, 0.3), randf_range(-0.3, 0.3), randf_range(-0.3, 0.3))).normalized()
		object.angular_velocity = spin_axis * grenade_spin_speed

		var id: String = equipped_trash_data.get("id", "trash")
		var val: float = equipped_trash_data.get("value", 1.0)

		if throw_costs_credit:
			slop_credit = maxf(0.0, slop_credit - val)
			daily_sc_earned = maxf(0.0, daily_sc_earned - val)
			slop_credit_changed.emit(slop_credit, -val)

		_show_feedback("Hauled %s like a grenade!" % id.capitalize())

		is_trash_grenade_equipped = false
		equipped_trash_data = {}
		_update_hud()
		if NetworkManager.is_multiplayer_active() and not object.scene_file_path.is_empty():
			NetworkManager.broadcast_throw_trash(object.scene_file_path, spawn_pos, object.global_rotation, object.linear_velocity * object.mass)
	else:
		# Standard drop/throw for regular physics props
		var throw_direction = -head.global_basis.z
		object.linear_velocity = throw_direction * throw_force
		object.angular_velocity = Vector3.ZERO


# ===========================================================================
# Economy & Inventory Helpers
# ===========================================================================

## Spend SlopCredit (e.g. for upgrades or shops). Returns true if successful.
func spend_slop_credit(amount: float) -> bool:
	if amount <= 0.0:
		return false
	if slop_credit >= amount:
		slop_credit -= amount
		slop_credit_changed.emit(slop_credit, -amount)
		_update_hud()
		return true
	return false


## Returns a duplicate of the trash bag inventory counts
func get_trash_bag_contents() -> Dictionary:
	return trash_bag.duplicate()


## Clear the trash bag (e.g. after depositing in a bin/recycler)
func empty_trash_bag() -> Dictionary:
	var contents := trash_bag.duplicate()
	trash_bag.clear()
	trash_inventory_items.clear()
	total_items_in_bag = 0
	_update_hud()
	return contents


# ===========================================================================
# In-Game HUD (Reticle, Action Bar, SlopCredit, Bag Count, Aim Prompt)
# ===========================================================================

func _setup_hud() -> void:
	if not show_hud:
		return

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "TrashBagHUD"
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	# 1. Center Crosshair (explicit center offsets so window resizing stays dead-center)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -15
	crosshair.offset_right = 15
	crosshair.offset_top = -15
	crosshair.offset_bottom = 15
	crosshair.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.75))
	crosshair.add_theme_font_size_override("font_size", 22)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	# 2. Action / Cooldown Bar (under crosshair, Minecraft-style)
	_action_bar = ProgressBar.new()
	_action_bar.set_anchors_preset(Control.PRESET_CENTER)
	_action_bar.offset_left = -22
	_action_bar.offset_right = 22
	_action_bar.offset_top = 18
	_action_bar.offset_bottom = 24
	_action_bar.show_percentage = false
	_action_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_bar.min_value = 0.0
	_action_bar.max_value = 1.0
	_action_bar.value = 0.0
	_action_bar.visible = false

	var ab_bg := StyleBoxFlat.new()
	ab_bg.bg_color = Color(0.04, 0.05, 0.07, 0.8)
	ab_bg.border_color = Color(0.25, 0.3, 0.35, 0.9)
	ab_bg.set_border_width_all(1)
	ab_bg.corner_radius_top_left = 2
	ab_bg.corner_radius_top_right = 2
	ab_bg.corner_radius_bottom_left = 2
	ab_bg.corner_radius_bottom_right = 2
	_action_bar.add_theme_stylebox_override("background", ab_bg)

	_action_bar_style_fill = StyleBoxFlat.new()
	_action_bar_style_fill.bg_color = Color(0.25, 0.95, 0.45, 0.95)
	_action_bar_style_fill.corner_radius_top_left = 1
	_action_bar_style_fill.corner_radius_top_right = 1
	_action_bar_style_fill.corner_radius_bottom_left = 1
	_action_bar_style_fill.corner_radius_bottom_right = 1
	_action_bar.add_theme_stylebox_override("fill", _action_bar_style_fill)

	root.add_child(_action_bar)

	# 3. Aim Interaction Prompt
	_hud_prompt_label = Label.new()
	_hud_prompt_label.set_anchors_preset(Control.PRESET_CENTER)
	_hud_prompt_label.offset_left = -220
	_hud_prompt_label.offset_right = 220
	_hud_prompt_label.offset_top = 30
	_hud_prompt_label.offset_bottom = 60
	_hud_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_prompt_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.55, 0.95))
	_hud_prompt_label.add_theme_font_size_override("font_size", 15)
	_hud_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_prompt_label.visible = false
	root.add_child(_hud_prompt_label)

	# 4. Toast notification for collected / hauled items
	_hud_toast_label = Label.new()
	_hud_toast_label.set_anchors_preset(Control.PRESET_CENTER)
	_hud_toast_label.offset_left = -220
	_hud_toast_label.offset_right = 220
	_hud_toast_label.offset_top = -62
	_hud_toast_label.offset_bottom = -32
	_hud_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_toast_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25, 1.0))
	_hud_toast_label.add_theme_font_size_override("font_size", 18)
	_hud_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_label.modulate.a = 0.0
	root.add_child(_hud_toast_label)

	# 5. Top-Left Inventory / Score Panel
	var panel := PanelContainer.new()
	panel.position = Vector2(24, 24)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style_box := StyleBoxFlat.new()
	style_box.bg_color = Color(0.06, 0.08, 0.12, 0.75)
	style_box.border_color = Color(0.2, 0.35, 0.45, 0.6)
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	style_box.content_margin_left = 16
	style_box.content_margin_top = 10
	style_box.content_margin_right = 16
	style_box.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style_box)
	panel.visible = false # Hidden in favor of the industrial GameHUD
	root.add_child(panel)

	# Instantiate Industrial Art GameHUD
	game_hud = GameHUD.new()
	game_hud.name = "GameHUD"
	add_child(game_hud)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_hud_sc_label = Label.new()
	_hud_sc_label.text = "SlopCredit: 0.0 SC"
	_hud_sc_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.2, 1.0))
	_hud_sc_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(_hud_sc_label)

	_hud_bag_label = Label.new()
	_hud_bag_label.text = "Trash Bag: 0 items"
	_hud_bag_label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95, 0.9))
	_hud_bag_label.add_theme_font_size_override("font_size", 14)
	vbox.add_child(_hud_bag_label)

	_hud_equipped_label = Label.new()
	_hud_equipped_label.text = "Ready: [G] to equip"
	_hud_equipped_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0, 0.85))
	_hud_equipped_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_hud_equipped_label)

	_setup_machine_hotbar(root)
	_update_hud()


func _show_action_bar(progress: float, fill_color: Color) -> void:
	if not is_instance_valid(_action_bar):
		return
	_action_bar.value = clampf(progress, 0.0, 1.0)
	if is_instance_valid(_action_bar_style_fill):
		_action_bar_style_fill.bg_color = fill_color
	_action_bar.visible = true


func _hide_action_bar() -> void:
	if is_instance_valid(_action_bar):
		_action_bar.visible = false
		_action_bar.value = 0.0


func _update_hud() -> void:
	_update_machine_hotbar()
	if is_instance_valid(game_hud):
		game_hud._refresh_inventory_from_player(self)

	if not is_instance_valid(_hud_sc_label):
		return
	_hud_sc_label.text = "SlopCredit: %.1f SC" % slop_credit
	if max_bag_capacity > 0:
		_hud_bag_label.text = "Trash Bag: %d / %d items" % [total_items_in_bag, max_bag_capacity]
	else:
		_hud_bag_label.text = "Trash Bag: %d items" % total_items_in_bag

	if is_instance_valid(_hud_equipped_label):
		if is_trash_grenade_equipped and not equipped_trash_data.is_empty():
			var item_name: String = equipped_trash_data.get("id", "trash").capitalize()
			var item_wt: float = equipped_trash_data.get("weight", 1.0)
			_hud_equipped_label.text = "💣 Ready: %s (%.1fkg)" % [item_name, item_wt]
			_hud_equipped_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35, 1.0))
		else:
			if total_items_in_bag > 0:
				_hud_equipped_label.text = "Ready: None ([G] to equip)"
				_hud_equipped_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0, 0.85))
			else:
				_hud_equipped_label.text = "Ready: Empty bag"
				_hud_equipped_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 0.6))


func _show_feedback(msg: String) -> void:
	if not is_instance_valid(_hud_toast_label):
		return
	_hud_toast_label.text = msg
	_hud_toast_label.modulate.a = 1.0
	if _hud_toast_tween and _hud_toast_tween.is_valid():
		_hud_toast_tween.kill()
	_hud_toast_tween = create_tween()
	_hud_toast_tween.tween_property(_hud_toast_label, "modulate:a", 0.0, 1.0).set_delay(0.6)


func _set_aim_prompt(txt: String, col: Color) -> void:
	if not is_instance_valid(_hud_prompt_label):
		return
	if _last_prompt_text != txt:
		_last_prompt_text = txt
		_hud_prompt_label.text = txt
	if _last_prompt_col != col:
		_last_prompt_col = col
		_hud_prompt_label.add_theme_color_override("font_color", col)
	if not _hud_prompt_label.visible:
		_hud_prompt_label.visible = true


func _update_aim_prompt() -> void:
	if not is_instance_valid(_hud_prompt_label):
		return

	# Build mode prompt takes priority
	if is_building:
		var m = BUILDABLE_MACHINES[selected_machine_index]
		if is_placement_valid:
			_set_aim_prompt("[LMB / C] Place %s | [R / Wheel] Rotate | [RMB / ESC] Cancel" % m.name, Color(0.3, 1.0, 0.5, 0.95))
		else:
			_set_aim_prompt("⚠️ Cannot place here (Aim at flat floor) | [RMB / ESC] Cancel", Color(1.0, 0.35, 0.3, 0.95))
		return

	# If currently holding N to end day early, keep that prompt visible
	if _end_day_hold_timer > 0.0:
		return

	# If grenade is equipped, prioritize showing the throw instruction & cooldown status
	if is_trash_grenade_equipped:
		var item_name: String = equipped_trash_data.get("id", "Trash").capitalize()
		var item_wt: float = equipped_trash_data.get("weight", 1.0)
		if throw_cooldown_timer > 0.0:
			_set_aim_prompt("Cooldown... | [G] Holster", Color(0.7, 0.7, 0.7, 0.8))
		else:
			_set_aim_prompt("[R-Click] Haul %s (%.1fkg) | [G] Holster" % [item_name, item_wt], Color(1.0, 0.45, 0.35, 1.0))
		return

	# Show throw cooldown if still cooling down
	if throw_cooldown_timer > 0.0 and _pickup_hold_timer <= 0.0:
		_set_aim_prompt("Cooldown...", Color(0.7, 0.7, 0.7, 0.8))
		return

	# Standard collection / pickup prompts
	if pickup_ray and pickup_ray.is_colliding():
		var target = pickup_ray.get_collider()
		if is_trash_object(target):
			var item_name: String = target.item_id.capitalize() if "item_id" in target else "Trash"
			var item_wt: float = _get_object_weight(target)
			_set_aim_prompt("[Hold L-Click] Bag %s (%.1fkg)" % [item_name, item_wt], Color(0.35, 1.0, 0.55, 0.95))
			return
		elif target is RigidBody3D and not held_object:
			_set_aim_prompt("[L-Click] Pick Up", Color(0.35, 1.0, 0.55, 0.95))
			return

	if _hud_prompt_label.visible:
		_hud_prompt_label.visible = false


# ===========================================================================
# Day / Night Callbacks
# ===========================================================================

## Procedural compacted / compost RigidBody3D preserving "compacted" group for Boss & Pest crits
func _create_compacted_throw_cube(cube_id: String, val: float, wt: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = maxf(0.5, wt)
	var cube_sz := Vector3(0.4, 0.4, 0.4)
	var mat := StandardMaterial3D.new()
	if cube_id == "compacted_metal":
		body.name = "CompactedMetalCube"
		mat.albedo_color = Color(0.65, 0.7, 0.75, 1.0)
		mat.metallic = 0.9
		mat.roughness = 0.25
	elif cube_id == "compacted_plastic":
		body.name = "CompactedPlasticCube"
		cube_sz = Vector3(0.35, 0.35, 0.35)
		mat.albedo_color = Color(0.2, 0.6, 0.95, 0.9)
		mat.roughness = 0.45
	else:
		body.name = "CompostBag"
		cube_sz = Vector3(0.4, 0.3, 0.4)
		mat.albedo_color = Color(0.35, 0.25, 0.12, 1.0)
		mat.roughness = 0.95

	var col_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = cube_sz
	col_shape.shape = box_shape
	body.add_child(col_shape)

	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = cube_sz
	mesh.mesh = box_mesh
	mesh.material_override = mat
	body.add_child(mesh)

	var script_text := """
extends RigidBody3D
var item_id: String = "%s"
var collection_value: float = %.2f
var weight: float = %.2f
func _ready() -> void:
	add_to_group("floatable")
	add_to_group("trash")
	add_to_group("compacted")
func collect() -> void:
	queue_free()
""" % [cube_id, val, wt]
	var scr := GDScript.new()
	scr.source_code = script_text
	scr.reload()
	body.set_script(scr)
	return body


## Called when the DayNightCycle transitions to a new day
func on_new_day_started() -> void:
	if is_building:
		cancel_build_mode()
	# Piggy Jar end-of-day interest: +$1 per $5 of total SC
	if piggy_jar_active and slop_credit >= 5.0:
		var interest: float = floorf(slop_credit / 5.0)
		slop_credit += interest
		slop_credit_changed.emit(slop_credit, interest)
		_show_feedback("🐷 Piggy Jar: +%.0f SC interest!" % interest)

	day_start_slop_credit = slop_credit
	daily_items_bagged = 0
	daily_sc_earned = 0.0
	_update_hud()
	_show_feedback("☀️ Good morning! New day has begun.")


## Called when the day is retried after a failed sunset quota
func on_day_retried() -> void:
	if is_building:
		cancel_build_mode()
	slop_credit = day_start_slop_credit
	daily_items_bagged = 0
	daily_sc_earned = 0.0
	_update_hud()
	_show_feedback("🔄 Day restarted! Meet the quota before sunset.")


## Full clean reset when starting a fresh Shift / Challenge run from Main Menu
func reset_for_new_run() -> void:
	if is_building:
		cancel_build_mode()
	if is_trash_grenade_equipped:
		holster_equipped_grenade()
	if held_object and is_instance_valid(held_object):
		drop_object()
	slop_credit = 15.0
	day_start_slop_credit = 15.0
	daily_items_bagged = 0
	daily_sc_earned = 0.0
	trash_bag.clear()
	trash_inventory_items.clear()
	total_items_in_bag = 0
	owned_perks.clear()
	owned_machines.clear()
	placed_machines.clear()
	has_compass = false
	extra_mult_per_item = 0.0
	metal_weight_multiplier = 1.0
	piggy_jar_active = false
	pickup_range_bonus = 0.0
	pickup_distance = 5.0
	base_speed = 7.0
	sprint_speed = 10.0
	max_bag_capacity = 0
	selected_hotbar_slot = 0
	selected_machine_index = 0
	if is_instance_valid(pickup_ray):
		pickup_ray.target_position = Vector3(0, 0, -pickup_distance)
	if is_instance_valid(game_hud):
		game_hud.sync_perks_from_player(self)
		game_hud.update_streak(0)
	_update_hud()


func _ensure_day_night_cycle() -> void:
	var existing = get_tree().get_first_node_in_group("day_night_cycle")
	if not existing:
		var dnc = DayNightCycle.new()
		dnc.name = "DayNightCycle"
		var host_scene: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
		if host_scene != null:
			host_scene.add_child.call_deferred(dnc)


# ===========================================================================
# Buy Menus (Items & Machines)
# ===========================================================================

## Helper to close any active morning/manual QuotaMenu without leaving duplicates stacked
func _close_all_quota_menus() -> void:
	if is_instance_valid(quota_menu_instance) and not quota_menu_instance.is_queued_for_deletion():
		quota_menu_instance.queue_free()
	quota_menu_instance = null
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and "quota_menu" in dnc and is_instance_valid(dnc.quota_menu) and not dnc.quota_menu.is_queued_for_deletion():
		dnc.quota_menu.queue_free()
		dnc.quota_menu = null


## Toggle the buy shop open / closed (B key)
func toggle_buy_menu() -> void:
	if is_building:
		cancel_build_mode()
	if is_instance_valid(buy_menu) and not buy_menu.is_queued_for_deletion():
		# Already open — close it
		buy_menu.queue_free()
		buy_menu = null
		var dnc_close = get_tree().get_first_node_in_group("day_night_cycle")
		if dnc_close and dnc_close.is_waiting_for_day_start:
			dnc_close.is_waiting_for_day_start = false
		capture_mouse()
		return

	# Close any other open menus first
	if is_instance_valid(machine_menu) and not machine_menu.is_queued_for_deletion():
		machine_menu.queue_free()
		machine_menu = null
	_close_all_quota_menus()

	# Open the menu
	var menu := BuyMenu.new()
	menu._player = self
	menu._dnc = get_tree().get_first_node_in_group("day_night_cycle")
	# Wire day_started signal so the menu can kick off the day
	menu.day_started.connect(_on_buy_menu_day_started)
	get_tree().current_scene.add_child(menu)
	buy_menu = menu
	release_mouse()


## Toggle the Machine buy shop open / closed (M key)
func toggle_machine_menu() -> void:
	if is_building:
		cancel_build_mode()
	if is_instance_valid(machine_menu) and not machine_menu.is_queued_for_deletion():
		machine_menu.queue_free()
		machine_menu = null
		var dnc_close = get_tree().get_first_node_in_group("day_night_cycle")
		if dnc_close and dnc_close.is_waiting_for_day_start:
			dnc_close.is_waiting_for_day_start = false
		capture_mouse()
		return

	# Close any other open menus first
	if is_instance_valid(buy_menu) and not buy_menu.is_queued_for_deletion():
		buy_menu.queue_free()
		buy_menu = null
	_close_all_quota_menus()

	var mm_script = load("res://machine_buy_menu.gd")
	if mm_script:
		var menu = mm_script.new()
		menu._player = self
		menu._dnc = get_tree().get_first_node_in_group("day_night_cycle")
		menu.day_started.connect(_on_buy_menu_day_started)
		get_tree().current_scene.add_child(menu)
		machine_menu = menu
		release_mouse()


func _on_buy_menu_day_started() -> void:
	# Menu closes itself — just capture mouse again
	capture_mouse()


## Toggle the Quota / Quest selection menu open / closed (Q key)
func toggle_quota_menu() -> void:
	if is_building:
		cancel_build_mode()
	# If the mandatory morning Contract Board from DayNightCycle is already open, do not stack a duplicate
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and "quota_menu" in dnc and is_instance_valid(dnc.quota_menu) and not dnc.quota_menu.is_queued_for_deletion() and dnc.quota_menu.visible:
		return
	if is_instance_valid(quota_menu_instance) and not quota_menu_instance.is_queued_for_deletion():
		quota_menu_instance.queue_free()
		quota_menu_instance = null
		capture_mouse()
		return

	# Close other menus first
	if is_instance_valid(buy_menu) and not buy_menu.is_queued_for_deletion():
		buy_menu.queue_free()
		buy_menu = null
	if is_instance_valid(machine_menu) and not machine_menu.is_queued_for_deletion():
		machine_menu.queue_free()
		machine_menu = null

	var qm_script = load("res://quota_menu.gd")
	if qm_script:
		var qm = qm_script.new()
		qm._player = self
		qm._dnc = dnc
		if dnc and dnc.is_waiting_for_day_start and dnc.has_method("_on_quota_selection_confirmed"):
			qm.day_started.connect(dnc._on_quota_selection_confirmed)
		get_tree().current_scene.add_child(qm)
		quota_menu_instance = qm
		release_mouse()


func _deferred_check_day_night_cycle() -> void:
	var existing = get_tree().get_first_node_in_group("day_night_cycle")
	if not existing:
		var dnc = DayNightCycle.new()
		dnc.name = "DayNightCycle"
		get_tree().current_scene.add_child(dnc)


func _has_active_group_node(group_name: String) -> bool:
	for n in get_tree().get_nodes_in_group(group_name):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.is_inside_tree():
			if "visible" in n and not n.visible:
				continue
			return true
	return false


## Fullscreen blocking overlays where gameplay hotkeys [B]/[M]/[Q]/[1-6]/[C]/[G]/[N] must NOT trigger
func _is_blocking_overlay_open() -> bool:
	if _has_active_group_node("title_screen") or _has_active_group_node("pause_menu") or _has_active_group_node("ui_modal_popup"):
		return true
	if is_instance_valid(pause_menu) and not pause_menu.is_queued_for_deletion() and pause_menu.is_inside_tree() and pause_menu.visible:
		return true
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and dnc.is_night and dnc._night_modal and dnc._night_modal.visible:
		return true
	return false


func _is_shop_or_contract_open() -> bool:
	if _has_active_group_node("buy_menu") or _has_active_group_node("machine_buy_menu") or _has_active_group_node("quota_menu"):
		return true
	if is_instance_valid(quota_menu_instance) and not quota_menu_instance.is_queued_for_deletion() and quota_menu_instance.is_inside_tree() and quota_menu_instance.visible:
		return true
	if is_instance_valid(buy_menu) and not buy_menu.is_queued_for_deletion() and buy_menu.is_inside_tree() and buy_menu.visible:
		return true
	if is_instance_valid(machine_menu) and not machine_menu.is_queued_for_deletion() and machine_menu.is_inside_tree() and machine_menu.visible:
		return true
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and "quota_menu" in dnc and is_instance_valid(dnc.quota_menu) and not dnc.quota_menu.is_queued_for_deletion() and dnc.quota_menu.visible:
		return true
	return false


## Checks if any modal UI (Title, Quota, Buy, Machine, Pause, Popups, Night settlement) is currently open
func is_any_menu_open() -> bool:
	if _is_blocking_overlay_open() or _is_shop_or_contract_open():
		return true
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and dnc.is_waiting_for_day_start:
		return true
	return false


## Toggles in-game Pause Menu (Figma 05_modals Compact Corkboard)
func toggle_pause_menu() -> void:
	if is_building:
		cancel_build_mode()
	if is_instance_valid(pause_menu) and not pause_menu.is_queued_for_deletion():
		if pause_menu.has_method("_on_resume"):
			pause_menu._on_resume()
		else:
			pause_menu.queue_free()
			capture_mouse()
		pause_menu = null
		return

	release_mouse()
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	var pm := UIModals.open_pause_menu(get_tree().current_scene, self, dnc)
	pm.closed.connect(func():
		if pause_menu == pm:
			pause_menu = null
	)
	pause_menu = pm


# ===========================================================================
# Machine Selection & Placement Logic (Num keys 1-3 & C to Build)
# ===========================================================================

func select_machine_by_id(mid: String) -> void:
	var hotbar_items := _get_hotbar_items()
	for hi in range(hotbar_items.size()):
		if hotbar_items[hi].id == mid:
			selected_hotbar_slot = hi
			break
	for i in range(BUILDABLE_MACHINES.size()):
		if BUILDABLE_MACHINES[i].id == mid:
			select_machine(i)
			return


func select_machine(index: int) -> void:
	if index < 0 or index >= BUILDABLE_MACHINES.size():
		return
	selected_machine_index = index
	var m = BUILDABLE_MACHINES[selected_machine_index]
	var owned_status := " [OWNED]" if is_machine_owned(m.id) else " [NOT OWNED - Press M to Buy]"
	var display_slot := str(selected_hotbar_slot + 1) if selected_hotbar_slot >= 0 and selected_hotbar_slot < _get_hotbar_items().size() else str(m.key)
	_show_feedback("[%s] Selected: %s %s%s" % [display_slot, m.icon, m.name, owned_status])
	_update_machine_hotbar()
	if is_building:
		_create_build_preview()


func is_machine_owned(mid: String) -> bool:
	return mid in owned_machines


func toggle_build_mode() -> void:
	if is_building:
		confirm_build_placement()
	else:
		start_build_mode()


func start_build_mode() -> void:
	var hotbar_items := _get_hotbar_items()
	if selected_hotbar_slot >= 0 and selected_hotbar_slot < hotbar_items.size():
		var slot_mid: String = str(hotbar_items[selected_hotbar_slot].id)
		for i in range(BUILDABLE_MACHINES.size()):
			if BUILDABLE_MACHINES[i].id == slot_mid:
				selected_machine_index = i
				break
	if selected_machine_index < 0 or selected_machine_index >= BUILDABLE_MACHINES.size():
		selected_machine_index = 0

	var m = BUILDABLE_MACHINES[selected_machine_index]
	if not is_machine_owned(m.id):
		_show_feedback("🔒 You do not own the %s yet! Press [M] to buy it." % m.name)
		return

	# Clear held object / grenade
	if is_trash_grenade_equipped:
		holster_equipped_grenade()
	if held_object:
		drop_object()

	is_building = true
	_create_build_preview()
	_update_machine_hotbar()
	_show_feedback("🔨 Build Mode: %s %s | Aim at floor & press [C] or [L-Click] to place" % [m.icon, m.name])


func cancel_build_mode() -> void:
	is_building = false
	if is_instance_valid(build_preview_node):
		build_preview_node.queue_free()
		build_preview_node = null
	_update_machine_hotbar()


func confirm_build_placement() -> void:
	if not is_building:
		return

	# Re-cast immediately to guarantee fresh placement coordinates at moment of click
	_update_build_preview(0.0)

	var m = BUILDABLE_MACHINES[selected_machine_index]
	var mid: String = m.id

	if not is_machine_owned(mid):
		_show_feedback("🔒 %s is not owned!" % m.name)
		cancel_build_mode()
		return

	if not is_placement_valid:
		_show_feedback("⚠️ Cannot build here! Aim at a flat floor.")
		return

	var target_pos := build_target_position
	var target_rot_y := build_rotation_deg

	# Check if machine instance already exists in world (ignore any preview nodes)
	var existing: Node3D = null
	if placed_machines.has(mid) and is_instance_valid(placed_machines[mid]) and placed_machines[mid] != build_preview_node:
		existing = placed_machines[mid]
	else:
		var candidates = get_tree().get_nodes_in_group(mid)
		for cand in candidates:
			if cand is Node3D and cand != build_preview_node and not cand.name.begins_with("BuildPreview_"):
				existing = cand
				break

	if existing and is_instance_valid(existing):
		# Relocate existing machine
		existing.global_position = target_pos
		existing.global_rotation = Vector3(0, target_rot_y, 0)
		existing.visible = true
		if "process_mode" in existing:
			existing.process_mode = Node.PROCESS_MODE_INHERIT
		placed_machines[mid] = existing
		_show_feedback("📦 Relocated %s %s!" % [m.icon, m.name])
	else:
		# Spawn new machine instance into the world
		var scene_path: String = m.scene_path
		if ResourceLoader.exists(scene_path):
			var packed = load(scene_path) as PackedScene
			if packed:
				var inst: Node3D = packed.instantiate()
				inst.name = "Machine_%s" % mid
				get_parent().add_child(inst)
				inst.global_position = target_pos
				inst.global_rotation = Vector3(0, target_rot_y, 0)
				inst.add_to_group(mid)
				placed_machines[mid] = inst
				_show_feedback("🔨 Successfully built %s %s!" % [m.icon, m.name])

	# Tween pop effect on placed machine
	if placed_machines.has(mid) and is_instance_valid(placed_machines[mid]):
		var node = placed_machines[mid]
		var orig_scale = Vector3.ONE
		node.scale = orig_scale * 0.75
		var tw = create_tween()
		tw.tween_property(node, "scale", orig_scale, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	NetworkManager.broadcast_place_machine(mid, m.scene_path, target_pos, target_rot_y)

	cancel_build_mode()


func _create_build_preview() -> void:
	if is_instance_valid(build_preview_node):
		build_preview_node.queue_free()
		build_preview_node = null

	if selected_machine_index < 0 or selected_machine_index >= BUILDABLE_MACHINES.size():
		return

	var m = BUILDABLE_MACHINES[selected_machine_index]
	var scene_path: String = m.scene_path
	if not ResourceLoader.exists(scene_path):
		return

	var packed = load(scene_path) as PackedScene
	if not packed:
		return

	build_preview_node = packed.instantiate()
	build_preview_node.name = "BuildPreview_" + m.id

	# Disable collisions, monitoring, and machine scripts on preview node
	if build_preview_node is Area3D:
		build_preview_node.monitoring = false
		build_preview_node.monitorable = false
	if build_preview_node is CollisionObject3D:
		build_preview_node.collision_layer = 0
		build_preview_node.collision_mask = 0

	for col in build_preview_node.find_children("*", "CollisionShape3D", true, false):
		if col is CollisionShape3D:
			col.disabled = true

	for col_obj in build_preview_node.find_children("*", "CollisionObject3D", true, false):
		if col_obj is CollisionObject3D:
			col_obj.collision_layer = 0
			col_obj.collision_mask = 0
			if col_obj is Area3D:
				col_obj.monitoring = false
				col_obj.monitorable = false

	for lbl in build_preview_node.find_children("*", "Label3D", true, false):
		if lbl is Label3D:
			lbl.visible = false

	# Disable processing
	build_preview_node.process_mode = Node.PROCESS_MODE_DISABLED

	_apply_preview_material(build_preview_node, true)
	get_parent().add_child(build_preview_node)

	# Crucial: remove from all gameplay groups AFTER add_child (since _ready adds to groups)
	build_preview_node.remove_from_group("machines")
	build_preview_node.remove_from_group(m.id)


func _update_build_preview(_delta: float) -> void:
	if not is_instance_valid(build_preview_node):
		return

	var space_state := get_world_3d().direct_space_state
	var cam := get_viewport().get_camera_3d()
	if not cam:
		cam = head.get_node_or_null("Camera3D") as Camera3D

	var from_pos: Vector3
	var forward_dir: Vector3
	var max_build_dist: float = 14.0

	if cam:
		var mouse_pos: Vector2
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			mouse_pos = get_viewport().get_visible_rect().size / 2.0
		else:
			mouse_pos = get_viewport().get_mouse_position()

		from_pos = cam.project_ray_origin(mouse_pos)
		forward_dir = cam.project_ray_normal(mouse_pos)
	else:
		from_pos = head.global_position
		forward_dir = -head.global_transform.basis.z.normalized()

	var to_pos: Vector3 = from_pos + forward_dir * max_build_dist

	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
	var excludes: Array[RID] = [get_rid()]
	if build_preview_node is CollisionObject3D:
		excludes.append(build_preview_node.get_rid())
	for child in build_preview_node.find_children("*", "CollisionObject3D", true, false):
		if child is CollisionObject3D:
			excludes.append(child.get_rid())
	query.exclude = excludes
	query.collision_mask = 1 # Ground / world terrain

	# Penetrate through collectible trash objects to hit the actual floor/ground underneath
	var hit: Dictionary = {}
	for _attempt in range(6):
		hit = space_state.intersect_ray(query)
		if hit and not hit.is_empty():
			var collider_obj = hit.collider
			if is_trash_object(collider_obj):
				if collider_obj is CollisionObject3D:
					excludes.append(collider_obj.get_rid())
					query.exclude = excludes
					continue
			break
		else:
			break

	if hit and not hit.is_empty():
		build_target_position = hit.position
		var is_flat: bool = hit.normal.dot(Vector3.UP) > 0.65
		var dist_valid: bool = from_pos.distance_to(build_target_position) >= 1.2
		is_placement_valid = is_flat and dist_valid
	else:
		var projected: Vector3 = from_pos + forward_dir * 5.0
		projected.y = global_position.y
		build_target_position = projected
		is_placement_valid = false

	build_preview_node.global_position = build_target_position
	build_preview_node.global_rotation = Vector3(0, build_rotation_deg, 0)
	_apply_preview_material(build_preview_node, is_placement_valid)


func _get_build_material(valid: bool) -> StandardMaterial3D:
	if _build_mat_valid == null:
		_build_mat_valid = StandardMaterial3D.new()
		_build_mat_valid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_build_mat_valid.albedo_color = Color(0.2, 0.95, 0.35, 0.55)
		_build_mat_valid.emission_enabled = true
		_build_mat_valid.emission = Color(0.1, 0.7, 0.25)
		_build_mat_valid.emission_energy_multiplier = 0.6
		_build_mat_valid.cull_mode = BaseMaterial3D.CULL_DISABLED

	if _build_mat_invalid == null:
		_build_mat_invalid = StandardMaterial3D.new()
		_build_mat_invalid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_build_mat_invalid.albedo_color = Color(0.95, 0.25, 0.25, 0.55)
		_build_mat_invalid.emission_enabled = true
		_build_mat_invalid.emission = Color(0.8, 0.1, 0.1)
		_build_mat_invalid.emission_energy_multiplier = 0.6
		_build_mat_invalid.cull_mode = BaseMaterial3D.CULL_DISABLED

	return _build_mat_valid if valid else _build_mat_invalid


func _apply_preview_material(node: Node, valid: bool) -> void:
	var mat = _get_build_material(valid)
	_apply_mat_recursive(node, mat)


func _apply_mat_recursive(node: Node, mat: Material) -> void:
	if node is GeometryInstance3D:
		node.material_override = mat
	elif node is CSGPrimitive3D:
		node.material = mat
	for child in node.get_children():
		_apply_mat_recursive(child, mat)


func _setup_machine_hotbar(root: Control) -> void:
	_build_hotbar_container = HBoxContainer.new()
	_build_hotbar_container.name = "MachineHotbar"
	_build_hotbar_container.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_build_hotbar_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_build_hotbar_container.offset_top = -82.0
	_build_hotbar_container.offset_bottom = -38.0
	_build_hotbar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_hotbar_container.add_theme_constant_override("separation", 6)
	root.add_child(_build_hotbar_container)

	_build_slot_panels.clear()
	_build_slot_labels.clear()

	# 6 compact slots (70x44 each) + Build Action (84x44) + 6*6px gaps = 540px total
	# Fits cleanly inside the 607px center gap between Pack Caddy (x=22..329) and Equipped Rail (x=936..1258)
	for i in range(HOTBAR_GRID_SLOTS):
		var panel = PanelContainer.new()
		panel.custom_minimum_size = Vector2(70, 44)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var lbl = Label.new()
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_override("font", UIAssets.get_font("bold"))
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(lbl)

		_build_hotbar_container.add_child(panel)
		_build_slot_panels.append(panel)
		_build_slot_labels.append(lbl)

	# Compass HUD Indicator (positioned cleanly below Event HUD Panel)
	_compass_label = Label.new()
	_compass_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_label.offset_left = -190
	_compass_label.offset_right = 190
	_compass_label.offset_top = 186
	_compass_label.offset_bottom = 212
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_override("font", UIAssets.get_font("bold"))
	_compass_label.add_theme_font_size_override("font_size", 13)
	_compass_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
	_compass_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	_compass_label.add_theme_constant_override("shadow_offset_y", 2)
	_compass_label.visible = false
	_compass_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_compass_label)

	# Build Action Indicator Slot (C key)
	_build_indicator_panel = PanelContainer.new()
	_build_indicator_panel.custom_minimum_size = Vector2(84, 44)
	_build_indicator_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_build_indicator_lbl = Label.new()
	_build_indicator_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_indicator_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_indicator_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_build_indicator_lbl.add_theme_font_override("font", UIAssets.get_font("extrabold"))
	_build_indicator_lbl.add_theme_font_size_override("font_size", 11)
	_build_indicator_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_indicator_panel.add_child(_build_indicator_lbl)

	_build_hotbar_container.add_child(_build_indicator_panel)


func give_summit_flag() -> void:
	has_summit_flag = true
	if not is_instance_valid(_held_flag_node):
		_held_flag_node = Node3D.new()
		_held_flag_node.name = "HeldSummitFlag"
		_held_flag_node.position = Vector3(0.36, -0.28, -0.58)
		_held_flag_node.rotation_degrees = Vector3(10.0, -14.0, -8.0)

		var pole := MeshInstance3D.new()
		var pole_cyl := CylinderMesh.new()
		pole_cyl.top_radius = 0.015
		pole_cyl.bottom_radius = 0.018
		pole_cyl.height = 0.72
		pole.mesh = pole_cyl
		var pole_mat := StandardMaterial3D.new()
		pole_mat.albedo_color = Color(0.85, 0.75, 0.30)
		pole_mat.metallic = 0.7
		pole.material_override = pole_mat
		_held_flag_node.add_child(pole)

		var cloth := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.28, 0.16, 0.015)
		cloth.mesh = box
		cloth.position = Vector3(0.14, 0.25, 0.0)
		var cloth_mat := StandardMaterial3D.new()
		cloth_mat.albedo_color = Color(0.15, 0.55, 0.95)
		cloth_mat.roughness = 0.4
		cloth.material_override = cloth_mat
		_held_flag_node.add_child(cloth)

		head.add_child(_held_flag_node)

	_held_flag_node.visible = true
	selected_hotbar_slot = 0
	if is_building:
		cancel_build_mode()
	_update_machine_hotbar()
	_show_feedback("🚩 Ranger Flag added to inventory! Climb to the Summit Peak and plant it!")


func consume_summit_flag() -> void:
	has_summit_flag = false
	if is_instance_valid(_held_flag_node):
		_held_flag_node.queue_free()
		_held_flag_node = null
	_update_machine_hotbar()


func _get_hotbar_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	if has_summit_flag:
		items.append({
			"id": "summit_flag",
			"name": "RANGER FLAG",
			"short_name": "FLAG",
			"icon": "🚩"
		})
	for mid in owned_machines:
		if mid == "critter_compass":
			continue
		for m in BUILDABLE_MACHINES:
			if m.id == mid:
				items.append(m)
				break
	return items


func _select_hotbar_slot(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= HOTBAR_GRID_SLOTS:
		return
	selected_hotbar_slot = slot_idx
	var items := _get_hotbar_items()
	if slot_idx < items.size():
		if items[slot_idx].id == "summit_flag":
			if is_building:
				cancel_build_mode()
			if is_instance_valid(_held_flag_node):
				_held_flag_node.visible = true
			_update_machine_hotbar()
			_show_feedback("🚩 Ranger Flag in hand! Climb to the Summit Peak and press [E] to plant!")
		else:
			if is_instance_valid(_held_flag_node):
				_held_flag_node.visible = false
			select_machine_by_id(items[slot_idx].id)
	else:
		if is_building:
			cancel_build_mode()
		if is_instance_valid(_held_flag_node):
			_held_flag_node.visible = false
		_update_machine_hotbar()


func _update_compass_hud() -> void:
	if not is_instance_valid(_compass_label):
		return

	# Always guide toward an active, unplanted Expedition Summit Peak
	var target_peak: Node3D = null
	for p in get_tree().get_nodes_in_group("summit_peak"):
		if p is Node3D and is_instance_valid(p) and bool(p.get("is_expedition_active")) and not bool(p.get("is_flag_planted")):
			target_peak = p
			break

	var compass_owned := has_compass or ("critter_compass" in owned_machines)
	if target_peak == null and not compass_owned:
		_compass_label.visible = false
		return

	var target_node: Node3D = target_peak
	var is_peak_target := (target_peak != null)
	var best_dist := INF
	if target_node != null:
		best_dist = global_position.distance_to(target_node.global_position)
	else:
		for mob in get_tree().get_nodes_in_group("event_mobs"):
			if not (mob is Node3D) or not is_instance_valid(mob) or mob.is_queued_for_deletion():
				continue
			if mob.get("is_dead") == true or mob.get("is_defeated") == true or mob.get("is_tamed") == true:
				continue
			var d := global_position.distance_to(mob.global_position)
			if d < best_dist:
				best_dist = d
				target_node = mob

	if not _compass_label.visible:
		_compass_label.visible = true
	# Dynamically clear EventHUDPanel when an event banner is visible
	var ev_visible := is_instance_valid(game_hud) and is_instance_valid(game_hud.event_panel) and game_hud.event_panel.visible
	var compass_top := 118
	if ev_visible:
		var panel_bottom := int(ceil(game_hud.event_panel.global_position.y + game_hud.event_panel.size.y))
		compass_top = maxi(180, panel_bottom + 6) if panel_bottom > 120 else 192
	if _compass_label.offset_top != compass_top:
		_compass_label.offset_top = compass_top
		_compass_label.offset_bottom = compass_top + 26
	if target_node == null:
		var idle_txt := "🧭 COMPASS: No active event mob"
		var idle_col := Color(0.65, 0.72, 0.78)
		if _last_compass_text != idle_txt:
			_last_compass_text = idle_txt
			_compass_label.text = idle_txt
		if _last_compass_col != idle_col:
			_last_compass_col = idle_col
			_compass_label.add_theme_color_override("font_color", idle_col)
		return

	var to_target := target_node.global_position - global_position
	to_target.y = 0.0
	var fwd := -global_basis.z
	fwd.y = 0.0
	var right := global_basis.x
	right.y = 0.0
	var dot_f := fwd.normalized().dot(to_target.normalized()) if to_target.length_squared() > 0.001 and fwd.length_squared() > 0.001 else 1.0
	var dot_r := right.normalized().dot(to_target.normalized()) if to_target.length_squared() > 0.001 and right.length_squared() > 0.001 else 0.0
	var arrow := "⬆️"
	if dot_f > 0.65:
		arrow = "⬆️ AHEAD"
	elif dot_f < -0.65:
		arrow = "⬇️ BEHIND"
	elif dot_r > 0.35:
		arrow = "↗️ RIGHT" if dot_f > 0.0 else "↘️ BACK-R"
	elif dot_r < -0.35:
		arrow = "↖️ LEFT" if dot_f > 0.0 else "↙️ BACK-L"

	var next_c_txt := ("⛰️ PEAK: %dm  [%s]" if is_peak_target else "🧭 SCANNER: %dm  [%s]") % [int(round(best_dist)), arrow]
	var next_c_col := Color(1.0, 0.88, 0.32) if is_peak_target else Color(0.45, 0.95, 1.0)
	if _last_compass_text != next_c_txt:
		_last_compass_text = next_c_txt
		_compass_label.text = next_c_txt
	if _last_compass_col != next_c_col:
		_last_compass_col = next_c_col
		_compass_label.add_theme_color_override("font_color", next_c_col)


func _update_compass_wallhack(delta: float) -> void:
	var compass_owned := has_compass or ("critter_compass" in owned_machines)
	if not compass_owned:
		if _wallhack_pulse_active:
			_clear_wallhack_overrides()
		if _wallhack_overlays_active:
			_wallhack_overlays_active = false
			_set_critter_wallhack_overlays(false, 0.0)
		return

	_wallhack_timer += delta
	_wallhack_overlays_active = true
	# Continuous breathing X-ray glow so critters are always visible through hills/trees/objects
	var xray_alpha := 0.56 + 0.30 * (0.5 + 0.5 * sin(_wallhack_timer * 4.0))
	_set_critter_wallhack_overlays(true, xray_alpha)

	# Periodic sonar highlight pulse for 3D-mesh bosses (e.g., Evernight Colossus)
	const CYCLE_SEC := 2.6
	const PULSE_SEC := 1.25
	var cycle_t := fmod(_wallhack_timer, CYCLE_SEC)
	if cycle_t <= PULSE_SEC:
		_wallhack_pulse_active = true
		var phase := clampf(cycle_t / PULSE_SEC, 0.0, 1.0)
		var alpha := sin(phase * PI) * 0.82
		_apply_wallhack_overrides(alpha)
	elif _wallhack_pulse_active:
		_clear_wallhack_overrides()


func _set_critter_wallhack_overlays(active: bool, alpha: float) -> void:
	var seen := {}
	for grp in ["critters", "event_mobs"]:
		for mob in get_tree().get_nodes_in_group(grp):
			if not is_instance_valid(mob) or seen.has(mob):
				continue
			seen[mob] = true
			if not mob.has_method("set_wallhack_active"):
				continue
			if not active or mob.get("is_dead") == true or mob.get("is_defeated") == true:
				mob.set_wallhack_active(false, Color.WHITE)
				continue
			var is_hostile := mob.is_in_group("evil_critters") or mob.is_in_group("bosses")
			var tint: Color
			if is_hostile:
				tint = Color(1.0, 0.25, 0.15, alpha)
			elif mob.get("is_tamed") == true:
				tint = Color(0.35, 1.0, 0.50, alpha * 0.65)
			else:
				tint = Color(0.20, 1.0, 0.85, alpha)
			mob.set_wallhack_active(true, tint)


func _apply_wallhack_overrides(alpha: float) -> void:
	var hostile_mat := StandardMaterial3D.new()
	hostile_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hostile_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hostile_mat.no_depth_test = true
	hostile_mat.render_priority = 12
	hostile_mat.albedo_color = Color(1.0, 0.25, 0.15, alpha)

	var peaceful_mat := StandardMaterial3D.new()
	peaceful_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	peaceful_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	peaceful_mat.no_depth_test = true
	peaceful_mat.render_priority = 12
	peaceful_mat.albedo_color = Color(0.20, 1.0, 0.85, alpha)

	var seen := {}
	for grp in ["event_mobs", "critters", "bosses"]:
		for mob in get_tree().get_nodes_in_group(grp):
			if not is_instance_valid(mob) or seen.has(mob):
				continue
			seen[mob] = true
			if mob.get("is_dead") == true or mob.get("is_defeated") == true:
				continue
			if mob.has_method("set_wallhack_active"):
				continue
			var is_hostile := mob.is_in_group("bosses") or mob.is_in_group("evil_critters")
			var mat := hostile_mat if is_hostile else peaceful_mat
			_override_mob_shapes_recursive(mob, mat)


func _override_mob_shapes_recursive(node: Node, mat: StandardMaterial3D) -> void:
	if node is MeshInstance3D or node is CSGPrimitive3D:
		var geo := node as GeometryInstance3D
		if not geo.has_meta("_wh_saved"):
			geo.set_meta("_wh_saved", true)
			geo.set_meta("_wh_orig_mat", geo.material_override)
			_wallhack_overridden.append(geo)
		geo.material_override = mat
	for child in node.get_children():
		_override_mob_shapes_recursive(child, mat)


func _clear_wallhack_overrides() -> void:
	_wallhack_pulse_active = false
	for geo in _wallhack_overridden:
		if is_instance_valid(geo):
			if geo.has_meta("_wh_orig_mat"):
				geo.material_override = geo.get_meta("_wh_orig_mat")
				geo.remove_meta("_wh_orig_mat")
			else:
				geo.material_override = null
			if geo.has_meta("_wh_saved"):
				geo.remove_meta("_wh_saved")
	_wallhack_overridden.clear()


func _update_machine_hotbar() -> void:
	if not is_instance_valid(_build_hotbar_container):
		return

	var items := _get_hotbar_items()
	for i in range(HOTBAR_GRID_SLOTS):
		if i >= _build_slot_panels.size() or i >= _build_slot_labels.size():
			continue

		var panel = _build_slot_panels[i]
		var lbl = _build_slot_labels[i]
		var is_sel = (i == selected_hotbar_slot)

		var style := StyleBoxFlat.new()
		style.set_border_width_all(0)
		style.set_corner_radius_all(7)
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.30)
		style.shadow_size = 4
		style.shadow_offset = Vector2(0, 2)

		if i < items.size():
			var m = items[i]
			lbl.text = "%d %s\n%s" % [i + 1, m.icon, m.get("short_name", m.name)]
			if is_sel:
				style.bg_color = Color(0.32, 0.23, 0.10, 0.95)
				style.border_width_bottom = 3
				style.border_color = Color(0.98, 0.78, 0.26, 1.0)
				lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.60))
			else:
				style.bg_color = Color(0.11, 0.13, 0.16, 0.86)
				lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.94))
		else:
			lbl.text = "%d" % (i + 1)
			style.bg_color = Color(0.14, 0.16, 0.20, 0.82) if is_sel else Color(0.08, 0.09, 0.12, 0.68)
			if is_sel:
				style.border_width_bottom = 3
				style.border_color = Color(0.85, 0.72, 0.38, 0.75)
			lbl.add_theme_color_override("font_color", Color(0.68, 0.70, 0.74) if is_sel else Color(0.45, 0.48, 0.54))

		panel.add_theme_stylebox_override("panel", style)

	# Update Build indicator slot
	if is_instance_valid(_build_indicator_panel) and is_instance_valid(_build_indicator_lbl):
		var style := StyleBoxFlat.new()
		style.set_border_width_all(0)
		style.set_corner_radius_all(7)
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.30)
		style.shadow_size = 4
		style.shadow_offset = Vector2(0, 2)

		if is_building:
			_build_indicator_lbl.text = "🔨 Place"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(0.38, 1.0, 0.56))
			style.bg_color = Color(0.10, 0.26, 0.14, 0.94)
			style.border_width_bottom = 3
			style.border_color = Color(0.32, 0.92, 0.50, 1.0)
		elif selected_hotbar_slot < items.size():
			_build_indicator_lbl.text = "[C] Build"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
			style.bg_color = Color(0.34, 0.22, 0.09, 0.92)
		else:
			_build_indicator_lbl.text = "[M] Shop"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(0.82, 0.84, 0.88))
			style.bg_color = Color(0.11, 0.13, 0.16, 0.84)

		_build_indicator_panel.add_theme_stylebox_override("panel", style)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(pos: Vector3, rot_y: float, head_x: float) -> void:
	_net_pos = pos
	_net_rot_y = rot_y
	_net_head_x = head_x
