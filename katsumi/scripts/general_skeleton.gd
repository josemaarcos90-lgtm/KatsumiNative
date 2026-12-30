extends Skeleton3D

var head_id: int = -1
var neck_id: int = -1

var head_base: Quaternion
var neck_base: Quaternion

var head_target: Quaternion
var neck_target: Quaternion

var timer := 1.0


func _ready() -> void:
	head_id = find_bone("Head")
	neck_id = find_bone("Neck")

	if head_id == -1 or neck_id == -1:
		push_error("KASUMI IDLE | Head ou Neck não encontrado")
		return

	head_base = get_bone_pose_rotation(head_id)
	neck_base = get_bone_pose_rotation(neck_id)

	head_target = head_base
	neck_target = neck_base

	print("KASUMI IDLE | Head: ", head_id, " | Neck: ", neck_id)
	print("KASUMI IDLE | OK")


func _process(delta: float) -> void:
	if head_id == -1 or neck_id == -1:
		return

	timer -= delta

	if timer <= 0.0:
		_novo_movimento()

	var head_now := get_bone_pose_rotation(head_id)
	var neck_now := get_bone_pose_rotation(neck_id)

	var t := 1.0 - exp(-1.5 * delta)

	set_bone_pose_rotation(
		head_id,
		head_now.slerp(head_target, t)
	)

	set_bone_pose_rotation(
		neck_id,
		neck_now.slerp(neck_target, t)
	)


func _novo_movimento() -> void:
	# 30% das vezes volta para a pose normal.
	if randf() < 0.30:
		head_target = head_base
		neck_target = neck_base

	else:
		var yaw := deg_to_rad(randf_range(-6.0, 6.0))
		var pitch := deg_to_rad(randf_range(-2.5, 2.5))
		var tilt := deg_to_rad(randf_range(-1.5, 1.5))

		var head_offset := Quaternion.from_euler(
			Vector3(pitch, yaw, tilt)
		)

		var neck_offset := Quaternion.from_euler(
			Vector3(
				pitch * 0.25,
				yaw * 0.25,
				0.0
			)
		)

		head_target = head_base * head_offset
		neck_target = neck_base * neck_offset

	timer = randf_range(3.0, 6.0)
