class_name BossData
extends EnemyData
## Two-phase boss. Phase changes are permanent and affect the next attack.

@export_group("Boss phases")
@export_range(0.01, 0.99, 0.01) var phase_health_ratio: float = 0.5
@export var second_attack: AttackData


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(phase_health_ratio) or phase_health_ratio <= 0 or phase_health_ratio >= 1:
		errors.append("Boss phase threshold must be finite and strictly between 0 and 1")
	if second_attack == null or second_attack == attack:
		errors.append("Boss requires a distinct second active attack")
	for config: AttackData in [attack, second_attack]:
		if config != null and config.kind not in [AttackData.Kind.MELEE, AttackData.Kind.RANGED]:
			errors.append("Minimal boss supports Melee and Ranged attacks; other kinds require X01")
	return errors
