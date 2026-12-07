
extends Node2D
class_name SpawnZone

const ENEMY_SCENE: PackedScene = preload("res://scenes/world/characters/enemy.tscn")
const POSITION_ATTEMPTS := 5

@export var config: SpawnZoneConfig

@onready var spawn_timer: Timer = $SpawnTimer

var _wander_areas: Array[WanderSpawnArea] = []
var _patrol_routes: Array[PatrolSpawnRoute] = []
var _guard_posts: Array[GuardSpawnPost] = []

var _location_id: String = ""
var _enemy_sources: Dictionary = {}

var _enemies: Array[Enemy] = []
var _initialized := false
var _active := false
var _remaining_time := 0.0
var _player: Node2D

signal enemy_combat_initiated(enemy: Enemy)


func _ready() -> void:
	spawn_timer.one_shot = true
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	
	_collect_sources(self)

	if config == null:
		push_error("SpawnZone: Missing configuration Resource.")
		return

	if not config.validate_config():
		push_error("SpawnZone '%s': Invalid configuration." % config.zone_id)
	
	_validate_sources()


# --------------------------------------------------
# PUBLIC API
# --------------------------------------------------

func initialize() -> void:
	if _initialized:
		return

	if config == null or not config.validate_config():
		return

	_initialized = true
	var saved_slots := WorldManager.get_spawn_zone_slots(_location_id, config.zone_id)

	if saved_slots.is_empty():
		# First visit: create the initial population.
		_spawn_batch(config.initial_spawn_count)
	else:
		# Returning visit: restore the previously saved population.
		_restore_saved_slots(saved_slots)

	if get_available_capacity() > 0:
		_schedule_replenishment()


func set_player(player: Node2D) -> void:
	_player = player


func set_location(value: String) -> void:
	_location_id = value


func activate() -> void:
	if _active:
		return

	_active = true

	for enemy in _get_living_enemies():
		enemy.set_world_active(true)

	if not _initialized:
		initialize()
		return

	if get_available_capacity() > 0:
		_schedule_replenishment()


func deactivate() -> void:
	if not _active:
		return

	_active = false

	if spawn_timer.time_left > 0.0:
		_remaining_time = spawn_timer.time_left
	else:
		_remaining_time = config.spawn_interval

	spawn_timer.stop()

	for enemy in _get_living_enemies():
		enemy.set_world_active(false)


func get_alive_count() -> int:
	return _get_living_enemies().size()


func get_available_capacity() -> int:
	if config == null:
		return 0

	return maxi(0, config.max_alive - get_alive_count())


func get_is_initialized() -> bool:
	return _initialized


func is_active() -> bool:
	return _active


# --------------------------------------------------
# SPAWN SOURCE
# --------------------------------------------------

func _collect_sources(node: Node) -> void:
	for child in node.get_children():
		if child is WanderSpawnArea:
			_wander_areas.append(child as WanderSpawnArea)
		elif child is PatrolSpawnRoute:
			var route := child as PatrolSpawnRoute
			if route.is_valid():
				_patrol_routes.append(route)
			else:
				push_warning("SpawnZone: route '%s' needs at least 2 points." % route.name)
		elif child is GuardSpawnPost:
			_guard_posts.append(child as GuardSpawnPost)
		_collect_sources(child)


func _validate_sources() -> void:
	var total_capacity := 0
	for behavior in [Enemy.Behavior.WANDER, Enemy.Behavior.PATROL, Enemy.Behavior.GUARD]:
		for source in _get_sources(behavior):
			total_capacity += _get_source_capacity(source)
	
	for entry in config.enemy_pool:
		if entry != null and _get_sources(entry.behavior).is_empty():
			push_warning("SpawnZone '%s': pool has a %s entry but the zone has no matching source." \
					% [config.zone_id, Enemy.Behavior.keys()[entry.behavior]])
	
	if config.max_alive > total_capacity:
		push_warning("SpawnZone '%s': max_alive (%d) exceeds total source capacity (%d)." \
				% [config.zone_id, config.max_alive, total_capacity])


func _get_sources(behavior: Enemy.Behavior) -> Array:
	match behavior:
		Enemy.Behavior.WANDER: return _wander_areas
		Enemy.Behavior.PATROL: return _patrol_routes
		Enemy.Behavior.GUARD: return _guard_posts
	return []


func _get_source_capacity(source: Node) -> int:
	if source is WanderSpawnArea:
		return (source as WanderSpawnArea).max_enemies
	if source is PatrolSpawnRoute:
		return (source as PatrolSpawnRoute).max_enemies
	return GuardSpawnPost.MAX_ENEMIES


func _get_source_occupancy(source: Node) -> int:
	var count := 0
	for enemy in _get_living_enemies():
		if _enemy_sources.get(enemy) == source:
			count += 1
	return count


func _has_free_source(behavior: Enemy.Behavior) -> bool:
	for source in _get_sources(behavior):
		if _get_source_occupancy(source) < _get_source_capacity(source):
			return true
	return false


# --------------------------------------------------
# INITIAL AND REPLENISHMENT SPAWNING
# --------------------------------------------------

func _spawn_batch(requested_count: int) -> int:
	if requested_count <= 0:
		return 0

	var available := get_available_capacity()
	var spawn_count := mini(requested_count, available)
	var spawned := 0

	for i in range(spawn_count):
		var entry := _select_enemy_entry()
		if entry == null:
			break

		var location := _pick_spawn_location(entry.behavior)
		if location.is_empty():
			break
		
		var slot_index := _get_available_slot_index()
		if slot_index < 0:
			break
		
		if _spawn_enemy(entry, location["source"], location["position"], slot_index):
			spawned += 1

	return spawned


func _spawn_enemy(entry: SpawnEntry, source: Node, spawn_pos: Vector2, slot_index: int) -> bool:
	var enemy := ENEMY_SCENE.instantiate() as Enemy

	if enemy == null:
		push_error("SpawnZone: Failed to instantiate Enemy.")
		return false

	# Set exported/runtime configuration before adding the node.
	# Enemy._ready() uses its initial position as its origin.
	if entry.encounter != null:
		enemy.encounter = entry.encounter
		enemy.monster_id = entry.encounter.get_lead_monster_id()
	else:
		enemy.monster_id = entry.monster_id
	enemy.behavior = entry.behavior
	enemy.patrol_speed = entry.patrol_speed
	enemy.patrol_range = entry.patrol_range
	enemy.idle_wait_time = entry.idle_wait_time
	
	if entry.behavior == Enemy.Behavior.WANDER and source is WanderSpawnArea:
		enemy.wander_area = source as WanderSpawnArea
	
	elif entry.behavior == Enemy.Behavior.PATROL and source is PatrolSpawnRoute:
		var route := source as PatrolSpawnRoute
		enemy.patrol_route = route
		enemy.patrol_waypoints = route.get_waypoints()
		
		var closest_index := 0
		var closest_distance := INF
		for i in range(enemy.patrol_waypoints.size()):
			var distance := spawn_pos.distance_squared_to(enemy.patrol_waypoints[i])
			if distance < closest_distance:
				closest_distance = distance
				closest_index = i
		
		enemy.patrol_waypoint_index = closest_index
		
		if not route.loop:
			enemy.patrol_direction = -1 if randf() < 0.5 else 1
	
	enemy.combat_initiated.connect(_on_enemy_combat_initiated)

	# Dynamic identity is separate from fixed SpawnPoint identity.
	enemy.spawn_zone_id = config.zone_id
	enemy.spawn_slot_index = slot_index
	enemy.spawn_instance_id = StringName("%s:%s:%d" % [_location_id, config.zone_id, slot_index])

	# Spawn beside this node in the world/Y-sort parent.
	var world_parent := get_parent() as Node2D

	if world_parent == null:
		enemy.queue_free()
		push_error("SpawnZone: No Node2D world parent available.")
		return false

	enemy.position = world_parent.to_local(spawn_pos)
	world_parent.add_child.call_deferred(enemy)

	_enemies.append(enemy)
	_enemy_sources[enemy] = source

	WorldManager.set_spawn_zone_slot(_location_id, config.zone_id,
		slot_index, _get_slot_save_data(entry, source, spawn_pos))
	
	enemy.tree_exiting.connect(_on_enemy_tree_exiting.bind(enemy), CONNECT_ONE_SHOT)
	enemy.set_world_active.call_deferred(_active)

	return true


func _get_slot_save_data(entry: SpawnEntry, source: Node, spawn_pos: Vector2) -> Dictionary:
	return {
		"state": "occupied",
		"entry_index": config.enemy_pool.find(entry),
		"source_path": str(get_path_to(source)),
		"position_x": spawn_pos.x,
		"position_y": spawn_pos.y,
	}


func _restore_saved_slots(saved_slots: Dictionary) -> void:
	for slot_key in saved_slots:
		var slot_index := int(slot_key)

		if slot_index < 0 or slot_index >= config.max_alive:
			push_warning(
				"SpawnZone '%s': Saved slot %s is outside the configured capacity."
				% [config.zone_id, slot_key]
			)
			continue
		
		var slot_data: Dictionary = saved_slots[slot_key]

		# Vacant slots should remain empty until replenishment.
		if slot_data.get("state", "occupied") == "vacant":
			continue
		
		var entry_index := int(slot_data.get("entry_index", -1))

		if entry_index < 0 or entry_index >= config.enemy_pool.size():
			push_warning(
				"SpawnZone '%s': Invalid saved entry index for slot %d."
				% [config.zone_id, slot_index]
			)
			continue

		var entry: SpawnEntry = config.enemy_pool[entry_index]
		if entry == null:
			continue

		var source_path := NodePath(str(slot_data.get("source_path", "")))
		var source := get_node_or_null(source_path)

		if not _is_valid_source_for_behavior(source, entry.behavior):
			push_warning(
				"SpawnZone '%s': Could not restore source for slot %d."
				% [config.zone_id, slot_index]
			)
			continue

		var spawn_pos := Vector2(float(slot_data.get("position_x", 0.0)), float(slot_data.get("position_y", 0.0)))

		if not _spawn_enemy(entry, source, spawn_pos, slot_index):
			push_warning(
				"SpawnZone '%s': Failed to restore slot %d."
				% [config.zone_id, slot_index]
			)


func _is_valid_source_for_behavior(source: Node, behavior: Enemy.Behavior) -> bool:
	if source == null:
		return false

	match behavior:
		Enemy.Behavior.WANDER:
			return source is WanderSpawnArea
		Enemy.Behavior.PATROL:
			return source is PatrolSpawnRoute
		Enemy.Behavior.GUARD:
			return source is GuardSpawnPost

	return false


func _get_available_slot_index() -> int:
	var occupied_slots: Dictionary = {}
	
	for enemy in _get_living_enemies():
		if enemy.spawn_slot_index >= 0:
			occupied_slots[enemy.spawn_slot_index] = true
	
	for slot_index in range(config.max_alive):
		if not occupied_slots.has(slot_index):
			return slot_index
	
	return -1


func _on_enemy_tree_exiting(enemy: Enemy) -> void:
	_enemies.erase(enemy)
	_enemy_sources.erase(enemy)

	if _active and get_available_capacity() > 0:
		_schedule_replenishment()


func _on_spawn_timer_timeout() -> void:
	if not _active:
		return

	_prune_enemies()

	var capacity := get_available_capacity()
	if capacity <= 0:
		return

	var batch_size := randi_range(config.min_spawn_count, config.max_spawn_count)
	batch_size = mini(batch_size, capacity)
	_spawn_batch(batch_size)
	if get_available_capacity() > 0:
		_schedule_replenishment()


func _schedule_replenishment() -> void:
	if not _active:
		return

	if get_available_capacity() <= 0:
		return

	if spawn_timer.is_stopped():
		var delay := config.spawn_interval

		if _remaining_time > 0.0:
			delay = _remaining_time

		_remaining_time = 0.0
		spawn_timer.start(delay)


# --------------------------------------------------
# SPAWN POSITION SELECTION
# --------------------------------------------------

# Returns {} when nothing is available, else {"source": Node, "position": Vector2}
func _pick_spawn_location(behavior: Enemy.Behavior) -> Dictionary:
	var sources := _get_sources(behavior).duplicate()
	sources.shuffle()
	for source in sources:
		if _get_source_occupancy(source) >= _get_source_capacity(source):
			continue
		var patrol_waypoints := PackedVector2Array()
		if source is PatrolSpawnRoute:
			patrol_waypoints = (source as PatrolSpawnRoute).get_waypoints()
			if patrol_waypoints.size() < 2:
				continue
		for attempt in POSITION_ATTEMPTS:
			var spawn_pos: Vector2
			if source is PatrolSpawnRoute:
				spawn_pos = patrol_waypoints[randi_range(0, patrol_waypoints.size() - 1)]
			else:
				spawn_pos = _get_spawn_position(source)
			if _is_position_valid(spawn_pos):
				return {"source": source, "position": spawn_pos}
	return {}


func _get_spawn_position(source: Node) -> Vector2:
	if source is WanderSpawnArea:
		return (source as WanderSpawnArea).get_random_point()
	return (source as GuardSpawnPost).get_spawn_position()


func _is_position_valid(pos: Vector2) -> bool:
	if is_instance_valid(_player):
		if pos.distance_to(_player.global_position) < config.minimum_player_distance:
			return false
	for enemy in _get_living_enemies():
		if enemy.global_position.distance_to(pos) < config.marker_occupancy_radius:
			return false
	return true


# --------------------------------------------------
# ENEMY SELECTION
# --------------------------------------------------

func _select_enemy_entry() -> SpawnEntry:
	var candidates: Array[SpawnEntry] = []
	var total_weight := 0

	for entry in config.enemy_pool:
		if entry == null or entry.weight <= 0:
			continue
		if not _has_free_source(entry.behavior):
			continue
		candidates.append(entry)
		total_weight += entry.weight

	if total_weight <= 0:
		return null

	var roll := randi_range(1, total_weight)
	for entry in candidates:
		roll -= entry.weight
		if roll <= 0:
			return entry
	return null


# --------------------------------------------------
# POPULATION MAINTENANCE
# --------------------------------------------------

func _get_living_enemies() -> Array[Enemy]:
	var living: Array[Enemy] = []

	for enemy in _enemies:
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion():
			living.append(enemy)

	_enemies = living
	return living


func _prune_enemies() -> void:
	_get_living_enemies()


# --------------------------------------------------
# COMBAT PASSTHROUGH
# --------------------------------------------------

func _on_enemy_combat_initiated(enemy: Enemy) -> void:
	print("Encounter: ", enemy.spawn_instance_id, " | Slot: ", enemy.spawn_slot_index)
	enemy_combat_initiated.emit(enemy)
