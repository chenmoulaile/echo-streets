## 震屏探针：验证 trauma 链路（开火/受击/爆炸）与相机位移确实生效并能回正。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame --headless res://tmp/shake_runner.tscn
extends Node

var _pass := 0
var _fail := 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS  ", label, ("  [" + detail + "]") if detail != "" else "")
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _ready() -> void:
	print("=== SHAKE PROBE ===")
	await _run()
	print("=== shake pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i: int in 3:
		await get_tree().process_frame

	var shake: CameraShake = main.get_node_or_null(^"CameraShake") as CameraShake
	_ok("CameraShake 挂在关卡根下", shake != null)
	if shake == null:
		return

	var cam: Camera3D = get_viewport().get_camera_3d()
	_ok("拿到 Camera3D", cam != null)
	if cam == null:
		return

	_ok("初始 trauma=0", shake.current_trauma() <= 0.0001, "%.3f" % shake.current_trauma())
	_ok("初始 offset 归零", cam.h_offset == 0.0 and cam.v_offset == 0.0,
		"h=%.4f v=%.4f" % [cam.h_offset, cam.v_offset])

	# 1) 开火链路（手枪 recoil 由 Weapon 决定）
	var recoil: float = 1.0
	EventBus.player_fired.emit(null, recoil)
	var t_fire: float = shake.current_trauma()
	_ok("player_fired 抬高 trauma", t_fire > 0.05, "%.3f" % t_fire)

	# 2) 受击链路
	var before: float = shake.current_trauma()
	EventBus.player_hit.emit(20.0, null)
	_ok("player_hit 抬高 trauma", shake.current_trauma() > before,
		"%.3f -> %.3f" % [before, shake.current_trauma()])

	# 3) 位移确实作用到相机
	var peak: float = 0.0
	for i: int in 20:
		shake._process(0.016)
		peak = maxf(peak, absf(cam.h_offset) + absf(cam.v_offset))
	_ok("震屏产生相机位移", peak > 0.001, "peak=%.4f" % peak)
	_ok("位移幅度有上限（不甩飞）", peak < 0.5, "peak=%.4f" % peak)

	# 4) 只平移不改朝向：rotation.x/y 不动，弹道不受影响
	_ok("只改 h/v offset 与 roll（不转朝向）", absf(cam.rotation.x) < 0.0001 and absf(cam.rotation.y) < 0.0001,
		"x=%.4f y=%.4f" % [cam.rotation.x, cam.rotation.y])

	# 5) 衰减回正
	for i: int in 90:
		shake._process(0.016)
	_ok("trauma 衰减到 0", shake.current_trauma() <= 0.0001, "%.4f" % shake.current_trauma())
	_ok("offset 复位", cam.h_offset == 0.0 and cam.v_offset == 0.0 and cam.rotation.z == 0.0,
		"h=%.4f v=%.4f roll=%.4f" % [cam.h_offset, cam.v_offset, cam.rotation.z])
