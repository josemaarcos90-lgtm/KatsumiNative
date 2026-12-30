extends Node3D
# Only drives Head. Every J_Sec_* rotation is produced by the original VRM runtime.
var avatar: Node3D
var skel: Skeleton3D
var secondary: Node
var label: Label
var modifier: Node
var head: int
var head_pose: Quaternion
var seconds := 0.0
var ticks := 0
var max_hair_angle := 0.0
var hair_bones: Array[int] = []
var hair_poses: Array[Quaternion] = []
var chains := 0
var segments := 0
var missing := 0
var simulation := true
var moving := true

func _ready() -> void:
 var canvas := CanvasLayer.new()
 add_child(canvas)
 var box := VBoxContainer.new()
 box.position = Vector2(12, 12)
 canvas.add_child(box)
 label = Label.new()
 box.add_child(label)
 avatar = load("res://kasumi.tscn").instantiate()
 add_child(avatar)
 skel = avatar.get_node_or_null("GeneralSkeleton") as Skeleton3D
 secondary = avatar.get_node_or_null("secondary")
 if skel == null or secondary == null:
  label.text = "FALHA: GeneralSkeleton ou secondary ausente. Reimporte o VRM."
  push_error(label.text)
  set_process(false)
  return
 head = skel.find_bone("Head")
 if head < 0:
  label.text = "FALHA: osso Head ausente."
  set_process(false)
  return
 head_pose = skel.get_bone_pose_rotation(head)
 chains = secondary.spring_bones.size()
 for spring in secondary.spring_bones:
  for bone_name in spring.joint_nodes:
   if skel.find_bone(bone_name) < 0: missing += 1
 for runtime in secondary.spring_bones_internal:
  segments += runtime.verlets.size()
 for i in range(skel.get_bone_count()):
  var bone_name := skel.get_bone_name(i)
  if bone_name.begins_with("J_Sec_") and "Hair" in bone_name:
   hair_bones.append(i)
   hair_poses.append(skel.get_bone_pose_rotation(i))
 modifier = secondary.internal_modifier_node
 if modifier == null:
  label.text = "FALHA: modificador original ausente."
  set_process(false)
  return
 modifier.modification_processed.connect(_sample)
 var move_button := Button.new()
 move_button.text = "Pausar/retomar movimento da cabeça"
 move_button.pressed.connect(func(): moving = not moving)
 box.add_child(move_button)
 var physics_button := Button.new()
 physics_button.text = "Ligar/desligar SpringBone original"
 physics_button.pressed.connect(func():
  simulation = not simulation
  modifier.set("active", simulation)
 )
 box.add_child(physics_button)
 print("SPRING CHECK | chains=", chains, " | segmentos=", segments, " | juntas ausentes=", missing)

func _process(delta: float) -> void:
 if moving:
  seconds += delta
  # Move for 2 seconds, then hold for 3 to expose settling.
  var phase := fmod(seconds, 5.0)
  var angle := sin(phase * PI) * 0.20 if phase < 2.0 else 0.0
  skel.set_bone_pose_rotation(head, head_pose * Quaternion(Vector3.FORWARD, angle))
 label.text = "SpringBone VRM original: %s\nChains: %d | Segmentos: %d | Ausentes: %d\nAtualizações: %d | Pico cabelo: %.2f graus\n2 s movimento / 3 s repouso" % ["LIGADO" if simulation else "DESLIGADO", chains, segments, missing, ticks, rad_to_deg(max_hair_angle)]

func _sample() -> void:
 ticks += 1
 for i in range(hair_bones.size()):
  max_hair_angle = max(max_hair_angle, hair_poses[i].angle_to(skel.get_bone_pose_rotation(hair_bones[i])))
 if ticks == 120:
  print("SPRING CHECK | atualizacoes=", ticks, " | pico cabelo graus=", rad_to_deg(max_hair_angle))
