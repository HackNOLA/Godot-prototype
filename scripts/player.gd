extends CharacterBody3D

@export var is_human := false       # only the controlled player reads input
@export var team := 0               # 0 / 1
@export var role := 0               # 0=Striker, 1=Mid, 2=Def (int for now)
@export var walk_speed := 2.0
@export var run_speed := 5.0
@export var turn_speed := 10.0
@export var possess_range := 1.3    # within this, a moving player keeps the ball
@export var dribble_distance := 0.7 # how far ahead of the player the ball sits
@export var dribble_stiffness := 8.0 # how hard the ball is pulled to that spot
@export var kick_force := 7.0       # impulse on Space
@export var kick_lift := 2.0        # upward component of a kick
@export var kick_range := 1.6       # how close to kick
@export var kick_lockout := 0.45    # seconds possession is released after a kick
@export var dribble_turn_speed := 4.0 # slower turn while carrying -> turns show as strafe/backpedal carry
@export var strafe_sign := 1.0      # flip to -1 if left/right dribble clips look mirrored
@export var pass_gain := 1.6        # impulse scales with distance to mate
@export var pass_min := 3.0
@export var pass_max := 9.0
@export var pass_lift := 0.6        # slight loft so the pass rolls clean

const ROLE_STRIKER := 0
const ROLE_MID := 1
const ROLE_DEF := 2
@export var ai_arrive := 0.6   # AI stops steering within this of its target spot
@export var ai_run_dist := 4.0 # AI runs (not walks) when this far out of position

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var possession_blend := 0.0
var kick_timer := 0.0
var _home := Vector3.ZERO       # spawn spot -> AI holds this lateral lane
@onready var anim_tree: AnimationTree = get_node_or_null("AnimationTree")
@onready var ball: RigidBody3D = get_node_or_null("../Ball")

func _ready() -> void:
	add_to_group("players")
	_home = global_position
	# prefer the grouped ball; @onready hard-path is the fallback until tagged
	var b := get_tree().get_first_node_in_group("ball")
	if b:
		ball = b
	Game.register(self)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	# human reads arrow keys (R = run); AI steers toward a role-based support spot.
	var dir := Vector3.ZERO
	var running := false
	if is_human:
		var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
		dir = Vector3(input.x, 0.0, input.y)
		running = Input.is_key_pressed(KEY_R)
	else:
		var goal := _ai_goal()
		var to := goal - global_position
		to.y = 0.0
		var d := to.length()
		if d > ai_arrive:
			dir = to.normalized()
		# run when chasing a pass or far out of position; walk when nearly set
		running = (Game.pending_receiver == self) or d > ai_run_dist
	var speed := run_speed if running else walk_speed

	kick_timer = maxf(kick_timer - delta, 0.0)
	# possession decided up front so facing can react to it this frame
	var has_possession := ball and kick_timer <= 0.0 \
		and global_position.distance_to(ball.global_position) <= possess_range

	if dir.length() > 0.1:
		dir = dir.normalized()
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		# always face travel dir (full 360). while carrying, turn slower so the
		# facing lags the input -> sideways/backward travel reads as strafe/
		# backpedal on the dribble blendspace (model fwd = +Z).
		var target_yaw := atan2(dir.x, dir.z)
		var rate := dribble_turn_speed if has_possession else turn_speed
		rotation.y = lerp_angle(rotation.y, target_yaw, rate * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)

	move_and_slide()

	var planar := Vector2(velocity.x, velocity.z).length()
	var fwd := global_transform.basis.z  # model forward = +Z
	fwd.y = 0.0
	fwd = fwd.normalized()

	# possession: ball close, not just kicked -> keep steering it to a point just
	# ahead of the feet. Stays active even when slow/stopped so the controller
	# BRAKES the ball to that point instead of letting it coast away.
	if has_possession and Game.possessor == self:
		var ahead := global_position + fwd * dribble_distance
		var to := ahead - ball.global_position
		# steer horizontally toward the dribble point; leave Y to gravity.
		# lerp instead of hard-set so the ball eases in (no jitter at the target)
		var target_v := to * dribble_stiffness
		ball.linear_velocity.x = lerpf(ball.linear_velocity.x, target_v.x, 0.5)
		ball.linear_velocity.z = lerpf(ball.linear_velocity.z, target_v.z, 0.5)

	# pass: ground ball toward the best mate. only the human carrier passes; with
	# no target we fall through and let the kick below shoot instead.
	if ball and is_human and Game.possessor == self and Input.is_action_just_pressed("pass"):
		var target = Game.best_pass_target(self)
		if target != null:
			var d: Vector3 = target.global_position - ball.global_position
			d.y = 0.0
			var dist := d.length()
			var force := clampf(dist * pass_gain, pass_min, pass_max)
			ball.apply_central_impulse(d.normalized() * force + Vector3.UP * pass_lift)
			kick_timer = kick_lockout
			Game.begin_pass(self, target)
			if anim_tree:
				# reuse the strike one-shot for the pass animation
				anim_tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

	# active kick: Space, ball in range -> impulse forward + up, release possession
	if ball and is_human and Input.is_action_just_pressed("kick"):
		if global_position.distance_to(ball.global_position) <= kick_range:
			ball.apply_central_impulse(fwd * kick_force + Vector3.UP * kick_lift)
			kick_timer = kick_lockout
			if anim_tree:
				# fire the strike one-shot over the locomotion
				anim_tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

	if anim_tree:
		anim_tree.set("parameters/loco/blend_position", planar)
		# dribble run only while actually moving with the ball
		var target := 1.0 if (has_possession and planar > 0.3) else 0.0
		possession_blend = move_toward(possession_blend, target, delta * 6.0)
		anim_tree.set("parameters/mix/blend_amount", possession_blend)

		# pick the carry clip by travel direction relative to facing, so a
		# down-field-facing player shows strafe/backpedal dribbles. unit vector
		# -> edge of the 2D space; (right, forward) in model-local axes.
		var move_dir := Vector3(velocity.x, 0.0, velocity.z)
		if move_dir.length() > 0.05:
			move_dir = move_dir.normalized()
			var right := global_transform.basis.x
			right.y = 0.0
			right = right.normalized()
			var bp := Vector2(move_dir.dot(right) * strafe_sign, move_dir.dot(fwd))
			anim_tree.set("parameters/dribble/blend_position", bp)

# --- off-ball AI -----------------------------------------------------------
# Non-human players steer toward a role-based support spot near the ball; the
# pending pass receiver instead runs straight at the ball to collect it.
func _ai_goal() -> Vector3:
	# the spot this AI wants to be: the ball if it's collecting a pass, else its
	# role-based support position. (returns own pos when no ball -> stays put)
	if ball == null:
		return global_position
	return ball.global_position if Game.pending_receiver == self else _support_target()

func _support_target() -> Vector3:
	# advance/trail along the attack axis with the ball, holding your own lane (_home.z)
	var ahead := 0.0
	match role:
		ROLE_STRIKER: ahead = 5.0
		ROLE_MID:     ahead = 0.0
		ROLE_DEF:     ahead = -7.0
	var x := ball.global_position.x + Game.attack_dir.x * ahead
	return Vector3(clampf(x, -18.0, 18.0), _home.y, _home.z)
