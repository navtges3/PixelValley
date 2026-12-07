extends TestCase


func run_tests() -> int:
	_begin_test_run()
	_test_store_and_retrieve_slot()
	_test_multiple_slots_are_independent()
	_test_clear_slot()
	_test_invalid_identifiers_are_ignored()
	_test_slot_data_is_defensively_copied()
	_test_save_load_round_trip_and_legacy_data()
	WorldManager.reset()
	return _finish_test_run("WorldManager SpawnZone slot tests")


func _test_store_and_retrieve_slot() -> void:
	WorldManager.reset()
	var slot_data := {
		"enemy_id": "goblin_scout",
		"spawn_instance_id": "forest_entrance_goblin_0",
		"health": 12,
	}

	WorldManager.set_spawn_zone_slot("forest", &"forest_entrance_zone", 0, slot_data)
	var slots := WorldManager.get_spawn_zone_slots("forest", &"forest_entrance_zone")

	_expect_true(slots.has("0"), "the stored slot is returned using its string index")
	_expect_equal(slots["0"], slot_data, "the stored slot fields and values are preserved")


func _test_multiple_slots_are_independent() -> void:
	WorldManager.reset()
	var first_slot := {"enemy_id": "goblin_scout", "health": 12}
	var other_slot := {"enemy_id": "goblin_archer", "health": 8}
	var updated_first_slot := {"enemy_id": "goblin_scout", "health": 6}

	WorldManager.set_spawn_zone_slot("forest", &"forest_entrance_zone", 0, first_slot)
	WorldManager.set_spawn_zone_slot("forest", &"forest_entrance_zone", 3, other_slot)
	WorldManager.set_spawn_zone_slot("forest", &"forest_entrance_zone", 0, updated_first_slot)
	var slots := WorldManager.get_spawn_zone_slots("forest", &"forest_entrance_zone")

	_expect_equal(slots["0"], updated_first_slot, "updating slot 0 replaces its record")
	_expect_equal(slots["3"], other_slot, "updating slot 0 leaves slot 3 unchanged")


func _test_clear_slot() -> void:
	WorldManager.reset()
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", 0, {"enemy_id": "goblin_scout"}
	)
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", 3, {"enemy_id": "goblin_archer"}
	)

	WorldManager.clear_spawn_zone_slot("forest", &"forest_entrance_zone", 0)
	var slots := WorldManager.get_spawn_zone_slots("forest", &"forest_entrance_zone")

	_expect_false(slots.has("0"), "clearing slot 0 removes only that slot")
	_expect_equal(
		slots["3"],
		{"enemy_id": "goblin_archer"},
		"clearing slot 0 preserves slot 3"
	)


func _test_invalid_identifiers_are_ignored() -> void:
	WorldManager.reset()

	_expect_equal(
		WorldManager.get_spawn_zone_slots("", &"forest_entrance_zone"),
		{},
		"an empty location ID returns no slots"
	)
	_expect_equal(
		WorldManager.get_spawn_zone_slots("forest", &""),
		{},
		"an empty zone ID returns no slots"
	)
	WorldManager.set_spawn_zone_slot(
		"", &"forest_entrance_zone", 0, {"enemy_id": "goblin_scout"}
	)
	WorldManager.set_spawn_zone_slot(
		"forest", &"", 0, {"enemy_id": "goblin_scout"}
	)
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", -1, {"enemy_id": "goblin_scout"}
	)
	WorldManager.clear_spawn_zone_slot("", &"forest_entrance_zone", 0)
	WorldManager.clear_spawn_zone_slot("forest", &"", 0)
	WorldManager.clear_spawn_zone_slot("forest", &"forest_entrance_zone", -1)

	var save_data := WorldManager.get_save_data()
	_expect_false(save_data.has(""), "an empty location ID does not create a location")
	_expect_equal(
		save_data["forest"]["spawn_zone_slots"],
		{},
		"invalid writes do not create any SpawnZone slot records"
	)


func _test_slot_data_is_defensively_copied() -> void:
	WorldManager.reset()
	var original_data := {
		"enemy_id": "goblin_scout",
		"state": {"health": 12},
	}
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", 0, original_data
	)

	original_data["enemy_id"] = "orc_grunt"
	original_data["state"]["health"] = 0
	var retrieved_slots := WorldManager.get_spawn_zone_slots(
		"forest", &"forest_entrance_zone"
	)
	retrieved_slots["0"]["enemy_id"] = "slime"
	retrieved_slots["0"]["state"]["health"] = 1
	var stored_slots := WorldManager.get_spawn_zone_slots(
		"forest", &"forest_entrance_zone"
	)

	_expect_equal(
		stored_slots["0"],
		{"enemy_id": "goblin_scout", "state": {"health": 12}},
		"mutating input and returned nested dictionaries does not mutate stored data"
	)


func _test_save_load_round_trip_and_legacy_data() -> void:
	WorldManager.reset()
	var slot_zero := {"enemy_id": "goblin_scout", "health": 12}
	var slot_three := {"enemy_id": "goblin_archer", "health": 8}
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", 0, slot_zero
	)
	WorldManager.set_spawn_zone_slot(
		"forest", &"forest_entrance_zone", 3, slot_three
	)
	var saved_data := WorldManager.get_save_data()

	WorldManager.load_save_data(saved_data)
	var restored_slots := WorldManager.get_spawn_zone_slots(
		"forest", &"forest_entrance_zone"
	)
	_expect_equal(restored_slots["0"], slot_zero, "slot 0 survives save/load")
	_expect_equal(restored_slots["3"], slot_three, "slot 3 survives save/load")

	WorldManager.load_save_data({
		"forest": {
			"unlocked": true,
			"defeated_spawners": [],
			"claimed_loot_ids": [],
		},
	})
	_expect_equal(
		WorldManager.get_spawn_zone_slots("forest", &"forest_entrance_zone"),
		{},
		"legacy location data without SpawnZone slots loads with no records"
	)
	_expect_equal(
		WorldManager.get_save_data()["forest"]["spawn_zone_slots"],
		{},
		"legacy locations receive an empty SpawnZone slot dictionary"
	)
