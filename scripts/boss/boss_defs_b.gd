## ch02 / ch03 BOSS 数值表（boss_roster bundle，审计 §5.3）。
## class_name BossDefsB，static func defs() -> Array[Dictionary]。
## 各 BOSS 三阶段各一条「机制反转」，走伤害规则/招式表，不靠加血区分。
class_name BossDefsB
extends RefCounted

const CH02 := {
	"id": "boss_02",
	"chapter": "chapter_02",
	"title": "BREAKER",
	"sprite": "boss_02",
	"pos": Vector3(0, 0, -16),
	"wave": -1,
	"max_health": 1250.0,
	"armor": 0.9,
	"weakspot_mult": 2.0,
	"punish_mult": 3.0,
	"face_rule": "FACE",       ## P3 反转为 FACE_FLIP（装甲换到背面）
	"speed": [1.6, 2.1, 2.6],  ## P3 速度 ×1.25
	"idle_gap": [1.0, 0.6, 0.35],
	"sweep": {"damage": 34.0, "cooldown": [4.5, 4.0, 3.0]},  ## P3 冷却 −30%
	"charge": {"enabled": [true, true, true], "cooldown": [7.0, 6.0, 5.0], "damage": 26.0},
	"p3_rule": "",
	"hints": [
		"FRONT IS ARMORED - GET BEHIND IT",
		"IT TURNS FASTER NOW",
		"ARMOR MOVED TO ITS BACK - SHOOT FROM THE FRONT",
	],
}

const CH03 := {
	"id": "boss_03",
	"chapter": "chapter_03",
	"title": "CHOIR",
	"sprite": "boss_03",
	"pos": Vector3(0, 0, -13),
	"wave": -1,
	"max_health": 1400.0,
	"armor": 0.85,
	"weakspot_mult": 2.0,
	"punish_mult": 3.0,
	"linked_shield": true,     ## P3 有召唤物时全部伤害 ×0.1
	"speed": [1.5, 2.0, 2.3],
	"idle_gap": [1.0, 0.6, 0.3],
	"summon": {"count": [4, 4, 5], "cooldown": [8.0, 8.0, 7.0]},
	"charge": {"enabled": [false, true, true], "cooldown": [0.0, 6.0, 4.5], "damage": 24.0},
	"slam": {"radius": [3.4, 3.4, 4.2], "damage": [28, 28, 34], "cooldown": [5.0, 4.0, 3.0]},
	"p3_rule": "",
	"hints": [
		"IT CALLS THEM - INTERRUPT THE SUMMON",
		"KEEP MOVING",
		"LINKED - KILL THE ADDS FIRST",
	],
}

static func defs() -> Array[Dictionary]:
	return [CH02, CH03]