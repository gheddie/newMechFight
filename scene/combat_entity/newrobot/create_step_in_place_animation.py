import math
import bpy
from mathutils import Matrix, Vector

ACTION_NAME = "StepInPlace"
FPS = 30
END_FRAME = 45               # Läuft exakt von Frame 1 bis Frame 45
HALF_CYCLE = (END_FRAME - 1) // 2  # 22 Frames pro Bein (Frames 1–23 rechts, 23–45 links)

FORWARD_AXIS = "X"
SWING_AXIS = "Y"
FORWARD_SIGN = 1.0  # Passend zum Walk- und Idle-Skript

BASE_KNEE_BEND_DROP = 0.14  # Gleiche Grundbeugung wie bei Idle/Walk für weiche Übergänge
LIFT_HEIGHT = 0.22          # Moderates Anheben auf der Stelle (kein Vorwärtsweg)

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


def heavy_lift_wave(t):
    """Träges Anheben auf der Stelle (0..1..0) mit kurzer Standpause vor dem Seitenwechsel."""
    t = clamp01(t)
    if t < 0.16 or t > 0.84:
        return 0.0
    u = (t - 0.16) / 0.68
    if u < 0.5:
        v = u / 0.5
        return smoothstep(v) ** 1.35
    v = (1.0 - u) / 0.5
    return smoothstep(v) ** 1.15


def unit_axis(name, sign=1.0):
    v = Vector((0.0, 0.0, 0.0))
    v[AXIS_INDEX[name]] = sign
    return v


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


def create_step_in_place_action(arm):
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

    total_frames = END_FRAME - 1
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END_FRAME

    for pb in pbones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)
    bpy.context.view_layer.update()

    fwd_dir = unit_axis(FORWARD_AXIS, FORWARD_SIGN)
    up_dir = Vector((0.0, 0.0, 1.0))
    swing_axis = unit_axis(SWING_AXIS, 1.0)

    lock_hinge_and_detect_knee_sign(arm, swing_axis, fwd_dir)

    rest_to_local = {
        name: pbones[name].bone.matrix_local.to_3x3().transposed()
        for name in ("bone.pelvis.center", "ik.foot.l", "ik.foot.r")
    }
    floor_z = {
        "l": pbones["bone.foot.l"].head.z,
        "r": pbones["bone.foot.r"].head.z,
    }

    pelvis_delta = up_dir * (-BASE_KNEE_BEND_DROP)
    pb_pelvis = pbones["bone.pelvis.center"]
    pb_pelvis.location = rest_to_local["bone.pelvis.center"] @ pelvis_delta
    bpy.context.view_layer.update()
    for side in ("l", "r"):
        stance_pb = pbones[f"bone.foot.{side}"]
        for _ in range(10):
            lift = stance_pb.head.z - floor_z[side]
            if lift <= 1e-4:
                break
            pb_pelvis.location += rest_to_local["bone.pelvis.center"] @ (-up_dir * lift)
            bpy.context.view_layer.update()
    fixed_pelvis_loc = pb_pelvis.location.copy()

    for idx in range(total_frames + 1):
        frame = 1 + idx
        scene.frame_set(frame)

        if idx < HALF_CYCLE:
            t = idx / HALF_CYCLE
            ik_l_delta = Vector((0.0, 0.0, 0.0))
            ik_r_delta = up_dir * (LIFT_HEIGHT * heavy_lift_wave(t))
        elif idx < total_frames:
            t = (idx - HALF_CYCLE) / (total_frames - HALF_CYCLE)
            ik_r_delta = Vector((0.0, 0.0, 0.0))
            ik_l_delta = up_dir * (LIFT_HEIGHT * heavy_lift_wave(t))
        else:
            ik_l_delta = Vector((0.0, 0.0, 0.0))
            ik_r_delta = Vector((0.0, 0.0, 0.0))

        pb_pelvis.location = fixed_pelvis_loc
        pb_pelvis.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb_pelvis.keyframe_insert(data_path="location", frame=frame)
        pb_pelvis.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        for fixed_name in ("bone.spine", "bone.head"):
            if fixed_name in pbones:
                pb_fixed = pbones[fixed_name]
                pb_fixed.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
                pb_fixed.keyframe_insert(data_path="rotation_quaternion", frame=frame)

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

    set_linear_interpolation(action)
    scene.frame_set(1)
    print(
        f"Action '{ACTION_NAME}' erstellt: Frames 1–{END_FRAME} "
        f"({total_frames / FPS:.2f} s Loop, Oberkörper komplett ruhig, Hubhöhe = {LIFT_HEIGHT:.2f})."
    )


def main():
    arm = find_armature()
    create_step_in_place_action(arm)


if __name__ == "__main__":
    main()
