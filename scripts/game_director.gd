extends Node

# autoload singleton `Game`: owns multi-player roster, possession + passing,
# and control switching. _ready runs before the scene exists, so the ball and
# camera are resolved lazily by group.

var players: Array = []
var attack_dir := Vector3(1, 0, 0)  # team attacks toward +X (GoalRight)
var score_blue := 0    # blue attacks +X, scores in the orange (right) net
var score_orange := 0
var controlled = null
var possessor = null
var pending_receiver = null
var last_passer = null
var ball = null
var camera = null

func _get_ball():
	if not is_instance_valid(ball):
		ball = get_tree().get_first_node_in_group("ball")
	return ball

func _get_camera():
	if not is_instance_valid(camera):
		camera = get_tree().get_first_node_in_group("chase_camera")
	return camera

func register(p) -> void:
	if not players.has(p):
		players.append(p)
	if controlled == null and p.is_human:
		set_controlled(p)

func set_controlled(p) -> void:
	if controlled and controlled != p:
		controlled.is_human = false
	p.is_human = true
	controlled = p
	var cam = _get_camera()
	if cam:
		cam.target = p

func cycle_controlled() -> void:
	if controlled == null or players.is_empty():
		return
	var n := players.size()
	var start := players.find(controlled)
	for i in range(1, n + 1):
		var it = players[(start + i) % n]
		if not is_instance_valid(it):
			continue
		if it != controlled and it.team == controlled.team:
			set_controlled(it)
			return

func select_nearest_to_ball() -> void:
	# defensive/off-ball switch: jump control to the teammate closest to the ball
	var b = _get_ball()
	if b == null or controlled == null:
		return
	var best = null
	var best_d := INF
	for p in players:
		if not is_instance_valid(p):
			continue
		if p == controlled or p.team != controlled.team:
			continue
		var d: float = p.global_position.distance_to(b.global_position)
		if d < best_d:
			best_d = d
			best = p
	if best:
		set_controlled(best)

func best_pass_target(from):
	# model forward = +Z, flattened. candidates are mates roughly ahead.
	var fwd: Vector3 = from.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var best = null
	var best_d := INF
	var best_mate = null
	var best_mate_d := INF
	for p in players:
		if not is_instance_valid(p):
			continue
		if p == from or p.team != from.team:
			continue
		var to: Vector3 = p.global_position - from.global_position
		to.y = 0.0
		var d := to.length()
		if d < best_mate_d:
			best_mate_d = d
			best_mate = p
		if to.normalized().dot(fwd) > 0.3 and d < best_d:
			best_d = d
			best = p
	if best:
		return best
	return best_mate

func begin_pass(from, target) -> void:
	pending_receiver = target
	last_passer = from

func add_goal(team: String) -> void:
	if team == "blue":
		score_blue += 1
	elif team == "orange":
		score_orange += 1
	print("SCORE  blue %d - %d orange" % [score_blue, score_orange])

func clear_possession() -> void:
	possessor = null
	pending_receiver = null
	last_passer = null

func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("switch_player"):
		cycle_controlled()
	if Input.is_action_just_pressed("select_player"):
		select_nearest_to_ball()

	var b = _get_ball()
	if b == null:
		return

	# receive switch: ball reached the intended receiver -> hand them control
	if pending_receiver != null and is_instance_valid(pending_receiver) \
		and pending_receiver.global_position.distance_to(b.global_position) <= pending_receiver.possess_range:
		if last_passer and is_instance_valid(last_passer) and "kick_timer" in last_passer:
			last_passer.kick_timer = last_passer.kick_lockout
		set_controlled(pending_receiver)
		possessor = pending_receiver
		pending_receiver = null
		last_passer = null
	# possession update for the active player
	elif controlled and is_instance_valid(controlled) and controlled.kick_timer <= 0.0 \
		and controlled.global_position.distance_to(b.global_position) <= controlled.possess_range:
		possessor = controlled
	else:
		possessor = null
