extends "res://core/arena.gd"

# Shared-screen bluffing. Only the claim and lock indicators leave the controller
# before the reveal. AI guests receive the same public cues as everyone else.
enum { SECRET, CLAIM, GUESS, REVEAL }
const ART := [
	"res://games/dating/show.svg","res://games/dating/vampire.svg",
	"res://games/dating/ghost.svg","res://games/dating/wolf.svg",
	"res://games/dating/skeleton.svg","res://games/dating/tv.svg","res://games/dating/mummy.svg"
]
const GUESTS := ["VAL  /  NIGHT SHIFT", "BOO  /  BRIDE-TO-BE", "FERN  /  ACCOUNTANT",
	"BONES  /  LIFEGUARD", "KIP  /  LOCAL TV", "RA  /  COURIER"]
const BLUSH := Color("ff75a1")
const GOLD := Color("ffd97a")
const IVORY := Color("fff4db")
const BLUE := Color("74dcff")
const KEY := ["A", "X"]
# Each guest has eight first-date questions. The first reply fits the guest's
# backstory more often. A fresh shuffle decides whether it is A or X.
const DATES := [
	["I burn easily. Where should we meet?", "A basement cinema", "A tanning salon"],
	["What's your idea of a romantic gift?", "A matching coffin", "Garlic in bulk"],
	["I haven't slept in 400 years. Help?", "Blackout curtains", "A sunrise alarm"],
	["I can't see myself in photos.", "I'll draw you", "Get a selfie stick"],
	["I get clingy at dawn.", "Let's hide in a cave", "I'll open a skylight"],
	["What do you call a perfect night?", "A new moon", "A garlic festival"],
	["I brought a whole bouquet.", "Those bats are lovely", "They need watering"],
	["You look familiar.", "We met last century", "We met at the dentist"],
	["I keep walking through my front door.", "Try the doorbell", "Get a bigger lock"],
	["I'm terrible at staying in touch.", "Let's buy a spirit board", "Stop ghosting me"],
	["Which song for our first dance?", "One with a good boo", "One with a pulse"],
	["How did you know I was here?", "The room went cold", "I saw your shoes"],
	["My veil keeps slipping.", "Pin it to a cloud", "Staple it in place"],
	["Want to meet my roommates?", "I'll bring a medium", "I'll bring a vacuum"],
	["I saved us a table.", "It floats beautifully", "Where are its legs?"],
	["Do you believe in ghosts?", "I do now", "Who's asking?"],
	["It's a full moon and rent is due.", "Count the bones", "Howl at the bank"],
	["What's your best asset?", "A balanced chequebook", "My squeaky toy"],
	["My taxes are due. Take me somewhere.", "A walk in the park", "A filing cabinet"],
	["What did you bring to our picnic?", "A rack of ribs", "A silver spoon"],
	["My boss threw me a bone.", "Tax deductible?", "Good dog!"],
	["I dream of a house with a yard.", "For buried savings", "For twelve postmen"],
	["I've got fleas and a mortgage.", "Let's refinance", "Try a bigger collar"],
	["Are you a cat person?", "Only on weekdays", "I'm three cats"],
	["I lost a rib at the beach.", "I'll help you dig", "I brought sauce"],
	["I have a bone to pick with you.", "I've got all night", "Pick a different one"],
	["What do you like about me?", "Your cheekbones", "Your glowing skin"],
	["The pool is closed. Now what?", "Go fossil hunting", "Eat a wet sandwich"],
	["I forgot to pack sunblock.", "Borrow my umbrella", "Try furniture polish"],
	["Will you spot me at the gym?", "I've got your back", "Which one is yours?"],
	["I have butterflies in my stomach.", "I'll get a net", "You have a stomach?"],
	["Guess what I found in the pool.", "Your missing knee", "A very wet map"],
	["My screen goes fuzzy when I blush.", "Try a better antenna", "Slap the side"],
	["Where do you see us in five years?", "In syndication", "At a recycling plant"],
	["I'd like to meet your parents.", "They're on channel 8", "They're unplugged"],
	["What's your love language?", "Closed captions", "The mute button"],
	["My last date changed the channel.", "I'll stay tuned", "Is there a game on?"],
	["You were in my dream last night.", "Was it in colour?", "Skip the adverts"],
	["How would you rate this date?", "Five glowing stars", "Mostly static"],
	["I'm nervous about our first kiss.", "We can hit pause", "I'll check the fuse"],
	["You said you had baggage.", "Just one sarcophagus", "Seven live geese"],
	["I haven't dated in 3,000 years.", "Let's unwrap that", "Your parcel is late"],
	["My last delivery was cursed.", "Return to sender", "Sign for another"],
	["It's our anniversary. Any plans?", "A pyramid tour", "Start a pyramid scheme"],
	["My shoes are full of sand.", "Let's go barefoot", "Start a beach"],
	["My best friend is a cat.", "Take me to the boss", "I brought a dog"],
	["Tell me a secret.", "I kept your letters", "I read your parcels"],
	["I need a break from work.", "A nice long nap", "Build another tomb"],
]
const PER_GUEST := 8
const ENDPOINTS := [3.7, 5.25, 7.15, 8.5]
var host := 0
var turns := 0
var turn := 0
var phase := SECRET
var secret := -1
var claim := -1
var tell := false
var real_pick := false
var favorite := 0
var prompt := 0
var times: Array[float] = []
var deck: Array[int] = []
var players: Array = []
var guesses: Array[int] = []
var gains: Array[int] = []
# An early guest guess can stake two hearts on the reveal. Only the stake
# is public, never the chosen button or the host's private reply.
var stakes: Array[int] = []
var speaker: Sprite2D
var faces: Array[Texture2D] = []
var lane: float
var t := 0.0
var age := 0.0
var who: String
var previous_claims: Array[Vector2i] = []

static func info() -> Dictionary:
	return {
		"id":"dating", "title":"Dead End Dating", "mode":"Free",
		"min":2, "max":8, "duration":68, "tagline":"Meet someone with a little history.",
		"rules":["Host picks A or X, then can bluff.",
			"Guess right for 1. Wrong pays host.",
			"Hold until first bell to bet 2."],
		"controls":["Claim A / X","Reply A","Reply X"],
		"roles":["Host / Guest"], "metric":"HEARTS", "color":"ff89b6", "assets":ART
	}

func begin() -> void:
	picture(ART[0], self, Vector2(640, 360)).z_index = -20
	for k in range(1, ART.size()):
		faces.append(load(ART[k]))
	speaker = Sprite2D.new()
	add_child(speaker)
	speaker.position = Vector2(202, 241)
	speaker.scale = Vector2.ONE * 0.95
	for pass_id in 2:
		var order := range(GUESTS.size())
		order.shuffle()
		if not deck.is_empty() and order[0] == deck.back() / PER_GUEST:
			order.push_back(order.pop_front())
		for character in order:
			var id: int = character * PER_GUEST + randi_range(0, PER_GUEST - 1)
			if id in deck:
				id = character * PER_GUEST + (id + 1) % PER_GUEST
			deck.append(id)
	turns = 6 if n == 2 or n == 3 else (8 if n == 4 else n)
	# Keep every seat's number of hosting opportunities equal.
	meta_info = meta_info.duplicate()
	meta_info.duration = turns * ENDPOINTS.back()
	left = meta_info.duration
	lane = 1190.0 / n
	guesses.resize(n)
	gains.resize(n)
	stakes.resize(n)
	previous_claims.resize(n)
	previous_claims.fill(Vector2i.ZERO)
	for i in n:
		var x := 45 + (i + 0.5) * lane
		var rig = actor(i, self, Vector2(x, 650), 0.95, false)
		players.append(rig)
	_next_date()

func _next_date() -> void:
	host = turn % n
	who = "P%d" % (host + 1)
	prompt = deck[turn]
	speaker.texture = faces[prompt / PER_GUEST]
	phase = SECRET
	secret = -1
	claim = -1
	real_pick = false
	tell = false
	favorite = randi() % 2
	guesses.fill(-1)
	gains.fill(0)
	stakes.fill(1)
	times.clear()
	for i in n:
		times.append(randf_range(0.47, 1.31))
	status = "DATE   %d  /  %d      •      Most hearts wins     •     Right guess pays you. Wrong pays the host." % [turn + 1, turns]

func _tap_reply(i: int) -> int:
	if tap(i): return 0
	if tap(i, "x"): return 1
	return -1

func _bot_guess() -> int:
	if randf() < [0.86, 0.49, 0.24][difficulty]:
		return randi() % 2
	if cpu(host):
		# The animated tell is deliberately imperfect. The real button is
		# never inspected while a spectator decides what to choose.
		if randf() < 0.29:
			return favorite
		return 1 - claim if tell else claim
	var history := previous_claims[host]
	if history.y > 0 and randf() < 0.52:
		return claim if history.x * 2 >= history.y else 1 - claim
	return favorite if randf() < 0.68 else claim

func _transition(next: int) -> void:
	phase = next
	match phase:
		CLAIM:
			var doubled := false
			for i in n:
				if i == host: continue
				if cpu(i):
					if randf() < [0.07, 0.13, 0.18][difficulty]:
						guesses[i] = favorite if randf() < 0.65 else 1 - favorite
						stakes[i] = 2
				elif guesses[i] >= 0 and held(i, "a" if guesses[i] == 0 else "x"):
					stakes[i] = 2
				doubled = doubled or stakes[i] == 2
			if secret < 0:
				# A skipped secret is house-picked. The host cannot score for it.
				secret = randi() % 2
			sfx("charge" if doubled else "click", 0.62)
		GUESS:
			if claim < 0: claim = secret
			if cpu(host):
				var liar := secret != claim
				tell = liar if randf() < [0.88, 0.77, 0.71][difficulty] else not liar
			if not _all_locked(): sfx("near")
		REVEAL:
			previous_claims[host] += Vector2i(int(claim == secret), 1)
			for i in n:
				if i == host or guesses[i] == -1: continue
				if guesses[i] == secret:
					gains[i] += stakes[i]
				elif real_pick:
					gains[host] += stakes[i]
			for i in n:
				scores[i] += gains[i]
				if gains[i]:
					burst(players[i].position - Vector2(0, 96), GOLD, 7)
			sfx("whoop" if claim == secret else "squawk", 0.8)

func _all_locked() -> bool:
	for i in n:
		if i != host and stakes[i] < 2: return false
	return true

func _all_answered() -> bool:
	for i in n:
		if i != host and guesses[i] < 0: return false
	return true

func step(dt: float) -> void:
	t += dt
	if t >= ENDPOINTS[3] or left <= 0.0:
		turn += 1
		if turn >= turns:
			finish(leaders() if scores.max() > 0 else [], "Dinner went well. Nobody has a pulse.")
			return
		_next_date()
		t -= ENDPOINTS[3]
	if phase < REVEAL and t >= ENDPOINTS[phase]:
		_transition(phase + 1)
	age = t - (0.0 if phase == SECRET else ENDPOINTS[phase - 1])
	if phase == SECRET:
		var selection := _tap_reply(host)
		if cpu(host) and secret < 0 and age > 0.76 + times[host]:
			selection = favorite if randf() < 0.73 else 1 - favorite
		if selection >= 0:
			secret = selection
			real_pick = true
			if not cpu(host): sfx("ready", 0.7)
	elif phase == CLAIM:
		if cpu(host):
			if age > times[host] and claim < 0:
				claim = secret if randf() < 0.5 else 1 - secret
		else:
			var stick_x := stick(host).x
			var selection := _tap_reply(host)
			if selection >= 0:
				claim = selection
			elif absf(stick_x) > 0.6:
				claim = int(stick_x > 0)
	if phase != REVEAL:
		for i in n:
			if i == host or stakes[i] == 2: continue
			var answer := _tap_reply(i)
			if cpu(i) and phase == GUESS and age > times[i] and guesses[i] < 0:
				answer = _bot_guess()
			if answer >= 0:
				guesses[i] = answer
				if not cpu(i): sfx("click", 0.6)
	# Skip the vote once everyone has wagered. Otherwise allow at least
	# 1.35 seconds to read the public claim and adjust an ordinary guess.
	if phase == GUESS and (_all_locked() or (age >= 1.35 and _all_answered())):
		meta_info.duration -= ENDPOINTS[GUESS] - t
		left = maxf(0, meta_info.duration - elapsed)
		t = ENDPOINTS[GUESS]
		age = 0.0
		_transition(REVEAL)
	_pose()

func _pose() -> void:
	if not reduced:
		speaker.position.y = 241 + 4 * sin(elapsed * 3)
		speaker.rotation = 0.045 * sin(elapsed * 3.4)
	for i in n:
		var state := "idle"
		if phase == REVEAL:
			state = "win" if gains[i] else "lose"
		elif i == host:
			if phase == GUESS and tell:
				state = "stumble"
			elif phase != SECRET:
				state = "emote"
		players[i].pose(state, elapsed, 1 if i < n * 0.5 else -1)

func _draw() -> void:
	if players.is_empty(): return
	var shade := tint(host)
	var big := 3 if session.settings.large else 0
	var is_reveal := phase == REVEAL
	var guest: Array = DATES[prompt]
	draw_circle(Vector2(201, 255), 141, INK)
	draw_circle(Vector2(201, 255), 134, GOLD)
	draw_circle(Vector2(201, 255), 125, Color("7c2d58"))
	for k in 16:
		var ray := Vector2.RIGHT.rotated(TAU * k / 16.0)
		twinkle(Vector2(201, 255) + ray * 129, 9.0, IVORY)
	tile(55, 367, 293, 45, INK, GOLD, 3, 14, 4)
	word(201, 389, GUESTS[prompt / PER_GUEST], 23 + big, GOLD, 273, true)
	var edge := 377.0
	poly([335, 219, 394, 174, 399, 253], INK)
	tile(edge, 126, 815, 148, IVORY, INK, 6, 28, 8)
	poly([346, 218, 400, 177, 402, 249], IVORY)
	word(784, 163, "HOST   " + who + "   /   " + ["SECRET", "CLAIM", "GUESS", "REVEAL"][phase] + ("   /   CPU" if cpu(host) else ""), 22 + big, Color("a13d62"), 720, true)
	word(784, 216, guest[0], 38 + big, INK, 766)
	for j in 2:
		var x := edge + 416 * j
		var choice: String = guest[1 if j == favorite else 2]
		var hinted := claim == j and phase >= CLAIM
		var correct := secret == j and is_reveal
		var tone := LIME if j == 0 else BLUE
		var outline := GOLD if correct else (shade if hinted else Color("754066"))
		tile(x, 293, 400, 119, Color("301e39"), outline, 6 if correct or hinted else 3, 24, 6)
		draw_circle(Vector2(x + 46, 351), 26, tone)
		word(x + 46, 351, KEY[j], 32, INK)
		word(x + 231, 351, choice, 27 + big, IVORY, 311)
		if hinted or correct:
			var marker := "REAL REPLY" if correct else who + (" LIED!" if is_reveal else " SAYS")
			tile(x + 123, 275, 160, 37, outline, INK, 3, 12)
			word(x + 203, 293, marker, 20, INK, 150, true)
	_draw_instruction(shade, big)
	for i in n:
		var x: float = players[i].position.x
		var width := minf(lane - 10, 177)
		var col := tint(i)
		var host_seat := i == host
		if host_seat:
			poly([x - 30, 515, x + 30, 515, x + 81, 659, x - 81, 659], Color("ffe28a36"))
		draw_set_transform(Vector2(x, 651), 0, Vector2(1, 0.16))
		draw_circle(Vector2.ZERO, 59, col if host_seat else Color("1b0c28"))
		draw_set_transform(Vector2.ZERO)
		var cell := "GUEST"
		if host_seat:
			cell = "HOST" if (phase != SECRET or secret < 0) else "HOST SET"
		elif guesses[i] != -1:
			cell = "SET"
			if stakes[i] == 2:
				cell = "2x LOCK"
			elif phase == SECRET and held(i, "a" if guesses[i] == 0 else "x"):
				cell = "2x HOLD"
		if is_reveal:
			cell = KEY[secret] if host_seat else ("PASS" if guesses[i] < 0 else KEY[guesses[i]])
			if gains[i]: cell += " +%d" % gains[i]
		var left_edge := x - width * 0.5
		tile(left_edge, 660, width, 43, INK, col, 3, 12, 4)
		tile(left_edge + 2, 662, 48, 39, col, col, 2, 10)
		word(left_edge + 26, 681, "P%d" % (i + 1), 24, INK, 43, true)
		word(left_edge + width * 0.5 + 24, 681, cell, 22 + big, GOLD if gains[i] else IVORY, width - 58, true)

func _draw_instruction(c: Color, big: int) -> void:
	var action := ""
	var tip := ""
	match phase:
		SECRET:
			action = "Host " + who + "   •   Tap A or X in secret"
			tip = "Guests   •   Wait to guess, or hold A or X until the bell to bet 2."
			if secret >= 0: action = "Host " + who + "   •   Reply hidden. Tap A or X to change."
			if cpu(host):
				action = "Guests   •   Wait for " + who + " to speak, or wager now"
				tip = "Hold A or X until the bell to lock a guess worth 2 hearts."
		CLAIM:
			action = "Host " + who + "   •   Show A or X. Bluff to fool guests!"
			tip = "Left or A to claim A. Right or X to claim X. Skip to tell the truth."
			if cpu(host):
				action = "Host " + who + " might be bluffing!"
				tip = "Watch the host. A nervous stumble might give away a bluff."
		GUESS:
			action = "Guests   •   Tap A or X to guess " + who + "'s secret reply"
			if cpu(host):
				tip = who + (" looks nervous. Could be a bluff." if tell else " looks calm. Could be the truth.")
			else:
				var history := previous_claims[host]
				tip = "Check your friend's poker face. Wrong picks pay the host."
				if history.y > 0:
					tip = "%s told the truth %d out of %d times. Trust them?" % [who, history.x, history.y]
		REVEAL:
			action = "%s claimed %s.   Secret %s!    %s" % [who, KEY[claim], KEY[secret], "BLUFF!" if secret != claim else "TRUTH!"]
			if gains[host]:
				tip = "%s earned +%d! " % [who, gains[host]] + ["Love is mostly paperwork.", "Nice poker face.", "Cupid has filed a complaint."][turn % 3]
			else:
				tip = ["Nobody fooled. Please consult a licensed exorcist.", "No tricks this time. How refreshing.", "A rare case of successful communication."][turn % 3]
			if not real_pick: tip = "House pick. The host missed the deadline."
	tile(112, 432, 1056, 83, INK, c, 4, 21, 6)
	var remaining := maxf(0, ENDPOINTS[phase] - t)
	var total: float = ENDPOINTS[phase] - (0.0 if phase == SECRET else ENDPOINTS[phase - 1])
	draw_arc(Vector2(159, 473), 27, -PI * 0.5, TAU * remaining / total - PI * 0.5, 40, c, 6, true)
	word(159, 473, str(ceili(remaining)), 26, IVORY)
	word(660, 458, action, 32 + big, c, 895, true)
	word(660, 491, tip, 21 + big, PAPER, 910)
