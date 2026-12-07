extends BaseLocation
class_name BaseCombatLocation

var _spawn_zones: Array[SpawnZone] = []


# Override with the location's LOCATION_ID string constant
func _get_location_id() -> String:
	return ""


func _on_location_ready() -> void:
	_activate_spawn_points()
	_discover_spawn_zones()


func _on_player_attached() -> void:
	super._on_player_attached()
	
	for zone in _spawn_zones:
		zone.set_player(player)


func _restore_combat_position() -> void:
	if player != null and GameState.pre_combat_position != Vector2.ZERO:
		player.global_position = GameState.pre_combat_position
		GameState.pre_combat_position = Vector2.ZERO


func _apply_default_player_placement() -> void:
	if GameState.pre_combat_position != Vector2.ZERO:
		_restore_combat_position()
	else:
		super._apply_default_player_placement()


func _activate_spawn_points() -> void:
	var points: Array = []
	for node in get_tree().get_nodes_in_group("spawn_point"):
		if node is SpawnPoint and not points.has(node):
			points.append(node)
	for sp in points:
		sp.spawn(y_sorted_world, _on_combat_initiated, _get_location_id())


func _discover_spawn_zones() -> void:
	_spawn_zones.clear()
	
	for node in get_tree().get_nodes_in_group("spawn_zone"):
		var zone := node as SpawnZone
		
		if zone == null or not is_ancestor_of(zone):
			continue
		
		_spawn_zones.append(zone)
		zone.set_location(_get_location_id())
		if not zone.enemy_combat_initiated.is_connected(_on_combat_initiated):
			zone.enemy_combat_initiated.connect(_on_combat_initiated)


func _on_combat_initiated(enemy: Enemy) -> void:
	if GameState.party == null or not GameState.party.can_fight():
		return
	enemy.set_physics_process(false)
	var retreat_dir := (player.global_position - enemy.global_position) if player != null else Vector2.DOWN
	if retreat_dir == Vector2.ZERO:
		retreat_dir = Vector2.DOWN
	if player != null:
		GameState.pre_combat_position = player.global_position
		var battle_party := (
			GameState.party.create_battle_party()
			if GameState.party != null
			else BattleParty.new()
		)
		var battle_data := {
			"hero": GameState.leader,
			"player_party": battle_party,
			"persistent_party": GameState.party,
			"monster_id": enemy.monster_id,
			"spawn_point_id": enemy.spawn_point_id,
			"location_id": _get_location_id(),
			"flee_position": player.global_position + retreat_dir.normalized() * 96.0
		}
		if enemy.encounter != null:
			battle_data["encounter"] = enemy.encounter
		ScreenManager.go_to_screen(ScreenManager.ScreenName.BATTLE, "", battle_data)
