import bpy
import bmesh


def ensure_object_mode():
    if bpy.context.active_object and bpy.context.active_object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')


def make_mesh_data_single_user(mesh_objects):
    seen = set()
    for obj in mesh_objects:
        if obj.data in seen or obj.data.users > 1:
            obj.data = obj.data.copy()
        seen.add(obj.data)


def has_negative_scale(obj):
    return (obj.scale.x * obj.scale.y * obj.scale.z) < 0.0


def apply_scales_and_fix_normals(mesh_objects):
    ensure_object_mode()
    make_mesh_data_single_user(mesh_objects)

    bpy.ops.object.select_all(action='DESELECT')
    flipped_objects = []

    for obj in mesh_objects:
        if has_negative_scale(obj):
            flipped_objects.append(obj)
        obj.select_set(True)

    if mesh_objects:
        bpy.context.view_layer.objects.active = mesh_objects[0]
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    for obj in flipped_objects:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.normal_update()
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()


def material_signature(mat, decimals=4):
    if mat is None:
        return None

    if mat.use_nodes and mat.node_tree:
        bsdf = next(
            (n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'),
            None,
        )
        if bsdf:
            base = tuple(round(v, decimals) for v in bsdf.inputs['Base Color'].default_value)
            metallic = round(float(bsdf.inputs['Metallic'].default_value), decimals)
            roughness = round(float(bsdf.inputs['Roughness'].default_value), decimals)
            emission = tuple(round(v, decimals) for v in bsdf.inputs['Emission Color'].default_value)
            emission_strength = round(float(bsdf.inputs['Emission Strength'].default_value), decimals)
            has_tex = any(n.type == 'TEX_IMAGE' for n in mat.node_tree.nodes)
            if has_tex:
                return ('TEX', mat.name)
            return ('BSDF', base, metallic, roughness, emission, emission_strength, mat.use_backface_culling)

    diffuse = tuple(round(v, decimals) for v in mat.diffuse_color)
    return (
        'SIMPLE',
        diffuse,
        round(float(mat.metallic), decimals),
        round(float(mat.roughness), decimals),
        mat.use_backface_culling,
    )


def merge_identical_materials(mesh_objects, decimals=4):
    canonical_by_sig = {}
    remap = {}

    for mat in sorted(bpy.data.materials, key=lambda m: m.name):
        sig = material_signature(mat, decimals=decimals)
        if sig is None:
            continue
        if sig not in canonical_by_sig:
            canonical_by_sig[sig] = mat
        else:
            remap[mat] = canonical_by_sig[sig]

    for obj in mesh_objects:
        for slot in obj.material_slots:
            if slot.material in remap:
                slot.material = remap[slot.material]

    for dup in remap:
        if dup.users == 0:
            bpy.data.materials.remove(dup)

    return len(remap)


def main():
    mesh_objects = [obj for obj in bpy.context.scene.objects if obj.type == 'MESH']
    apply_scales_and_fix_normals(mesh_objects)
    merged_count = merge_identical_materials(mesh_objects, decimals=4)
    print(f"Bereinigt: {len(mesh_objects)} Meshes, {merged_count} doppelte Materialien zusammengelegt.")


if __name__ == '__main__':
    main()
