import math
import bpy
from mathutils import Euler, Matrix, Quaternion


ACTION_NAME = "Walk"
FPS = 30
CYCLE_FRAMES = 30  # Frame 1 bis 31 (1,0 Sekunde Loop)

# Y = vor/zurück schwingen, X = seitlich rollen, Z = um Hochachse drehen
SWING_AXIS = "Y"
ROLL_AXIS = "X"
TWIST_AXIS = "Z"

# Falls Knie nach vorn statt nach hinten knicken oder Beine verkehrt herum laufen,
# SWING_SIGN auf -1.0 stellen.
SWING_SIGN = 1.0


def find_armature():
    arm = bpy.data.objects.get("Armature")
    if arm and arm.type == "ARMATURE":
        return arm
    for obj in bpy.context.scene.objects:
        if obj.type == "ARMATURE":
            return obj
    raise RuntimeError("Keine Armature in der Szene gefunden.")


def ensure_pose_mode(arm):
    if bpy.context.active_object and bpy.context.active_object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")


def armature_delta_to_bone_local_quat(arm, bone_name, arm_euler_deg):
    """Wandelt eine Drehung im Armature-Raum in das lokale Quaternion des Bones um."""
    bone = arm.data.bones[bone_name]
    rest_rot = bone.matrix_local.to_3x3()
    eul = Euler([math.radians(a) for a in arm_euler_deg], "XYZ")
    delta_arm = eul.to_matrix()
    local_mat = rest_rot.transposed() @ delta_arm @ rest_rot
    return local_mat.to_quaternion()


def make_angles(swing_deg=0.0, roll_deg=0.0, twist_deg=0.0):
    vals = {"X": 0.0, "Y": 0.0, "Z": 0.0}
    vals[SWING_AXIS] += swing_deg * SWING_SIGN
    vals[ROLL_AXIS] += roll_deg
    vals[TWIST_AXIS] += twist_deg
    return (vals["X"], vals["Y"], vals["Z"])


def keep_foot_level(arm, foot_bone_name, keep_yaw=True):
    """Richtet den Fuß exakt auf seine Ruhe-Neigung (parallel zum Boden) aus."""
    if foot_bone_name not in arm.pose.bones:
        return
    bpy.context.view_layer.update()
    pb = arm.pose.bones[foot_bone_name]
    rest_rot = pb.bone.matrix_local.to_3x3()

    if keep_yaw:
        cur_rot = pb.matrix.to_3x3()
        delta = cur_rot @ rest_rot.transposed()
        yaw = delta.to_euler("XYZ").z
        target_rot = Euler((0.0, 0.0, yaw), "XYZ").to_matrix() @ rest_rot
    else:
        target_rot = rest_rot

    parent_rot = pb.parent.matrix.to_3x3() if pb.parent else Matrix.Identity(3)
    parent_rest = pb.parent.bone.matrix_local.to_3x3() if pb.parent else Matrix.Identity(3)
    rest_rel = parent_rest.transposed() @ rest_rot
    local_mat = rest_rel.transposed() @ parent_rot.transposed() @ target_rot
    pb.rotation_quaternion = local_mat.to_quaternion()


def create_walk_action(arm):
    ensure_pose_mode(arm)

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

    rest_locs = {}
    for pbone in arm.pose.bones:
        pbone.rotation_mode = "QUATERNION"
        pbone.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pbone.location = (0.0, 0.0, 0.0)
        rest_locs[pbone.name] = pbone.bone.matrix_local.to_3x3().transposed()

    neutral = {
        "pelvis_z": 0.0,
        "pelvis_twist": 0.0,
        "pelvis_roll": 0.0,
        "spine_twist": 0.0,
        "spine_swing": 0.0,
        "head_twist": 0.0,
        "head_swing": 0.0,
        "ul_l": (0.0, 0.0, 0.0),
        "ll_l": (0.0, 0.0, 0.0),
        "ul_r": (0.0, 0.0, 0.0),
        "ll_r": (0.0, 0.0, 0.0),
    }

    # Start (Frame 1) und Ende (Frame 31) neutral im Stand; Schritte dazwischen
    keyframes = [
        (1, neutral),
        (
            1 + CYCLE_FRAMES // 4,
            {
                "pelvis_z": -0.06,
                "pelvis_twist": 0.0,
                "pelvis_roll": 0.0,
                "spine_twist": 0.0,
                "spine_swing": 3.0,
                "head_twist": 0.0,
                "head_swing": -2.0,
                "ul_l": (-24.0, 0.0, 0.0),
                "ll_l": (-10.0, 0.0, 0.0),
                "ul_r": (26.0, 0.0, 0.0),
                "ll_r": (-6.0, 0.0, 0.0),
            },
        ),
        (
            1 + CYCLE_FRAMES // 2,
            {
                "pelvis_z": 0.05,
                "pelvis_twist": 0.0,
                "pelvis_roll": 0.0,
                "spine_twist": 0.0,
                "spine_swing": 1.5,
                "head_twist": 0.0,
                "head_swing": -1.0,
                "ul_l": (6.0, 0.0, 0.0),
                "ll_l": (-34.0, 0.0, 0.0),
                "ul_r": (2.0, 0.0, 0.0),
                "ll_r": (-4.0, 0.0, 0.0),
            },
        ),
        (
            1 + (3 * CYCLE_FRAMES) // 4,
            {
                "pelvis_z": -0.06,
                "pelvis_twist": 0.0,
                "pelvis_roll": 0.0,
                "spine_twist": 0.0,
                "spine_swing": 3.0,
                "head_twist": 0.0,
                "head_swing": -2.0,
                "ul_l": (26.0, 0.0, 0.0),
                "ll_l": (-6.0, 0.0, 0.0),
                "ul_r": (-24.0, 0.0, 0.0),
                "ll_r": (-10.0, 0.0, 0.0),
            },
        ),
        (1 + CYCLE_FRAMES, neutral),
    ]

    bone_map = {
        "ul_l": "bone.upperleg.l",
        "ll_l": "bone.lowerleg.l",
        "ul_r": "bone.upperleg.r",
        "ll_r": "bone.lowerleg.r",
    }

    for frame, pose in keyframes:
        scene.frame_set(frame)

        pelvis_name = "bone.pelvis.center"
        if pelvis_name in arm.pose.bones:
            pb = arm.pose.bones[pelvis_name]
            delta_loc_arm = Matrix.Identity(3)[2] * pose["pelvis_z"]
            pb.location = rest_locs[pelvis_name] @ delta_loc_arm
            pb.keyframe_insert(data_path="location", frame=frame)

            pb.rotation_quaternion = armature_delta_to_bone_local_quat(
                arm,
                pelvis_name,
                make_angles(0.0, pose["pelvis_roll"], pose["pelvis_twist"]),
            )
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        if "bone.spine" in arm.pose.bones:
            pb = arm.pose.bones["bone.spine"]
            pb.rotation_quaternion = armature_delta_to_bone_local_quat(
                arm,
                "bone.spine",
                make_angles(pose["spine_swing"], 0.0, pose["spine_twist"]),
            )
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        if "bone.head" in arm.pose.bones:
            pb = arm.pose.bones["bone.head"]
            pb.rotation_quaternion = armature_delta_to_bone_local_quat(
                arm,
                "bone.head",
                make_angles(pose["head_swing"], 0.0, pose["head_twist"]),
            )
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

        for key, bname in bone_map.items():
            if bname not in arm.pose.bones:
                continue
            swing, roll, twist = pose[key]
            pb = arm.pose.bones[bname]
            pb.rotation_quaternion = armature_delta_to_bone_local_quat(
                arm,
                bname,
                make_angles(swing, roll, twist),
            )
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    for frame in range(1, 1 + CYCLE_FRAMES + 1):
        scene.frame_set(frame)
        for foot_name in ("bone.foot.l", "bone.foot.r"):
            if foot_name in arm.pose.bones:
                keep_foot_level(arm, foot_name, keep_yaw=True)
                arm.pose.bones[foot_name].keyframe_insert(
                    data_path="rotation_quaternion",
                    frame=frame,
                )

    scene.frame_set(1)
    print(f"Action '{ACTION_NAME}' erstellt: Start/Ende auf Frame 1 und {1 + CYCLE_FRAMES} neutral im Stand.")


def main():
    arm = find_armature()
    create_walk_action(arm)


if __name__ == "__main__":
    main()
