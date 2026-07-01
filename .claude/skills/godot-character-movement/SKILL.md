---
name: godot-character-movement
description: Set up a 3rd-person CharacterBody3D with Mixamo walk/run/idle animations on a Godot 4 character. Use when adding player movement, wiring Mixamo FBX animations, building an AnimationTree blendspace, or fixing glitchy/teleporting/backwards-facing character movement. Godot 4.7, godot-mcp-pro tools.
---

# Godot Character Movement (Mixamo + CharacterBody3D)

Wires a humanoid mesh (e.g. Mixamo FBX) into a moving, animated `CharacterBody3D` with speed-blended idle/walk/run. Built for Godot 4.7 via `godot-mcp-pro` MCP tools.

## Prereqs
- A character mesh `.fbx`/`.glb` with a `Skeleton3D`.
- Mixamo animation clips as separate FBX files (Idle, Walking, Running). Upload the SAME character to Mixamo so bone names match — otherwise you need a `BoneMap` retarget.
- A scene with a walkable floor (StaticBody3D + collision).

## Build steps

1. **Wrap mesh in a CharacterBody3D.** Add `CharacterBody3D` "Player" under root. Reparent the mesh instance under Player (`move_node`). Reset mesh local position to `(0,0,0)`.

2. **Capsule collision.** `setup_collision` shape=capsule on Player. The shape spawns centered on origin → set `CollisionShape.position.y = height/2` so the capsule BOTTOM sits at Player origin (the feet/ground point). Place Player origin at the floor's top Y.

3. **Verify feet placement** (don't eyeball — editor cam angle lies). Run `execute_editor_script`: merge all `VisualInstance3D` AABBs in global space; `min_y` should equal the floor top Y.

4. **AnimationPlayer + library.** Each Mixamo FBX imports as a scene with its own `AnimationPlayer` holding one clip (named `mixamo_com`). Build ONE library on the character: for each anim FBX, `load().instantiate()`, find its `AnimationPlayer`, `.duplicate()` the clip into an `AnimationLibrary` under a clean name (Idle/Walk/Run), set `loop_mode = Animation.LOOP_LINEAR`, free the instance. Add the library to a new `AnimationPlayer` placed as a sibling of the `Skeleton3D` (so track paths like `Skeleton3D:Root` resolve via default `root_node = ".."`).

5. **AnimationTree blendspace.** `AnimationNodeBlendSpace1D` as `tree_root`, points: Idle@0, Walk@2, Run@5 (positions = the speeds). `tree.anim_player = tree.get_path_to(ap)`; `tree.active = true`. Param to drive is `parameters/blend_position` (no node prefix when blendspace is the root directly).

6. **Save via MCP `save_scene`** (NOT ResourceSaver) so embedded anims persist in the `.tscn`.

7. **Attach the controller script** (below) to Player. Set the scene as main scene if needed.

## ⚠️ Gotchas (each one bit us)

- **Root motion = teleport.** Mixamo clips NOT exported "In Place" bake forward travel into the `Root` bone, then snap back on loop → character teleports/jitters, AND double-moves with code velocity. Fix: download with **"In Place" checked**, OR flatten the `Root` position track's X/Z to the first key's value (keep Y for vertical bob). Loop the clip tracks (`Skeleton3D:Root` type POSITION_3D) and `track_set_key_value`.

- **Facing backwards.** Mixamo model forward is **+Z**, not -Z. Use `atan2(dir.x, dir.z)`. If character faces opposite travel on ALL axes, that's a 180° yaw offset → flip the sign.

- **Bone names must match.** Anim tracks target `Skeleton3D:<Bone>`. Verify character `Skeleton3D` bone names equal the anim track bone names before wiring. Mismatch (e.g. `mixamorig:` prefix) → needs BoneMap retarget.

- **`anim_player` path is relative to the AnimationTree node**, not absolute.

- **Can't read the running game from `execute_editor_script`** — it's a separate process. Use `capture_frames` with `node_data` to inspect runtime state.

- **Fixed camera hides bugs** — character walks out of frame. Add a follow camera before serious testing.

## Controller script (player.gd)

```gdscript
extends CharacterBody3D

@export var walk_speed := 2.0
@export var run_speed := 5.0
@export var turn_speed := 10.0

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
@onready var anim_tree: AnimationTree = get_node_or_null("AnimationTree")

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var dir := Vector3(input.x, 0.0, input.y)
	var running := Input.is_key_pressed(KEY_SHIFT)
	var speed := run_speed if running else walk_speed

	if dir.length() > 0.1:
		dir = dir.normalized()
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		var target_yaw := atan2(dir.x, dir.z)  # model forward = +Z
		rotation.y = lerp_angle(rotation.y, target_yaw, turn_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)

	move_and_slide()

	if anim_tree:
		anim_tree.set("parameters/blend_position", Vector2(velocity.x, velocity.z).length())
```

Uses arrow keys (`ui_*`, zero setup). For WASD add input actions `move_left/right/forward/back` and swap the `get_vector` call. Speeds (2/5) must match the blendspace point positions.

## Follow camera (3rd-person)

A fixed camera lets the character walk off-screen and hides movement bugs — add a follow cam early. Keep it a **top-level Camera3D** with a script that tracks the target's position; do NOT parent the camera under the character (it inherits the character's yaw and spins on every turn).

Core recipe — damped position follow + look-at:

```gdscript
extends Camera3D

@export var target_path: NodePath = NodePath("../Player")
@export var offset := Vector3(0.0, 5.0, 8.0)  # up, behind. atan(up/behind) = down tilt
@export var follow_speed := 5.0
@export var look_height := 1.0

@onready var target: Node3D = get_node_or_null(target_path)

func _physics_process(delta: float) -> void:
	if target == null:
		return
	var desired := target.global_position + offset
	var t := 1.0 - exp(-follow_speed * delta)   # frame-rate independent damping
	global_position = global_position.lerp(desired, t)
	look_at(target.global_position + Vector3.UP * look_height)
```

Key points applicable to ANY 3rd-person / follow setup:
- **`1.0 - exp(-speed * delta)`** is the correct frame-rate-independent damping factor. Never `lerp(a, b, speed * delta)` directly — that's frame-rate dependent.
- **Tune the down-angle via offset ratio:** tilt ≈ `atan(offset.y / offset.z)`. (5/8 ≈ 32°.) Higher `offset.y` = more top-down; bigger `offset.z` = further back / more field visible.
- **World-fixed offset** (above) = broadcast/chase style, no spin. For **over-the-shoulder** that rotates with the player, rotate `offset` by the target's yaw: `desired = target.global_position + target.global_transform.basis * offset`.
- **Look slightly above the feet** (`look_height ~1`) so the character sits centered, not at screen bottom.
- For a **shared-target** cam (ball + player, co-op), aim at the midpoint and scale `offset.z` with the spread.
- Add a `SpringArm3D` only when you need the camera to avoid clipping through walls — skip it on open ground.

## Possession / dribbling a RigidBody (ball)

To make a character keep a physics object (ball) in front of it while moving:

- **Separate physics layers so the player and ball never collide with each other.** If they do, a RigidBody steered toward the player grinds against the capsule edge → both jitter/vibrate, and the ball acts as a wall that stalls the CharacterBody. Put the player on its own layer, the ball on another, and have *both* collide only with the ground layer:
  - Ground: `collision_layer = 1`
  - Player: `collision_layer = 4` (layer 3), `collision_mask = 1`
  - Ball: `collision_layer = 2`, `collision_mask = 1`
- **Steer the ball with a damped velocity controller, not a hard set.** Each physics frame, when the ball is in range and the player is moving, push the ball's horizontal velocity toward a point a fixed distance ahead of the player; leave Y to gravity. Lerp the velocity so it eases in (no overshoot jitter):
  ```gdscript
  var ahead := global_position + fwd * dribble_distance
  var target_v := (ahead - ball.global_position) * dribble_stiffness
  ball.linear_velocity.x = lerpf(ball.linear_velocity.x, target_v.x, 0.5)
  ball.linear_velocity.z = lerpf(ball.linear_velocity.z, target_v.z, 0.5)
  ```
- **Kick** = `apply_central_impulse(fwd * force + Vector3.UP * lift)`, then set a short lockout timer during which possession steering is skipped, so the ball actually flies free.
- **Animate possession** with a BlendTree: a `Blend2` mixing the locomotion blendspace (`loco`) against a dribble-run clip (`dribble`); drive `parameters/mix/blend_amount` toward 1 while in possession, 0 otherwise. The soccer Mixamo `jog forward` clip works as the dribble run (flatten its root motion like any other).
- **One-shot actions (kick/strike) over locomotion:** add an `AnimationNodeOneShot` as the LAST node in the BlendTree — input 0 = the rest of the tree (mix output), input 1 = the action clip (loop_mode NONE). Connect OneShot → output. Fire it from code on the action:
  `anim_tree.set("parameters/<oneshot>/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)`. Set small `fadein_time`/`fadeout_time` (~0.1/0.2) so it blends in and out instead of snapping. The body keeps walking/dribbling underneath while the kick plays on top.

## Lighting (so the scene isn't black)

A default `DirectionalLight3D` sits at rotation `(0,0,0)` = pointing horizontally → floors get grazing light and render near-black. Always:
- Angle it down: `rotation_degrees ≈ (-50, -35, 0)`.
- `shadow_enabled = true` for grounding shadows.
- Add ambient fill so shadows aren't pitch black: on the `WorldEnvironment`'s `Environment`, set `ambient_light_source = AMBIENT_SOURCE_SKY` and `ambient_light_energy ~0.6`. `tonemap_mode = TONE_MAPPER_FILMIC` for nicer range.
