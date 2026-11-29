## ch04 BOSS 数值表（boss_roster bundle，审计 §5.3）。
## class_name BossDefsC，static func defs() -> Array[Dictionary]。
## ECHO PRIME：三招全开、冷却最短；P3 core_swap 把弱点从面罩下移到胸口。
class_name BossDefsC
extends RefCounted

const CH04 := {
	"id": "boss_04",
	"chapter": "chapter_04",
	"title": "ECHO PRIME",
	"sprite": "boss_04",
	"pos": Vector3(0, 0, -12),
	"wave": -1,
	"max_health": 1600.0,
	"armor": 0.85,
	"weakspot_mult": 2.0,
	"punish_mult": 3.0,
	"core_swap": true,         ## P3 弱点下移到胸口 core_y
	"core_y": 1.30,
	"speed": [1.6, 2.1, 2.4],
	"idle_gap": [0.9, 0.5, 0.3],
	"slam": {"radius": [3.6, 3.6, 4.4], "damage": [30, 30, 36], "cooldown": [4.0, 3.5, 2.8]},
	"charge": {"enabled": [true, true, true], "cooldown": [6.0, 5.0, 4.0], "damage": 26.0},
	"summon": {"count": [3, 4, 4], "cooldown": [10.0, 9.0, 8.0]},
	"p3_rule": "",
	"hints": [
		"AIM FOR THE VISOR",
		"NO MORE WARNINGS",
		"CORE EXPOSED - AIM LOWER",
	],
}

static func defs() -> Array[Dictionary]:
	return [CH04]