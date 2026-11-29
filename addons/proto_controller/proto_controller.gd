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
# Perk / Mod variables  (set by BuyMenu when player purchases upgrades — 20 Figma Mods)
# ===========================================================================
## Extra score multiplier bonus added per item correctly sorted (HI-VIS VEST)
var extra_mult_per_item: float = 0.0
## Weight multiplier for metal/can items toward quota (CAN CRUSHER)
var metal_weight_multiplier: float = 1.0
## Daily additive multiplier bonus (COMPOST HEAP + ROCKSLIDE RIDER, resets each morning)
var daily_bonus_mult: float = 0.0
## Cumulative bonus patrol seconds per day (THERMOS OF COCOA)
var thermos_cocoa_bonus_sec: float = 0.0
## Passive & active flags for all 20 Figma Mod Cards
var compost_heap_active: bool = false
var magnet_pull_active: bool = false
var headlamp_active: bool = false
var bin_labels_active: bool = false
var piggy_jar_active: bool = false
var safety_net_active: bool = false
var safety_net_used_today: bool = false
var sorting_savant_active: bool = false
var sorted_items_streak_count: int = 0
var landfill_tax_active: bool = false
var metal_detector_active: bool = false
var pitons_pouch_active: bool = false
var pitons_remaining: int = 0
var _piton_has_anchor: bool = false
var _piton_anchor_pos: Vector3 = Vector3.ZERO
var _piton_marker: MeshInstance3D = null
var leaf_blower_active: bool = false
var leaf_blower_cooldown: float = 0.0
var rainbow_run_active: bool = false
var rainbow_recent_types: Array[String] = []
var trash_panda_active: bool = false
var _trash_panda_timer: float = 0.0
var rockslide_rider_active: bool = false
var _rockslide_rider_cd: float = 0.0
var golden_grabber_active: bool = false
var mountain_goat_active: bool = false
var golden_hour_active: bool = false
var _headlamp_light: SpotLight3D = null
var _mod_scan_timer: float = 0.0
## Bonus pickup range added on top of base (MAGNET GLOVES)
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
var _compass_panel: Control = null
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

# Hotbar UI references (Unified Riveted Industrial Machine Dock)
var _build_hotbar_container: Control = null
var _build_slot_panels: Array[Panel] = []
var _build_slot_num_labels: Array[Label] = []
var _build_slot_icons: Array[TextureRect] = []
var _build_slot_labels: Array[Label] = []
var _build_indicator_panel: Panel = null
var _build_indicator_key_lbl: Label = null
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
var _held_orig_scale: Vector3 = Vector3.ONE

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
var _hud_toast_panel: PanelContainer = null
var _hud_toast_icon: TextureRect = null
var _hud_toast_label: Label = null
var _hud_toast_tween: Tween = null
var _action_bar: ProgressBar = null
var _action_bar_style_fill: StyleBoxFlat = null

# First-Person Park Ranger Grabber Claw Viewmodel State
var _viewmodel: Node3D = null
var _is_sprinting_now: bool = false
var _was_on_floor_prev: bool = true
var _prev_fall_speed: float = 0.0
var _current_grab_progress: float = 0.0
var _current_aim_state: int = 0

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
		_ensure_ranger_viewmodel(false)
		return
	check_input_mappings()
	look_rotation.y = rotation.y
	look_rotation.x = head.rotation.x
	pickup_ray.target_position = Vector3(0, 0, -pickup_distance)
	day_start_slop_credit = slop_credit
	add_to_group("player")  # Waterbody script uses this group for water physics
	_ensure_day_night_cycle()
	_setup_hud()
	_ensure_ranger_viewmodel(true)


func _ensure_ranger_viewmodel(is_local: bool) -> void:
	var vm_script = load("res://ranger_viewmodel.gd")
	if vm_script == null:
		return
	if is_local:
		var cam := head.get_node_or_null("Camera3D") as Camera3D
		if cam and _viewmodel == null:
			_viewmodel = vm_script.new()
			cam.add_child(_viewmodel)
			_viewmodel.setup_third_person_ranger(self, true)
	else:
		if _viewmodel == null:
			_viewmodel = vm_script.new()
			add_child(_viewmodel)
			_viewmodel.visible = false
			_viewmodel.setup_third_person_ranger(self, false)


func _input(event: InputEvent) -> void:
	if not _is_local_player():
		return
	var menu_open := is_any_menu_open()
	if not menu_open and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		mouse_captured = true
	# Smooth camera look in _input so moving/clicking never stalls rotation
	if mouse_captured and event is InputEventMouseMotion and not menu_open:
		rotate_look(event.relative)
		if is_instance_valid(_viewmodel) and _viewmodel.has_method("on_mouse_look"):
			_viewmodel.on_mouse_look(event.relative)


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
			elif event.keycode == KEY_F and pitons_pouch_active:
				_plant_piton_anchor()
			elif event.keycode == KEY_V and leaf_blower_active:
				_trigger_leaf_blower()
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
	if is_instance_valid(_viewmodel) and _viewmodel.has_method("update_viewmodel"):
		_viewmodel.aim_state = _current_aim_state
		_viewmodel.grab_progress = _current_grab_progress
		_viewmodel.is_build_mode = is_building
		var flag_out := is_instance_valid(_held_flag_node) and _held_flag_node.visible
		_viewmodel.is_flag_out = flag_out
		_viewmodel.is_grenade_out = (held_object != null)
		var hspd := Vector2(velocity.x, velocity.z).length()
		_viewmodel.update_viewmodel(delta, hspd, is_on_floor(), velocity.y, _is_sprinting_now, menu_open)
	if is_trash_grenade_equipped and is_instance_valid(held_object):
		_position_ready_object()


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
	_process_mod_perks(delta)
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
		_is_sprinting_now = true
	else:
		move_speed = base_speed
		_is_sprinting_now = false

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

	var pre_vel_y := velocity.y
	# Use velocity to actually move
	move_and_slide()

	# Trigger viewmodel landing dip + Safety Net / Pitons Pouch protection on hard falls
	var on_floor_now := is_on_floor()
	if on_floor_now and not _was_on_floor_prev and _prev_fall_speed < -3.5:
		if pitons_pouch_active and _piton_has_anchor and _prev_fall_speed < -13.0:
			global_position = _piton_anchor_pos + Vector3(0.0, 0.35, 0.0)
			velocity = Vector3.ZERO
			_show_feedback("Pitons Pouch caught your fall! Back at cliff anchor.", "pitons_pouch")
		elif safety_net_active and not safety_net_used_today and _prev_fall_speed < -11.0:
			safety_net_used_today = true
			_show_feedback("Safety Net cushioned fall! Streak & bag protected.", "safety_net")
		if is_instance_valid(_viewmodel) and _viewmodel.has_method("trigger_land_bump"):
			_viewmodel.trigger_land_bump(clampf(-_prev_fall_speed / 9.0, 0.4, 1.3))
	_was_on_floor_prev = on_floor_now
	_prev_fall_speed = pre_vel_y if not on_floor_now else 0.0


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

	# Magnetic suction visual into Grabber Claw + jaw-snap recoil punch (exact v1 animation!)
	if is_instance_valid(_viewmodel):
		if object is Node3D and _viewmodel.has_method("play_pickup_suction"):
			_viewmodel.play_pickup_suction((object as Node3D).global_position, id)
		if _viewmodel.has_method("trigger_grab_punch"):
			_viewmodel.trigger_grab_punch()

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
				_current_grab_progress = progress

				# Green progress bar filling up like breaking a block in Minecraft
				_show_action_bar(progress, Color(0.25, 0.95, 0.45, 0.95))

				if progress >= 1.0:
					bag_object(target)
					_reset_pickup_hold()
				return

	# Reset if mouse button released or no longer looking at trash
	if _pickup_hold_timer > 0.0 or _current_grab_progress > 0.0:
		_reset_pickup_hold()


func _reset_pickup_hold() -> void:
	_pickup_hold_timer = 0.0
	_current_grab_progress = 0.0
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
	_held_orig_scale = held_object.scale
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


## Computes combined mesh AABB in root_node's local space (accounting for child node offsets/scales)
func _compute_local_mesh_aabb(root_node: Node3D) -> AABB:
	var result := AABB()
	var has_any := false
	for mi in root_node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var rel_tf := Transform3D.IDENTITY
		var cur: Node = m
		while cur != null and cur != root_node:
			if cur is Node3D:
				rel_tf = (cur as Node3D).transform * rel_tf
			cur = cur.get_parent()
		var a: AABB = rel_tf * m.mesh.get_aabb()
		if not has_any:
			result = a
			has_any = true
		else:
			result = result.merge(a)
	return result


## Positions the equipped grenade in the first-person gloved Ranger hand (bottom-right of view)
func _position_ready_object() -> void:
	if not held_object or not is_instance_valid(held_object):
		return

	held_object.freeze = true
	held_object.collision_layer = 0
	held_object.collision_mask = 0

	var cam := head.get_node_or_null("Camera3D") as Camera3D
	var ref_tf: Transform3D = cam.global_transform if cam != null else head.global_transform
	# Follow the animated gloved throwing hand palm when RangerViewmodel is active!
	var palm_tf := ref_tf
	if is_instance_valid(_viewmodel) and "_throw_hand_pivot" in _viewmodel and is_instance_valid(_viewmodel._throw_hand_pivot):
		palm_tf = (_viewmodel._throw_hand_pivot as Node3D).global_transform
	else:
		palm_tf.origin = ref_tf * Vector3(0.30, -0.32, -0.52)

	# Normalize visual scale gently while cradled in hand so oversized bottles fit cleanly in palm
	var aabb := _compute_local_mesh_aabb(held_object)
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	var hand_scale := _held_orig_scale
	if max_dim > 0.01:
		var world_max := max_dim * maxf(_held_orig_scale.x, maxf(_held_orig_scale.y, _held_orig_scale.z))
		if world_max > 0.28:
			hand_scale = _held_orig_scale * (0.26 / world_max)

	var seated_height := clampf((aabb.size.y * hand_scale.y) * 0.44, 0.055, 0.125)
	var palm_seat: Vector3 = palm_tf.origin + palm_tf.basis.y * seated_height - palm_tf.basis.z * 0.01
	var center_off := aabb.position + aabb.size * 0.5
	var hand_basis := palm_tf.basis.rotated(palm_tf.basis.x, deg_to_rad(10)).rotated(palm_tf.basis.y, deg_to_rad(-18))
	hand_basis = hand_basis.scaled_local(hand_scale)
	# Shift by local mesh center so the item rests squarely inside the cupped gloved palm
	var final_origin := palm_seat - (hand_basis * center_off)
	held_object.global_transform = Transform3D(hand_basis, final_origin)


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
		held_object.remove_collision_exception_with(self)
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

	# Restore full un-sheared world scale before launching!
	if is_trash_grenade_equipped:
		object.global_basis = object.global_basis.orthonormalized().scaled_local(_held_orig_scale)

	# Spawn slightly in front of head so it doesn't collide with player on release
	var spawn_pos: Vector3 = head.global_position - head.global_basis.z * 0.85 + head.global_basis.y * -0.15
	object.global_position = spawn_pos

	object.freeze = false
	object.collision_layer = 1
	object.collision_mask = 1
	object.add_collision_exception_with(self)
	# Re-enable solid player collision cleanly 0.28s after release so thrown trash is never ghosted!
	get_tree().create_timer(0.28).timeout.connect(func():
		if is_instance_valid(object) and is_instance_valid(self):
			object.remove_collision_exception_with(self)
	)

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

		if is_instance_valid(_viewmodel) and _viewmodel.has_method("trigger_throw_punch"):
			_viewmodel.trigger_throw_punch()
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
	_hud_layer.layer = 11
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	# 1. Center Crosshair (with dark contrast halo so it stays sharp over sky & grass)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -15
	crosshair.offset_right = 15
	crosshair.offset_top = -15
	crosshair.offset_bottom = 15
	crosshair.add_theme_font_override("font", UIAssets.get_font("bold"))
	crosshair.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.92))
	crosshair.add_theme_constant_override("outline_size", 3)
	crosshair.add_theme_color_override("font_outline_color", Color(0.06, 0.08, 0.10, 0.80))
	crosshair.add_theme_font_size_override("font_size", 20)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	# 2. Action / Cooldown Bar (sleek industrial bar under crosshair)
	_action_bar = ProgressBar.new()
	_action_bar.set_anchors_preset(Control.PRESET_CENTER)
	_action_bar.offset_left = -58
	_action_bar.offset_right = 58
	_action_bar.offset_top = 18
	_action_bar.offset_bottom = 24
	_action_bar.show_percentage = false
	_action_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_bar.min_value = 0.0
	_action_bar.max_value = 1.0
	_action_bar.value = 0.0
	_action_bar.visible = false

	var ab_bg := StyleBoxFlat.new()
	ab_bg.bg_color = Color(0.06, 0.075, 0.10, 0.88)
	ab_bg.border_color = Color(0.21, 0.25, 0.30, 0.95)
	ab_bg.set_border_width_all(1)
	ab_bg.set_corner_radius_all(1)
	_action_bar.add_theme_stylebox_override("background", ab_bg)

	_action_bar_style_fill = StyleBoxFlat.new()
	_action_bar_style_fill.bg_color = Color(0.27, 0.88, 0.47, 1.0)
	_action_bar_style_fill.set_corner_radius_all(1)
	_action_bar.add_theme_stylebox_override("fill", _action_bar_style_fill)

	root.add_child(_action_bar)

	# 3. Aim Interaction Prompt (centered slim gunmetal plate hugging text cleanly)
	var prompt_center := CenterContainer.new()
	prompt_center.set_anchors_preset(Control.PRESET_CENTER)
	prompt_center.offset_left = -280
	prompt_center.offset_right = 280
	prompt_center.offset_top = 30
	prompt_center.offset_bottom = 62
	prompt_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prompt_center)

	_hud_prompt_label = Label.new()
	_hud_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hud_prompt_label.add_theme_font_override("font", UIAssets.get_font("bold"))
	_hud_prompt_label.add_theme_color_override("font_color", Color(0.38, 0.96, 0.56, 1.0))
	_hud_prompt_label.add_theme_font_size_override("font_size", 12)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.08, 0.10, 0.12, 0.86)
	psb.border_color = Color(0.24, 0.32, 0.36, 0.90)
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(2)
	psb.content_margin_left = 12
	psb.content_margin_right = 12
	psb.content_margin_top = 5
	psb.content_margin_bottom = 5
	_hud_prompt_label.add_theme_stylebox_override("normal", psb)
	_hud_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_prompt_label.visible = false
	prompt_center.add_child(_hud_prompt_label)

	# 4. Riveted Ranger Steel Toast Banner with optional pixel-art card/machine/mod icon
	var toast_center := CenterContainer.new()
	toast_center.set_anchors_preset(Control.PRESET_CENTER)
	toast_center.offset_left = -360
	toast_center.offset_right = 360
	toast_center.offset_top = -78
	toast_center.offset_bottom = -38
	toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_center)

	_hud_toast_panel = PanelContainer.new()
	_hud_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_panel.modulate.a = 0.0
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.08, 0.098, 0.125, 0.90)
	tsb.border_color = Color(0.62, 0.34, 0.12, 0.95)
	tsb.set_border_width_all(2)
	tsb.set_corner_radius_all(3)
	tsb.content_margin_left = 12
	tsb.content_margin_right = 14
	tsb.content_margin_top = 5
	tsb.content_margin_bottom = 5
	_hud_toast_panel.add_theme_stylebox_override("panel", tsb)
	toast_center.add_child(_hud_toast_panel)

	var toast_hbox := HBoxContainer.new()
	toast_hbox.add_theme_constant_override("separation", 8)
	toast_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	toast_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_panel.add_child(toast_hbox)

	_hud_toast_icon = TextureRect.new()
	_hud_toast_icon.custom_minimum_size = Vector2(24, 24)
	_hud_toast_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hud_toast_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_hud_toast_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hud_toast_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_icon.visible = false
	toast_hbox.add_child(_hud_toast_icon)

	_hud_toast_label = Label.new()
	_hud_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hud_toast_label.add_theme_font_override("font", UIAssets.get_font("extrabold"))
	_hud_toast_label.add_theme_color_override("font_color", Color(1.0, 0.87, 0.34, 1.0))
	_hud_toast_label.add_theme_constant_override("outline_size", 2)
	_hud_toast_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.85))
	_hud_toast_label.add_theme_font_size_override("font_size", 13)
	_hud_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_label.modulate.a = 0.0
	toast_hbox.add_child(_hud_toast_label)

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
	if is_instance_valid(_viewmodel) and _viewmodel.has_method("sync_ranger_gear"):
		_viewmodel.sync_ranger_gear(total_items_in_bag, max_bag_capacity if max_bag_capacity > 0 else 12, "hivis_vest" in owned_perks)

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


func _show_feedback(msg: String, icon_id: String = "") -> void:
	if not is_instance_valid(_hud_toast_label):
		return
	_hud_toast_label.text = msg
	_hud_toast_label.modulate.a = 1.0
	if is_instance_valid(_hud_toast_icon):
		var icon_tex: Texture2D = UIAssets.get_perk_icon(icon_id) if icon_id != "" else null
		_hud_toast_icon.texture = icon_tex
		_hud_toast_icon.visible = (icon_tex != null)
	if is_instance_valid(_hud_toast_panel):
		_hud_toast_panel.modulate.a = 1.0
	if _hud_toast_tween and _hud_toast_tween.is_valid():
		_hud_toast_tween.kill()
	_hud_toast_tween = create_tween()
	if is_instance_valid(_hud_toast_panel):
		_hud_toast_tween.tween_property(_hud_toast_panel, "modulate:a", 0.0, 0.9).set_delay(0.85)
		_hud_toast_tween.parallel().tween_property(_hud_toast_label, "modulate:a", 0.0, 0.9).set_delay(0.85)
	else:
		_hud_toast_tween.tween_property(_hud_toast_label, "modulate:a", 0.0, 0.9).set_delay(0.85)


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
			if max_bag_capacity > 0 and total_items_in_bag >= max_bag_capacity:
				_current_aim_state = 3
				_set_aim_prompt("🎒 Trash Bag Full (%d/%d)! Sell at NPC [E]" % [total_items_in_bag, max_bag_capacity], Color(1.0, 0.42, 0.30, 0.98))
			else:
				_current_aim_state = 1
				_set_aim_prompt("[Hold L-Click] Bag %s (%.1fkg)" % [item_name, item_wt], Color(0.35, 1.0, 0.55, 0.95))
			return
		elif target is RigidBody3D and not held_object:
			_current_aim_state = 2
			_set_aim_prompt("[L-Click] Pick Up", Color(0.35, 1.0, 0.55, 0.95))
			return

	# Headlamp passive auto-identify: detects closest trash within 5m even without dead-center aim
	if headlamp_active and not held_object:
		var best_t: Node3D = null
		var best_d := 5.0
		var cam_fwd := -head.global_basis.z.normalized()
		for cand in _find_nearby_trash_bodies(5.0):
			var to_c := cand.global_position - head.global_position
			var d := to_c.length()
			if d < best_d and d > 0.15 and cam_fwd.dot(to_c / d) > 0.45:
				best_d = d
				best_t = cand
		if best_t != null:
			var t_name: String = str(best_t.get("item_id")).capitalize() if "item_id" in best_t else best_t.name
			var t_wt: float = _get_object_weight(best_t)
			_current_aim_state = 1
			_set_aim_prompt("HEADLAMP: %s (%.1fkg | %.1fm)" % [t_name, t_wt, best_d], Color(0.98, 0.90, 0.42, 0.96))
			return

	_current_aim_state = 0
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
		_show_feedback("Piggy Jar: +%.0f SC interest!" % interest, "piggy_jar")

	day_start_slop_credit = slop_credit
	daily_items_bagged = 0
	daily_sc_earned = 0.0
	daily_bonus_mult = 0.0
	safety_net_used_today = false
	if pitons_pouch_active:
		pitons_remaining = 2
	_piton_has_anchor = false
	if is_instance_valid(_piton_marker):
		_piton_marker.queue_free()
		_piton_marker = null
	rainbow_recent_types.clear()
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
	daily_bonus_mult = 0.0
	thermos_cocoa_bonus_sec = 0.0
	compost_heap_active = false
	magnet_pull_active = false
	headlamp_active = false
	bin_labels_active = false
	piggy_jar_active = false
	safety_net_active = false
	safety_net_used_today = false
	sorting_savant_active = false
	sorted_items_streak_count = 0
	landfill_tax_active = false
	metal_detector_active = false
	pitons_pouch_active = false
	pitons_remaining = 0
	_piton_has_anchor = false
	if is_instance_valid(_piton_marker):
		_piton_marker.queue_free()
		_piton_marker = null
	leaf_blower_active = false
	leaf_blower_cooldown = 0.0
	rainbow_run_active = false
	rainbow_recent_types.clear()
	trash_panda_active = false
	_trash_panda_timer = 0.0
	rockslide_rider_active = false
	_rockslide_rider_cd = 0.0
	golden_grabber_active = false
	_apply_golden_grabber_visual(false)
	mountain_goat_active = false
	golden_hour_active = false
	if is_instance_valid(_headlamp_light):
		_headlamp_light.queue_free()
		_headlamp_light = null
	pickup_range_bonus = 0.0
	pickup_distance = 5.0
	base_speed = 7.0
	sprint_speed = 10.0
	jump_velocity = 4.5
	floor_max_angle = deg_to_rad(45.0)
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


## Toggle the Quota / Quest selection menu open / closed (ONLY allowed before shift starts — locked silently mid-shift!)
func toggle_quota_menu() -> void:
	if is_building:
		cancel_build_mode()
	var dnc = get_tree().get_first_node_in_group("day_night_cycle")
	if dnc and "quota_menu" in dnc and is_instance_valid(dnc.quota_menu) and not dnc.quota_menu.is_queued_for_deletion() and dnc.quota_menu.visible:
		return
	if is_instance_valid(quota_menu_instance) and not quota_menu_instance.is_queued_for_deletion():
		quota_menu_instance.queue_free()
		quota_menu_instance = null
		capture_mouse()
		return
	# Silent lock once shift has begun: contracts can only be selected at the start of the day!
	if dnc and not dnc.is_waiting_for_day_start:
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
	_show_feedback("[%s] Selected: %s%s" % [display_slot, m.name, owned_status], str(m.id))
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
		_show_feedback("Locked: %s not owned! Press [M] to buy." % m.name, str(m.id))
		return

	# Clear held object / grenade
	if is_trash_grenade_equipped:
		holster_equipped_grenade()
	if held_object:
		drop_object()

	is_building = true
	_create_build_preview()
	_update_machine_hotbar()
	_show_feedback("Build Mode: %s | Aim at floor & press [C] or [L-Click]" % m.name, str(m.id))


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
		_show_feedback("Relocated %s!" % m.name, mid)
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
				_show_feedback("Built %s!" % m.name, mid)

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
	# Unified Riveted Industrial Machine Dock (560x76, flush above 560x22 Keybind Rail -> bottom y=700!)
	_build_hotbar_container = Control.new()
	_build_hotbar_container.name = "MachineDock"
	_build_hotbar_container.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_build_hotbar_container.offset_left = -280.0
	_build_hotbar_container.offset_right = 280.0
	_build_hotbar_container.offset_top = -124.0
	_build_hotbar_container.offset_bottom = -48.0
	_build_hotbar_container.custom_minimum_size = Vector2(560, 76)
	_build_hotbar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_build_hotbar_container)

	var dock_bg := UIAssets.create_texture_rect("res://UI/01_hud/hud_machine_dock_bg.png")
	dock_bg.position = Vector2.ZERO
	dock_bg.size = Vector2(560, 76)
	dock_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_hotbar_container.add_child(dock_bg)

	_build_slot_panels.clear()
	_build_slot_num_labels.clear()
	_build_slot_icons.clear()
	_build_slot_labels.clear()

	# 6 precision bays snapped inside hud_machine_dock_bg.png cutouts (x = 22 + i * 68, y = 13, 62x50)
	for i in range(HOTBAR_GRID_SLOTS):
		var panel := Panel.new()
		panel.position = Vector2(22.0 + float(i) * 68.0, 13.0)
		panel.size = Vector2(62, 50)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var num_lbl := Label.new()
		num_lbl.position = Vector2(5, 1)
		num_lbl.size = Vector2(18, 14)
		num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		num_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		num_lbl.add_theme_font_override("font", UIAssets.get_font("black"))
		num_lbl.add_theme_font_size_override("font_size", 10)
		num_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(num_lbl)

		var icon_rect := TextureRect.new()
		icon_rect.position = Vector2(15, 3)
		icon_rect.size = Vector2(32, 30)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.visible = false
		panel.add_child(icon_rect)

		var lbl := Label.new()
		lbl.position = Vector2(0, 34)
		lbl.size = Vector2(62, 14)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_override("font", UIAssets.get_font("extrabold"))
		lbl.add_theme_font_size_override("font_size", 9)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(lbl)

		_build_hotbar_container.add_child(panel)
		_build_slot_panels.append(panel)
		_build_slot_num_labels.append(num_lbl)
		_build_slot_icons.append(icon_rect)
		_build_slot_labels.append(lbl)

	# Integrated Right-Side Action Trigger Plate (x = 440, y = 13, 100x50)
	_build_indicator_panel = Panel.new()
	_build_indicator_panel.position = Vector2(440, 13)
	_build_indicator_panel.size = Vector2(100, 50)
	_build_indicator_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_hotbar_container.add_child(_build_indicator_panel)

	var key_pill := PanelContainer.new()
	key_pill.position = Vector2(26, 6)
	key_pill.size = Vector2(48, 17)
	key_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ksb := StyleBoxFlat.new()
	ksb.bg_color = Color(0.16, 0.10, 0.04, 0.86)
	ksb.set_corner_radius_all(2)
	key_pill.add_theme_stylebox_override("panel", ksb)
	_build_indicator_panel.add_child(key_pill)

	_build_indicator_key_lbl = Label.new()
	_build_indicator_key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_indicator_key_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_build_indicator_key_lbl.add_theme_font_override("font", UIAssets.get_font("black"))
	_build_indicator_key_lbl.add_theme_font_size_override("font_size", 10)
	_build_indicator_key_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_pill.add_child(_build_indicator_key_lbl)

	_build_indicator_lbl = Label.new()
	_build_indicator_lbl.position = Vector2(0, 26)
	_build_indicator_lbl.size = Vector2(100, 20)
	_build_indicator_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_indicator_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_build_indicator_lbl.add_theme_font_override("font", UIAssets.get_font("black"))
	_build_indicator_lbl.add_theme_font_size_override("font_size", 12)
	_build_indicator_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_indicator_panel.add_child(_build_indicator_lbl)

	# Unified Riveted Compass Scanner Plate (264x25, cleanly below Event Banner / End Day Tab)
	_compass_panel = Control.new()
	_compass_panel.name = "CompassPlate"
	_compass_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_panel.offset_left = -132
	_compass_panel.offset_right = 132
	_compass_panel.offset_top = 185
	_compass_panel.offset_bottom = 210
	_compass_panel.custom_minimum_size = Vector2(264, 25)
	_compass_panel.visible = false
	_compass_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_compass_panel)

	var comp_bg := UIAssets.create_texture_rect("res://UI/01_hud/hud_compass_bg.png")
	comp_bg.position = Vector2.ZERO
	comp_bg.size = Vector2(264, 25)
	comp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.add_child(comp_bg)

	var comp_dial := TextureRect.new()
	comp_dial.texture = UIAssets.get_perk_icon("critter_compass")
	comp_dial.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	comp_dial.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	comp_dial.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	comp_dial.position = Vector2(15, 3)
	comp_dial.size = Vector2(19, 19)
	comp_dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.add_child(comp_dial)

	_compass_label = Label.new()
	_compass_label.position = Vector2(38, 1)
	_compass_label.size = Vector2(210, 23)
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_override("font", UIAssets.get_font("extrabold"))
	_compass_label.add_theme_font_size_override("font_size", 11)
	_compass_label.add_theme_color_override("font_color", Color(0.48, 0.94, 0.99))
	_compass_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.add_child(_compass_label)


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
	_show_feedback("Ranger Flag added! Climb to the Summit Peak and plant it!", "summit_flag")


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
			_show_feedback("Ranger Flag in hand! Climb to the Summit Peak and press [E] to plant!", "summit_flag")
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
	if not is_instance_valid(_compass_panel) or not is_instance_valid(_compass_label):
		return

	# Always guide toward an active, unplanted Expedition Summit Peak
	var target_peak: Node3D = null
	for p in get_tree().get_nodes_in_group("summit_peak"):
		if p is Node3D and is_instance_valid(p) and bool(p.get("is_expedition_active")) and not bool(p.get("is_flag_planted")):
			target_peak = p
			break

	var compass_owned := has_compass or ("critter_compass" in owned_machines)
	if target_peak == null and not compass_owned:
		_compass_panel.visible = false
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

	if not _compass_panel.visible:
		_compass_panel.visible = true
	# Dynamically clear EventHUDPanel when an event banner is visible
	var ev_visible := is_instance_valid(game_hud) and is_instance_valid(game_hud.event_panel) and game_hud.event_panel.visible
	var compass_top := 113
	if ev_visible:
		var panel_bottom := int(ceil(game_hud.event_panel.global_position.y + game_hud.event_panel.size.y))
		compass_top = maxi(184, panel_bottom + 7) if panel_bottom > 120 else 185
	if _compass_panel.offset_top != compass_top:
		_compass_panel.offset_top = compass_top
		_compass_panel.offset_bottom = compass_top + 25
	if target_node == null:
		var idle_txt := "SCANNER: No active mob"
		var idle_col := Color(0.62, 0.70, 0.78)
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
	var arrow := "↑ AHEAD"
	if dot_f > 0.65:
		arrow = "↑ AHEAD"
	elif dot_f < -0.65:
		arrow = "↓ BEHIND"
	elif dot_r > 0.35:
		arrow = "↗ RIGHT" if dot_f > 0.0 else "↘ BACK-R"
	elif dot_r < -0.35:
		arrow = "↖ LEFT" if dot_f > 0.0 else "↙ BACK-L"

	var next_c_txt := ("PEAK: %dm  |  %s" if is_peak_target else "SCANNER: %dm  |  %s") % [int(round(best_dist)), arrow]
	var next_c_col := Color(0.98, 0.88, 0.42) if is_peak_target else Color(0.48, 0.94, 0.99)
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


func _get_machine_icon_tex(mid: String) -> Texture2D:
	var pixel_tex := UIAssets.get_perk_icon(mid)
	if pixel_tex != null:
		return pixel_tex
	match mid:
		"composter":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_composter.png")
		"metal_crusher":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_crusher.png")
		"plastic_burner":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_burner.png")
		"trap_hostile":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_trap_hostile.png")
		"trap_peaceful":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_trap_peaceful.png")
		"summit_flag":
			return UIAssets.get_tex("res://UI/01_hud/icon_mach_flag.png")
	return UIAssets.get_tex("res://UI/01_hud/icon_mach_crusher.png")


func _update_machine_hotbar() -> void:
	if not is_instance_valid(_build_hotbar_container):
		return

	var items := _get_hotbar_items()
	for i in range(HOTBAR_GRID_SLOTS):
		if i >= _build_slot_panels.size() or i >= _build_slot_labels.size():
			continue

		var panel: Panel = _build_slot_panels[i]
		var num_lbl: Label = _build_slot_num_labels[i]
		var icon_rect: TextureRect = _build_slot_icons[i]
		var lbl: Label = _build_slot_labels[i]
		var is_sel := (i == selected_hotbar_slot)

		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(2)

		if i < items.size():
			var m: Dictionary = items[i]
			var short_txt := str(m.get("short_name", m.name)).to_upper()
			num_lbl.text = "%d" % (i + 1)
			num_lbl.position = Vector2(4, 1)
			num_lbl.size = Vector2(16, 13)
			num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			num_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			num_lbl.add_theme_font_size_override("font_size", 9)

			icon_rect.texture = _get_machine_icon_tex(str(m.id))
			icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			icon_rect.visible = (icon_rect.texture != null)
			lbl.text = short_txt
			lbl.visible = true

			if is_sel:
				style.bg_color = Color(0.24, 0.165, 0.07, 0.96)
				style.set_border_width_all(1)
				style.border_width_bottom = 3
				style.border_color = Color(0.95, 0.70, 0.19, 1.0)
				num_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.49))
				lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.76))
			else:
				style.bg_color = Color(0.067, 0.082, 0.102, 0.95)
				style.set_border_width_all(1)
				style.border_color = Color(0.17, 0.20, 0.24, 1.0)
				num_lbl.add_theme_color_override("font_color", Color(0.60, 0.65, 0.71))
				lbl.add_theme_color_override("font_color", Color(0.80, 0.83, 0.87))
		else:
			icon_rect.texture = null
			icon_rect.visible = false
			lbl.text = ""
			lbl.visible = false

			num_lbl.text = "%d" % (i + 1)
			num_lbl.position = Vector2(0, 0)
			num_lbl.size = Vector2(62, 50)
			num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			num_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			num_lbl.add_theme_font_size_override("font_size", 12)

			style.bg_color = Color(0.08, 0.095, 0.115, 0.92) if is_sel else Color(0.043, 0.051, 0.063, 0.92)
			style.set_border_width_all(1)
			if is_sel:
				style.border_width_bottom = 3
				style.border_color = Color(0.85, 0.66, 0.24, 0.85)
				num_lbl.add_theme_color_override("font_color", Color(0.76, 0.80, 0.86))
			else:
				style.border_color = Color(0.13, 0.16, 0.19, 1.0)
				num_lbl.add_theme_color_override("font_color", Color(0.28, 0.31, 0.36))

		panel.add_theme_stylebox_override("panel", style)

	# Update integrated right-side Action Trigger Plate (matching Streak Counter brass plate!)
	if is_instance_valid(_build_indicator_panel) and is_instance_valid(_build_indicator_lbl):
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(2)
		style.set_border_width_all(2)

		if is_building:
			if is_instance_valid(_build_indicator_key_lbl):
				_build_indicator_key_lbl.text = "[LMB]"
				_build_indicator_key_lbl.add_theme_color_override("font_color", Color(0.62, 1.0, 0.74))
			_build_indicator_lbl.text = "PLACE"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(0.07, 0.16, 0.09))
			style.bg_color = Color(0.24, 0.78, 0.42, 1.0)
			style.border_color = Color(0.10, 0.40, 0.20, 1.0)
		elif selected_hotbar_slot < items.size():
			if is_instance_valid(_build_indicator_key_lbl):
				_build_indicator_key_lbl.text = "[C]"
				_build_indicator_key_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.49))
			_build_indicator_lbl.text = "BUILD"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(0.13, 0.08, 0.03))
			style.bg_color = Color(0.86, 0.56, 0.11, 1.0)
			style.border_color = Color(0.46, 0.26, 0.04, 1.0)
		else:
			if is_instance_valid(_build_indicator_key_lbl):
				_build_indicator_key_lbl.text = "[M]"
				_build_indicator_key_lbl.add_theme_color_override("font_color", Color(0.95, 0.74, 0.30))
			_build_indicator_lbl.text = "SHOP"
			_build_indicator_lbl.add_theme_color_override("font_color", Color(0.85, 0.89, 0.94))
			style.bg_color = Color(0.16, 0.19, 0.23, 0.98)
			style.border_color = Color(0.32, 0.37, 0.43, 1.0)

		_build_indicator_panel.add_theme_stylebox_override("panel", style)


# ===========================================================================
# 20 Figma Mod Card Runtime Mechanics
# ===========================================================================

func _find_nearby_trash_bodies(radius: float) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	var r2 := radius * radius
	var seen := {}
	for grp in ["trash", "collectible", "compacted"]:
		for n in get_tree().get_nodes_in_group(grp):
			if n is RigidBody3D and is_instance_valid(n) and not n.is_queued_for_deletion() and n != held_object and not seen.has(n):
				seen[n] = true
				if n.global_position.distance_squared_to(global_position) <= r2:
					out.append(n)
	if out.is_empty():
		var space := get_world_3d().direct_space_state
		if space:
			var sp := SphereShape3D.new()
			sp.radius = radius
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = sp
			q.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, 0.8, 0.0))
			q.exclude = [get_rid()]
			for hit in space.intersect_shape(q, 24):
				var col = hit.get("collider")
				if col is RigidBody3D and is_trash_object(col) and col != held_object and not seen.has(col):
					seen[col] = true
					out.append(col)
	return out


func _process_mod_perks(delta: float) -> void:
	if leaf_blower_cooldown > 0.0:
		leaf_blower_cooldown = maxf(0.0, leaf_blower_cooldown - delta)
	if _rockslide_rider_cd > 0.0:
		_rockslide_rider_cd = maxf(0.0, _rockslide_rider_cd - delta)

	# 1. Magnet Gloves: gently pull loose trash within 1.5m toward the Grabber Claw
	if magnet_pull_active and not held_object:
		var pull_target := head.global_position + (-head.global_basis.z * 0.9) + Vector3(0.0, -0.25, 0.0)
		for body in _find_nearby_trash_bodies(1.65):
			if not body.freeze:
				var dir := pull_target - body.global_position
				var dist := dir.length()
				if dist > 0.25:
					body.apply_central_force((dir / dist) * 14.0 * body.mass)

	# 2. Rockslide Rider: award +0.5 daily Mult when surfing steep downhill slopes fast
	if rockslide_rider_active and _rockslide_rider_cd <= 0.0 and is_on_floor():
		var fn := get_floor_normal()
		var slope_deg := rad_to_deg(acos(clampf(fn.dot(Vector3.UP), -1.0, 1.0)))
		var horiz_spd := Vector2(velocity.x, velocity.z).length()
		if slope_deg >= 20.0 and horiz_spd >= base_speed * 0.85:
			_rockslide_rider_cd = 8.0
			daily_bonus_mult += 0.5
			if is_instance_valid(game_hud):
				game_hud.update_streak(game_hud.current_streak)
			_show_feedback("Rockslide Rider! +0.5 Mult bonus (×%.1f)" % (game_hud.current_mult if is_instance_valid(game_hud) else 1.5), "rockslide_rider")

	# 3. Trash Panda Pal: auto-collect 1 nearby trash item every 6 seconds
	if trash_panda_active:
		_trash_panda_timer += delta
		if _trash_panda_timer >= 6.0:
			_trash_panda_timer = 0.0
			if max_bag_capacity <= 0 or total_items_in_bag < max_bag_capacity:
				var nearby := _find_nearby_trash_bodies(10.0)
				if not nearby.is_empty():
					var best: RigidBody3D = nearby[0]
					var best_d := best.global_position.distance_squared_to(global_position)
					for b in nearby:
						var d := b.global_position.distance_squared_to(global_position)
						if d < best_d:
							best_d = d
							best = b
					bag_object(best)
					_show_feedback("Trash Panda Pal collected 1 trash for you!", "trash_panda_pal")

	# 4. Metal Detector: highlight metal trash within 8m every 0.35s
	if metal_detector_active:
		_mod_scan_timer += delta
		if _mod_scan_timer >= 0.35:
			_mod_scan_timer = 0.0
			for body in _find_nearby_trash_bodies(8.0):
				var id_l: String = (str(body.get("item_id")) if "item_id" in body else str(body.name)).to_lower()
				if id_l.contains("can") or id_l.contains("metal") or id_l.contains("kaleng") or id_l.contains("tin"):
					for mi in body.find_children("*", "MeshInstance3D", true, false):
						if mi is MeshInstance3D and not mi.has_meta("_md_glow"):
							mi.set_meta("_md_glow", true)
							var mat := StandardMaterial3D.new()
							mat.albedo_color = Color(0.98, 0.84, 0.32, 0.45)
							mat.emission_enabled = true
							mat.emission = Color(1.0, 0.82, 0.25)
							mat.emission_energy_multiplier = 1.6
							mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							mat.no_depth_test = true
							mi.material_overlay = mat


func _enable_headlamp() -> void:
	if is_instance_valid(_headlamp_light) or not is_instance_valid(head):
		return
	_headlamp_light = SpotLight3D.new()
	_headlamp_light.name = "RangerHeadlamp"
	_headlamp_light.position = Vector3(0.0, 0.08, -0.15)
	_headlamp_light.light_color = Color(1.0, 0.94, 0.78)
	_headlamp_light.light_energy = 1.8
	_headlamp_light.spot_range = 16.0
	_headlamp_light.spot_angle = 36.0
	head.add_child(_headlamp_light)


func _apply_golden_grabber_visual(enabled: bool = true) -> void:
	if not is_instance_valid(_viewmodel):
		return
	var gold_mat: StandardMaterial3D = null
	if enabled:
		gold_mat = StandardMaterial3D.new()
		gold_mat.albedo_color = Color(0.99, 0.80, 0.20)
		gold_mat.metallic = 0.85
		gold_mat.roughness = 0.22
		gold_mat.emission_enabled = true
		gold_mat.emission = Color(0.65, 0.45, 0.06)
		gold_mat.emission_energy_multiplier = 0.28
	for target_name in ["GrabberBoom", "GrabberCollar", "JawLeft", "JawRight"]:
		var node := _viewmodel.find_child(target_name, true, false)
		if node is MeshInstance3D:
			if enabled:
				if not node.has_meta("_orig_mat"):
					node.set_meta("_orig_mat", node.material_override)
				node.material_override = gold_mat
			elif node.has_meta("_orig_mat"):
				node.material_override = node.get_meta("_orig_mat")
		elif node != null:
			for ch in node.get_children():
				if ch is MeshInstance3D:
					if enabled:
						if not ch.has_meta("_orig_mat"):
							ch.set_meta("_orig_mat", ch.material_override)
						ch.material_override = gold_mat
					elif ch.has_meta("_orig_mat"):
						ch.material_override = ch.get_meta("_orig_mat")


func _plant_piton_anchor() -> void:
	if pitons_remaining <= 0:
		_show_feedback("No cliff pitons left today (resets tomorrow)!", "pitons_pouch")
		return
	pitons_remaining -= 1
	_piton_has_anchor = true
	_piton_anchor_pos = global_position
	if is_instance_valid(_piton_marker):
		_piton_marker.queue_free()
	_piton_marker = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.06
	cyl.bottom_radius = 0.02
	cyl.height = 0.42
	_piton_marker.mesh = cyl
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.96, 0.72, 0.18)
	pm.emission_enabled = true
	pm.emission = Color(0.96, 0.65, 0.12)
	pm.emission_energy_multiplier = 0.9
	_piton_marker.material_override = pm
	get_tree().current_scene.add_child(_piton_marker)
	_piton_marker.global_position = _piton_anchor_pos + Vector3(0.0, 0.21, 0.0)
	_show_feedback("Cliff Piton anchored! (%d left today)" % pitons_remaining, "pitons_pouch")


func _trigger_leaf_blower() -> void:
	if leaf_blower_cooldown > 0.0:
		_show_feedback("Leaf Blower recharging (%.0fs)..." % ceilf(leaf_blower_cooldown), "leaf_blower")
		return
	leaf_blower_cooldown = 20.0
	var fwd := -head.global_basis.z.normalized()
	var blown := 0
	for body in _find_nearby_trash_bodies(10.0):
		var to_b := body.global_position - head.global_position
		if to_b.length() > 0.1 and fwd.dot(to_b.normalized()) > 0.35:
			body.freeze = false
			body.apply_central_impulse((fwd + Vector3(0.0, 0.35, 0.0)).normalized() * 11.0 * body.mass)
			blown += 1
	_show_feedback("Leaf Blower gust fired! (%d trash pushed | CD 20s)" % blown, "leaf_blower")


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(pos: Vector3, rot_y: float, head_x: float) -> void:
	_net_pos = pos
	_net_rot_y = rot_y
	_net_head_x = head_x
