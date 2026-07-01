extends Camera3D

@export var target_path: NodePath = NodePath("../Player")
@export var offset := Vector3(0.0, 10.0, 17.0)  # up 10, behind 17 -> ~30 deg down, zoomed out
@export var follow_speed := 4.0
@export var look_speed := 4.0   # damp the aim too, so a target swap doesn't snap the angle
@export var look_height := 1.0

@onready var target: Node3D = get_node_or_null(target_path)
var _look_point := Vector3.ZERO

func _ready() -> void:
	# discoverable by the director, which retargets `target` on control switch
	add_to_group("chase_camera")
	if target:
		_look_point = target.global_position + Vector3.UP * look_height

func _physics_process(delta: float) -> void:
	if target == null:
		return
	var desired := target.global_position + offset
	# frame-rate independent damping (position AND aim) — damping the look point
	# means a control-switch glides the camera around instead of snapping rotation
	global_position = global_position.lerp(desired, 1.0 - exp(-follow_speed * delta))
	_look_point = _look_point.lerp(target.global_position + Vector3.UP * look_height, 1.0 - exp(-look_speed * delta))
	look_at(_look_point)
