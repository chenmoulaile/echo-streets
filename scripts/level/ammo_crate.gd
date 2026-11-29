## 弹药补给箱（Area3D，玩家触碰一次性补备弹）。
## class_name AmmoCrate
## 挂载节点类型: Area3D（SupplyLayer 按 data.supply_points 生成）
## 依赖信号: 发出 EventBus.supply_picked_up / ammo_changed
## 节点路径假设: 挂在 World 下；检测 Player（INTERACT 层 vs PLAYER 掩码）。
## 与 PDF 的对应: 推进段「资源拾取」(p.4)；弹药经济最小补给（审计 §5.5 E）。
## 一次性：body_entered 命中玩家后补弹、隐藏、关监测，不再重复触发。
class_name AmmoCrate
extends Area3D

const BOX_SIZE := Vector3(0.55, 0.32, 0.36)
const SHOTGUN_RESERVE := 6
const DEFAULT_RESERVE := 24

func _ready() -> void:
	add_to_group("AmmoCrate")
	collision_layer = GameLayers.INTERACT
	collision_mask = GameLayers.PLAYER
	monitoring = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = BOX_SIZE
	shape.shape = box
	add_child(shape)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = BOX_SIZE
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = load("res://assets/sprites/ammo_box.png") as Texture2D
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mi.material_override = mat
	mi.position.y = BOX_SIZE.y * 0.5
	add_child(mi)
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if not body.is_in_group(GameLayers.GROUP_PLAYER):
		return
	_grant(body)
	visible = false
	monitoring = false
	set_deferred("monitoring", false)

## 遍历玩家武器槽，给每把枪补备弹；随后补发一次当前手持武器的弹药信号。
func _grant(player: Node) -> void:
	var weapons: Array[Weapon] = _collect_weapons(player)
	var last_gained: int = 0
	var active: Weapon = _active_weapon(player)
	for w: Weapon in weapons:
		var amount: int = SHOTGUN_RESERVE if w.data.shotgun_viewmodel else DEFAULT_RESERVE
		last_gained += w.add_reserve(amount)
	# add_reserve 只广播非手持武器的弹药会覆盖 HUD，这里补发手持武器的真实数值
	if active != null:
		EventBus.ammo_changed.emit(active.mag_ammo(), active.reserve_ammo())
	EventBus.supply_picked_up.emit(0, last_gained)

func _collect_weapons(player: Node) -> Array[Weapon]:
	var out: Array[Weapon] = []
	var mount: Node = player.get_node_or_null(^"CameraRig/Camera3D/WeaponMount")
	if mount == null:
		return out
	for child: Node in mount.get_children():
		if child is Weapon:
			out.append(child as Weapon)
	return out

func _active_weapon(player: Node) -> Weapon:
	if player is Player:
		return (player as Player).active_weapon()
	return null