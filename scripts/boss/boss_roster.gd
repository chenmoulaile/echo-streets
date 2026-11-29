## BOSS 数值注册表（全 static，按章节 id 查表）+ 数值表访问器。
## class_name BossRoster
## 本 bundle 只登记 ch01 一条；后续 bundle 把各自脚本的 GDScript 路径塞进
## EXTRA_DEFS（各脚本提供 static func defs() -> Array[Dictionary]，按 "chapter" 匹配）。
## 「机制反转」口径：阶段差异走伤害规则与招式表，不许靠加血区分。
class_name BossRoster
extends RefCounted

const EXTRA_DEFS: Array[GDScript] = [
	preload("res://scripts/boss/boss_defs_b.gd"),
	preload("res://scripts/boss/boss_defs_c.gd"),
]

const CH01 := {
	"id": "boss_01",
	"chapter": "chapter_01",
	"title": "RIOT ECHO",
	"sprite": "boss_01",
	"pos": Vector3(0, 0, -14),
	"wave": -1,  ## 本章最后一波
	"max_health": 1100.0,
	"armor": 0.85,
	"weakspot_mult": 2.0,
	"punish_mult": 3.0,
	"speed": [1.5, 2.0, 2.3],
	"idle_gap": [1.0, 0.6, 0.3],
	"slam": {"radius": [3.4, 3.4, 4.2], "damage": [28, 28, 34], "cooldown": [5.0, 4.0, 3.0]},
	"charge": {"enabled": [false, true, true], "cooldown": [0.0, 6.0, 4.5], "damage": 24.0},
	"summon": {"count": [3, 3, 4], "cooldown": [12.0, 10.0, 8.0]},
	"p3_rule": "SEAL",
	"hints": [
		"ARMORED - AIM FOR THE VISOR",
		"IT CHARGES NOW - SIDESTEP",
		"VISOR SEALED - PUNISH AFTER THE CHARGE",
	],
}

static func defs() -> Array[Dictionary]:
	var out: Array[Dictionary] = [CH01]
	for script: GDScript in EXTRA_DEFS:
		out.append_array(script.call("defs"))
	return out

static func def_for(chapter_id: String) -> Dictionary:
	for d: Dictionary in defs():
		if String(d.get("chapter")) == chapter_id:
			return d
	return {}

## 探针兜底：本章还没有专属 def 时（终章在 boss_roster bundle 才登记）取第一条
static func first_def() -> Dictionary:
	var all: Array[Dictionary] = defs()
	return all[0] if not all.is_empty() else {}

# ── 数值表访问器（boss_base / boss_moves / 探针共用）────────────

## 阶段表：def[key] = [P1, P2, P3]，越界钳制
static func f(def: Dictionary, key: String, i: int, fallback: float) -> float:
	var a: Array = def.get(key, [])
	if a.is_empty():
		return fallback
	return float(a[clampi(i, 0, a.size() - 1)])

## 子表：def[table] = {key: [...]}
static func pf(def: Dictionary, table: String, key: String, i: int, fallback: float) -> float:
	return f(def.get(table, {}) as Dictionary, key, i, fallback)

static func weak_mult(def: Dictionary) -> float:
	return float(def.get("weakspot_mult", 2.0))

static func punish_mult(def: Dictionary) -> float:
	return float(def.get("punish_mult", 3.0))

static func armor(def: Dictionary) -> float:
	return float(def.get("armor", 0.0))

static func charge_enabled(def: Dictionary, phase: int) -> bool:
	var a: Array = (def.get("charge", {}) as Dictionary).get("enabled", [])
	if a.is_empty():
		return false
	return bool(a[clampi(phase - 1, 0, a.size() - 1)])

static func charge_damage(def: Dictionary) -> float:
	return float((def.get("charge", {}) as Dictionary).get("damage", 20.0))

static func slam_radius(def: Dictionary, phase: int) -> float:
	return pf(def, "slam", "radius", phase - 1, 3.4)

static func slam_damage(def: Dictionary, phase: int) -> float:
	return pf(def, "slam", "damage", phase - 1, 28.0)

static func summon_count(def: Dictionary, phase: int) -> int:
	return int(pf(def, "summon", "count", phase - 1, 3.0))

static func move_cooldown(def: Dictionary, move: String, phase: int) -> float:
	match move:
		"slam":
			return pf(def, "slam", "cooldown", phase - 1, 5.0)
		"charge":
			return pf(def, "charge", "cooldown", phase - 1, 6.0)
		"summon":
			return pf(def, "summon", "cooldown", phase - 1, 12.0)
		"sweep":
			return pf(def, "sweep", "cooldown", phase - 1, 4.0)
	return 5.0
