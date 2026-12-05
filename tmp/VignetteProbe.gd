## 受击暗角探针：定位不渲染是逻辑（intensity/visible/size）还是渲染（shader/层级）。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame --headless res://tmp/vignette_runner.tscn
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
	print("=== VIGNETTE PROBE ===")
	await _run()
	print("=== vignette pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var hud: CanvasLayer = main.get_node_or_null(^"Hud") as CanvasLayer
	_ok("main.tscn 里有 Hud", hud != null)
	if hud == null:
		return

	var widgets: Node = hud.get_node_or_null(^"HudRoot/HudWidgets")
	_ok("HudRoot/HudWidgets 存在", widgets != null)
	if widgets == null:
		return

	var vig: DamageVignette = widgets.get_node_or_null(^"DamageVignette") as DamageVignette
	_ok("DamageVignette 节点存在", vig != null)
	if vig == null:
		return

	print("  size=%s visible=%s intensity=%.3f" % [vig.size, vig.visible, vig.current_intensity()])
	_ok("暗角铺满全屏", vig.size.x > 400.0 and vig.size.y > 200.0, str(vig.size))
	_ok("material 是 ShaderMaterial", vig.material is ShaderMaterial)
	# tint 必须真的灌进 shader：fragment 输出 tint.rgb，不读 ColorRect.color。
	var tint: Color = vig.material.get_shader_parameter(&"tint")
	print("  tint=%s" % tint)
	_ok("tint 已灌入 shader 且是压深的血红色", tint.r > 0.3 and tint.r < 0.5 and tint.g < 0.1,
		str(tint))
	_ok("满血时 visible=false", not vig.visible)

	# 1) 受击 flash
	vig.flash()
	vig._process(0.016)
	print("  after flash: visible=%s intensity=%.3f" % [vig.visible, vig.current_intensity()])
	_ok("flash 后 visible=true", vig.visible)
	_ok("flash 后 intensity>0.5", vig.current_intensity() > 0.5, "%.3f" % vig.current_intensity())

	# 2) 低血呼吸（hp=16/100）
	vig.set_health_ratio(0.16)
	vig._hit = 0.0
	vig._process(0.016)
	var low: float = vig.current_intensity()
	print("  low hp 0.16: visible=%s intensity=%.3f" % [vig.visible, low])
	_ok("低血 visible=true", vig.visible)
	_ok("低血 intensity>0.05", low > 0.05, "%.3f" % low)

	# 3) EventBus 链路
	vig._hit = 0.0
	EventBus.player_hit.emit(10.0, null)
	_ok("player_hit 触发 flash", vig._hit >= 1.0, "_hit=%.2f" % vig._hit)

	# 4) 层级：HUD 必须在 PostFX 之上
	var postfx: CanvasLayer = main.get_node_or_null(^"PostFX") as CanvasLayer
	_ok("PostFX 存在", postfx != null)
	if postfx != null:
		print("  PostFX.layer=%d Hud.layer=%d" % [postfx.layer, hud.layer])
		_ok("Hud.layer > PostFX.layer", hud.layer > postfx.layer,
			"post=%d hud=%d" % [postfx.layer, hud.layer])

	# 5) 满血恢复
	vig.set_health_ratio(1.0)
	vig._hit = 0.0
	vig._process(0.016)
	_ok("满血无受击时 visible=false", not vig.visible)
