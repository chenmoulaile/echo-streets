## 像素 HUD 总装层：HudWidgets（血量/弹药/准星/命中反馈/枪械贴图/枪口火光）
## + 状态文字部件 HudStatus（章节/波次/击杀/威胁/死亡提示/横幅/教程）
## + EventBus 接线。本文件只做装配、接线与转发；读数部件的绘制与动画在
## scripts/ui/hud_widgets.gd 与 scripts/ui/hud_status.gd（PDF 红线：单文件 ≤300，
## 2026-11 拆分把状态文字搬去了 HudStatus）。
## class_name: Hud
## 挂载节点类型: CanvasLayer（放在 main.tscn 的 UI 层，独立于 3D 世界）
## 依赖信号: EventBus.player_health_changed / ammo_changed / reload_started /
##           reload_cancelled / reload_finished / weapon_switched / player_fired /
##           player_dry_fire / player_hit / zombie_hit / kill_count_changed /
##           wave_started / zombie_count_changed / director_pressure_changed /
##           game_state_changed / chapter_started / ads_changed / tutorial_step
## 节点路径假设: 无。所有子节点在 _build_ui() 里用代码创建 —— 手写大型 .tscn 的
##               格式风险高于收益，且 HUD 需要按 480x270 逻辑分辨率精确摆放。
class_name Hud
extends CanvasLayer

var _root: Control
var _widgets: HudWidgets
var _status: HudStatus
## ChapterFlow 探针靠 hud.get("_chapter_title") 断言横幅标题，必须保留此成员，
## 指向 HudStatus 内部的标题标签。
var _chapter_title: Label
var _pressure_word: String = "CALM"
var _alive: int = 0

func _ready() -> void:
	layer = 2
	_build_ui()
	_connect_bus()
	_widgets.set_health(100.0, 100.0)
	# 主动拉取初始状态：Player._ready 里的 _equip(0, true) 同步发 weapon_switched，
	# 那时本 HUD 还没接线（节点顺序上 Hud 在 Player 之后），信号已被丢弃。
	# 只靠信号推送会让枪械贴图与弹药数字停在默认值。
	_pull_initial_state.call_deferred()

func _exit_tree() -> void:
	_disconnect_bus()

func _process(delta: float) -> void:
	_status.tick(delta)

# ── UI 构建 ─────────────────────────────────────────────────────

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_widgets = HudWidgets.new()
	_root.add_child(_widgets)

	_status = HudStatus.new()
	_root.add_child(_status)
	_chapter_title = _status.title_label()

# ── 初始状态拉取 ────────────────────────────────────────────────

## 从场景里的 Player 拉一次当前武器与血量（幂等，找不到就静默跳过）
func _pull_initial_state() -> void:
	var player: Node = get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER)
	if player == null:
		return
	if player.has_method(&"active_weapon"):
		var weapon: Weapon = player.call(&"active_weapon") as Weapon
		if weapon != null and weapon.data != null:
			_apply_weapon(weapon.data)
			_widgets.set_ammo(weapon.mag_ammo(), weapon.reserve_ammo())
	var hp: Node = player.get_node_or_null(^"HealthComponent")
	if hp != null and hp.has_method(&"current_health"):
		_widgets.set_health(float(hp.call(&"current_health")),
			float(hp.get(&"max_health")))

func _apply_weapon(weapon_data: Resource) -> void:
	var wd: WeaponData = weapon_data as WeaponData
	if wd == null:
		return
	_widgets.set_weapon(wd)

# ── 事件接线 ────────────────────────────────────────────────────

func _connect_bus() -> void:
	EventBus.player_health_changed.connect(_on_health_changed)
	EventBus.ammo_changed.connect(_on_ammo_changed)
	EventBus.reload_started.connect(_on_reload_started)
	EventBus.reload_cancelled.connect(_on_reload_ended)
	EventBus.reload_finished.connect(_on_reload_ended)
	EventBus.weapon_switched.connect(_on_weapon_switched)
	EventBus.weapon_picked_up.connect(_on_weapon_picked_up)
	EventBus.player_fired.connect(_on_player_fired)
	EventBus.player_dry_fire.connect(_on_player_dry_fire)
	EventBus.player_hit.connect(_on_player_hit)
	EventBus.zombie_hit.connect(_on_zombie_hit)
	EventBus.zombie_died.connect(_on_zombie_died)
	EventBus.kill_count_changed.connect(_on_kill_count_changed)
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.zombie_count_changed.connect(_on_zombie_count_changed)
	EventBus.director_pressure_changed.connect(_on_pressure_changed)
	EventBus.game_state_changed.connect(_on_game_state_changed)
	EventBus.chapter_started.connect(_on_chapter_started)
	EventBus.ads_changed.connect(_on_ads_changed)
	EventBus.tutorial_step.connect(_on_tutorial_step)

func _disconnect_bus() -> void:
	var pairs: Array = [
		[EventBus.player_health_changed, _on_health_changed],
		[EventBus.ammo_changed, _on_ammo_changed],
		[EventBus.reload_started, _on_reload_started],
		[EventBus.reload_cancelled, _on_reload_ended],
		[EventBus.reload_finished, _on_reload_ended],
		[EventBus.weapon_switched, _on_weapon_switched],
		[EventBus.weapon_picked_up, _on_weapon_picked_up],
		[EventBus.player_fired, _on_player_fired],
		[EventBus.player_dry_fire, _on_player_dry_fire],
		[EventBus.player_hit, _on_player_hit],
		[EventBus.zombie_hit, _on_zombie_hit],
		[EventBus.zombie_died, _on_zombie_died],
		[EventBus.kill_count_changed, _on_kill_count_changed],
		[EventBus.wave_started, _on_wave_started],
		[EventBus.zombie_count_changed, _on_zombie_count_changed],
		[EventBus.director_pressure_changed, _on_pressure_changed],
		[EventBus.game_state_changed, _on_game_state_changed],
		[EventBus.chapter_started, _on_chapter_started],
		[EventBus.ads_changed, _on_ads_changed],
		[EventBus.tutorial_step, _on_tutorial_step],
	]
	for pair: Array in pairs:
		var sig: Signal = pair[0]
		var cb: Callable = pair[1]
		if sig.is_connected(cb):
			sig.disconnect(cb)

# ── 信号回调（纯转发，读数与动画在 widgets / status 内部）────────

func _on_health_changed(current: float, max_value: float) -> void:
	_widgets.set_health(current, max_value)

func _on_ammo_changed(mag_ammo: int, reserve_ammo: int) -> void:
	_widgets.set_ammo(mag_ammo, reserve_ammo)

func _on_reload_started(duration: float) -> void:
	_widgets.begin_reload(duration)

func _on_reload_ended() -> void:
	_widgets.end_reload()

func _on_weapon_switched(weapon_data: Resource, _slot_index: int) -> void:
	_apply_weapon(weapon_data)

## 拾取到新武器：复用教程提示位（一次性、几秒后淡出），不新增常驻 UI。
## 提示里带键位数字 —— 玩家刚捡到枪最想知道的正是"怎么切到它"。
func _on_weapon_picked_up(weapon_data: Resource, slot_index: int) -> void:
	var wd: WeaponData = weapon_data as WeaponData
	if wd == null:
		return
	_status.show_tutorial("ACQUIRED  %s  -  PRESS %d" % [wd.display_name, slot_index + 1])

func _on_player_fired(_weapon_data: Resource, _recoil: float) -> void:
	_widgets.play_fire()

func _on_player_dry_fire() -> void:
	_widgets.play_dry()

func _on_player_hit(_damage: float, _source: Node) -> void:
	_widgets.play_player_hit()

func _on_zombie_hit(_zombie: Node, _damage: float, is_weakspot: bool) -> void:
	_widgets.play_hit_marker(is_weakspot)

## 击杀刻线只在玩家亲手打死时出：BOSS 召唤物自爆、陷阱等非玩家击杀不该给反馈。
func _on_zombie_died(_zombie: Node, killer: Node) -> void:
	var player: Node = get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER)
	if player != null and killer == player:
		_widgets.play_kill_marker()

func _on_ads_changed(aiming: bool) -> void:
	_widgets.set_aiming(aiming)

func _on_tutorial_step(_step: int) -> void:
	_status.show_tutorial(Tutorial.text_for(_step))

func _on_kill_count_changed(total_kills: int) -> void:
	_status.set_kills(total_kills)

func _on_wave_started(wave_index: int, _total_count: int) -> void:
	_status.set_wave(wave_index + 1)

func _on_zombie_count_changed(alive: int) -> void:
	_alive = alive
	_status.set_threat(_pressure_word, _alive)

func _on_pressure_changed(pressure: float) -> void:
	_pressure_word = "CALM"
	if pressure >= 0.85:
		_pressure_word = "CRITICAL"
	elif pressure >= 0.6:
		_pressure_word = "HIGH"
	elif pressure >= 0.3:
		_pressure_word = "ALERT"
	_status.set_threat(_pressure_word, _alive)

func _on_game_state_changed(new_state: int) -> void:
	match new_state:
		GameManager.GameState.PLAYING:
			_status.set_state_text("")
		GameManager.GameState.PAUSED:
			_status.set_state_text("PAUSED")
		GameManager.GameState.DEAD:
			_status.set_state_text("YOU DIED   -   R TO RETRY")
		GameManager.GameState.LEVEL_COMPLETE:
			# 只有打完最后一章才会进这个状态（中间章由 GameManager 直接换章）
			_status.set_state_text("DEMO CLEARED   -   R TO RESTART")
		_:
			_status.set_state_text("")

## 章节开场横幅 + 左上常驻章节号。横幅负责"宣布"，常驻块负责"定位"，
## 所以横幅放标题与目标，常驻块只放编号 —— 同一句话不出现两次。
func _on_chapter_started(index: int, total: int, title: String, objective: String) -> void:
	_status.show_chapter(index, total, title, objective)
	# 换章后波次序号从 1 重新开始，这里同步复位，避免沿用上一章的 WAVE 5
	_status.set_wave(1)
