extends RigidBody3D

@export var respawn_position := Vector3(0.0, 0.6, 0.0)
@export var fall_y := -2.0  # below the pitch -> fell off

func _ready() -> void:
	add_to_group("ball")

func _physics_process(_delta: float) -> void:
	if global_position.y < fall_y:
		_respawn()

func _respawn() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_position = respawn_position
	# loose ball -> clear stale possession/pass state in the director
	var g = get_node_or_null("/root/Game")
	if g:
		g.clear_possession()
