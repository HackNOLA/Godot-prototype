extends Area3D

@export var ball_path: NodePath = NodePath("../Ball")
@export var respawn_position := Vector3(0.0, 0.6, 0.0)
@export var scoring_team := "blue"   # team credited when the ball enters this net

@onready var ball: RigidBody3D = get_node_or_null(ball_path)

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if body == ball:
		ball.linear_velocity = Vector3.ZERO
		ball.angular_velocity = Vector3.ZERO
		ball.global_position = respawn_position
		print("GOAL!")
		var g = get_node_or_null("/root/Game")
		if g:
			g.add_goal(scoring_team)
