## 自爆特效（specials bundle，审计 §5.6 B.0）：billboard 火光 + 地面扩散环。
## class_name: ExplosionFx
## 挂载节点类型: 不是节点 —— 纯静态入口，运行时自建节点 0.3 秒后自清理。
## 硬约束: 无光照、无 Light3D（探针断言全程场景树里没有 Light3D）。
class_name ExplosionFx
extends RefCounted

const FLASH_TEXTURE := preload("res://assets/fx/muzzle_flash.png")
const FLASH_TIME := 0.22
const RING_TIME := 0.25
const TOTAL_TIME := 0.3

## 在 parent 下播放一次爆炸。pos 为爆心（世界坐标），radius 为伤害半径。
static func play(parent: Node, pos: Vector3, radius: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var holder := Node3D.new()
	holder.name = "ExplosionFx"
	holder.position = pos
	parent.add_child(holder)

	var flash := Sprite3D.new()
	flash.texture = FLASH_TEXTURE
	flash.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	flash.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	flash.no_depth_test = true
	flash.pixel_size = 0.05
	flash.scale = Vector3(6.0, 6.0, 6.0)
	holder.add_child(flash)

	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius * 0.42
	mesh.outer_radius = radius * 0.5
	mesh.rings = 16
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.55, 0.16, 0.9)
	mesh.material = mat
	ring.mesh = mesh
	ring.scale = Vector3(0.12, 1.0, 0.12)
	holder.add_child(ring)

	var tw := holder.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3.ONE, RING_TIME).set_ease(Tween.EASE_OUT)
	tw.tween_property(flash, "scale", Vector3(9.0, 9.0, 9.0), FLASH_TIME).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(maxf(TOTAL_TIME - RING_TIME, 0.01))
	tw.chain().tween_callback(holder.queue_free)
