import bpy
import os

# Zielpfad direkt im Godot-Projektordner
EXPORT_PATH = r"C:\work\godot\4.8\newMechFight\scene\robot\robot.gltf"

def export_mech():
    os.makedirs(os.path.dirname(EXPORT_PATH), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=EXPORT_PATH,
        export_format='GLTF_SEPARATE',
        use_selection=False,
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
        export_def_bones=False,
        export_animations=True,
        export_animation_mode='ACTIONS',
        export_force_sampling=True,
        export_skins=True,
    )
    print(f"[Godot Export] Erfolgreich exportiert nach: {EXPORT_PATH}")

class EXPORT_OT_mech_to_godot(bpy.types.Operator):
    bl_idname = "export_scene.mech_to_godot"
    bl_label = "Export Mech to Godot"
    bl_description = "Exportiert den BattleMech direkt in den Godot-Projektordner"

    def execute(self, context):
        try:
            export_mech()
            self.report({'INFO'}, f"Mech exportiert nach {EXPORT_PATH}")
            return {'FINISHED'}
        except Exception as e:
            self.report({'ERROR'}, f"Export fehlgeschlagen: {e}")
            return {'CANCELLED'}

class VIEW3D_PT_mech_godot_export(bpy.types.Panel):
    bl_space_type = 'VIEW_3D'
    bl_region_type = 'UI'
    bl_category = "Tool"
    bl_label = "Godot Mech Export"

    def draw(self, context):
        layout = self.layout
        layout.operator("export_scene.mech_to_godot", icon='EXPORT')

classes = (
    EXPORT_OT_mech_to_godot,
    VIEW3D_PT_mech_godot_export,
)

def register():
    for cls in classes:
        bpy.utils.register_class(cls)

def unregister():
    for cls in reversed(classes):
        bpy.utils.unregister_class(cls)

if __name__ == "__main__":
    register()
    export_mech()
