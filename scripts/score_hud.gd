extends Node3D

# Floating 3D scoreboard above midfield. Two billboarded Label3Ds (blue/orange)
# poll the GameDirector each frame and show the running score.

@onready var blue: Label3D = get_node_or_null("Blue")
@onready var orange: Label3D = get_node_or_null("Orange")

func _process(_delta: float) -> void:
	var g = get_node_or_null("/root/Game")
	if g == null:
		return
	if blue:
		blue.text = str(g.score_blue)
	if orange:
		orange.text = str(g.score_orange)
