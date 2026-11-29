## BOSS 通用招式（全 static 协程，入参 boss）+ 招式层用移动/表现辅助。
## class_name BossMoves
## 状态推进全部经由 BossBase 的 telegraph / recover / enter_stagger 原语完成，
## 本层不持有任何状态；每段挂起后都会检查 abort/dead，死亡或玩家中断时协程
## 自然退出，不留悬挂引用。数值一律读 BossRoster 访问器。
class_name BossMoves
extends RefCounted

const BossRoster := preload("res://scripts/boss/boss_roster.gd")

const SLAM_WINDUP := 0.7
const SLAM_RECOVER := 1.6
const CHARGE_WINDUP := 0.6
const CHARGE_SPEED := 9.5
const CHARGE_TIME := 1.2
const CHARGE_HIT_DIST := 1.3
const CHARGE_STAGGER := 3.0    ## 撞墙惩罚窗口（规格值）
const CHARGE_RECOVER := 1.2
const SUMMON_WINDUP := 1.2
const SUMMON_RECOVER := 1.0
const SUMMON_BONUS := 2.5      ## summon 前摇弱点倍率（规格：×2.5）
const MIN_PLAYER_DIST := 8.0   ## summon 刷怪点距玩家的最小距离（规格值）
const SWEEP_WINDUP := 0.7
const SWEEP_RECOVER := 1.4
const SWEEP_RANGE := 2.8       ## 扇形半径（规格值）
const SWEEP_HALF_ANGLE := 70.0 ## 扇形半角（度）

## 震地：前摇 0.7 秒原地（精灵下沉 2 px）→ 施法点冲击环 → 恢复 1.6 秒。
static func slam(boss) -> void:
	boss.begin_move()
	sprite_sink(boss, 2.0)
	boss.telegraph(SLAM_WINDUP)
	await wait_locked(boss)
	sprite_sink(boss, 0.0)
	if not boss.is_aborted():
		var phase: int = boss.phase()
		var r: float = BossRoster.slam_radius(boss.def, phase)
		ring(boss, boss.global_position, r)
		boss.shockwave(boss.global_position, r, BossRoster.slam_damage(boss.def, phase))
	boss.recover(SLAM_RECOVER)
	await wait_locked(boss)
	boss.move_finished()

## 冲撞：前摇 0.6 秒锁定方向 → 9.5 m/s 冲最多 1.2 秒；水平 ≤1.3 米判命中；
## is_on_wall() → STAGGER 3.0 秒（惩罚窗口）；超时未撞 → 恢复 1.2 秒。
static func charge(boss) -> void:
	boss.begin_move()
	boss.telegraph(CHARGE_WINDUP)
	await wait_locked(boss)
	if boss.is_aborted():
		boss.move_finished()
		return
	var dir: Vector3 = boss.lock_dir()
	boss.set_active()
	var t: float = 0.0
	var staggered: bool = false
	while t < CHARGE_TIME and not boss.is_aborted():
		charge_step(boss, dir, CHARGE_SPEED)
		await boss.get_tree().physics_frame
		if boss.is_aborted():
			break
		if boss.is_on_wall():
			stop_horizontal(boss)
			boss.enter_stagger(CHARGE_STAGGER)
			staggered = true
			await wait_locked(boss)
			break
		if player_within(boss, CHARGE_HIT_DIST):
			stop_horizontal(boss)
			hit_player(boss, BossRoster.charge_damage(boss.def))
			break
		t += boss.get_physics_process_delta_time()
	stop_horizontal(boss)
	if not staggered and not boss.is_aborted():
		boss.recover(CHARGE_RECOVER)
		await wait_locked(boss)
	boss.move_finished()

## 召唤：前摇 1.2 秒原地不动（期间弱点倍率 ×2.5）→ spawn_external 出 N 只
## zombie_fodder（距玩家 ≥8 米的刷怪点）→ 恢复 1.0 秒。
static func summon(boss) -> void:
	boss.begin_move()
	set_summon_bonus(boss, true)
	boss.telegraph(SUMMON_WINDUP)
	await wait_locked(boss)
	set_summon_bonus(boss, false)
	if not boss.is_aborted():
		boss.spawn_minions(BossRoster.summon_count(boss.def, boss.phase()), MIN_PLAYER_DIST)
	boss.recover(SUMMON_RECOVER)
	await wait_locked(boss)
	boss.move_finished()

## 挥锤：前摇 0.7 秒 → 以自身朝向为中心 ±70°、半径 2.8 米扇形命中 → 恢复 1.4 秒。
## 表现：TorusMesh 半环在 0.2 秒内扫过扇形。
static func sweep(boss) -> void:
	boss.begin_move()
	boss.telegraph(SWEEP_WINDUP)
	await wait_locked(boss)
	if not boss.is_aborted():
		var phase: int = boss.phase()
		var dmg: float = BossRoster.pf(boss.def, "sweep", "damage", phase - 1, 34.0)
		sweep_hit(boss, dmg)
		sweep_ring(boss)
	boss.recover(SWEEP_RECOVER)
	await wait_locked(boss)
	boss.move_finished()

## 扇形命中判定：水平距 ≤ 半径且与朝向夹角 ≤ 半角。
static func sweep_hit(boss, damage: float) -> void:
	if boss._player == null:
		return
	var to: Vector3 = boss._player.global_position - boss.global_position
	to.y = 0.0
	if to.length() > SWEEP_RANGE:
		return
	var fwd: Vector3 = (-boss.global_transform.basis.z).normalized()
	if fwd.dot(to.normalized()) < cos(deg_to_rad(SWEEP_HALF_ANGLE)):
		return
	hit_player(boss, damage)

## 半环表现：无光照 TorusMesh 在 0.2 秒内扫过扇形后销毁。
static func sweep_ring(boss) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.55, 0.20, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	var parent: Node = boss.get_parent()
	if parent == null:
		parent = boss
	parent.add_child(mi)
	mi.global_position = boss.global_position + Vector3(0.0, 0.6, 0.0)
	mi.scale = Vector3.ONE * SWEEP_RANGE * 0.4
	var tw: Tween = boss.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * SWEEP_RANGE, 0.2)
	tw.tween_callback(mi.queue_free)

## 召唤物走 spawn_external（契约），入 BossMinion 组；本体从 boss_base 搬来（行数红线）。
static func spawn_minions(boss, count: int, min_dist: float = 8.0) -> void:
	if boss._spawner == null:
		return
	var scene: PackedScene = load("res://scenes/zombie_fodder.tscn") as PackedScene
	if scene == null:
		return
	var holder := boss._spawner.get_node_or_null(^"SpawnPoints") as Node3D
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i: int in count:
		var pos: Vector3 = SpawnPoints.pick(holder, boss._player, min_dist, rng, boss.global_position)
		var minion: Node = boss._spawner.spawn_external(scene, pos)
		if minion != null:
			minion.add_to_group(BossBase.MINION_GROUP)

## 震地结算：水平 ≤R 且视线未被 WORLD 挡住才扣血；本体从 boss_base 搬来。
static func shockwave(boss, center: Vector3, radius: float, damage: float) -> void:
	if boss._player == null:
		return
	var flat: Vector3 = boss._player.global_position - center
	flat.y = 0.0
	if flat.length() > radius:
		return
	var from: Vector3 = center + Vector3(0.0, 1.2, 0.0)
	var to: Vector3 = boss._player.global_position + Vector3(0.0, 1.2, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, GameLayers.WORLD)
	if not boss.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return
	hit_player(boss, damage)

# ── 协程辅助（读写 boss 的锁定/速度/标记，全部无状态）─────────

## 等当前锁定段（前摇/恢复/踉跄）走完；死亡或 abort 时立即返回
static func wait_locked(boss) -> void:
	while boss._lock_left > 0.0 and not boss.is_aborted():
		await boss.lock_done

static func charge_step(boss, dir: Vector3, speed: float) -> void:
	boss.velocity.x = dir.x * speed
	boss.velocity.z = dir.z * speed

static func stop_horizontal(boss) -> void:
	boss.velocity.x = 0.0
	boss.velocity.z = 0.0

static func player_within(boss, dist: float) -> bool:
	if boss._player == null:
		return false
	var d: Vector3 = boss._player.global_position - boss.global_position
	d.y = 0.0
	return d.length() <= dist

static func hit_player(boss, damage: float) -> void:
	if boss._player != null and boss._player.has_method(&"take_damage"):
		boss._player.call(&"take_damage", damage, false, boss)

## 前摇表现：精灵整体下沉 N 个纹理像素（只做整数像素平移）
static func sprite_sink(boss, px: float) -> void:
	var spr: Sprite3D = boss._sprite
	if spr != null:
		spr.position.y = boss._sprite_base_y - px * spr.pixel_size

static func set_summon_bonus(boss, on: bool) -> void:
	boss.set_meta(&"summon_bonus", on)

## 冲击环表现：无光照 TorusMesh（全项目运行时不留灯），0.25 秒内从 0.2R 扩到
## R 后销毁。父容器用 boss 的父级（World），环不受 boss 释放影响。
static func ring(boss, center: Vector3, radius: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.88
	torus.outer_radius = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.42, 0.18, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	var parent: Node = boss.get_parent()
	if parent == null:
		parent = boss
	parent.add_child(mi)
	mi.global_position = center + Vector3(0.0, 0.08, 0.0)
	mi.scale = Vector3.ONE * radius * 0.2
	var tw: Tween = boss.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * radius, 0.25)
	tw.tween_callback(mi.queue_free)
