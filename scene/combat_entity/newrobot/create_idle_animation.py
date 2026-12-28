import math
import bpy
from mathutils import Matrix, Vector

ACTION_NAME = "Idle"
FPS = 30
CYCLE_FRAMES = 120  # 4,0 Sekunden pro ruhigem Hydraulik-Zyklus (Frames 1–121)

FORWARD_AXIS = "X"
SWING_AXIS = "Y"
FORWARD_SIGN = 1.0  # Passend zum Walk-Skript

BASE_KNEE_BEND_DROP = 0.14  # Gleiche Grundhaltung wie beim Walk-Start, damit Übergänge weich sind
BREATH_DROP = 0.032         # Langsames Einsacken und Wiederanheben der schweren Hydraulik
SPINE_PITCH_DEG = 1.6       # Dezentes Vor-/Zurücknicken beim Druckaufbau (kein seitliches Rollen)
HEAD_LAG_FRAMES = 6         # Verzögerte Massenträgheit des Kopfes

AXIS_INDEX = {"X": 0, "Y": 1, "Z": 2}


def find_armature():
    arm = bpy.data.objects.get("Armature")
    if arm and arm.type == "ARMATURE":
        return arm
    for obj in bpy.context.scene.objects:
        if obj.type == "ARMATURE":
            return obj
    raise RuntimeError("Keine Armature in der Szene gefunden.")


def ensure_pose_mode(arm):
    view_layer = bpy.context.view_layer
    active = view_layer.objects.active
    if active and active.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    for obj in view_layer.objects:
        obj.select_set(False)
    arm.hide_set(False)
    arm.hide_viewport = False
    arm.select_set(True)
    view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")


def unit_axis(name, sign=1.0):
    v = Vector((0.0, 0.0, 0.0))
    v[AXIS_INDEX[name]] = sign
    return v


def rotate_bone_around_arm_axis(arm, bone_name, axis_vec, angle_rad):
    bone = arm.data.bones[bone_name]
    rest_rot = bone.matrix_local.to_3x3()
    delta_arm = Matrix.Rotation(angle_rad, 3, axis_vec)
    local_mat = rest_rot.transposed() @ delta_arm @ rest_rot
    return local_mat.to_quaternion()


def lock_hinge_and_detect_knee_sign(arm, swing_vec, fwd_dir):
    """Sperrt Ober-/Unterschenkel auf 1 Scharnier-Achse und verhindert Knie-Umschlagen."""
    pbones = arm.pose.bones
    for name in ("bone.upperleg.l", "bone.lowerleg.l", "bone.upperleg.r", "bone.lowerleg.r"):
        pb = pbones[name]
        rest_rot = pb.bone.matrix_local.to_3x3()
        alignments = [abs(rest_rot.col[i].dot(swing_vec)) for i in range(3)]
        free_idx = alignments.index(max(alignments))
        pb.lock_ik_x = free_idx != 0
        pb.lock_ik_y = free_idx != 1
        pb.lock_ik_z = free_idx != 2

    for side in ("l", "r"):
        lower_pb = pbones[f"bone.lowerleg.{side}"]
        foot_pb = pbones[f"bone.foot.{side}"]
        ik_con = lower_pb.constraints.get("IK_Foot")
        prev_mute = ik_con.mute if ik_con else True
        if ik_con:
            ik_con.mute = True

        free_idx = (
            0 if not lower_pb.lock_ik_x else (1 if not lower_pb.lock_ik_y else 2)
        )
        axis_name = ("x", "y", "z")[free_idx]
        test_angle = math.radians(20.0)

        results = {}
        for sign in (1.0, -1.0):
            eul = [0.0, 0.0, 0.0]
            eul[free_idx] = sign * test_angle
            lower_pb.rotation_mode = "XYZ"
            lower_pb.rotation_euler = eul
            bpy.context.view_layer.update()
            rel_fwd = (foot_pb.head - lower_pb.head).dot(fwd_dir)
            results[sign] = rel_fwd

        lower_pb.rotation_euler = (0.0, 0.0, 0.0)
        lower_pb.rotation_mode = "QUATERNION"
        if ik_con:
            ik_con.mute = prev_mute

        bend_sign = 1.0 if results[1.0] < results[-1.0] else -1.0
        setattr(lower_pb, f"use_ik_limit_{axis_name}", True)
        if bend_sign > 0.0:
            setattr(lower_pb, f"ik_min_{axis_name}", math.radians(3.0))
            setattr(lower_pb, f"ik_max_{axis_name}", math.radians(115.0))
        else:
            setattr(lower_pb, f"ik_min_{axis_name}", math.radians(-115.0))
            setattr(lower_pb, f"ik_max_{axis_name}", math.radians(-3.0))


def hydraulic_idle_wave(phase):
    """Schweres, leicht asymmetrisches Hydraulik-Pumpen (0..1, periodisch über 2*pi)."""
    raw = 0.5 - 0.5 * math.cos(phase)
    return raw ** 1.35 + 0.08 * math.sin(2.0 * phase)


def set_linear_interpolation(action):
    fcurves = getattr(action, "fcurves", None)
    if fcurves is None and hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                for bag in getattr(strip, "channelbags", ()):
                    for fc in bag.fcurves:
                        for kp in fc.keyframe_points:
                            kp.interpolation = "LINEAR"
        return
    if fcurves:
        for fc in fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"


def create_idle_action(arm):
    ensure_pose_mode(arm)
    pbones = arm.pose.bones

    for req in ("bone.pelvis.center", "ik.foot.l", "ik.foot.r"):
        if req not in pbones:
            raise RuntimeError(f"Bone '{req}' fehlt – bitte zuerst das IK-Target-Skript ausführen.")

    if not arm.animation_data:
        arm.animation_data_create()

    old_action = bpy.data.actions.get(ACTION_NAME)
    if old_action:
        bpy.data.actions.remove(old_action)

    action = bpy.data.actions.new(name=ACTION_NAME)
    action.use_fake_user = True
    arm.animation_data.action = action

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = 1 + CYCLE_FRAMES

    for pb in pbones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)
    bpy.context.view_layer.update()

    fwd_dir = unit_axis(FORWARD_AXIS, FORWARD_SIGN)
    up_dir = Vector((0.0, 0.0, 1.0))
    swing_axis = unit_axis(SWING_AXIS, 1.0)
    probe = Matrix.Rotation(0.01, 3, swing_axis) @ up_dir
    fwd_pitch_sign = 1.0 if probe.dot(fwd_dir) > 0.0 else -1.0

    lock_hinge_and_detect_knee_sign(arm, swing_axis, fwd_dir)

    rest_to_local = {
        name: pbones[name].bone.matrix_local.to_3x3().transposed()
        for name in ("bone.pelvis.center", "ik.foot.l", "ik.foot.r")
    }

    waves = [
        hydraulic_idle_wave(2.0 * math.pi * ((idx % CYCLE_FRAMES) / CYCLE_FRAMES))
        for idx in range(CYCLE_FRAMES + 1)
    ]

    for idx in range(CYCLE_FRAMES + 1):
        frame = 1 + idx
        scene.frame_set(frame)

        w = waves[idx]
        w_lag = waves[(idx - HEAD_LAG_FRAMES) % CYCLE_FRAMES]

        body_up = -BASE_KNEE_BEND_DROP - BREATH_DROP * w
        pelvis_delta = up_dir * body_up

        pb_pelvis = pbones["bone.pelvis.center"]
        pb_pelvis.location = rest_to_local["bone.pelvis.center"] @ pelvis_delta
        pb_pelvis.keyframe_insert(data_path="location", frame=frame)

        # Beide Füße bleiben während des gesamten Loops fest auf dem Boden verankert
        for ik_name in ("ik.foot.l", "ik.foot.r"):
            pb_ik = pbones[ik_name]
            pb_ik.location = (0.0, 0.0, 0.0)
            pb_ik.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
            pb_ik.keyframe_insert(data_path="location", frame=frame)
            pb_ik.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        if "bone.spine" in pbones:
            spine_rad = math.radians(SPINE_PITCH_DEG * w) * fwd_pitch_sign
            pb_spine = pbones["bone.spine"]
            pb_spine.rotation_quaternion = rotate_bone_around_arm_axis(
                arm, "bone.spine", swing_axis, spine_rad
            )
            pb_spine.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        if "bone.head" in pbones:
            head_diff = w_lag - w
            head_rad = math.radians(SPINE_PITCH_DEG * 0.85 * head_diff) * fwd_pitch_sign
            pb_head = pbones["bone.head"]
            pb_head.rotation_quaternion = rotate_bone_around_arm_axis(
                arm, "bone.head", swing_axis, head_rad
            )
            pb_head.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    set_linear_interpolation(action)
    scene.frame_set(1)
    print(
        f"Action '{ACTION_NAME}' erstellt: Frames 1–{1 + CYCLE_FRAMES} "
        f"({CYCLE_FRAMES / FPS:.1f} s nahtloser Loop, Fake User aktiv)."
    )


def main():
    arm = find_armature()
    create_idle_action(arm)


if __name__ == "__main__":
    main()
