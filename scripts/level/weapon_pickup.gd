## 武器拾取点（Area3D，玩家触碰即解锁对应武器）。
## class_name: WeaponPickup
## 挂载节点类型: Area3D（WeaponPickupLayer 按 ChapterData.weapon_pickups 生成）
## 依赖信号: 发出 EventBus.weapon_picked_up（由 Player.unlock_weapon 发）
## 节点路径假设: 挂在 World 下；检测 Player（INTERACT 层 vs PLAYER 掩码）。
##
## 为什么是触碰式而不是按 E：弹药箱（AmmoCrate）已经是触碰式，两者保持一致，
## 玩家不需要学第二种交互。拾取后立刻切到新枪，手感上就是"捡起来就用"。
## 一次性：命中玩家后隐藏并关监测。
class_name WeaponPickup
extends Area3D

const BOX_SIZE := Vector3(0.9, 0.5, 0.6)

## 要解锁的 WeaponData.pickup_id
var pickup_id: String = ""

func _ready() -> void:
	add_to_group("WeaponPickup")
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
	# 琥珀色染色：与普通弹药箱区分开，一眼看出"这个不一样"
	mat.albedo_color = Color(1.0, 0.86, 0.55, 1.0)
	mi.material_override = mat
	mi.position.y = BOX_SIZE.y * 0.5
	add_child(mi)
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if not body.is_in_group(GameLayers.GROUP_PLAYER):
		return
	# 已经解锁过（比如重开后又走了一遍）就不再弹提示，但仍然隐藏自己
	var slot: int = -1
	if body.has_method(&"unlock_weapon"):
		slot = int(body.call(&"unlock_weapon", pickup_id))
	visible = false
	monitoring = false
	set_deferred("monitoring", false)
	if slot < 0:
		push_warning("WeaponPickup: 玩家身上没有 pickup_id=%s 的武器。" % pickup_id)
