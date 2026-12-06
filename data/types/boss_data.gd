@tool
class_name BossData
extends EnemyData
## Phase changes are permanent and affect the next attack.

@export_group("Boss phases")
@export_range(0.01, 0.99, 0.01) var phase_health_ratio: float = 0.5
@export var second_attack: AttackData
## Optional phases after the second, in descending order of HP threshold.
@export var additional_phases: Array[BossPhaseData] = []


func phase_for_health(health_ratio: float) -> int:
	if health_ratio > phase_health_ratio:
		return 1
	var phase := 2
	for config: BossPhaseData in additional_phases:
		if health_ratio > config.health_ratio:
			break
		phase += 1
	return phase


func attack_for_phase(phase: int) -> AttackData:
	if phase == 1:
		return attack
	if phase == 2:
		return second_attack
	return additional_phases[phase - 3].attack


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(phase_health_ratio) or phase_health_ratio <= 0 or phase_health_ratio >= 1:
		errors.append("Boss phase threshold must be finite and strictly between 0 and 1")
	if second_attack == null or second_attack == attack:
		errors.append("Boss requires a distinct second active attack")
	var previous_threshold := phase_health_ratio
	for config: BossPhaseData in additional_phases:
		if config == null or config.attack == null:
			errors.append("Every additional boss phase requires an attack")
			continue
		if not is_finite(config.health_ratio) or config.health_ratio <= 0 or config.health_ratio >= previous_threshold:
			errors.append("Additional boss phase thresholds must be positive and strictly descending")
		previous_threshold = config.health_ratio
	return errors
