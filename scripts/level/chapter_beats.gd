## 五段式节拍表（PDF 二(一)：整备→推进→事件→喘息→高潮）。
## class_name ChapterBeats
## 全 static：四个章节脚本的 _waves(d) 改成一行 ChapterBeats.apply(d.id, d)，
## 节拍参数集中在此，避免写回章节文件（章节文件已贴 300 行红线）。
## 波次参数顺序：d.wave(total, max_alive, interval, special_ratio, speed, health,
##   prepare, rest, kind, hold)。
class_name ChapterBeats
extends RefCounted

## 补给箱落点（每章一组，站在地面、不与刷怪点/几何重合）。
const SUPPLY := {
	"chapter_01": [
		Vector3(-8.5, 0, -16), Vector3(8.5, 0, -16),
		Vector3(-8.5, 0, -7), Vector3(8.5, 0, -7),
		Vector3(-8.5, 0, 1), Vector3(8.5, 0, 1),
		Vector3(-8.5, 0, 12), Vector3(8.5, 0, 12),
	],
	"chapter_02": [
		Vector3(2.5, 0, 11), Vector3(2.5, 0, 5),
		Vector3(2.5, 0, -1), Vector3(2.5, 0, -7),
		Vector3(2.5, 0, -13), Vector3(-2.5, 0, 11),
		Vector3(-2.5, 0, -1), Vector3(-2.5, 0, -13),
	],
	"chapter_03": [
		Vector3(4, 0, 12), Vector3(4, 0, 6),
		Vector3(4, 0, 0), Vector3(4, 0, -6),
		Vector3(-4, 0, 12), Vector3(-4, 0, 6),
		Vector3(-4, 0, 0), Vector3(-4, 0, -6),
	],
	"chapter_04": [
		Vector3(-8, 0, 8), Vector3(8, 0, 8),
		Vector3(-8, 0, 2), Vector3(8, 0, 2),
		Vector3(-8, 0, -4), Vector3(8, 0, -4),
		Vector3(-8, 0, -10), Vector3(8, 0, -10),
		Vector3(-4, 0, 10), Vector3(4, 0, 10),
	],
}

static func apply(chapter_id: String, d: ChapterData) -> void:
	match chapter_id:
		"chapter_02":
			_beats_02(d)
		"chapter_03":
			_beats_03(d)
		"chapter_04":
			_beats_04(d)
		_:
			_beats_01(d)
	var pts: Array = SUPPLY.get(chapter_id, [])
	if not pts.is_empty():
		d.add_supply(pts)

## S1 整备 20s / S2 推进 / S3 尸潮 / S4 喘息 / S5 高潮（BOSS 由 BossEncounter 生成）
static func _beats_01(d: ChapterData) -> void:
	d.wave(0, 0, 1.0, 0.0, 1.00, 1.00, 20.0, 0.0, "prep")
	d.wave(18, 8, 1.6, 0.04, 1.00, 1.00, 2.5, 5.0)
	d.wave(34, 22, 0.55, 0.14, 1.08, 1.12, 3.0, 4.0, "horde")
	d.wave(5, 3, 3.0, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")
	d.wave(6, 6, 1.5, 0.0, 1.00, 1.00, 3.0, 0.0, "climax")

## S1 整备 / S2 推进 / S3 特感组合战 / S4 喘息 / S5 高潮
static func _beats_02(d: ChapterData) -> void:
	d.wave(0, 0, 1.0, 0.0, 1.00, 1.00, 20.0, 0.0, "prep")
	d.wave(20, 8, 1.5, 0.08, 1.02, 1.05, 2.5, 5.0)
	d.wave(24, 12, 1.1, 0.50, 1.10, 1.16, 3.0, 4.0, "squad")
	d.wave(6, 3, 2.8, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")
	d.wave(8, 8, 1.4, 0.0, 1.00, 1.00, 3.0, 0.0, "climax")

## S1 整备 / S2 推进 / S3 守点 45s / S4 喘息 / S5 高潮
static func _beats_03(d: ChapterData) -> void:
	d.wave(0, 0, 1.0, 0.0, 1.00, 1.00, 20.0, 0.0, "prep")
	d.wave(22, 10, 1.4, 0.10, 1.04, 1.08, 2.5, 5.0)
	d.wave(40, 16, 1.1, 0.20, 1.10, 1.20, 3.0, 4.0, "hold", 45.0)
	d.wave(6, 3, 2.8, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")
	d.wave(8, 8, 1.4, 0.0, 1.00, 1.00, 3.0, 0.0, "climax")

## S1 整备 25s / S2 推进 / S3 守点 60s / S4 喘息 / S5 高潮
static func _beats_04(d: ChapterData) -> void:
	d.wave(0, 0, 1.0, 0.0, 1.00, 1.00, 25.0, 0.0, "prep")
	d.wave(24, 10, 1.3, 0.12, 1.06, 1.10, 2.5, 5.0)
	d.wave(44, 20, 1.0, 0.26, 1.12, 1.20, 3.0, 4.0, "hold", 60.0)
	d.wave(8, 4, 2.5, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")
	d.wave(8, 8, 1.2, 0.0, 1.00, 1.00, 3.0, 0.0, "climax")