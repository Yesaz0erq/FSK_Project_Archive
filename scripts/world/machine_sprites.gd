extends RefCounted
## Orthographic atlas layout shared by the portrait baker and the codex.
const CAPTURE_SIZE := 160
const FRAME := Vector2i(112, 152)
const DIRECTIONS := 12
const POSES := 8
const WORLD_SIZE := 3.1
const FOCUS_HEIGHT := 1.06
const PITCH := 33.0
const FIRST_YAW := 45.0

# An open timber cage leaves both injection sockets visible before formation.
static func frame_model() -> Node3D:
	var root := Node3D.new()
	root.name = "machine_frame"
	var brass := Color("e7bb67")
	MeshKit.cyl(root, Vector3.UP * .095, .65, .71, .19, Color("514038"), 8)
	for i in 4:
		var corner := Vector3(.4, 0, .4).rotated(Vector3.UP, i * PI * .5)
		MeshKit.box(root, Vector3(.095, .84, .095), corner + Vector3.UP * .57, Color("935935"))
		MeshKit.box(root, Vector3(.15, .15, .15), corner + Vector3.UP * 1.01, brass)
		var rail := MeshKit.box(root, Vector3(.83, .09, .09), Vector3(0, .94, .4).rotated(Vector3.UP, i * PI * .5), brass)
		rail.rotation.y = i * PI * .5
	for i in 2:
		var socket := MeshKit.ball(root, Vector3(.19, 0, -.19) * (1 if i else -1) + Vector3.UP * .55, Vector3(.32, .45, .32), Color("554844"))
		socket.name = "eternity" if i else "silence"
	return root
