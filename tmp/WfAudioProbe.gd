## WF 音频探针：核对 wav 资产 / AudioManager 自动装载 / 总线 / 音量接线 / 语音池。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame --headless res://tmp/wf_audio_runner.tscn
## 退出码恒 1 属约定（RID 泄漏），判定只看 stdout 的 pass=/fail= 行。
extends Node

## 与 scripts/core/audio_manager.gd 的 _PATHS 清单一致（逐名核对齐全性）。
const WAV_NAMES := [
	"shoot_pistol", "shoot_shotgun", "reload_start", "reload_end",
	"dry_fire", "zombie_hit", "zombie_die", "player_hurt",
	"explosion", "pickup", "perk_pickup", "ui_move",
	"ui_select", "boss_roar", "ambient_loop",
]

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
	print("=== WF AUDIO PROBE ===")
	await _run()
	print("=== WFaudio pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	# —— 1. wav 资产齐全且时长 >0.05s ——
	for n: String in WAV_NAMES:
		var s := load("res://assets/audio/%s.wav" % n) as AudioStreamWAV
		_ok("wav %s 存在" % n, s != null)
		if s != null:
			_ok("wav %s 时长>0.05s" % n, s.get_length() > 0.05,
				"%.3fs" % s.get_length())
	var amb := load("res://assets/audio/ambient_loop.wav") as AudioStreamWAV
	_ok("ambient_loop ≈8s", amb != null and absf(amb.get_length() - 8.0) < 0.05,
		"%.3fs" % (amb.get_length() if amb != null else 0.0))

	# —— 2. AudioManager 在树 ——
	var am := get_node_or_null("/root/AudioManager")
	_ok("AudioManager 在树", am != null and am.has_method(&"debug_active_voices"))
	if am == null:
		return

	# —— 3. SFX / Music 总线存在 ——
	_ok("SFX 总线存在", AudioServer.get_bus_index("SFX") >= 0,
		str(AudioServer.get_bus_index("SFX")))
	_ok("Music 总线存在", AudioServer.get_bus_index("Music") >= 0,
		str(AudioServer.get_bus_index("Music")))

	# —— 4. set_volume(0) 后 Master 静音（先记旧值，探针结束还原）——
	GameSettings.ensure_loaded()
	var prev_vol: float = GameSettings.volume
	GameSettings.set_volume(0.0)
	var db: float = AudioServer.get_bus_volume_db(0)
	_ok("set_volume(0) 后 Master 静音", db <= -60.0, "%.1f dB" % db)
	GameSettings.set_volume(prev_vol)

	# —— 5. 模拟 player_fired → 语音池有活动语音；霰弹按数据分流 ——
	var before: int = am.call(&"debug_active_voices")
	var wd := WeaponData.new()  # 默认单弹丸 = 手枪
	EventBus.player_fired.emit(wd, 1.0)
	var after: int = am.call(&"debug_active_voices")
	_ok("player_fired 后 debug_active_voices>0", after > 0,
		"before=%d after=%d" % [before, after])
	# 同名 60ms 限流：第一发声仍占着语音，同帧再扣扳机不应新增语音
	EventBus.player_fired.emit(wd, 1.0)
	var throttled: int = am.call(&"debug_active_voices")
	_ok("同类 60ms 限流", throttled == after,
		"after=%d re-fired=%d" % [after, throttled])
	# 霰弹（多弹丸）走另一条采样，不受手枪限流影响
	wd.pellets = 8
	EventBus.player_fired.emit(wd, 1.0)
	var shotgun: int = am.call(&"debug_active_voices")
	_ok("霰弹分流（pellets>1）", shotgun == after + 1,
		"pistol=%d shotgun=%d" % [after, shotgun])

	# —— 6. game_state_changed 清残留 ——
	EventBus.game_state_changed.emit(int(GameManager.GameState.DEAD))
	var cleared: int = am.call(&"debug_active_voices")
	_ok("game_state_changed 清残留", cleared == 0, "left=%d" % cleared)
