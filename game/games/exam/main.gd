extends "res://core/arena.gd"
# Five pages, two different questions about each. There are no text questions.
const ROOT := "res://games/exam/"
const ART := [ROOT+"class.svg", ROOT+"owl.svg", ROOT+"snail.svg", ROOT+"boot.svg",
	ROOT+"ufo.svg", ROOT+"cake.svg", ROOT+"duck.svg", ROOT+"cactus.svg",
	ROOT+"eye.svg", ROOT+"key.svg"]
const GOLD := Color("ffdb67")
const MINT := Color("84fcd1")
const SKY := Color("78dcff")
const RED := Color("ff7e7b")
const CARD := Color("fff3d4")
const STUDY := 2.8
const VOTE := 2.1
const RESULT := 0.90
const FAST := 0.90
const SHEET := STUDY + 2.0 * (VOTE + RESULT)
enum { LOOK, ASK, MARK }
var faces: Array[Texture2D] = []
var owl: Sprite2D
var students: Array = []
var cards: Array = []
var choices: Array = []
var targets: Array = []
var page := -1
var phase := LOOK
var question := -1
var spot := -1
var age := 0.0
var lane := 0.0

static func info() -> Dictionary:
	return {
		"id":"exam", "title":"The Very Final Exam", "mode":"Free", "min":2, "max":8,
		"duration":44, "tagline":"Our invigilator has eyes in the back of his head.",
		"rules":["Memorise each numbered picture.", "Find two hidden pictures per page.", "Right +2. Fast +3. Wrong costs 1."],
		"controls":["Left / Right", "Pick left", "Pick right"],
		"roles":["Student"], "metric":"MARKS", "color":"78e1be",
		"assets":ART, "prop":ART[1]
	}

func begin() -> void:
	picture(ART[0], self, Vector2(640, 360)).z_index = -20
	owl = picture(ART[1], self, Vector2(146, 312), 0.84)
	for index in range(2, ART.size()):
		faces.append(load(ART[index]))
	lane = minf(1192.0 / n, 274.0)
	for i in n:
		var x := 640.0 + (i - (n - 1) * 0.5) * lane
		var rig = actor(i, self, Vector2(x, 650), 1.0, false)
		students.append({"rig":rig, "x":x, "pick":-1, "fast":false, "swing":0,
			"latch":false, "last":-1.0, "memory":[], "thinks":0.0})
	_open(0)

func _open(p: int) -> void:
	page = p
	phase = LOOK
	age = 0.0
	question = -1
	cards = range(faces.size())
	cards.shuffle()
	cards.resize([3,4,5,5,6][p])
	targets = range(cards.size())
	targets.shuffle()
	status = "PAGE   %d / 5     •     Remember the order. Two questions per page." % (p + 1)
	for i in n:
		var s = students[i]
		s.pick = -1
		s.memory = cards.duplicate()
		# Bots encode a noisy copy of the visible row. They do not read
		# the answer key when asked, and longer rows are harder.
		if cpu(i):
			for k in cards.size():
				if randf() < [0.54, 0.33, 0.12][difficulty] + p * 0.065:
					s.memory[k] = -1
	if p > 0: sfx("zip", 0.68)

func _ask(q: int) -> void:
	question = q
	phase = ASK
	spot = targets[q]
	var distractors := cards.duplicate()
	distractors.erase(cards[spot])
	choices = [cards[spot], distractors.pick_random()]
	choices.shuffle()
	for i in n:
		var s = students[i]
		s.pick = -1
		s.swing = 0
		s.thinks = randf_range(0.52, 1.41) + [0.34, 0.08, -0.31][difficulty] + 0.035 * page
	status = "PAGE   %d / 5     •     QUESTION   %d / 2     •     One answer each. Wrong costs 1." % [page+1, q+1]
	sfx("snap", 0.80)

func _mark() -> void:
	phase = MARK
	var correct := choices.find(cards[spot])
	var hits := 0
	for i in n:
		var s = students[i]
		if s.pick < 0: continue
		if s.pick == correct:
			s.swing = 3 if s.fast else 2
			hits += 1
			burst(Vector2(s.x, 562), tint(i), 5)
		else:
			s.swing = -mini(scores[i], 1)
		scores[i] += s.swing
	status = "PAGE   %d / 5     •     %d of %d got it right     •     %s" % [page+1, hits, n,
		"Suspiciously good." if hits == n else ("The owl weeps." if hits == 0 else "Keep your eyes on your own desk.")]
	sfx("stamp", 0.85)

func _decide(i: int, s: Dictionary) -> int:
	# A fresh stick tilt is an alternative to either button. Keep held
	# directions latched across a reveal so they cannot submit twice.
	var horizontal := stick(i).x
	var edge: bool = not s.latch and absf(horizontal) > 0.47
	if absf(horizontal) < 0.24: s.latch = false
	elif edge: s.latch = true
	if phase != ASK or s.pick != -1: return -1
	if cpu(i):
		if age < s.thinks: return -1
		var known := choices.find(s.memory[spot])
		return known if known >= 0 else randi() % 2
	if tap(i): return 0
	if tap(i, "x"): return 1
	if edge: return int(horizontal > 0)
	return -1

func step(_dt: float) -> void:
	var p := mini(int(elapsed / SHEET), 4)
	if p != page: _open(p)
	var when := elapsed - p * SHEET
	if when < STUDY:
		age = when
	else:
		var q := mini(int((when - STUDY) / (VOTE + RESULT)), 1)
		if q != question: _ask(q)
		age = when - STUDY - q * (VOTE + RESULT)
		if age >= VOTE:
			if phase == ASK: _mark()
			age -= VOTE
	for i in n:
		var s = students[i]
		var vote := _decide(i, s)
		if vote >= 0:
			s.pick = vote
			s.fast = age <= FAST
			s.last = elapsed
			if not cpu(i): sfx("click", 0.64)
		var pose := "idle"
		if phase == ASK and s.pick >= 0: pose = "hold"
		if phase == MARK: pose = "win" if s.swing > 0 else "lose"
		s.rig.pose(pose, elapsed, 1 if s.x <= 640 else -1)
		if not reduced:
			s.rig.position.y = 650 - maxf(0, 1 - (elapsed - s.last) * 5) * 9
	if not reduced:
		owl.position.y = 309 + 6 * sin(elapsed * 3)
		owl.rotation = 0.045 * sin(elapsed * 2.3) - (0.13 if phase == MARK else 0.0)
	if left <= 0.0:
		finish(leaders() if scores.max() > 0 else [], "The owl has eaten your permanent record.")

func _icon(index: int, x: float, y: float, size: float) -> void:
	draw_texture_rect(faces[index], Rect2(x-size/2, y-size/2, size, size), false)

func _card(index: int, x: float, y: float, width: float, height: float) -> void:
	var selected := phase != LOOK and index == spot
	var showing := phase == LOOK or (phase == MARK and selected)
	var outline := GOLD if selected else INK
	var offset := 0.0
	if not reduced and phase == LOOK:
		offset = 12.0 * (1.0 - smoothstep(0.0, 0.26, age - 0.035 * index))
	y += offset
	tile(x-width/2, y-height/2, width, height, CARD if showing else Color("273252"), outline, 5, 16, 7)
	if showing:
		_icon(cards[index], x, y+5, minf(height-10, width-6))
	else:
		tile(x-width/2+10, y-height/2+10, width-20, height-20, Color("53468a") if selected else Color("283c5c"), GOLD if selected else Color("527080"), 3, 10)
		if selected:
			twinkle(Vector2(x-39, y+14), 8, GOLD)
			twinkle(Vector2(x+34, y-18), 9, GOLD)
			word(x, y+5, "?", 86, GOLD, 70, true, 6)
		else:
			twinkle(Vector2(x, y+5), 27, Color("527080"))
	tile(x-24, y-height/2-14, 48, 38, GOLD if selected else INK, INK, 3, 11)
	word(x, y-height/2+5, str(index+1), 27, INK if selected else PAPER, 40, true)

func _draw() -> void:
	if students.is_empty(): return
	var big := 3 if session.settings.large else 0
	var center := 717.0
	var studying := phase == LOOK
	var step_x := minf(911.0 / cards.size(), 201.0)
	var headline := "MEMORISE THE PICTURES" if studying else ("WHAT WAS AT  %d ?" % (spot+1) if phase == ASK else "NUMBER  %d   WAS   %s" % [spot+1,"A" if choices[0]==cards[spot] else "X"])
	word(center, 143, headline, 44 + big, GOLD if phase != MARK else MINT, 795, true, 6)
	for i in cards.size():
		var x := center + (i - (cards.size()-1)*0.5) * step_x
		_card(i, x, 294 if studying else 270, step_x-13, 184 if studying else 148)
	if studying:
		word(center, 446, "Two will be on the test!", 33+big, PAPER, 700, true, 4)
	else:
		for j in 2:
			var x := center + (j-0.5)*461
			var right = cards[spot] == choices[j]
			var edge := MINT if j == 0 else SKY
			if phase == MARK: edge = LIME if right else RED
			tile(x-214, 365, 428, 117, CARD if phase==ASK or right else Color("bea49a"), edge if phase==MARK else INK, 6, 25, 6)
			draw_circle(Vector2(x-145,423), 41, INK)
			draw_circle(Vector2(x-145,423), 36, edge)
			word(x-145,423,"A" if j==0 else "X",45,INK)
			_icon(choices[j],x-29,423,110)
			if phase == MARK:
				word(x+114,423,"YES!" if right else "NO",38,INK,148,true)
			else:
				word(x+114,423,"LEFT" if j==0 else "RIGHT",32,INK,152,true)
	var full: float = [STUDY, VOTE, RESULT][phase]
	var bar := GOLD if studying else (MINT if phase == MARK or age<=FAST else SKY)
	tile(277,504,880,19,INK,INK,2,7)
	tile(282,508,maxf(2,870*(1.0-clampf(age/full,0,1))),11,bar,Color.TRANSPARENT,0,5)
	var plaque := "PAGE   %d / 5" % (page+1) if studying else ("+3   FAST" if age<=FAST else "+2   HIT")
	if phase == MARK: plaque = "PENCILS UP!"
	tile(60,439,171,48,INK,bar,3,14,4)
	word(145,463,plaque,26+big,bar,150,true)
	for i in n:
		var s = students[i]
		var x: float = s.x
		var w := minf(lane-9, 185)
		var col := tint(i)
		var caption := "LOOK"
		if phase==ASK: caption = "SET" if s.pick>=0 else "PICK!"
		if phase==MARK:
			caption = ("A " if s.pick==0 else "X ") + ("+%d"%s.swing if s.swing>0 else str(s.swing)) if s.pick>=0 else "PASS"
		tile(x-w/2,623,w,65,Color("71363d"),INK,4,10,5)
		tile(x-w/2+4,628,w-8,10,Color("f79857"),Color.TRANSPARENT,0,4)
		tile(x-w/2,650,w,53,INK,col,3,13,4)
		tile(x-w/2+4,654,49,45,col,Color.TRANSPARENT,0,10)
		word(x-w/2+28,676,"P%d"%(i+1),26,INK,45,true)
		word(x+24,676,caption,25+big,(GOLD if s.swing>0 else RED) if phase==MARK else PAPER,w-62,true)
