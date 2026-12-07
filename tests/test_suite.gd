extends Node


@onready var _effect_test_cases: Array[TestCase] = [
	$Effects/ActiveEffectTests,
	$Effects/EffectIntegrationTests,
	$Effects/EffectLifecycleEventTests,
]

@onready var _combatant_test_cases: Array[TestCase] = [
	$Characters/PartyTests,
	$Combatants/CombatantStatsTests,
	$Combatants/BattlePartyTests,
	$Combatants/BattleTurnOrderTests,
	$Combatants/AbilityTargetingTests,
	$Combatants/EncounterDefinitionTests,
	$Combatants/EnemyAITests,
]

@onready var _quest_test_cases: Array[TestCase] = [
	$Quests/QuestManagerMultiQuestTests,
	$Quests/QuestManagerLifecycleTests,
	$Quests/QuestSaveMigrationTests,
	$Quests/NpcQuestIntegrationTests,
]

@onready var _reward_test_cases: Array[TestCase] = [
	$Rewards/RewardServiceTests,
]

@onready var _world_test_cases: Array[TestCase] = [
	$World/WorldLootSourceTests,
	$World/WorldManagerSpawnZoneSlotsTests,
]

@onready var _dialogue_test_cases: Array[TestCase] = [
	$Dialogue/DialogueRunnerTests,
	$Dialogue/DialogueStateTests,
	$Dialogue/DialogueWindowTests,
]

@onready var _npc_test_cases: Array[TestCase] = [
	$Npcs/NpcActorTests,
	$Npcs/NpcDialogueIntegrationTests,
]

@onready var _input_test_cases: Array[TestCase] = [
	$Input/InputManagerTests,
	$Input/MenuFocusNavigationTests,
]

@onready var _ui_test_cases: Array[TestCase] = [
	$UI/GameWindowConsolidationTests,
	$UI/BattleAbilityTooltipTests,
	$UI/AcquisitionNotificationTests,
]

@onready var _game_test_cases: Array[TestCase] = [
	$GameArchitecture/PersistentPlayerTests,
]

func _ready() -> void:
	var total_failures: int = 0
	total_failures += _run_section("COMBATANTS", _combatant_test_cases)
	total_failures += _run_section("EFFECTS", _effect_test_cases)
	total_failures += _run_section("QUESTS", _quest_test_cases)
	total_failures += _run_section("REWARDS", _reward_test_cases)
	total_failures += _run_section("WORLD", _world_test_cases)
	total_failures += _run_section("DIALOGUE", _dialogue_test_cases)
	total_failures += _run_section("NPCS", _npc_test_cases)
	total_failures += _run_section("INPUT", _input_test_cases)
	total_failures += _run_section("UI", _ui_test_cases)
	total_failures += await _run_async_section("GAME ARCHITECTURE", _game_test_cases)

	print("\n========== TEST SUMMARY ==========")
	if total_failures == 0:
		print("All test sections passed.")
	else:
		printerr("Test suite failed: %d total failures" % total_failures)
	get_tree().quit(0 if total_failures == 0 else 1)


func _run_section(section_name: String, test_cases: Array[TestCase]) -> int:
	print("\n========== %s TESTS ==========" % section_name)
	var section_failures: int = 0
	for test_case: TestCase in test_cases:
		section_failures += test_case.run_tests()

	if section_failures == 0:
		print("%s tests passed." % section_name.capitalize())
	else:
		printerr("%s tests failed: %d" % [section_name.capitalize(), section_failures])
	return section_failures


func _run_async_section(section_name: String, test_cases: Array[TestCase]) -> int:
	print("\n========== %s TESTS ==========" % section_name)
	var section_failures: int = 0
	for test_case: TestCase in test_cases:
		if test_case.has_method("run_async_tests"):
			section_failures += await test_case.run_async_tests()
		else:
			section_failures += test_case.run_tests()

	if section_failures == 0:
		print("%s tests passed." % section_name.capitalize())
	else:
		printerr("%s tests failed: %d" % [section_name.capitalize(), section_failures])
	return section_failures
