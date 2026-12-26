extends CharacterBody2D
## Feet are the origin. A short buffer and coyote window keep couch input forgiving.
const GRAVITY := 1500.0
const LAUNCH := 690.0
var grace := 0.0
var queued := 0.0
var facing := 1.0

## Keep the labels of two jumping players readable as they pass through each other.
static func place_tags(players: Array) -> void:
	var occupied: Array[Vector2] = []
	var heads := {}
	for player in players:
		if player.visible:
			heads[player] = player.position + Vector2(0,player.badge.position.y+36)
	for p in players:
		if not p.visible:
			continue
		var point := Vector2(p.position.x, p.position.y + p.badge.position.y)
		var lower := 151 if absf(point.x - 640) < 280 else 108
		point.y = maxf(point.y,lower)
		# Two-dimensional packing keeps the pointer near its owner when an
		# entire crew passes through the same spot. Try a second row before
		# moving a marker several character widths along the screen.
		for j in 34:
			var slot := j%5
			var x := 0 if slot==0 else (slot+1)/2*(1 if slot%2 else -1)
			var row := j/5
			var candidate := point + Vector2(x*49,-43*row)
			if row>=3:
				candidate = point + Vector2((j-9)/2*49*(1 if j%2 else -1),0)
			if candidate.x < 28 or candidate.x > 1252 or candidate.y < lower:
				continue
			var clear := true
			if row<3:
				for player in heads:
					if player==p:
						continue
					var gap: Vector2 = heads[player]-candidate+Vector2(0,16)
					if absf(gap.x)<45 and absf(gap.y)<41:
						clear = false
						break
			if not clear:
				continue
			for other in occupied:
				if absf(other.x-candidate.x)<47 and absf(other.y-candidate.y)<40:
					clear = false
					break
			if clear:
				p.badge.position = candidate - p.position
				occupied.append(candidate)
				break

func _init() -> void:
	collision_layer = 0
	collision_mask = 1
	floor_snap_length = 5.0
	platform_on_leave = PLATFORM_ON_LEAVE_DO_NOTHING
	var hit := CollisionShape2D.new()
	hit.shape = RectangleShape2D.new()
	hit.shape.size = Vector2(34, 55)
	hit.position.y = -27.5
	add_child(hit)

static func platform(parent: Node, at: Vector2, width: float, id: int) -> AnimatableBody2D:
	var shelf := AnimatableBody2D.new()
	shelf.sync_to_physics = false
	shelf.collision_mask = 0
	shelf.set_meta("shelf", id)
	shelf.position = at
	var cap := CollisionShape2D.new()
	cap.shape = RectangleShape2D.new()
	cap.shape.size = Vector2(width, 14)
	cap.position.y = 7
	cap.one_way_collision = true
	shelf.add_child(cap)
	parent.add_child(shelf)
	return shelf

func floor_id() -> int:
	if is_on_floor():
		for j in get_slide_collision_count():
			var contact := get_slide_collision(j)
			if contact.get_normal().y < -0.5:
				return int(contact.get_collider().get_meta("shelf", -1))
	return -1

func drive(dt: float, target_speed: float, jump: bool, direct: bool = false) -> bool:
	grace = 0.10 if is_on_floor() else grace - dt
	queued = 0.14 if jump else queued - dt
	var launched := grace > 0 and queued > 0
	if launched:
		velocity.y = -LAUNCH
		queued = 0
		grace = 0
	elif not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * dt, 950)
	var acceleration := 3000.0
	if direct:
		if velocity.x * target_speed < 0:
			acceleration = 8200.0 if is_on_floor() else 6950.0
		elif absf(target_speed)<1:
			acceleration = 6100.0
		else:
			acceleration = 4760.0 if is_on_floor() else 4110.0
	velocity.x = move_toward(velocity.x, target_speed, dt * acceleration)
	if absf(target_speed) > 20:
		facing = signf(target_speed)
	move_and_slide()
	position.x = clampf(position.x, 33, 1247)
	return launched
