import math
import bpy
from mathutils import Matrix, Vector

ACTION_NAME = "Walk"
FPS = 30
HALF_CYCLE = 42  # Frames 1–85 bei 30 FPS

FORWARD_AXIS = "X"
SWING_AXIS = "Y"
FORWARD_SIGN = 1.0  # Bei Rückwärtslauf auf -1.0 stellen

STEP_LENGTH_FACTOR = 1.15   # Reduziert (weiterhin > 1 Fußlänge Vorsprung, ohne Streck-Singularität)
ARC_HEIGHT_RATIO = 0.58     # Schwerer, flacherer Kreisbogen
MIN_KNEE_BEND_DROP = 0.14   # Dauerhafte leichte Grundbeugung, damit kein Knie durchschlägt
PRELOAD_DIP = 0.05          # Kurzes Anziehen vor dem Abheben
DROP_ON_PLANT = 0.14        # Zusätzliches Einsacken beim Aufsetzen
SETTLE_OVERSHOOT = 0.07     # Gedämpftes Nachfedern
SPINE_PITCH_DEG = 3.2       # Dezentes Nicken ohne Seitwärtsbewegung
HEAD_LAG_FRAMES = 4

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


def clamp01(x):
    return max(0.0, min(1.0, x))


def smoothstep(t):
    t = clamp01(t)
    return t * t * (3.0 - 2.0 * t)


def mech_swing_curve(t):
    t = clamp01(t)
    if t < 0.18:
        u = t / 0.18
        return 0.04 * (u ** 4)
    if t < 0.80:
        u = (t - 0.18) / 0.62
        s = smoothstep(u)
        return 0.04 + 0.96 * (0.65 * s + 0.35 * (u ** 1.45))
    return 1.0


def damped_rebound(u):
    u = clamp01(u)
    return math.sin(math.pi * u) * math.exp(-2.8 * u)


def spine_pitch_profile(t):
    t = clamp01(t)
    if t < 0.76:
        return -0.30 * math.sin(math.pi * (t / 0.76))
    return damped_rebound((t - 0.76) / 0.24)


def unit_axis(name, sign=1.0):
    v = Vector((0.0, 0.0, 0.0))
    v[AXIS_INDEX[name]] = sign
    return v


def measure_foot_length(arm, fwd_dir_arm):
    arm_inv = arm.matrix_world.inverted()
    for name in ("foot.r", "foot.l"):
        obj = bpy.data.objects.get(name)
        if obj and obj.type == "MESH":
            projections = [
                (arm_inv @ (obj.matrix_world @ Vector(corner))).dot(fwd_dir_arm)
                for corner in obj.bound_box
            ]
            length = max(projections) - min(projections)
            if length > 1e-4:
                return length
    return 0.60


def arc_offset(distance, progress, fwd_dir, up_dir):
    radius = distance * 0.5
    theta = math.pi * (1.0 - progress)
    fwd = radius * (1.0 + math.cos(theta))
    up = radius * ARC_HEIGHT_RATIO * math.sin(theta)
    return fwd_dir * fwd + up_dir * up


def rotate_bone_around_arm_axis(arm, bone_name, axis_vec, angle_rad):
    bone = arm.data.bones[bone_name]
    rest_rot = bone.matrix_local.to_3x3()
    delta_arm = Matrix.Rotation(angle_rad, 3, axis_vec)
    local_mat = rest_rot.transposed() @ delta_arm @ rest_rot
    return local_mat.to_quaternion()


def lock_hinge_and_detect_knee_sign(arm, swing_vec, fwd_dir, up_dir):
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


def create_walk_action(arm):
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

    total_frames = HALF_CYCLE * 2
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = 1 + total_frames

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

    lock_hinge_and_detect_knee_sign(arm, swing_axis, fwd_dir, up_dir)

    rest_to_local = {
        name: pbones[name].bone.matrix_local.to_3x3().transposed()
        for name in ("bone.pelvis.center", "ik.foot.l", "ik.foot.r")
    }
    floor_z = {
        "l": pbones["bone.foot.l"].head.z,
        "r": pbones["bone.foot.r"].head.z,
    }

    foot_length = measure_foot_length(arm, fwd_dir)
    step_length = foot_length * STEP_LENGTH_FACTOR
    pitch_history = []

    for idx in range(total_frames + 1):
        frame = 1 + idx
        scene.frame_set(frame)

        if idx <= HALF_CYCLE:
            t = idx / HALF_CYCLE
            stance_side = "l"
            ik_l_delta = Vector((0.0, 0.0, 0.0))
            ik_r_delta = arc_offset(step_length, mech_swing_curve(t), fwd_dir, up_dir)

            preload = PRELOAD_DIP * math.sin(math.pi * clamp01(t / 0.22))
            body_fwd = (step_length * 0.5) * smoothstep(clamp01((t - 0.28) / 0.66))
            plant = DROP_ON_PLANT * smoothstep(clamp01((t - 0.56) / 0.26))
            settle = SETTLE_OVERSHOOT * damped_rebound((t - 0.80) / 0.20) if t >= 0.80 else 0.0
            body_up = -MIN_KNEE_BEND_DROP - preload - plant - settle
            pitch_val = spine_pitch_profile(t)
        else:
            t = (idx - HALF_CYCLE) / HALF_CYCLE
            stance_side = "r"
            ik_r_delta = fwd_dir * step_length
            ik_l_delta = arc_offset(step_length * 2.0, mech_swing_curve(t), fwd_dir, up_dir)

            preload = PRELOAD_DIP * math.sin(math.pi * clamp01(t / 0.22))
            body_fwd = step_length * 0.5 + step_length * smoothstep(clamp01((t - 0.28) / 0.66))
            recover = 1.0 - smoothstep(clamp01(t / 0.42))
            plant = smoothstep(clamp01((t - 0.56) / 0.26))
            settle = SETTLE_OVERSHOOT * damped_rebound((t - 0.80) / 0.20) if t >= 0.80 else 0.0
            body_up = -MIN_KNEE_BEND_DROP - preload - DROP_ON_PLANT * max(recover, plant) - settle
            pitch_val = spine_pitch_profile(t)

        pitch_history.append(pitch_val)
        pelvis_delta = fwd_dir * body_fwd + up_dir * body_up

        pb_pelvis = pbones["bone.pelvis.center"]
        pb_pelvis.location = rest_to_local["bone.pelvis.center"] @ pelvis_delta

        pb_ikl = pbones["ik.foot.l"]
        pb_ikl.location = rest_to_local["ik.foot.l"] @ ik_l_delta
        pb_ikl.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb_ikl.keyframe_insert(data_path="location", frame=frame)
        pb_ikl.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        pb_ikr = pbones["ik.foot.r"]
        pb_ikr.location = rest_to_local["ik.foot.r"] @ ik_r_delta
        pb_ikr.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb_ikr.keyframe_insert(data_path="location", frame=frame)
        pb_ikr.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        bpy.context.view_layer.update()
        stance_pb = pbones[f"bone.foot.{stance_side}"]
        for _ in range(10):
            lift = stance_pb.head.z - floor_z[stance_side]
            if lift <= 1e-4:
                break
            pb_pelvis.location += rest_to_local["bone.pelvis.center"] @ (-up_dir * lift)
            bpy.context.view_layer.update()
        pb_pelvis.keyframe_insert(data_path="location", frame=frame)

        if "bone.spine" in pbones:
            spine_rad = math.radians(SPINE_PITCH_DEG * pitch_val) * fwd_pitch_sign
            pb_spine = pbones["bone.spine"]
            pb_spine.rotation_quaternion = rotate_bone_around_arm_axis(arm, "bone.spine", swing_axis, spine_rad)
            pb_spine.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        if "bone.head" in pbones:
            lag_idx = max(0, idx - HEAD_LAG_FRAMES)
            head_lag_diff = pitch_history[lag_idx] - pitch_val
            head_rad = math.radians(SPINE_PITCH_DEG * 0.75 * head_lag_diff) * fwd_pitch_sign
            pb_head = pbones["bone.head"]
            pb_head.rotation_quaternion = rotate_bone_around_arm_axis(arm, "bone.head", swing_axis, head_rad)
            pb_head.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    set_linear_interpolation(action)
    scene.frame_set(1)
    print(
        f"Action '{ACTION_NAME}' erstellt: Schrittweite = {step_length:.3f} "
        f"({step_length / foot_length:.2f}x Fußlänge), Knie-Limits auf 3°–115° gesetzt."
    )


def main():
    arm = find_armature()
    create_walk_action(arm)


if __name__ == "__main__":
    main()
