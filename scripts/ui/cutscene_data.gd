## 章节开场过场的数据层：每章 5 格分镜（截帧路径 + 字幕）与对应玩家位姿。
## 全 static 无状态。字幕口径与 HUD/教程一致：英文大写短句；
## 中文原意写在各章注释里供人工审稿。每格 ≤ 2 行、每行 ≤ 44 字符
## （WfCutsceneProbe 有断言，改文案先跑探针）。
## 分镜图是真实关卡截帧：tmp/CutsceneShots.gd（带窗口跑）按 poses_for 的位姿
## 把玩家摆进关卡逐格截帧，存 assets/cutscene/ch0N_k.png。
## 文案或章节布局改动后重跑截图管线刷新 PNG，再 --headless --import。
## 地点口径：只写游戏里真实存在的四章地点（大堂/办公层/商场中庭/天台），
## 不写 PDF 原文里的校区、实验室 —— 项目里没有那些关卡。
class_name CutsceneData
extends RefCounted

## 每格自动停留秒数。5 格 x 7.0 = 35 秒，落在任务书 30–60 秒区间。
const PANEL_TIME := 7.0

static func panels_for(chapter_index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match chapter_index:
		0:
			# ch01 节拍：幕墙外的城市静了四十分钟 → 电台叫你上天台 →
			# 大堂此刻是空的 → 检查弹药，正门从外面顶死 → 它们上来了，守住大堂
			out = [
				{"shot": "res://assets/cutscene/ch01_1.png",
					"text": "THE CITY BEYOND THE GLASS WENT\nQUIET FORTY MINUTES AGO"},
				{"shot": "res://assets/cutscene/ch01_2.png",
					"text": "THE RADIO SAYS: GET TO THE ROOFTOP"},
				{"shot": "res://assets/cutscene/ch01_3.png",
					"text": "THE LOBBY IS STILL EMPTY. FOR NOW."},
				{"shot": "res://assets/cutscene/ch01_4.png",
					"text": "CHECK YOUR AMMO. THE FRONT DOORS\nARE BARRED FROM OUTSIDE."},
				{"shot": "res://assets/cutscene/ch01_5.png",
					"text": "THEY ARE COMING UP. HOLD THE LOBBY."},
			]
		1:
			# ch02 节拍：电梯停在办公层 → 工位间有动静 → 玻璃会议室里的是同事 →
			# 别开那扇门 → 清出通往中庭的路
			out = [
				{"shot": "res://assets/cutscene/ch02_1.png",
					"text": "THE ELEVATOR STUCK ON THE OFFICE\nFLOOR"},
				{"shot": "res://assets/cutscene/ch02_2.png",
					"text": "SOMETHING SHUFFLES BETWEEN THE\nCUBICLES"},
				{"shot": "res://assets/cutscene/ch02_3.png",
					"text": "THE PEOPLE IN THE GLASS ROOM ARE\nSTILL YOUR COWORKERS"},
				{"shot": "res://assets/cutscene/ch02_4.png",
					"text": "DO NOT OPEN THAT DOOR"},
				{"shot": "res://assets/cutscene/ch02_5.png",
					"text": "CLEAR A PATH TO THE ATRIUM"},
			]
		2:
			# ch03 节拍：中庭广播还在放 → 扶梯卡在半程 → 二层环廊有影子 →
			# （补一拍：贴边推进）→ 守住中庭等电梯恢复
			out = [
				{"shot": "res://assets/cutscene/ch03_1.png",
					"text": "THE ATRIUM PA IS STILL PLAYING TO\nNO ONE"},
				{"shot": "res://assets/cutscene/ch03_2.png",
					"text": "THE ESCALATORS STUCK HALFWAY UP"},
				{"shot": "res://assets/cutscene/ch03_3.png",
					"text": "A SHADOW CROSSED THE SECOND FLOOR\nWALKWAY"},
				{"shot": "res://assets/cutscene/ch03_4.png",
					"text": "TAKE THE SERVICE LANE. STAY LOW."},
				{"shot": "res://assets/cutscene/ch03_5.png",
					"text": "HOLD THE ATRIUM UNTIL THE ELEVATOR\nWAKES UP"},
			]
		3:
			# ch04 节拍：天台风大 → 停机坪的灯还亮 → 最后一段路 →
			# 那东西也上来了 → 打完它
			out = [
				{"shot": "res://assets/cutscene/ch04_1.png",
					"text": "THE WIND UP HERE NEVER STOPS"},
				{"shot": "res://assets/cutscene/ch04_2.png",
					"text": "THE HELIPAD LIGHTS ARE STILL ON"},
				{"shot": "res://assets/cutscene/ch04_3.png",
					"text": "ONE LAST STRETCH. KEEP MOVING."},
				{"shot": "res://assets/cutscene/ch04_4.png",
					"text": "IT CLIMBED UP WITH YOU. THERE IS NO\nWAY DOWN"},
				{"shot": "res://assets/cutscene/ch04_5.png",
					"text": "KILL IT. END THE NIGHT."},
			]
		_:
			pass
	return out

## 截帧位姿：pos 是玩家身体落点（y 取地面），yaw_deg 绕 Y（0 = 朝 -Z），
## pitch_deg 为视线俯仰（正 = 抬头）。坐标来自各章 chapter_0N_*.gd 的布局注释。
## 原则：站在通行动线中央，别把相机怼进墙/道具里。
static func poses_for(chapter_index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match chapter_index:
		0:
			# 大堂 22x46，幕墙在 x=-11，前台在 z=-23，出生 (0,0,18) 朝 -Z
			out = [
				{"pos": Vector3(-6.0, 0.0, 8.0), "yaw_deg": 90.0, "pitch_deg": -5.0},
				{"pos": Vector3(0.0, 0.0, 12.0), "yaw_deg": 45.0, "pitch_deg": 18.0},
				{"pos": Vector3(0.0, 0.0, 16.0), "yaw_deg": 0.0, "pitch_deg": 0.0},
				{"pos": Vector3(0.0, 0.0, -16.0), "yaw_deg": 0.0, "pitch_deg": 0.0},
				{"pos": Vector3(0.0, 0.0, 4.0), "yaw_deg": 180.0, "pitch_deg": -8.0},
			]
		1:
			# 办公层 24x40，会议室 x=5.6（z=-11..-6 与 z=-1..4），工位 x=-8.6/-4.2
			out = [
				{"pos": Vector3(0.0, 0.0, 15.0), "yaw_deg": -20.0, "pitch_deg": 0.0},
				{"pos": Vector3(-4.0, 0.0, 6.0), "yaw_deg": 60.0, "pitch_deg": -5.0},
				{"pos": Vector3(0.0, 0.0, 1.0), "yaw_deg": -80.0, "pitch_deg": 0.0},
				{"pos": Vector3(3.0, 0.0, -3.0), "yaw_deg": -55.0, "pitch_deg": 0.0},
				{"pos": Vector3(0.0, 0.0, -10.0), "yaw_deg": 0.0, "pitch_deg": -5.0},
			]
		2:
			# 中庭 26x36 双层挑空，环廊 y=2.8，店铺 x=±9，出生 (0,0,15)
			out = [
				{"pos": Vector3(0.0, 0.0, 15.0), "yaw_deg": 0.0, "pitch_deg": 10.0},
				{"pos": Vector3(7.0, 0.0, 6.0), "yaw_deg": 115.0, "pitch_deg": 0.0},
				{"pos": Vector3(0.0, 0.0, 2.0), "yaw_deg": 0.0, "pitch_deg": 25.0},
				{"pos": Vector3(-7.0, 0.0, -4.0), "yaw_deg": -115.0, "pitch_deg": 5.0},
				{"pos": Vector3(0.0, 0.0, -6.0), "yaw_deg": 180.0, "pitch_deg": -10.0},
			]
		3:
			# 天台 30x34 开放空间，太阳能板两侧，出生 (0,0,12)
			out = [
				{"pos": Vector3(0.0, 0.0, 12.0), "yaw_deg": 0.0, "pitch_deg": 10.0},
				{"pos": Vector3(0.0, 0.0, 6.0), "yaw_deg": 0.0, "pitch_deg": -12.0},
				{"pos": Vector3(-6.0, 0.0, -4.0), "yaw_deg": 45.0, "pitch_deg": -5.0},
				{"pos": Vector3(0.0, 0.0, -10.0), "yaw_deg": 180.0, "pitch_deg": -2.0},
				{"pos": Vector3(5.0, 0.0, -8.0), "yaw_deg": -30.0, "pitch_deg": 0.0},
			]
		_:
			pass
	return out
