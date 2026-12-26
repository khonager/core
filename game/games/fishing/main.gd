extends "res://core/arena.gd"

# The same tide table supplies every seat. A missed hook consumes one cast.
enum { DRIFT, BITE, REEL, LANDED, SLIPPED }
const SURFACE := 348.0
const SEA := Color("87ffe6")
const ALERT := Color("ff755f")
const SUN := Color("ffe477")
const NAMES := ["Puffer", "Left boot", "Duck", "Angler", "Bones", "Ghost"]
const ART := [
	"res://games/fishing/pier.svg", "res://games/fishing/raft.svg",
	"res://games/fishing/puffer.svg", "res://games/fishing/boot.svg",
	"res://games/fishing/duck.svg", "res://games/fishing/angler.svg",
	"res://games/fishing/bones.svg", "res://games/fishing/ghost.svg"
]
var rods: Array[Dictionary] = []
var tide: Array[Vector3] = []
var lane: float
var gauge: float
var size_factor: float
var art: Array[Texture2D] = []

static func info() -> Dictionary:
	return {
		"id":"fishing", "title":"Absolutely Normal Fishing", "mode":"Free",
		"min":2, "max":8, "duration":38, "tagline":"Some of these fish have jobs.",
		"rules":["Most loot wins. Down for double.",
			"Press A at BITE! Hold A to reel.",
			"Release before red. X cools once."],
		"controls":["Depth","Hook / reel","Cool once"],
		"roles":["Angler"], "metric":"LOOT", "color":"78f2da", "assets":ART
	}

func begin() -> void:
	picture(ART[0], self, Vector2(640, 360)).z_index = -20
	for k in range(2, ART.size()):
		art.append(load(ART[k]))
	for k in 48:
		tide.append(Vector3(randf_range(1.45, 2.47), randi_range(0, 2), randf() * TAU))
	lane = 1240.0 / n
	gauge = minf(lane - 14, 278)
	size_factor = clampf(lane / 187.0, 0.78, 1.03)
	for i in n:
		var x := 20 + lane * (i + 0.5)
		var stage := Node2D.new()
		stage.position = Vector2(x, 289)
		stage.z_index = -6
		add_child(stage)
		var raft := picture(ART[1], stage, Vector2(0, 20))
		raft.scale.x = minf(1.53, lane / 168.0)
		var person = actor(i, stage, Vector2(-31 * size_factor, 0), size_factor, false)
		var badge := tag(i, self, Vector2(x - 31 * size_factor, 288 - 128 * size_factor))
		# Badges live above the fishing line even when a catch is lifted.
		var fish := Sprite2D.new()
		add_child(fish)
		fish.z_index = -1
		var q := {
			"x":x, "stage":stage, "person":person, "fish":fish, "tag":badge,
			"deep":false, "cast":0, "depth":444.0, "phase":DRIFT, "age":0.0,
			"heat":0.0, "progress":0.0, "ice":true, "slack":0.0, "reason":"",
			"wait":0.0, "attempt":0.0, "bot_held":false, "perfect":false,
			"lower":0.0, "upper":0.0, "brake":false, "release_now":false, "value":0, "kind":0
		}
		rods.append(q)
		_cast(i, q)
		_layout(q)
	status = "UP   Shallows +2      /      DOWN   Deep +4       •       Watch for BITE!"

func _cast(i: int, q: Dictionary) -> void:
	q.phase = DRIFT
	q.age = 0.0
	q.heat = 0.0
	q.progress = 0.0
	q.slack = 0.0
	q.ice = true
	q.perfect = false
	q.release_now = false
	q.wait = tide[q.cast].x
	# CPU angling uses the same line and button limits. Higher levels react
	# sooner, take more deep casts and release closer to maximum tension.
	if cpu(i):
		q.deep = randf() < [0.20, 0.51, 0.86][difficulty]
		q.attempt = randf_range(0.21, [1.32, 0.99, 0.49][difficulty])
		q.lower = randf_range(0.12, 0.32)
		q.upper = randf_range([0.60, 0.72, 0.82][difficulty], [1.08, 0.97, 0.95][difficulty])
		q.brake = randf() < [0.15, 0.51, 0.9][difficulty]
		q.bot_held = true

func _outcome(i: int, q: Dictionary, won: bool, message: String) -> void:
	q.phase = LANDED if won else SLIPPED
	q.age = 0.0
	q.reason = message
	var point := Vector2(q.x, SURFACE)
	if won:
		scores[i] += q.value
		burst(point, tint(i), 11)
		popup(Vector2(q.x, 244), "+%d" % q.value, SUN)
		sfx("combo" if q.ice else "score", 0.76 if not cpu(i) else 0.34)
	else:
		burst(point, SEA, 4)
		sfx("splash", 0.68 if not cpu(i) else 0.28)

func _hook(i: int, q: Dictionary) -> void:
	if q.age <= 0.32:
		q.perfect = true
		q.value += 1
		popup(Vector2(q.x, 356), "FAST  +1", SUN)
	q.phase = REEL
	q.age = 0.0
	q.heat = 0.09
	if not cpu(i):
		sfx("pop" if q.perfect else "pickup", 0.67)

func _reel(i: int, q: Dictionary, dt: float) -> void:
	var wind := held(i)
	var cool := tap(i, "x")
	if cpu(i):
		if q.heat > 0.69 and q.ice and q.brake:
			cool = true
		elif q.heat >= q.upper:
			q.bot_held = false
		elif q.heat < q.lower:
			q.bot_held = true
		wind = q.bot_held
	if cool and q.ice:
		q.ice = false
		q.heat = maxf(0.0, q.heat - 0.55)
		burst(Vector2(q.x, 650), SEA, 7)
		if not cpu(i):
			sfx("steam", 0.55)
	var tug := sin(q.age * 5 + tide[q.cast].z)
	if wind:
		q.slack = 0.0
		q.heat += dt * ((0.95 if q.deep else 0.70) + tug * 0.24)
		q.progress += dt * (0.445 if q.deep else 0.655)
	else:
		q.slack += dt
		q.heat = maxf(0.0, q.heat - 1.12 * dt)
		if q.slack > 0.5:
			q.progress = maxf(0.0, q.progress - dt * 0.15)
	if q.heat >= 0.61:
		q.release_now = true
	elif q.heat <= 0.22:
		q.release_now = false
	if q.heat >= 1.0:
		_outcome(i, q, false, "SNAP!")
	elif q.slack >= 1.48:
		_outcome(i, q, false, "ESCAPED")
	elif q.progress >= 1.0:
		if q.ice:
			q.value += 1
		_outcome(i, q, true, NAMES[q.kind] + "  +%d" % q.value)

func step(dt: float) -> void:
	for i in n:
		var q := rods[i]
		q.age += dt
		match q.phase:
			DRIFT:
				var turn := stick(i).y
				if absf(turn) > 0.55:
					q.deep = turn > 0
				q.depth = move_toward(q.depth, 515 if q.deep else 444, dt * 290)
				q.value = 4 if q.deep else 2
				q.kind = (int(tide[q.cast].y) + i) % 3 + (3 if q.deep else 0)
				if q.age >= q.wait:
					q.phase = BITE
					q.age = 0.0
					burst(Vector2(q.x, SURFACE), SUN, 6)
					if tap(i):
						_hook(i, q)
					elif not cpu(i):
						sfx("near", 0.7)
				elif tap(i):
					_outcome(i, q, false, "TOO SOON")
			BITE:
				var strike: bool = q.age >= q.attempt if cpu(i) else tap(i)
				if q.age > (0.87 if q.deep else 1.08):
					_outcome(i, q, false, "MISSED")
				elif strike:
					_hook(i, q)
			REEL:
				_reel(i, q, dt)
			LANDED, SLIPPED:
				if q.age >= (0.85 if q.phase == LANDED else 0.64):
					q.cast += 1
					_cast(i, q)
		_layout(q)
	if elapsed > 3.0:
		status = "Most loot wins     •     Fast hook +1     •     Land without X +1"
	if left < 6.0:
		status = "LAST CALL     •     Up for a quick catch      /      Down for double"
	if left <= 0.0:
		finish(leaders() if scores.max() > 0 else [], "The lake would like its stuff back.")

func _layout(q: Dictionary) -> void:
	var sway := sin(3.2 * elapsed + q.x * 0.014)
	var drift := 0.0 if reduced else sway * 3.2
	q.stage.position.y = 289 + drift
	q.tag.position.y = q.stage.position.y - 128 * size_factor
	var pose_name := "hold"
	if q.phase == LANDED:
		pose_name = "win"
	elif q.phase == SLIPPED:
		pose_name = "stumble"
	q.person.pose(pose_name, elapsed)
	q.person.rotation = 0.0 if reduced or q.phase != REEL else 0.04 - 0.2 * q.heat
	var fish: Sprite2D = q.fish
	fish.texture = art[q.kind]
	fish.visible = q.phase != SLIPPED
	var depth := lerpf(q.depth, SURFACE + 9, minf(q.progress, 1.0))
	var bob := 0.0 if reduced else 6.0 * sway
	var center: float = q.x + 12
	if q.phase == DRIFT:
		center += lerpf(minf(gauge * 0.3, lane * 0.5 - 60), 0.0, pow(q.age / q.wait, 2))
		fish.modulate = Color("7db9d6bc")
	else:
		fish.modulate = Color.WHITE
	fish.position = Vector2(center, depth + bob)
	var zoom := 0.68
	fish.rotation = -0.07 * sway if not reduced else 0.0
	if q.phase == REEL and not reduced:
		fish.rotation = -0.4 + 0.22 * sin(elapsed * 15)
	if q.phase == LANDED:
		var lift := 1.0 if reduced else smoothstep(0.0, 0.27, q.age)
		fish.position = Vector2(q.x, lerpf(SURFACE, 452, lift))
		zoom = lerpf(0.68, minf(1.15, gauge / 136), lift)
	fish.scale = Vector2.ONE * zoom

func _draw() -> void:
	for k in 35:
		var off := 0.0 if reduced else elapsed * (10.0 + k % 9)
		var pt := Vector2(35 + k * 241 % 1210, 611 - fposmod(k * 74 + off, 238))
		draw_arc(pt, 2 + k % 6, 0.2, 5.91, 16, Color("a5ffed65"), 2, true)
	for i in n:
		var q := rods[i]
		var x: float = q.x
		if i != 0:
			var barrier: float = x - lane * 0.5
			draw_dashed_line(Vector2(barrier, 358), Vector2(barrier, 608), Color("b9e6f448"), 2, 11)
		var color := tint(i)
		var stage_y: float = q.stage.position.y
		var anchor := Vector2(x - 19, stage_y - 40 * size_factor)
		var tip := Vector2(x + minf(gauge * 0.39, 93), stage_y - 106 * size_factor)
		var bend: float = q.heat * 48 if q.phase == REEL else 0
		tip.y += bend
		if q.phase not in [LANDED, SLIPPED]:
			_line(q, anchor, tip, color)
		_gauge(q, x, color)

func _line(q: Dictionary, anchor: Vector2, tip: Vector2, c: Color) -> void:
	var arch := Curve2D.new()
	arch.add_point(anchor, Vector2.ZERO, Vector2(28, -63))
	arch.add_point(tip, Vector2(-24, -45 * q.heat - 4))
	var points := arch.tessellate()
	draw_polyline(points, INK, 10, true)
	draw_polyline(points, c, 4, true)
	draw_circle(anchor, 10, INK)
	draw_circle(anchor, 6, SUN)
	var fish: Vector2 = q.fish.position
	var hook := Vector2(q.x - 19, fish.y - 2)
	if q.phase != DRIFT:
		var lip := Vector2(-29, 0)
		if q.kind == 1: lip.y = 11
		if q.kind == 2: lip.y = -7
		hook = fish + lip.rotated(q.fish.rotation)
	var float_pos := Vector2(q.x + 27, SURFACE + (13 if q.phase == BITE else 0))
	var line := PackedVector2Array([tip, float_pos, hook - Vector2(0, 8)])
	draw_polyline(line, Color("142344ad"), 5, true)
	draw_polyline(line, Color("f6ffdf"), 2.5, true)
	draw_arc(hook - Vector2(7, 6), 7, 0, PI * 1.12, 16, PAPER, 3, true)
	draw_circle(float_pos, 12, INK)
	draw_circle(float_pos, 9, SUN if q.phase == BITE else ALERT)
	draw_line(float_pos - Vector2(10, 0), float_pos + Vector2(10, 0), PAPER, 4)
	draw_line(float_pos - Vector2(0, 10), float_pos - Vector2(0, 17), INK, 4)

func _gauge(q: Dictionary, x: float, color: Color) -> void:
	var caption := "WAIT"
	var color_hint := PAPER
	var width := minf(154, gauge)
	var text := ("DEEP  +4" if q.deep else "SHALLOW  +2")
	if q.phase == BITE:
		caption = "A   BITE!"
		color_hint = SUN
	elif q.phase == REEL:
		caption = "HOLD A"
		color_hint = SEA
		if q.release_now:
			caption = "LET GO"
			color_hint = ALERT
		elif q.slack > 0.88:
			caption = "A   HURRY!"
			color_hint = SUN
		text = "X   COOL" if q.ice else "COOL USED"
	elif q.phase == LANDED or q.phase == SLIPPED:
		caption = "GOT IT!" if q.phase == LANDED else q.reason
		text = q.reason if q.phase == LANDED else "TRY AGAIN"
		color_hint = SUN if q.phase == LANDED else ALERT
	# A fixed prompt and tension bar let a player track one lane through a
	# hook, release and recovery without shifting focus halfway through.
	var tag_y := 575.0
	var pulse := 1.0
	if q.phase == BITE and not reduced:
		pulse += 0.06 * sin(13 * q.age)
	tile(x - width * 0.5, tag_y - 20, width, 40, INK, color_hint, 3, 12, 3)
	word(x, tag_y - 1, caption, roundi(25 * pulse), color_hint, width - 12, true)
	if q.phase == REEL:
		tile(x - width / 2, 598, width, 9, INK, INK, 1, 4)
		tile(x - width / 2, 598, width * clampf(q.progress, 0.01, 1.0), 9, SEA, INK, 1, 4)
	var l := x - gauge * 0.5
	tile(l, 613, gauge, 83, Color("15162bef"), color, 3, 16, 5)
	word(x, 635, text, 21, SUN if q.phase == LANDED else PAPER, gauge - 13)
	var span := gauge - 26
	tile(l + 13, 655, span, 25, Color("363a56"), INK, 2, 7)
	if q.phase == REEL:
		var fill_width := clampf(q.heat, 0.0, 1.0) * span
		draw_rect(Rect2(l + 13 + span * 0.74, 656, span * 0.26, 23), Color("952947"))
		for k in range(0, int(span * 0.26) - 6, 9):
			var base := l + 13 + span * 0.74 + k
			draw_line(Vector2(base, 678), Vector2(base + 7, 656), ALERT, 2)
		if fill_width > 1:
			tile(l + 13, 655, fill_width, 25, ALERT if q.heat > 0.61 else SEA, INK, 2, 5)
		var needle := l + 13 + fill_width
		poly([needle - 8, 648, needle + 8, 648, needle, 661], PAPER)
	elif q.phase == BITE:
		tile(l + 13, 655, span * maxf(0.0, 1.0 - q.age / (0.87 if q.deep else 1.08)), 25, SUN, INK, 2, 5)
	elif q.phase == LANDED:
		word(x, 667, "NO X  +1" if q.ice else ("FAST  +1" if q.perfect else "LANDED"), 17, SUN, span - 5)
	else:
		word(x, 667, "A   AT BITE", 17, color, span - 5)
