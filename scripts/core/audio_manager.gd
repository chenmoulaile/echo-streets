## 音频管理器（Autoload）—— SFX 语音池 / 无缝循环垫乐 / 主音量接线
## class_name: 无（Autoload 注册名 AudioManager 已是全局标识符，再加 class_name
##           会报 "hides an autoload singleton"，同 EventBus / GameManager 约定）
## 挂载节点类型: Node（Project Settings > Autoload，名称 AudioManager，
##               路径 res://scripts/core/audio_manager.gd，注册在 GameManager 之后）
## 依赖信号: 全部经 EventBus：
##   监听 —— player_fired / player_dry_fire / reload_started / reload_finished /
##           zombie_hit / zombie_died / player_hit / supply_picked_up / perk_taken /
##           special_skill_started / boss_spawned / game_state_changed /
##           settings_changed
##   发出 —— 无（音频是纯消费端，不发玩法事件）
## 节点路径假设: 无（自身是 Autoload，不引用任何场景节点；音乐不挂场景，
##               title 与 main 两个场景下都由本类自行循环）
## 设计约束:
##   1. SFX/Music 总线运行时经 AudioServer 建（免 .tres）；Master 音量唯一
##      事实来源是 GameSettings.volume —— 本类只在启动与 settings_changed 时
##      重调 GameSettings.apply_volume()，不持有第二份音量状态。
##   2. 8 个 SFX 语音轮转：全部占用时抢时间戳最旧的语音（枪声压掉枪声）。
##   3. 同名音效 60ms 内限流：机枪连发时避免同一采样叠满 8 条语音变噪声墙。
##   4. process_mode = ALWAYS：暂停（设置面板 / ESC 菜单）时 UI 音与垫乐继续。
extends Node

const BUS_SFX := "SFX"
const BUS_MUSIC := "Music"
const VOICE_COUNT := 8
const THROTTLE_MS := 60

## wav 清单。key 即 play() 的音效名；probe 按同一清单核对资产齐全性。
const _PATHS := {
	"shoot_pistol": "res://assets/audio/shoot_pistol.wav",
	"shoot_shotgun": "res://assets/audio/shoot_shotgun.wav",
	"reload_start": "res://assets/audio/reload_start.wav",
	"reload_end": "res://assets/audio/reload_end.wav",
	"dry_fire": "res://assets/audio/dry_fire.wav",
	"zombie_hit": "res://assets/audio/zombie_hit.wav",
	# 与 zombie_hit 同采样但独立限流桶：特感起手低吼不该被同 60ms 内的命中声吞掉
	"skill_roar": "res://assets/audio/zombie_hit.wav",
	"zombie_die": "res://assets/audio/zombie_die.wav",
	"player_hurt": "res://assets/audio/player_hurt.wav",
	"explosion": "res://assets/audio/explosion.wav",
	"pickup": "res://assets/audio/pickup.wav",
	"perk_pickup": "res://assets/audio/perk_pickup.wav",
	"ui_move": "res://assets/audio/ui_move.wav",
	"ui_select": "res://assets/audio/ui_select.wav",
	"boss_roar": "res://assets/audio/boss_roar.wav",
	"ambient_loop": "res://assets/audio/ambient_loop.wav",
}

var _streams: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
## 与 _voices 平行的占用时间戳，语音池满时抢最旧。
var _voice_stamp: Array[int] = []
var _stamp_counter: int = 0
## 同名音效上次触发的 ticks_msec，限流用。
var _last_ms: Dictionary = {}
var _music: AudioStreamPlayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus(BUS_SFX)
	_ensure_bus(BUS_MUSIC)
	for key: String in _PATHS:
		_streams[key] = load(_PATHS[key])
	for i: int in VOICE_COUNT:
		var p := AudioStreamPlayer.new()
		p.bus = BUS_SFX
		add_child(p)
		_voices.append(p)
		_voice_stamp.append(0)
	_start_music()
	# 启动即把持久化音量灌到 Master（GameSettings.apply_volume 是唯一实现）。
	# 先 ensure_loaded：Autoload 初始化时全仓无人碰过 GameSettings，不加载的话
	# apply_volume 灌的是静态默认 1.0，标题垫乐会无视存档音量全量播放。
	GameSettings.ensure_loaded()
	GameSettings.apply_volume()
	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.player_fired.connect(_on_player_fired)
	EventBus.player_dry_fire.connect(_on_dry_fire)
	EventBus.reload_started.connect(_on_reload_started)
	EventBus.reload_finished.connect(_on_reload_finished)
	EventBus.zombie_hit.connect(_on_zombie_hit)
	EventBus.zombie_died.connect(_on_zombie_died)
	EventBus.player_hit.connect(_on_player_hit)
	EventBus.supply_picked_up.connect(_on_supply_picked_up)
	EventBus.perk_taken.connect(_on_perk_taken)
	EventBus.special_skill_started.connect(_on_special_skill_started)
	EventBus.boss_spawned.connect(_on_boss_spawned)
	EventBus.game_state_changed.connect(_on_game_state_changed)

# ── 总线与音乐 ──────────────────────────────────────────────────

func _ensure_bus(name: String) -> void:
	if AudioServer.get_bus_index(name) != -1:
		return
	AudioServer.add_bus()
	var idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, name)
	AudioServer.set_bus_send(idx, "Master")

## 垫乐不挂场景：Autoload 自启循环，title / main 均覆盖。
## wav 导入默认不循环，这里运行时把流改成整段 FORWARD 循环（8s 无缝）。
func _start_music() -> void:
	var stream := load(_PATHS["ambient_loop"]) as AudioStreamWAV
	if stream == null:
		push_error("AudioManager: ambient_loop.wav 加载失败，垫乐静默。")
		return
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length() * stream.mix_rate)
	_music = AudioStreamPlayer.new()
	_music.bus = BUS_MUSIC
	_music.stream = stream
	add_child(_music)
	_music.play()

# ── 播放 API ────────────────────────────────────────────────────

## UI/调试统一入口。pitch 变调（弱点升调等），volume_db 相对 SFX 总线。
func play(sfx_name: String, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	var stream: AudioStream = _streams.get(sfx_name)
	if stream == null:
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_last_ms.get(sfx_name, -THROTTLE_MS)) < THROTTLE_MS:
		return
	_last_ms[sfx_name] = now
	var idx := _grab_voice()
	var p := _voices[idx]
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()
	_voice_stamp[idx] = _stamp_counter
	_stamp_counter += 1

## 探针/调试：当前正在发声的 SFX 语音数（不含 Music）。
func debug_active_voices() -> int:
	var n := 0
	for p in _voices:
		if p.playing:
			n += 1
	return n

## 语音池轮转：有空语音用空的；全满抢时间戳最旧的。
func _grab_voice() -> int:
	for i: int in VOICE_COUNT:
		if not _voices[i].playing:
			return i
	var oldest := 0
	for i: int in VOICE_COUNT:
		if _voice_stamp[i] < _voice_stamp[oldest]:
			oldest = i
	_voices[oldest].stop()
	return oldest

# ── UI 音效公共入口（面板后续接入用；本包不改既有面板 UI）────────

func play_ui_move() -> void:
	play("ui_move")

func play_ui_select() -> void:
	play("ui_select")

# ── 事件接线 ────────────────────────────────────────────────────

## 枪声分流：一发多弹丸即霰弹（WeaponData.pellets），兜底显式契约字段
## shotgun_viewmodel —— 不用 display_name 或贴图名判断，改名就断。
func _on_player_fired(weapon_data: Resource, _recoil: float) -> void:
	var wd := weapon_data as WeaponData
	var is_shotgun: bool = wd != null and (wd.pellets > 1 or wd.shotgun_viewmodel)
	play("shoot_shotgun" if is_shotgun else "shoot_pistol")

func _on_dry_fire() -> void:
	play("dry_fire")

func _on_reload_started(_duration: float) -> void:
	play("reload_start")

func _on_reload_finished() -> void:
	play("reload_end")

## 弱点命中音高更高：打击点价值用音色区分，玩家不用看伤害数字也知道打中了。
func _on_zombie_hit(_zombie: Node, _damage: float, is_weakspot: bool) -> void:
	play("zombie_hit", 1.25 if is_weakspot else 1.0)

func _on_zombie_died(_zombie: Node, _killer: Node) -> void:
	play("zombie_die")

func _on_player_hit(_damage: float, _source: Node) -> void:
	play("player_hurt")

func _on_supply_picked_up(_kind: int, _amount: int) -> void:
	play("pickup")

func _on_perk_taken(_perk: String) -> void:
	play("perk_pickup")

## 特感技能起手：没有专用采样，用 zombie_hit 降调当低吼（skill_roar 独立限流桶）。
func _on_special_skill_started(_kind: int, _user: Node) -> void:
	play("skill_roar", 0.75)

func _on_boss_spawned(_boss: Node, _title: String, _max_health: float) -> void:
	play("boss_roar")

## 状态切换清残留：死亡 / 通关 / 暂停瞬间清空；PLAYING（含恢复）不清，
## 否则将来面板把 ui_select 接到恢复按钮时点击音会被立即掐断。
func _on_game_state_changed(new_state: int) -> void:
	if new_state == int(GameManager.GameState.PLAYING):
		return
	for p in _voices:
		p.stop()

func _on_settings_changed() -> void:
	GameSettings.apply_volume()
