"""
Pipeline de rigging del profesor holograma (THOMY).

Toma el GLB crudo de Meshy (1M caras, texturas 4K) y produce un GLB listo para
móvil: malla decimada, shape keys faciales, esqueleto humanoide con pesos
automáticos y un set de animaciones de aula.

Uso:
  blender -b -P tools/blender/rig_professor.py -- <entrada.glb> <salida.glb> [preview_dir]
"""
import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Quaternion, Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, DST = argv[0], argv[1]
PREVIEW = argv[2] if len(argv) > 2 else None

TARGET_FACES = 150000
FPS = 30

# Articulaciones en el espacio original de Meshy (Z arriba, -Y = frente).
# Estimadas a partir de secciones transversales del mesh y verificadas con renders.
J = {
    "hips": (-0.07, 0.17, -0.06),
    "spine": (-0.07, 0.17, 0.12),
    "chest": (-0.07, 0.17, 0.35),
    "neck": (-0.06, 0.15, 0.58),
    "head": (-0.06, 0.13, 0.665),
    "head_end": (-0.06, 0.12, 0.95),
    "shoulder_R": (-0.11, 0.16, 0.55),
    "upperarm_R": (-0.25, 0.17, 0.53),
    "forearm_R": (-0.33, 0.10, 0.29),
    "hand_R": (-0.236, -0.17, 0.37),
    "hand_end_R": (-0.19, -0.31, 0.43),
    "shoulder_L": (-0.01, 0.16, 0.55),
    "upperarm_L": (0.115, 0.17, 0.53),
    "forearm_L": (0.245, 0.11, 0.275),
    "hand_L": (0.33, -0.035, 0.36),
    "hand_end_L": (0.38, -0.12, 0.44),
    "thigh_R": (-0.17, 0.12, -0.12),
    "shin_R": (-0.20, 0.10, -0.46),
    "foot_R": (-0.23, 0.11, -0.84),
    "toe_R": (-0.23, -0.10, -0.93),
    "thigh_L": (0.035, 0.20, -0.12),
    "shin_L": (0.04, 0.205, -0.46),
    "foot_L": (0.055, 0.22, -0.84),
    "toe_L": (0.17, 0.07, -0.93),
}
# Rasgos faciales (para shape keys)
FACE = {
    "mouth": Vector((-0.06, -0.02, 0.698)),
    "eye_R": Vector((-0.10, 0.0, 0.79)),
    "eye_L": Vector((-0.02, 0.0, 0.79)),
}

FINGERS = ["thumb", "index", "middle", "ring", "pinky"]


def build_bones():
    """(nombre, cabeza, cola, padre, deforma). ~65 huesos: columna de 3 segmentos, cuello doble,
    mandíbula, clavículas, huesos de torsión en brazo y antebrazo, 15 falanges por mano y dedos del pie."""
    bones = [
        ("root", None, None, None, False),
        ("hips", "hips", "spine_01", "root", True),
        ("spine_01", "spine_01", "spine_02", "hips", True),
        ("spine_02", "spine_02", "spine_03", "spine_01", True),
        ("spine_03", "spine_03", "neck_01", "spine_02", True),
        ("neck_01", "neck_01", "neck_02", "spine_03", True),
        ("neck_02", "neck_02", "head", "neck_01", True),
        ("head", "head", "head_end", "neck_02", True),
        ("jaw", "jaw", "chin", "head", True),
    ]
    for s in "LR":
        bones += [
            (f"clavicle_{s}", f"shoulder_{s}", f"upperarm_{s}", "spine_03", True),
            (f"upperarm_{s}", f"upperarm_{s}", f"upperarm_mid_{s}", f"clavicle_{s}", True),
            (f"upperarm_twist_{s}", f"upperarm_mid_{s}", f"forearm_{s}", f"upperarm_{s}", True),
            (f"forearm_{s}", f"forearm_{s}", f"forearm_mid_{s}", f"upperarm_twist_{s}", True),
            (f"forearm_twist_{s}", f"forearm_mid_{s}", f"hand_{s}", f"forearm_{s}", True),
            (f"hand_{s}", f"hand_{s}", f"hand_end_{s}", f"forearm_twist_{s}", True),
        ]
        for f in FINGERS:
            bones += [
                (f"{f}_01_{s}", f"{f}_j0_{s}", f"{f}_j1_{s}", f"hand_{s}", True),
                (f"{f}_02_{s}", f"{f}_j1_{s}", f"{f}_j2_{s}", f"{f}_01_{s}", True),
                (f"{f}_03_{s}", f"{f}_j2_{s}", f"{f}_j3_{s}", f"{f}_02_{s}", True),
            ]
        bones += [
            (f"thigh_{s}", f"thigh_{s}", f"shin_{s}", "hips", True),
            (f"shin_{s}", f"shin_{s}", f"foot_{s}", f"thigh_{s}", True),
            (f"foot_{s}", f"foot_{s}", f"ball_{s}", f"shin_{s}", True),
            (f"toe_{s}", f"ball_{s}", f"toe_{s}", f"foot_{s}", True),
        ]
    return bones


def log(*a):
    print("[rig]", *a, flush=True)


# ---------------------------------------------------------------- import
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
mesh = next(o for o in bpy.data.objects if o.type == "MESH")
mesh.name = "JaimeFarfan"
bpy.context.view_layer.objects.active = mesh
mesh.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# Centrar: pies en el suelo, cadera sobre el origen.
min_z = min(v.co.z for v in mesh.data.vertices)
OFFSET = Vector((-J["hips"][0], -J["hips"][1], -min_z))
mesh.data.transform(Matrix.Translation(OFFSET))
J = {k: Vector(v) + OFFSET for k, v in J.items()}
FACE = {k: v + OFFSET for k, v in FACE.items()}
log("offset", OFFSET, "faces in", len(mesh.data.polygons))

# ---------------------------------------------------------------- decimate
# Meshy parte los vértices en cada costura UV (~100k bordes abiertos). Fusionarlos
# cierra la malla: sin esto el decimado abre agujeros y los pesos por calor fallan.
bm = bmesh.new()
bm.from_mesh(mesh.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
log("open edges after merge", sum(1 for e in bm.edges if e.is_boundary))
bm.to_mesh(mesh.data)

# Dedos: detección geodésica sobre la malla a resolución completa.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fingers import detect_fingers  # noqa: E402

for s_ in "LR":
    fj = detect_fingers(bm, J[f"hand_{s_}"], J[f"hand_end_{s_}"], s_)
    for f, joints in fj.items():
        for k, pt in enumerate(joints):
            J[f"{f}_j{k}_{s_}"] = pt
    J[f"hand_end_{s_}"] = fj["middle"][0]
    log("fingers", s_, {f: round((j[3] - j[0]).length, 3) for f, j in fj.items()})
bm.free()

# Articulaciones derivadas
lerp = lambda a, b, t: a.lerp(b, t)  # noqa: E731
J["spine_01"] = J["spine"]
J["spine_02"] = lerp(J["spine"], J["chest"], 0.5)
J["spine_03"] = J["chest"]
J["neck_01"] = J["neck"]
J["neck_02"] = lerp(J["neck"], J["head"], 0.5)
J["jaw"] = Vector((J["head"].x, J["head"].y - 0.01, FACE["mouth"].z + 0.035))
J["chin"] = Vector((J["head"].x, FACE["mouth"].y + 0.005, FACE["mouth"].z - 0.06))
for s_ in "LR":
    J[f"upperarm_mid_{s_}"] = lerp(J[f"upperarm_{s_}"], J[f"forearm_{s_}"], 0.5)
    J[f"forearm_mid_{s_}"] = lerp(J[f"forearm_{s_}"], J[f"hand_{s_}"], 0.5)
    ball = lerp(J[f"foot_{s_}"], J[f"toe_{s_}"], 0.62)
    ball.z = J[f"toe_{s_}"].z + 0.035
    J[f"ball_{s_}"] = ball
BONES = build_bones()
log("bones", len(BONES))
# La cara conserva más densidad para que las shape keys se vean bien.
vg = mesh.vertex_groups.new(name="keep_detail")
head_c = (J["head"] + J["head_end"]) / 2
# La cara y las manos conservan más densidad (shape keys y dedos).
keep = [v.index for v in mesh.data.vertices
        if ((v.co - head_c).length < 0.17 and v.co.y < J["head"].y)
        or (v.co - (J["hand_L"] + J["hand_end_L"]) / 2).length < 0.15
        or (v.co - (J["hand_R"] + J["hand_end_R"]) / 2).length < 0.15]
vg.add(keep, 1.0, "REPLACE")
dec = mesh.modifiers.new("dec", "DECIMATE")
dec.decimate_type = "COLLAPSE"
dec.ratio = TARGET_FACES / len(mesh.data.polygons)
dec.vertex_group = "keep_detail"
dec.invert_vertex_group = True  # el grupo limita dónde se decima: invertido protege la cara
dec.vertex_group_factor = 1.0
dec.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier="dec")
mesh.vertex_groups.remove(mesh.vertex_groups["keep_detail"])
log("faces out", len(mesh.data.polygons))
bpy.ops.object.shade_smooth()

# ---------------------------------------------------------------- material / textures
mat = mesh.data.materials[0]
nt = mat.node_tree
bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
base_img = None
for n in list(nt.nodes):
    if n.type == "TEX_IMAGE":
        if any(l.to_socket.name == "Base Color" for l in n.outputs[0].links):
            base_img = n.image
        else:
            nt.nodes.remove(n)
for n in list(nt.nodes):
    if n.type in ("NORMAL_MAP", "SEPARATE_COLOR"):
        nt.nodes.remove(n)
bsdf.inputs["Metallic"].default_value = 0.0
bsdf.inputs["Roughness"].default_value = 0.6
base_img.scale(2048, 2048)
base_img.name = "jaime_basecolor"
for img in list(bpy.data.images):
    if img != base_img:
        bpy.data.images.remove(img)

# ---------------------------------------------------------------- armature
arm_data = bpy.data.armatures.new("JaimeRig")
arm = bpy.data.objects.new("JaimeRig", arm_data)
bpy.context.scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
eb = arm_data.edit_bones
for name, h, t, parent, deform in BONES:
    b = eb.new(name)
    if name == "root":
        b.head, b.tail = Vector((0, 0, 0)), Vector((0, 0.25, 0))
    else:
        b.head, b.tail = J[h], J[t]
    b.use_deform = deform
    if parent:
        b.parent = eb[parent]
        b.use_connect = False
# Roll consistente: eje Z del hueso apuntando hacia atrás del personaje (+Y).
bpy.ops.armature.select_all(action="SELECT")
bpy.ops.armature.calculate_roll(type="GLOBAL_POS_Y")
bpy.ops.object.mode_set(mode="OBJECT")

# ---------------------------------------------------------------- skinning
# Pesos por difusión de calor (Blender). Si fallan, respaldo geométrico:
# inverso de la distancia de cada vértice a cada segmento de hueso.
import numpy as np

bpy.ops.object.select_all(action="DESELECT")
mesh.select_set(True)
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
nv = len(mesh.data.vertices)
unweighted = sum(1 for v in mesh.data.vertices if not v.groups)
log("heat weights: unweighted verts", unweighted, "/", nv)
if unweighted > nv * 0.002:
    log("heat weighting incomplete -> geometric weights")
    for g in list(mesh.vertex_groups):
        mesh.vertex_groups.remove(g)

    co = np.empty(nv * 3)
    mesh.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    deform = [b_ for b_ in BONES if b_[4]]
    dist = np.empty((nv, len(deform)))
    for i, (name, h, t, _, _) in enumerate(deform):
        a, b = np.array(J[h]), np.array(J[t])
        ab = b - a
        u = np.clip(((co - a) @ ab) / (ab @ ab), 0, 1)
        dist[:, i] = np.linalg.norm(co - (a + u[:, None] * ab), axis=1)
    w = 1.0 / np.maximum(dist, 0.004) ** 7
    top = np.argsort(-w, axis=1)[:, :4]
    for i, (name, *_r) in enumerate(deform):
        g = mesh.vertex_groups.new(name=name)
        rows = np.where((top == i).any(axis=1))[0]
        tot = np.take_along_axis(w, top, axis=1).sum(axis=1)
        vals = w[rows, i] / tot[rows]
        for vi, val in zip(rows.tolist(), vals.tolist()):
            if val > 0.01:
                g.add([vi], val, "REPLACE")

bpy.ops.object.select_all(action="DESELECT")
bpy.context.view_layer.objects.active = mesh
mesh.select_set(True)

# El calor reparte peso de los brazos sobre todo el saco (y el saco "sigue" al brazo como
# una capa). Se recorta cada hueso de extremidad a un radio alrededor de su segmento; lo que
# sobra queda para la columna al normalizar.
LIMB_RADIUS = {
    "clavicle": 0.13, "upperarm": 0.11, "forearm": 0.095, "hand": 0.075,
    "thumb": 0.026, "index": 0.022, "middle": 0.022, "ring": 0.022, "pinky": 0.02,
    "thigh": 0.15, "shin": 0.11, "foot": 0.1, "toe": 0.08,
}
# A dónde va el peso recortado: brazos al torso (no al brazo), dedos a la mano, piernas al padre.
TRIM_TO = {"clavicle": "spine_03", "upperarm": "spine_03", "forearm": "spine_03", "hand": "forearm_twist",
           "thigh": "hips", "shin": "thigh", "foot": "shin", "toe": "foot"}
segs = {b_[0]: (Vector(J[b_[1]]), Vector(J[b_[2]])) for b_ in BONES if b_[4]}
gidx = {g.index: g.name for g in mesh.vertex_groups}
trimmed = 0
for v in mesh.data.vertices:
    gains = {}
    for ge in list(v.groups):
        name = gidx[ge.group]
        kind = name.split("_")[0]
        if kind not in LIMB_RADIUS:
            continue
        a, b = segs[name]
        ab = b - a
        u = max(0.0, min(1.0, (v.co - a).dot(ab) / ab.length_squared))
        d = (v.co - (a + ab * u)).length
        r = LIMB_RADIUS[kind]
        keepw = 1.0 if d < r else max(0.0, 1 - (d - r) / r)  # transición ancha: sin desgarros
        if keepw < 1.0:
            side = name[-1]
            dest = TRIM_TO.get(kind, "hand")
            dest = dest if dest in ("spine_03", "hips") else f"{dest}_{side}"
            if dest == "spine_03" and v.co.z < J["spine_02"].z:
                dest = "spine_02"
            gains[dest] = gains.get(dest, 0) + ge.weight * (1 - keepw)
            ge.weight *= keepw
    for dest, w_ in gains.items():
        trimmed += 1
        mesh.vertex_groups[dest].add([v.index], w_, "ADD")
log("trimmed limb weights on", trimmed, "verts")

# Mandíbula: pesos propios (el calor no distingue la barbilla de la cara).
jaw_g, head_g = mesh.vertex_groups["jaw"], mesh.vertex_groups["head"]
jm = FACE["mouth"]
for v in mesh.data.vertices:
    co = v.co
    if co.z > jm.z + 0.004 or co.z < jm.z - 0.12 or co.y > J["head"].y + 0.02:
        jaw_g.remove([v.index])
        continue
    lat = max(0.0, min(1.0, 1 - (abs(co.x - jm.x) - 0.045) / 0.03))
    below = max(0.0, min(1.0, (jm.z + 0.004 - co.z) / 0.012))
    fade = max(0.0, min(1.0, (co.z - (jm.z - 0.12)) / 0.05))
    depth = max(0.0, min(1.0, 1 - (co.y - (J["head"].y - 0.06)) / 0.1))
    w_ = lat * below * fade * depth
    if w_ > 0.01:
        for ge in v.groups:
            ge.weight *= (1 - w_)
        jaw_g.add([v.index], w_, "REPLACE")
    else:
        jaw_g.remove([v.index])

# Limpieza: máximo 4 influencias por vértice y normalizar (requisito glTF).
bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.5, repeat=3)
bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
bpy.ops.object.mode_set(mode="OBJECT")
unweighted = sum(1 for v in mesh.data.vertices if not v.groups)
log("unweighted verts", unweighted)

# ---------------------------------------------------------------- shape keys
mesh.shape_key_add(name="Basis")
verts = mesh.data.vertices


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def add_key(name, fn):
    sk = mesh.shape_key_add(name=name, from_mix=False)
    n = 0
    for v in verts:
        d = fn(v.co)
        if d is not None and d.length > 1e-7:
            sk.data[v.index].co = v.co + d
            n += 1
    log("shape key", name, "verts", n)


m = FACE["mouth"]
face_front_y = J["head"].y - 0.02


def jaw_open(co):
    # Mandíbula: todo lo que está bajo la línea de la boca baja y rota levemente.
    if co.y > face_front_y + 0.04 or co.z > m.z + 0.004 or co.z < m.z - 0.11:
        return None
    lat = smooth(1 - (abs(co.x - m.x) - 0.035) / 0.045)
    below = smooth((m.z + 0.004 - co.z) / 0.012)
    fade = smooth((co.z - (m.z - 0.11)) / 0.05)
    depth = smooth(1 - (co.y - (face_front_y - 0.04)) / 0.12)
    w = lat * below * fade * depth
    return Vector((0, 0.004 * w, -0.022 * w)) if w > 0 else None


def mouth_wide(co):
    # Comisuras hacia afuera y arriba (sonrisa / vocal E).
    if co.y > face_front_y or abs(co.z - m.z) > 0.025:
        return None
    dx = co.x - m.x
    if abs(dx) > 0.05:
        return None
    w = smooth(abs(dx) / 0.03) * smooth(1 - (abs(dx) - 0.03) / 0.02) * smooth(1 - abs(co.z - m.z) / 0.025)
    return Vector((math.copysign(0.006, dx) * w, 0.002 * w, 0.003 * w)) if w > 0 else None


def mouth_round(co):
    # Labios hacia adelante y al centro (vocal O / U).
    if co.y > face_front_y or abs(co.z - m.z) > 0.022 or abs(co.x - m.x) > 0.04:
        return None
    w = smooth(1 - abs(co.z - m.z) / 0.022) * smooth(1 - abs(co.x - m.x) / 0.04)
    return Vector((-(co.x - m.x) * 0.25 * w, -0.006 * w, 0)) if w > 0 else None


def blink(co):
    # Párpado superior baja hacia la línea del ojo.
    for e in (FACE["eye_L"], FACE["eye_R"]):
        if co.y > face_front_y + 0.03:
            continue
        dx, dz = co.x - e.x, co.z - e.z
        if abs(dx) < 0.03 and -0.006 < dz < 0.03:
            w = smooth(1 - abs(dx) / 0.03) * smooth(1 - (dz - 0.012) / 0.018) if dz > 0.012 else smooth(1 - abs(dx) / 0.03)
            return Vector((0, 0, -min(dz + 0.003, 0.012) * w))
    return None


def look(dir_x):
    def fn(co):
        for e in (FACE["eye_L"], FACE["eye_R"]):
            if co.y > face_front_y + 0.02:
                continue
            r = math.hypot(co.x - e.x, (co.z - e.z) * 1.6)
            if r < 0.014:
                return Vector((dir_x * 0.0035 * smooth(1 - r / 0.014), 0, 0))
        return None
    return fn


def brow_up(co):
    for e in (FACE["eye_L"], FACE["eye_R"]):
        dz = co.z - (e.z + 0.03)
        if co.y < face_front_y + 0.03 and abs(co.x - e.x) < 0.03 and abs(dz) < 0.02:
            return Vector((0, 0, 0.005 * smooth(1 - abs(dz) / 0.02) * smooth(1 - abs(co.x - e.x) / 0.03)))
    return None


add_key("jawOpen", jaw_open)
add_key("mouthWide", mouth_wide)
add_key("mouthRound", mouth_round)
add_key("blink", blink)
add_key("lookLeft", look(+1))
add_key("lookRight", look(-1))
add_key("browUp", brow_up)

# ---------------------------------------------------------------- animation helpers
pbones = arm.pose.bones
REST_Q = {b.name: b.matrix_local.to_quaternion() for b in arm_data.bones}
REST_M = {b.name: b.matrix_local.to_3x3() for b in arm_data.bones}
AX = {"x": Vector((1, 0, 0)), "y": Vector((0, 1, 0)), "z": Vector((0, 0, 1))}
for pb in pbones:
    pb.rotation_mode = "QUATERNION"


def world_rot(bone, rots):
    """Rotación local equivalente a girar el hueso alrededor de ejes del armature.
    Convención: +x inclina hacia adelante huesos que suben / hacia atrás los que bajan,
    +z gira hacia la izquierda del personaje, +y abre el brazo derecho (cierra el izquierdo).
    El eje también puede ser un Vector (p. ej. el eje de flexión de un dedo)."""
    q = Quaternion()
    for axis, deg in rots:
        q = Quaternion(AX[axis] if isinstance(axis, str) else axis, math.radians(deg)) @ q
    r = REST_Q[bone]
    return r.inverted() @ q @ r


# Ejes de flexión de los dedos: el lateral de la palma, con el signo de la curvatura en reposo.
FLEX = {}
for s_ in "LR":
    lateral = (J[f"pinky_j0_{s_}"] - J[f"index_j0_{s_}"]).normalized()
    sign = 0.0
    for f in FINGERS[1:]:
        d1 = J[f"{f}_j1_{s_}"] - J[f"{f}_j0_{s_}"]
        d3 = J[f"{f}_j3_{s_}"] - J[f"{f}_j2_{s_}"]
        sign += d1.cross(d3).dot(lateral)
    axis = lateral * (1 if sign >= 0 else -1)
    for f in FINGERS[1:]:
        FLEX[(f, s_)] = axis
    d1 = J[f"thumb_j1_{s_}"] - J[f"thumb_j0_{s_}"]
    d3 = J[f"thumb_j3_{s_}"] - J[f"thumb_j2_{s_}"]
    c = d1.cross(d3)
    t_axis = c.normalized() if c.length > 0.15 * d1.length * d3.length else axis.copy()
    # Signo por prueba: al flexionar, la punta del pulgar debe acercarse a la base del meñique.
    j0, tip, target = J[f"thumb_j0_{s_}"], J[f"thumb_j3_{s_}"], J[f"pinky_j0_{s_}"]
    moved = j0 + Quaternion(t_axis, math.radians(25)) @ (tip - j0)
    if (moved - target).length > (tip - target).length:
        t_axis = -t_axis
    FLEX[("thumb", s_)] = t_axis

# Alias de las poses: un giro de "chest" se reparte entre las vértebras, etc.
ALIAS = {"spine": [("spine_01", 1.0)], "chest": [("spine_02", 0.5), ("spine_03", 0.5)],
         "neck": [("neck_01", 0.5), ("neck_02", 0.5)],
         "shoulder_L": [("clavicle_L", 1.0)], "shoulder_R": [("clavicle_R", 1.0)]}
CURL_SPLIT = {"thumb": (0.35, 0.7, 0.6), "finger": (0.85, 1.0, 0.65)}
DEFAULT_CURL = 14


def expand(pose):
    out = {}
    for k, rots in pose.items():
        if k.startswith("fingers_"):
            continue
        for bone, f in ALIAS.get(k, [(k, 1.0)]):
            out.setdefault(bone, []).extend((ax, d * f) for ax, d in rots)
    for s_ in "LR":
        curl = {f: DEFAULT_CURL for f in FINGERS}
        for name, deg in pose.get(f"fingers_{s_}", []):
            for f in (FINGERS if name == "all" else [name]):
                curl[f] = deg
        for f in FINGERS:
            split = CURL_SPLIT["thumb" if f == "thumb" else "finger"]
            for k in range(3):
                out[f"{f}_0{k + 1}_{s_}"] = [(FLEX[(f, s_)], curl[f] * split[k])]
    return out


def set_pose(frame, pose, hips_loc=(0, 0, 0)):
    pose = expand(pose)
    for pb in pbones:
        if pb.name == "root":
            continue
        pb.rotation_quaternion = world_rot(pb.name, pose.get(pb.name, []))
        pb.keyframe_insert("rotation_quaternion", frame=frame)
    hp = pbones["hips"]
    hp.location = REST_M["hips"].inverted() @ Vector(hips_loc)
    hp.keyframe_insert("location", frame=frame)


def merge(*poses):
    out = {}
    for p in poses:
        for k, v in p.items():
            out[k] = out.get(k, []) + list(v)
    return out


def make_action(name, keys, loop=True):
    """keys: lista de (segundos, pose, hips_loc). Los ciclos repiten la primera pose al final."""
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for t, pose, loc in keys:
        set_pose(round(t * FPS) + 1, pose, loc)
    act.use_fake_user = True
    # Suavizado: bezier automático con extremos planos.
    for fc in getattr(act, "fcurves", []):
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.handle_left_type = kp.handle_right_type = "AUTO_CLAMPED"
    log("action", name)
    return act


# Poses base (relativas al rest de Meshy: brazos flexionados al frente).
RELAX = {
    "fingers_L": [("all", 16), ("thumb", 8)], "fingers_R": [("all", 16), ("thumb", 8)],
    "forearm_L": [("x", 38)], "forearm_R": [("x", 30)],
    "upperarm_L": [("y", 6)], "upperarm_R": [("y", -4)],
    "hand_L": [("x", 15)], "hand_R": [("x", 15)],
}
ARMS_DOWN = {
    "fingers_L": [("all", 28), ("thumb", 12)], "fingers_R": [("all", 28), ("thumb", 12)],
    "upperarm_L": [("y", 4), ("x", -6)], "upperarm_R": [("y", -4), ("x", -6)],
    "forearm_L": [("x", 72)], "forearm_R": [("x", 72)],
    "hand_L": [("x", 20)], "hand_R": [("x", 20)],
}

# ---- idle: respiración + balanceo de peso
make_action("idle", [
    (0.0, merge(RELAX, {"chest": [("x", 0)], "head": [("z", 0)]}), (0, 0, 0)),
    (1.0, merge(RELAX, {"chest": [("x", -1.5)], "spine": [("y", 1)], "head": [("z", 3), ("x", 1)],
                        "forearm_R": [("x", -4)], "forearm_L": [("x", 3)]}), (0.012, 0, 0.004)),
    (2.0, merge(RELAX, {"chest": [("x", 0.5)], "head": [("z", -1)]}), (0, 0, 0)),
    (3.0, merge(RELAX, {"chest": [("x", -1.5)], "spine": [("y", -1)], "head": [("z", -3), ("x", -1)],
                        "forearm_L": [("x", -5)]}), (-0.012, 0, 0.004)),
    (4.0, merge(RELAX, {"chest": [("x", 0)], "head": [("z", 0)]}), (0, 0, 0)),
])

# ---- talk: gestos de explicación con ambas manos (beats)
TALK_A = [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.5, merge(RELAX, {"fingers_R": [("all", 30), ("index", 12)], "forearm_R": [("x", -22)], "upperarm_R": [("y", 10)], "hand_R": [("x", -10)],
                        "chest": [("z", -4)], "head": [("x", 3)]}), (0, 0, 0)),
    (1.0, merge(RELAX, {"forearm_R": [("x", -5)], "forearm_L": [("x", -18)], "upperarm_L": [("y", -8)],
                        "chest": [("z", 3)], "head": [("z", 4)]}), (0, 0, 0)),
    (1.6, merge(RELAX, {"fingers_R": [("all", 4)], "fingers_L": [("all", 4)], "forearm_R": [("x", -28)], "forearm_L": [("x", -26)], "upperarm_R": [("y", 12)],
                        "upperarm_L": [("y", -12)], "hand_R": [("z", 15)], "hand_L": [("z", -15)],
                        "chest": [("x", 3)], "head": [("x", -3)]}), (0, 0, -0.005)),
    (2.2, merge(RELAX, {"forearm_R": [("x", -8)], "chest": [("z", -2)], "head": [("z", -3)]}), (0, 0, 0)),
    (3.0, merge(RELAX, {}), (0, 0, 0)),
]
make_action("talk_a", TALK_A)

make_action("talk_b", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.6, merge(RELAX, {"upperarm_L": [("x", -25), ("y", -15)], "forearm_L": [("x", -30)],
                        "hand_L": [("x", -15)], "chest": [("z", 6)], "head": [("z", 5), ("x", 2)]}), (0.008, 0, 0)),
    (1.2, merge(RELAX, {"fingers_L": [("all", 6)], "upperarm_L": [("x", -18), ("y", -24)], "forearm_L": [("x", -24), ("z", 10)],
                        "chest": [("z", 8)], "head": [("z", 7)]}), (0.01, 0, 0)),
    (1.9, merge(RELAX, {"upperarm_L": [("x", -10), ("y", -6)], "forearm_L": [("x", -10)],
                        "forearm_R": [("x", -15)], "chest": [("z", 2)]}), (0, 0, 0)),
    (2.5, merge(RELAX, {"forearm_R": [("x", -20)], "upperarm_R": [("y", 8)], "head": [("x", 3)]}), (0, 0, 0)),
    (3.2, merge(RELAX, {}), (0, 0, 0)),
])

# ---- walk: ciclo en el sitio (el desplazamiento lo hace el motor 3D)
SW = 20  # grados de zancada


def walk_pose(phase):
    # Rotación +X lleva el pie hacia atrás (el frente es -Y): con s = -sin la pierna en vuelo avanza
    # y la de apoyo retrocede, como en una caminata real (con +sin el ciclo era un moonwalk).
    s = -math.sin(phase * 2 * math.pi)
    c = math.cos(phase * 2 * math.pi)
    lift_R = max(0.0, -c)  # pierna en vuelo -> rodilla flexionada
    lift_L = max(0.0, c)
    return merge(ARMS_DOWN, {
        "thigh_R": [("x", -SW * s - 8 * lift_R)], "thigh_L": [("x", SW * s - 8 * lift_L)],
        "shin_R": [("x", 38 * lift_R)], "shin_L": [("x", 38 * lift_L)],
        "foot_R": [("x", -10 * lift_R + 8 * s)], "foot_L": [("x", -10 * lift_L - 8 * s)],
        "upperarm_R": [("x", 14 * s)], "upperarm_L": [("x", -14 * s)],
        "forearm_R": [("x", -6 * max(0, s))], "forearm_L": [("x", -6 * max(0, -s))],
        "hips": [("z", 5 * s)], "chest": [("z", -7 * s), ("x", 3)], "head": [("z", 2 * s)],
    })


WALK_T = 1.1
# El ciclo empieza a mitad de zancada: si sus extremos fueran los primeros/últimos keyframes, el
# suavizado de Blender los frenaría a velocidad cero y la caminata daría un tirón en cada paso.
# Se agregan dos keyframes de más a cada lado y se exporta solo el ciclo exacto.
walk = make_action("walk", [(WALK_T * i / 8, walk_pose(i / 8), (0, 0, -0.018 * abs(math.sin(i / 8 * 2 * math.pi)))) for i in range(-2, 11)])
walk.use_frame_range = True
walk.frame_start = 1
walk.frame_end = 1 + round(WALK_T * FPS)
walk.use_cyclic = True

# ---- point: brazo extendido (el motor 3D lo apunta al elemento de la diapositiva)
# Brazo recto: el antebrazo (en reposo flexionado al frente) gira +60° para alinearse.
POINT_R = merge(RELAX, {"upperarm_R": [("y", 78), ("x", -12)], "forearm_R": [("x", 60)], "hand_R": [("x", 40)],
                        "chest": [("z", -10)], "head": [("z", -20)], "forearm_L": [("x", 15)],
                        "fingers_R": [("all", 62), ("index", 0), ("thumb", 30)]})
POINT_L = merge(RELAX, {"upperarm_L": [("y", -78), ("x", -12)], "forearm_L": [("x", 52)], "hand_L": [("x", 40)],
                        "chest": [("z", 10)], "head": [("z", 20)], "forearm_R": [("x", 15)],
                        "fingers_L": [("all", 62), ("index", 0), ("thumb", 30)]})
make_action("point_R", [(0, POINT_R, (0, 0, 0)), (1.0, merge(POINT_R, {"hand_R": [("x", 6)]}), (0, 0, 0)), (2.0, POINT_R, (0, 0, 0))])
make_action("point_L", [(0, POINT_L, (0, 0, 0)), (1.0, merge(POINT_L, {"hand_L": [("x", 6)]}), (0, 0, 0)), (2.0, POINT_L, (0, 0, 0))])

# ---- swipe: barrido para pasar de diapositiva (der -> izq)
make_action("swipe", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.35, merge(RELAX, {"upperarm_L": [("y", -55), ("x", -30)], "forearm_L": [("x", -35)], "hand_L": [("z", -20)],
                         "chest": [("z", 12)], "head": [("z", 15)]}), (0.01, 0, 0)),
    (0.8, merge(RELAX, {"upperarm_L": [("y", 10), ("x", -45), ("z", 40)], "forearm_L": [("x", -40), ("z", 30)],
                        "hand_L": [("z", 25)], "chest": [("z", -10)], "head": [("z", -8)]}), (-0.01, 0, 0)),
    (1.3, merge(RELAX, {}), (0, 0, 0)),
], loop=False)

# ---- zoom: manos juntas que se separan (pinch-out)
make_action("zoom", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.4, merge(RELAX, {"upperarm_R": [("y", -12), ("x", -20)], "upperarm_L": [("y", 12), ("x", -20)],
                        "forearm_R": [("x", -25), ("z", 28)], "forearm_L": [("x", -25), ("z", -28)],
                        "head": [("x", 4)], "fingers_L": [("all", 35), ("index", 25), ("thumb", 35)],
                        "fingers_R": [("all", 35), ("index", 25), ("thumb", 35)]}), (0, 0, 0)),
    (1.0, merge(RELAX, {"fingers_L": [("all", 0)], "fingers_R": [("all", 0)], "upperarm_R": [("y", 45), ("x", -35)], "upperarm_L": [("y", -45), ("x", -35)],
                        "forearm_R": [("x", -35), ("z", -22)], "forearm_L": [("x", -35), ("z", 22)],
                        "hand_R": [("z", 20)], "hand_L": [("z", -20)], "chest": [("x", -3)],
                        "head": [("x", -4)], "neck": [("x", -3)]}), (0, 0, 0.005)),
    (1.6, merge(RELAX, {}), (0, 0, 0)),
], loop=False)

# ---- listen: escucha atenta, manos juntas, cabeza ladeada
LISTEN = merge(ARMS_DOWN, {"upperarm_R": [("y", -10), ("x", -14)], "upperarm_L": [("y", 10), ("x", -14)],
                           "forearm_R": [("x", -28), ("z", 38)], "forearm_L": [("x", -28), ("z", -38)],
                           "chest": [("x", 4)], "neck": [("x", 4)],
                           "fingers_L": [("all", 40), ("thumb", 20)], "fingers_R": [("all", 40), ("thumb", 20)]})
make_action("listen", [
    (0.0, merge(LISTEN, {"head": [("y", -6)]}), (0, 0, 0)),
    (1.5, merge(LISTEN, {"head": [("y", -9), ("x", 4)]}), (0.006, 0, 0)),
    (2.2, merge(LISTEN, {"head": [("y", -7), ("x", -2)]}), (0.006, 0, 0)),
    (3.5, merge(LISTEN, {"head": [("y", -5), ("x", 3)]}), (0, 0, 0)),
    (4.5, merge(LISTEN, {"head": [("y", -6)]}), (0, 0, 0)),
])

# ---- think: mano a la barbilla, mirada arriba
THINK = merge(RELAX, {"upperarm_R": [("x", -25), ("y", -12)], "forearm_R": [("x", -48), ("z", 22)],
                      "hand_R": [("x", -25)], "head": [("x", -8), ("z", 10)], "forearm_L": [("x", 25)],
                      "upperarm_L": [("y", -8)], "fingers_R": [("all", 50), ("index", 8), ("thumb", 15)]})
make_action("think", [(0, THINK, (0, 0, 0)), (1.2, merge(THINK, {"head": [("x", -5), ("z", 14)]}), (0, 0, 0)),
                      (2.4, THINK, (0, 0, 0))])

# ---- laugh: rebote de hombros y cabeza atrás
make_action("laugh", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.2, merge(RELAX, {"chest": [("x", -6)], "head": [("x", -14)], "shoulder_R": [("y", -5)], "shoulder_L": [("y", 5)]}), (0, 0, 0.01)),
    (0.4, merge(RELAX, {"chest": [("x", -2)], "head": [("x", -8)]}), (0, 0, 0)),
    (0.6, merge(RELAX, {"chest": [("x", -6)], "head": [("x", -15)], "shoulder_R": [("y", -6)], "shoulder_L": [("y", 6)]}), (0, 0, 0.01)),
    (0.8, merge(RELAX, {"chest": [("x", -1)], "head": [("x", -6)]}), (0, 0, 0)),
    (1.1, merge(RELAX, {"chest": [("x", 6)], "head": [("x", 8)], "forearm_R": [("x", -15)]}), (0, 0, -0.01)),
    (1.6, merge(RELAX, {}), (0, 0, 0)),
], loop=False)

# ---- wave: saludo
WAVE = merge(RELAX, {"fingers_R": [("all", 0), ("thumb", 0)], "upperarm_R": [("y", 75), ("x", -15)], "forearm_R": [("x", -90), ("y", -100)], "chest": [("z", -4)],
                     "head": [("x", -3)]})
make_action("wave", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.4, merge(WAVE, {"forearm_R": [("y", 25)]}), (0, 0, 0)),
    (0.7, merge(WAVE, {"forearm_R": [("y", -15)]}), (0, 0, 0)),
    (1.0, merge(WAVE, {"forearm_R": [("y", 25)]}), (0, 0, 0)),
    (1.3, merge(WAVE, {"forearm_R": [("y", -15)]}), (0, 0, 0)),
    (1.8, merge(RELAX, {}), (0, 0, 0)),
], loop=False)

# ---- nod: asentir
make_action("nod", [
    (0.0, merge(RELAX, {}), (0, 0, 0)),
    (0.25, merge(RELAX, {"head": [("x", 12)], "neck": [("x", 4)]}), (0, 0, 0)),
    (0.5, merge(RELAX, {"head": [("x", -3)]}), (0, 0, 0)),
    (0.75, merge(RELAX, {"head": [("x", 10)], "neck": [("x", 3)]}), (0, 0, 0)),
    (1.1, merge(RELAX, {}), (0, 0, 0)),
], loop=False)

arm.animation_data.action = bpy.data.actions["idle"]

# ---------------------------------------------------------------- previews
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "FLAT"
    sc.display.shading.color_type = "TEXTURE"
    sc.render.resolution_x, sc.render.resolution_y = 400, 560
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.2
    shots = [("idle", 31), ("talk_a", 49), ("walk", 9), ("walk", 25), ("point_R", 15), ("swipe", 25),
             ("zoom", 31), ("listen", 30), ("think", 20), ("laugh", 7), ("wave", 13)]
    for act, fr in shots:
        arm.animation_data.action = bpy.data.actions[act]
        sc.frame_set(fr)
        for view, loc, rot in (("f", (0, -5, 0.95), (90, 0, 0)), ("s", (5, 0, 0.95), (90, 0, 90))):
            cam.location = loc
            cam.rotation_euler = [math.radians(a) for a in rot]
            sc.render.filepath = os.path.join(PREVIEW, f"{act}_{fr}_{view}.png")
            bpy.ops.render.render(write_still=True)
    # face keys
    cam.data.ortho_scale = 0.35
    cam.location, cam.rotation_euler = (J["head"].x, -3, FACE["mouth"].z + 0.06), [math.radians(90), 0, 0]
    arm.animation_data.action = bpy.data.actions["idle"]
    sc.frame_set(1)
    for kb in mesh.data.shape_keys.key_blocks[1:]:
        for k2 in mesh.data.shape_keys.key_blocks[1:]:
            k2.value = 0
        kb.value = 1
        sc.render.filepath = os.path.join(PREVIEW, f"face_{kb.name}.png")
        bpy.ops.render.render(write_still=True)
    for kb in mesh.data.shape_keys.key_blocks[1:]:
        kb.value = 0
    sc.render.filepath = os.path.join(PREVIEW, "face_neutral.png")
    bpy.ops.render.render(write_still=True)

# ---------------------------------------------------------------- export
arm.animation_data.action = bpy.data.actions["idle"]
bpy.context.scene.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
mesh.select_set(True)
arm.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=DST,
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_skins=True,
    export_morph=True,
    export_morph_normal=False,
    export_animations=True,
    export_animation_mode="ACTIONS",
    export_force_sampling=True,
    export_image_format="JPEG",
    export_jpeg_quality=82,
    export_tangents=False,
)
log("exported", DST, os.path.getsize(DST) // 1024, "KB")
