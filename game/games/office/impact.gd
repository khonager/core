extends RefCounted

# A brief articulated collapse. The CharacterBody2D owns all translation and
# collision. Each cutout joint retains its animated pivot and independent
# angular momentum, then springs back to the current authored pose.
const ACTIVE_TIME=0.87
const SETTLE_AT=0.56
var joints:Array[Dictionary]=[]
var carrier:Node2D
var age:=ACTIVE_TIME
var last_velocity:=Vector2.ZERO
var side:=1.0

func _init(rig:Node2D,pivot:Node2D):
	carrier=pivot
	var hips=rig.get_node("Puppet/Hips")
	# Angular stops in radians, spring constant, damping, impact leverage.
	_mount(pivot,-1.69,1.69,64,7.3,1.0)
	_mount(hips,-.61,.61,110,12,-.22)
	_mount(hips.get_node("Head"),-.43,.43,148,8,-.52)
	for limb in 2:
		var s=1 if limb==0 else -1
		var arm=hips.get_node("Shoulder%d"%limb)
		var thigh=hips.get_node("Thigh%d"%limb)
		_mount(arm,-2.62,2.4,56,5.6,s*1.14)
		_mount(arm.get_node("Elbow"),-2.03,1.84,93,6.8,-s*.85)
		_mount(thigh,-1.68,1.30,81,6.1,-s*.76)
		_mount(thigh.get_node("Knee"),-.04,2.25,79,6.6,s*.79)

func _mount(node:Node2D,lo:float,hi:float,k:float,damping:float,lever:float):
	joints.append({"bone":node,"low":lo,"high":hi,"k":k,"friction":damping,
		"lever":lever,"angle":0.0,"spin":0.0})

func strike(before:Vector2,after:Vector2,facing:float):
	age=0.0
	last_velocity=after
	side=facing
	var impulse=after-before
	var twist=signf(after.x)*clampf(impulse.length()*.023,15.0,23.0)
	for j in joints:
		j.angle=j.bone.rotation
		j.spin=twist*j.lever*(1.0 if j.bone==carrier else side)

func follow(dt:float,velocity:Vector2):
	carrier.rotation=0
	if age>=ACTIVE_TIME:
		return
	age+=dt
	# Use wall/ground impacts, excluding the acceleration of free fall.
	var jolt=velocity-last_velocity-Vector2.DOWN*1620*dt
	last_velocity=velocity
	var settle=smoothstep(SETTLE_AT,ACTIVE_TIME,age)
	for j in joints:
		var node:Node2D=j.bone
		var animated=node.rotation
		var target=clampf(animated,j.low,j.high)
		j.spin+=clampf((jolt.x+.45*jolt.y)*.012,-8,8)*j.lever*(1.0 if node==carrier else side)
		var torque=j.k*(target-j.angle)-j.friction*j.spin
		j.spin+=torque*dt
		j.angle+=j.spin*dt
		if j.angle<j.low or j.angle>j.high:
			j.spin*=-.23
			j.angle=clampf(j.angle,j.low,j.high)
		node.rotation=lerpf(j.angle,animated,settle)
