# First-person hands for held items: a detailed MakeHuman (MPFB, CC0 base mesh) forearm and hand with real fingers,
# closed round the handle of the held tool in a power grip (set joint angles; the handle fitted into the hole the
# fingers leave, diagonally across the palm), then textured with baked detail: skin tone matched to the player's body, pores and knuckle wrinkles in
# the normal map, nails, redder knuckles and fingertips, dirt worked into the creases, veins and forearm hair, and the
# fur sleeve of the player's mantle over the forearm (make_wrap, the old leather wrist wrap, is kept but unused).
#   blender -b --python tools/blender/gen_fp_hand.py [-- --preview out.png] [-- --stage pose]
# Item convention used by HandModels: the handle runs along +Y (glTF) through the fist, index/thumb side toward
# +Y (the tool's head), the grip centre at the origin, the forearm going back along +Z.
# The hand is SKINNED: its skeleton (forearm, hand, three bones per finger) is exported with it, the grip round the
# handle as the rest pose, and three poses as animations the game blends between: Grip (rest), Open (a relaxed
# hand, fingers loosely curled) and Fist (fingers closed into the palm, for punching).
# Body source: MPFB when it is installed, otherwise the MakeHuman man SK_Human_M1.gltf already in the project (same
# base mesh and game_engine skeleton, its fingers skinned).
# Output: assets/models/humans/SM_FP_Hand_R.gltf (+ .bin; the left hand is this one mirrored in the game), textures
# T_FP_Hand_{albedo,normal,rough}.png in humans/textures; the wrap uses Poly Haven's brown_leather (CC0).
import bpy, bmesh, json, math, os, shutil, sys, tempfile
import numpy as np
from mathutils import Matrix, Vector, Quaternion

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
HUM = os.path.join(ROOT, "assets", "models", "humans")
TEXSRC = os.path.join(ROOT, "art_source", "textures")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = ARGS[ARGS.index("--preview") + 1] if "--preview" in ARGS else ""
STAGE = ARGS[ARGS.index("--stage") + 1] if "--stage" in ARGS else "all"

HANDLE_R = 0.016     # handle radius the fist closes round, in the hand's own units: the game draws the hand HAND_SCALE (1.18) larger than the items, so their hafts (17-22 mm) are 13-20 mm here (HandModels.HAND_HOLE_R = this + CONTACT)
CONTACT = 0.0015     # skin rests this far off the handle
def _arg(name, default):
    return float(ARGS[ARGS.index(name) + 1]) if name in ARGS else default
# The grip (checked against a first-person holding guide: fingers wrapped round the handle with no gap, the thumb
# over them, the wrist straight while the tool leans): the handle crosses the palm diagonally, well behind the
# knuckles (in the palm, not under the fingers, or they cannot close round it), pressed into the soft pads.
GRIP_DIAG = _arg("--diag", 0.45)        # tan of the handle's diagonal across the palm (0.45 = 24°)
GRIP_BACK = _arg("--back", 0.04)        # how far behind the knuckle line the handle crosses the palm (m)
GRIP_SQUISH = _arg("--squish", 0.003)   # how far the palm's soft pads may give way round the handle (m)
GRIP_CLEAR_PCT = _arg("--clear", 10.0)  # percent of the palm strip allowed to press into the handle
# Finger joint angles of the grip (knuckle, middle, tip; degrees), the little finger curled most, as a hand closes
# round a haft; the handle is then fitted into the hole they leave (fit_handle). --curl scales them all.
# --collide 1 closes each finger until it touches a handle placed first instead (the old way: it stops early).
GRIP_CURL_K = _arg("--curl", 0.75)
GRIP_CURL = {} if _arg("--collide", 0.0) else {
    "index": (55.0, 92.0, 50.0), "middle": (62.0, 95.0, 52.0), "ring": (68.0, 95.0, 50.0), "pinky": (74.0, 92.0, 48.0)}
# The body the arm is cut from (MPFB macros): a strong man who works with his hands
BODY_MUSCLE = _arg("--muscle", 1.0)
BODY_WEIGHT = _arg("--weight", 0.8)
BODY_AGE = _arg("--age", 0.6)
FOREARM = 0.21       # metres of forearm kept behind the wrist, short of the elbow (its bulge in the rest pose)
FOREARM_EXT = 0.30   # ... then carried on straight, widening a little, so the cut end stays out of view (--short-arm)
# The whole arm is kept (forearm, elbow and upper arm up to UPPER_KEEP below the shoulder) so the game can bend the
# elbow by IK (ArmIK) with the shoulder fixed behind the view, as first-person arm rigs do; --short-arm keeps only
# the forearm, carried on straight (the old hand).
SHORT_ARM = "--short-arm" in ARGS
UPPER_KEEP = 0.2     # metres of upper arm kept above the elbow (the shoulder stays out of view)
TEX = 2048
def lin(c):
    """sRGB (as picked from a texture) -> linear, which is what shader colours are in."""
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


# Skin of the player's body (T_Human_SapiensM_body averaged over the old hand, sRGB): sun-browned
SKIN = lin(tuple(c * _arg("--tone", 0.86) for c in (0.469, 0.306, 0.229)))   # darker: weathered and dirty, as the guide shows it
FINGERS = ["index", "middle", "ring", "pinky"]
# Curl ratio of the three joints while closing (knuckle, middle, tip) and their limits (degrees)
RATIO = (0.8, 1.5, 0.9)
THUMB_LIFT = float(ARGS[ARGS.index("--lift") + 1]) if "--lift" in ARGS else 0.017
LIMIT = (95.0, 110.0, 80.0)


# ---------------------------------------------------------------- body

SOURCE_GLTF = os.path.join(HUM, "SK_Human_M1.gltf")
# the bones the exported hand keeps (everything else is folded into the forearm)
KEEP_BONES = ["upperarm_r", "lowerarm_r", "hand_r"] + [f"palm_{f}_r" for f in FINGERS] \
    + [f"{f}_0{i}_r" for f in FINGERS + ["thumb"] for i in (1, 2, 3)]
# Poses, per finger joint (knuckle, middle, tip; degrees of curl from straight)
OPEN_K = 0.22                 # the relaxed hand: this much of the grip's curl
FIST = (88.0, 104.0, 62.0)    # a closed fist (at least as closed as the grip); the thumb is laid over it by IK
# Per bone: bone-local curl axis and the grip angle (set while closing), and the grip rotation.
CURL_AXIS = {}
CURL_ANG = {}


def make_body():
    try:
        import bl_ext.blender_org.mpfb  # noqa: F401
    except ImportError:
        return make_body_gltf()
    return make_body_mpfb()


def make_body_gltf():
    bpy.ops.import_scene.gltf(filepath=SOURCE_GLTF, bone_heuristic="TEMPERANCE")
    objs = list(bpy.context.scene.objects)
    rig = next(o for o in objs if o.type == "ARMATURE")
    body = next(o for o in objs if o.type == "MESH" and o.name.startswith("Human"))
    for o in objs:
        if o not in (rig, body):
            bpy.data.objects.remove(o, do_unlink=True)
    mw = body.matrix_world.copy()
    body.parent = None
    body.matrix_world = mw
    for mod in list(body.modifiers):
        body.modifiers.remove(mod)
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
        pb.scale = Vector((1, 1, 1))
    if rig.animation_data:
        rig.animation_data.action = None
        for t in list(rig.animation_data.nla_tracks):
            rig.animation_data.nla_tracks.remove(t)
    bpy.context.view_layer.update()
    print("FPHAND source", SOURCE_GLTF, len(body.data.vertices), "verts")
    return body, rig


def make_body_mpfb():
    from bl_ext.blender_org.mpfb.services.humanservice import HumanService
    from bl_ext.blender_org.mpfb.services.targetservice import TargetService
    d = TargetService.get_default_macro_info_dict()
    # a strong man who works with his hands
    d.update({"gender": 1.0, "age": BODY_AGE, "muscle": BODY_MUSCLE, "weight": BODY_WEIGHT, "proportions": 0.6,
              "race": {"african": 0.3, "caucasian": 0.45, "asian": 0.25}})
    body = HumanService.create_human(scale=0.1, macro_detail_dict=d)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    bpy.context.view_layer.objects.active = body
    if body.data.shape_keys:
        body.shape_key_add(name="final", from_mix=True)
        final = body.data.shape_keys.key_blocks["final"]
        for v, k in zip(body.data.vertices, final.data):
            v.co = k.co
        body.shape_key_clear()
    for mod in list(body.modifiers):
        if mod.type == "MASK":
            body.modifiers.remove(mod)
    return body, rig


# Metacarpals (palm bones) the base skeleton lacks, as first-person arm rigs have them: one per finger from near the
# wrist to the knuckle, the finger hung from it, so the palm can cup round a haft (the ring and little fingers' side
# most, as a hand does in a power grip). Their weights are taken from the hand bone by distance (add_palm_bones).
PALM_CUP = {"index": 0.0, "middle": 3.0, "ring": 8.0, "pinky": 14.0}   # degrees, closing toward the palm in the grip


def add_palm_bones(rig, hand):
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    ebs = rig.data.edit_bones
    hb = ebs["hand_r"]
    for f in FINGERS:
        f1 = ebs[f"{f}_01_r"]
        eb = ebs.new(f"palm_{f}_r")
        eb.head = hb.head.lerp(f1.head, 0.2)
        eb.tail = f1.head.copy()
        eb.align_roll(hb.z_axis)
        eb.parent = hb
        f1.use_connect = False
        f1.parent = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    mw = rig.matrix_world
    segs = {f: (mw @ rig.data.bones[f"palm_{f}_r"].head_local, mw @ rig.data.bones[f"palm_{f}_r"].tail_local) for f in FINGERS}
    hg = hand.vertex_groups.get("hand_r")
    pg = {f: hand.vertex_groups.new(name=f"palm_{f}_r") for f in FINGERS}
    hmw = hand.matrix_world
    moved = 0
    for v in hand.data.vertices:
        w = next((g.weight for g in v.groups if g.group == hg.index), 0.0)
        if w <= 0.0:
            continue
        p = hmw @ v.co
        near = []
        for f, (a, b) in segs.items():
            ab = b - a
            t = min(max((p - a).dot(ab) / ab.length_squared, 0.0), 1.0)
            near.append(((p - (a + ab * t)).length, t, f))
        near.sort()
        d0, t0, f0 = near[0]
        d1, _, f1n = near[1]
        x = min(max((t0 - 0.15) / 0.45, 0.0), 1.0)
        share = w * x * x * (3 - 2 * x)          # along the metacarpal: none at the wrist, all at the knuckle
        if share <= 1e-4:
            continue
        k0, k1 = 1.0 / (d0 * d0 + 1e-6), 1.0 / (d1 * d1 + 1e-6)
        pg[f0].add([v.index], share * k0 / (k0 + k1), "ADD")
        pg[f1n].add([v.index], share * k1 / (k0 + k1), "ADD")
        hg.add([v.index], w - share, "REPLACE")
        moved += 1
    print("FPHAND palm bones added,", moved, "palm vertices shared")


def cup_palm(rig, grip):
    for f, deg in PALM_CUP.items():
        n = f"palm_{f}_r"
        b = rig.data.bones[n]
        d = (rig.matrix_world @ b.tail_local - rig.matrix_world @ b.head_local).normalized()
        pose_bone_rot(rig, n, d.cross(grip.n).normalized(), deg)
    bpy.context.view_layer.update()


def bone_head(rig, name):
    return rig.matrix_world @ rig.data.bones[name].head_local


def cut_arm(body, rig):
    """Right forearm + hand only (helpers dropped), each vertex tagged with its dominant bone."""
    gidx = {g.index: g.name for g in body.vertex_groups}
    wrist, elbow = bone_head(rig, "hand_r"), bone_head(rig, "lowerarm_r")
    shoulder = bone_head(rig, "upperarm_r")
    arm = (elbow - wrist).normalized()
    up = (shoulder - elbow).normalized()
    keep_bones = {"lowerarm_r", "hand_r"} | {f"{f}_0{i}_r" for f in FINGERS + ["thumb"] for i in (1, 2, 3)}
    if not SHORT_ARM:
        keep_bones.add("upperarm_r")
    bm = bmesh.new()
    bm.from_mesh(body.data)
    deform = bm.verts.layers.deform.active
    ok = set()
    has_body = "body" in body.vertex_groups   # MPFB tags the skin (vs. helper geometry); a glTF body is all skin
    for v in bm.verts:
        w = v[deform]
        names = {gidx[i] for i in w.keys()}
        if has_body and "body" not in names:
            continue
        best = max(((gidx[i], x) for i, x in w.items() if gidx[i] in keep_bones), key=lambda e: e[1], default=(None, 0))[0]
        p = body.matrix_world @ v.co
        if SHORT_ARM:
            if best and (p - wrist).dot(arm) < FOREARM and (p - wrist).length < FOREARM + 0.05:
                ok.add(v.index)
        elif best and (p - elbow).dot(up) < UPPER_KEEP and (best != "upperarm_r" or (p - elbow).dot(up) > -0.05):
            ok.add(v.index)
    kill = [f for f in bm.faces if not all(v.index in ok for v in f.verts)]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    me = bpy.data.meshes.new("SM_FP_Hand_R")
    bm.to_mesh(me)
    bm.free()
    hand = bpy.data.objects.new("SM_FP_Hand_R", me)
    bpy.context.scene.collection.objects.link(hand)
    hand.matrix_world = body.matrix_world
    for g in body.vertex_groups:
        hand.vertex_groups.new(name=g.name)
    # vertex groups survive bm.to_mesh through the deform layer
    mod = hand.modifiers.new("arm", "ARMATURE")
    mod.object = rig
    bpy.data.objects.remove(body, do_unlink=True)
    return hand


def dominant(hand):
    gidx = {g.index: g.name for g in hand.vertex_groups}
    out = []
    for v in hand.data.vertices:
        best, bw = None, 0.0
        for g in v.groups:
            n = gidx.get(g.group, "")
            if n.endswith("_r") and g.weight > bw:
                best, bw = n, g.weight
        out.append(best)
    return out


def posed_coords(hand):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = hand.evaluated_get(dg)
    me = ev.to_mesh()
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    ev.to_mesh_clear()
    co = co.reshape(-1, 3)
    mw = np.array(hand.matrix_world)
    return co @ mw[:3, :3].T + mw[:3, 3]


# ---------------------------------------------------------------- the grip

class Grip:
    def __init__(self, rig, hand):
        self.rig = rig
        H = lambda n: bone_head(rig, n)
        self.wrist, self.elbow = H("hand_r"), H("lowerarm_r")
        self.fdir = (H("middle_01_r") - self.wrist).normalized()
        self.across = (H("index_01_r") - H("pinky_01_r")).normalized()
        self.n = self.across.cross(self.fdir).normalized()          # palm side (right hand)
        dom = dominant(hand)
        co = posed_coords(hand)
        # check the palm side: the finger pads sit a little toward the palm of the knuckle line
        # the handle runs diagonally across the palm, from the base of the index finger (toward the fingertips) to
        # the heel of the hand on the little-finger side, as in a power grip: the tool leans away from the forearm
        # while the wrist stays straight (GRIP_DIAG = tan of that lean)
        self.axis = (self.across + self.fdir * GRIP_DIAG).normalized()
        knuck = (H("index_01_r") + H("middle_01_r") + H("ring_01_r") + H("pinky_01_r")) / 4
        # the handle lies across the palm, GRIP_BACK behind the knuckle line, so the fingers can close round it
        c0 = knuck - self.fdir * GRIP_BACK
        # against the palm (the fingers are opened off it first if they get in the way, then close on it)
        pts = np.array([c for c, d in zip(co, dom) if d == "hand_r"])
        # only the strip of palm the handle lies across (the thumb's ball and the heel of the hand may bulge round it)
        perp = (self.fdir - self.axis * self.fdir.dot(self.axis)).normalized()
        pts = pts[np.abs((pts - np.array(c0)) @ np.array(perp)) < 0.014]
        # pressed into the palm: the soft pads at either end of the crease give way round a handle held firmly, so
        # it sits where all but the outermost few percent of that strip clear it (by GRIP_SQUISH less than contact)
        h = 0.0
        while True:
            self.point = c0 + self.n * h
            if np.percentile(self.dist(pts), GRIP_CLEAR_PCT) >= HANDLE_R + CONTACT - GRIP_SQUISH or h > 0.12:
                break
            h += 0.001
        print("FPHAND handle off the knuckle line", round(h, 4))

    def dist(self, co):
        """Distance of points (N,3) from the handle axis."""
        a = np.array(self.axis)
        d = co - np.array(self.point)
        d = d - np.outer(d @ a, a)
        return np.linalg.norm(d, axis=1)


def pose_bone_rot(rig, name, axis_world, deg):
    pb = rig.pose.bones[name]
    b = rig.data.bones[name]
    k = (b.matrix_local.to_3x3().inverted() @ axis_world).normalized()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = Quaternion(k, math.radians(deg))
    CURL_AXIS[name] = k.copy()
    CURL_ANG[name] = deg


def close_chain(rig, hand, grip, chain, axis, ratio, limit, dom, step=2.0):
    """Curls a finger chain round the handle: all joints close together; when a segment touches the handle it and
    the joints before it stop, the rest carry on."""
    # contact is judged on the outer part of each segment, not the joint it shares with the one before
    co0 = posed_coords(hand)
    seg_idx = []
    for i, name in enumerate(chain):
        b = rig.data.bones[name]
        h, t = np.array(rig.matrix_world @ b.head_local), np.array(rig.matrix_world @ b.tail_local)
        d = t - h
        ix = np.array([k for k, dd in enumerate(dom) if dd == name])
        if len(ix):
            along = ((co0[ix] - h) @ d) / max(float(d @ d), 1e-9)
            ix = ix[along > 0.35]
        seg_idx.append(ix)
    ang = [0.0, 0.0, 0.0]
    active = [True, True, True]
    co = posed_coords(hand)
    last = [grip.dist(co[ix]).min() if len(ix) else 1.0 for ix in seg_idx]
    print("FPHAND start", chain[0], [round(x, 4) for x in last], [len(ix) for ix in seg_idx])
    # a finger that already lies in the handle's way opens first, all its joints together, until clear
    for it in range(30):
        if min(last) >= HANDLE_R + CONTACT:
            break
        for i in range(3):
            ang[i] -= 2.0
        for i, name in enumerate(chain):
            pose_bone_rot(rig, name, axis, ang[i])
        bpy.context.view_layer.update()
        co = posed_coords(hand)
        last = [grip.dist(co[ix]).min() if len(ix) else 1.0 for ix in seg_idx]
    for it in range(200):
        if not any(active):
            break
        prev = list(ang)
        for i in range(3):
            if active[i]:
                ang[i] = min(ang[i] + step * ratio[i], limit[i])
                if ang[i] >= limit[i]:
                    active[i] = False
        for i, name in enumerate(chain):
            pose_bone_rot(rig, name, axis, ang[i])
        bpy.context.view_layer.update()
        co = posed_coords(hand)
        hit = -1
        for i in range(3):
            if not len(seg_idx[i]):
                continue
            m = grip.dist(co[seg_idx[i]]).min()
            # touching: within reach of the handle and still closing on it (a thumb that starts against it
            # may slide round it, but never into it)
            if m < HANDLE_R + CONTACT and m < last[i] - 1e-5:
                hit = max(hit, i)
            last[i] = m
        if hit >= 0:
            for i in range(hit + 1):
                if active[i] or ang[i] != prev[i]:
                    ang[i] = prev[i]
                active[i] = False
            for i, name in enumerate(chain):
                pose_bone_rot(rig, name, axis, ang[i])
            bpy.context.view_layer.update()
    return ang


def fit_handle(rig, hand, grip):
    """Moves the handle (its diagonal axis kept) to the middle of the curled fingers: the joints of a finger wrapped
    round a haft lie on a circle about its axis, so a circle is fitted through the knuckle, middle and end joints and
    the fingertip of the middle and ring fingers (in the plane across the handle); its centre becomes the handle's.
    Prints the clearance the skin leaves round that axis (the hole's radius)."""
    a = np.array(grip.axis)
    p0 = np.array(grip.point)
    u = np.array(grip.n)
    u = u - a * (u @ a)
    u /= np.linalg.norm(u)
    v = np.cross(a, u)
    mw = rig.matrix_world
    pts, ts = [], []
    for f in ("middle", "ring"):
        for j in (1, 2, 3):
            pb = rig.pose.bones[f"{f}_0{j}_r"]
            pts.append(np.array(mw @ pb.head))
        pts.append(np.array(mw @ rig.pose.bones[f"{f}_03_r"].tail))
    P = np.array(pts) - p0
    ts = P @ a
    q = np.stack([P @ u, P @ v], axis=1)
    # algebraic circle fit: x^2 + y^2 + D x + E y + F = 0
    A = np.column_stack([q[:, 0], q[:, 1], np.ones(len(q))])
    b = -(q[:, 0] ** 2 + q[:, 1] ** 2)
    D, E, F = np.linalg.lstsq(A, b, rcond=None)[0]
    cx, cy = -D / 2, -E / 2
    r_bones = math.sqrt(max(cx * cx + cy * cy - F, 0.0))
    grip.point = Vector((p0 + u * cx + v * cy + a * float(np.median(ts))).tolist())
    co = posed_coords(hand)
    dom = dominant(hand)
    keep = [i for i, d in enumerate(dom) if d and (d == "hand_r" or any(d.startswith(f) for f in FINGERS))]
    pts = co[keep]
    t = (pts - np.array(grip.point)) @ a
    near = pts[np.abs(t) < 0.03]
    hole = float(grip.dist(near).min()) if len(near) else 0.0
    print("FPHAND fit joint circle", round(r_bones, 4), "hole radius", round(hole, 4), "moved", [round(float(cx), 4), round(float(cy), 4)])
    return hole


def finger_hole(hand, grip):
    """How far the fingers' inner skin lies from the handle's axis: the median distance of the skin of the fingers'
    first two segments that faces the axis (index to little finger), i.e. the thickness of haft the fist closes on."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = hand.evaluated_get(dg)
    me = ev.to_mesh()
    n = len(me.vertices)
    co = np.empty(n * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    nr = np.empty(n * 3); me.vertices.foreach_get("normal", nr); nr = nr.reshape(-1, 3)
    ev.to_mesh_clear()
    mw = np.array(hand.matrix_world)
    co = co @ mw[:3, :3].T + mw[:3, 3]
    nr = nr @ mw[:3, :3].T
    dom = dominant(hand)
    fv = np.array([i for i, d in enumerate(dom) if d and any(d == f"{f}_0{j}_r" for f in FINGERS for j in (1, 2))])
    a = np.array(grip.axis)
    to_axis = np.array(grip.point) - co[fv]
    to_axis -= np.outer(to_axis @ a, a)
    dist = np.linalg.norm(to_axis, axis=1)
    facing = np.einsum("ij,ij->i", nr[fv], to_axis / np.maximum(dist[:, None], 1e-6))
    inner = dist[facing > 0.5]
    return float(np.median(inner)) if len(inner) else 0.0


def pose_fingers(rig, grip, k):
    for f in FINGERS:
        chain = [f"{f}_0{i}_r" for i in (1, 2, 3)]
        d = (bone_head(rig, chain[1]) - bone_head(rig, chain[0])).normalized()
        axis = d.cross(grip.n).normalized()
        for name, deg in zip(chain, GRIP_CURL[f]):
            pose_bone_rot(rig, name, axis, deg * k)
    bpy.context.view_layer.update()


def close_to_handle(rig, hand, grip):
    """Curls the fingers (all their joints in GRIP_CURL's proportions) until the haft they wrap is HANDLE_R thick:
    each try fits the handle into the fist (fit_handle) and measures the fingers' inner skin round it
    (finger_hole); a bisection on the curl. Prints the hole per curl (the game's HandModels.CURL_PER_M)."""
    lo, hi = 0.3, 1.2
    start = grip.point.copy()
    for it in range(9):
        k = (lo + hi) * 0.5
        grip.point = start.copy()
        pose_fingers(rig, grip, k)
        fit_handle(rig, hand, grip)
        h = finger_hole(hand, grip)
        print("FPHAND curl", round(k, 3), "finger hole", round(h, 4))
        if h > HANDLE_R + CONTACT:
            lo = k
        else:
            hi = k
    return k


def close_hand(rig, hand, grip):
    dom = dominant(hand)
    for f in FINGERS:
        chain = [f"{f}_0{i}_r" for i in (1, 2, 3)]
        d = (bone_head(rig, chain[1]) - bone_head(rig, chain[0])).normalized()
        axis = d.cross(grip.n).normalized()        # rotating about it swings the tip toward the palm
        if GRIP_CURL:
            continue
        a = close_chain(rig, hand, grip, chain, axis, RATIO, LIMIT, dom)
        print("FPHAND", f, [round(x) for x in a])
    if GRIP_CURL:
        # a power grip by its joint angles (knuckle, middle, tip), closed until the fingers lie on a HANDLE_R haft
        k = close_to_handle(rig, hand, grip) if "--curl" not in ARGS else GRIP_CURL_K
        if "--curl" in ARGS:
            pose_fingers(rig, grip, k)
            fit_handle(rig, hand, grip)
        print("FPHAND grip curl", round(k, 3), "finger hole", round(finger_hole(hand, grip), 4))
    # the thumb closes over the fingers: IK brings its tip onto the back of the curled index finger just past the
    # middle joint, where a thumb rests in a power grip; its base (the metacarpal, in the palm) stays stiff so the
    # palm does not crumple
    bpy.context.view_layer.update()
    mw = rig.matrix_world
    pip = mw @ rig.pose.bones["index_02_r"].head
    dip = mw @ rig.pose.bones["index_03_r"].head
    mid = pip * 0.65 + dip * 0.35
    out = mid - grip.point
    out = (out - grip.axis * out.dot(grip.axis)).normalized()
    target_p = mid + out * THUMB_LIFT   # resting on the finger, not sunk into it
    tgt = bpy.data.objects.new("thumb_target", None)
    bpy.context.scene.collection.objects.link(tgt)
    tgt.location = target_p
    chain = ("thumb_01_r", "thumb_02_r", "thumb_03_r")
    for n in chain:
        rig.pose.bones[n].rotation_mode = "QUATERNION"
    base = rig.pose.bones["thumb_01_r"]
    base.ik_stiffness_x = base.ik_stiffness_y = base.ik_stiffness_z = 0.97   # its skin folds if it turns much
    rig.pose.bones["thumb_02_r"].ik_stiffness_y = 0.9   # no twisting along the thumb
    rig.pose.bones["thumb_03_r"].ik_stiffness_y = 0.9
    pb = rig.pose.bones["thumb_03_r"]
    ik = pb.constraints.new("IK")
    ik.target = tgt
    ik.chain_count = 3
    ik.iterations = 800
    bpy.context.view_layer.update()
    mats = {n: rig.pose.bones[n].matrix.copy() for n in chain}
    pb.constraints.remove(ik)
    for n in chain:
        rig.pose.bones[n].matrix = mats[n]
        bpy.context.view_layer.update()
    tip = mw @ rig.pose.bones["thumb_03_r"].tail
    print("FPHAND thumb tip off target", round((tip - target_p).length, 4))
    co = posed_coords(hand)
    dom = dominant(hand)
    th = co[[i for i, d in enumerate(dom) if d and d.startswith("thumb_0") and d != "thumb_01_r"]]
    ix = co[[i for i, d in enumerate(dom) if d and d.startswith("index_")]]
    dd = np.linalg.norm(th[:, None, :] - ix[None, :, :], axis=2)
    print("FPHAND thumb-index closest", round(float(dd.min()), 4), "pairs<2mm", int((dd < 0.002).sum()))


def folded_faces(hand):
    """Faces the pose turned inside out (normal flipped against the rest pose): skin folding over itself."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = hand.evaluated_get(dg).to_mesh()
    rest = hand.data
    n = {}
    dom = dominant(hand)
    for a, b in zip(rest.polygons, ev.polygons):
        if a.normal.dot(b.normal) < -0.2:
            k = dom[a.vertices[0]]
            n[k] = n.get(k, 0) + 1
    hand.evaluated_get(dg).to_mesh_clear()
    return n


def extend_forearm(hand, wrist, elbow):
    """Extrudes the cut end of the forearm straight on toward the elbow, widening a little as a forearm does."""
    arm = (elbow - wrist).normalized()
    mw = hand.matrix_world
    bm = bmesh.new()
    bm.from_mesh(hand.data)
    edges = [e for e in bm.edges if e.is_boundary and all((mw @ v.co - wrist).dot(arm) > FOREARM * 0.6 for v in e.verts)]
    steps = 7
    for k in range(steps):
        res = bmesh.ops.extrude_edge_only(bm, edges=edges)
        verts = [g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)]
        edges = [g for g in res["geom"] if isinstance(g, bmesh.types.BMEdge) and g.is_boundary]
        c = sum((v.co for v in verts), Vector()) / len(verts)
        local_arm = (mw.inverted().to_3x3() @ arm).normalized()
        for v in verts:
            v.co = c + (v.co - c) * 1.025 + local_arm * (FOREARM_EXT / steps)
    bm.to_mesh(hand.data)
    bm.free()


# A forearm that works: thick with muscle below the elbow, tapering to a slim wrist (the base mesh is a lean man's).
FORE_THICK = 1.32      # girth at the muscle belly, x the base mesh
FORE_BACK = 1.12       # the muscle sits more on the back (extensors) than on the palm side
WRIST_KEEP = 0.025     # the wrist itself stays as it is (the wrap and the hand fit it)
FORE_BELLY = 0.13      # metres from the wrist to the thickest part
UPPER_THICK = 0.55     # the elbow and upper arm keep this share of the forearm's extra girth


def thicken_forearm(hand, wrist, arm_dir, palm_n, elbow_at=10.0):
    """Swells the forearm radially round its own axis, most at the muscle belly, nothing at the wrist, and keeps it
    thick from there to the cut end (item space, before smoothing and baking)."""
    me = hand.data
    pts = [v.co.copy() for v in me.vertices]
    # the forearm's axis: the centre of its cross-sections (the bone line runs off-centre in the base mesh)
    centres = {}
    for p in pts:
        a = (p - wrist).dot(arm_dir)
        if a > 0.0:
            k = int(a / 0.02)
            c, n = centres.get(k, (Vector(), 0))
            centres[k] = (c + p, n + 1)
    centres = {k: c / n for k, (c, n) in centres.items()}
    ks = sorted(centres)

    def centre_at(a):
        """Axis point at distance a along the arm: slice centres (at the middle of each 2 cm slice) interpolated."""
        x = a / 0.02 - 0.5
        k0 = max(min(int(math.floor(x)), ks[-1]), ks[0])
        k1 = min(k0 + 1, ks[-1])
        c0, c1 = centres.get(k0), centres.get(k1)
        if c0 is None or c1 is None:
            return c0 or c1
        return c0.lerp(c1, min(max(x - k0, 0.0), 1.0))

    back = -palm_n
    for v, p in zip(me.vertices, pts):
        a = (p - wrist).dot(arm_dir)
        if a <= WRIST_KEEP:
            continue
        t = min(max((a - WRIST_KEEP) / (FORE_BELLY - WRIST_KEEP), 0.0), 1.0)
        t = t * t * (3 - 2 * t)
        # past the belly the swell eases off toward the elbow and the upper arm (UPPER_THICK of the forearm's)
        if a > FORE_BELLY and elbow_at < 9.0:
            k = min(max((a - FORE_BELLY) / max(elbow_at - FORE_BELLY, 0.01), 0.0), 1.0)
            t *= 1.0 - (1.0 - UPPER_THICK) * k * k * (3 - 2 * k)
        c = centre_at(a)
        if c is None:
            continue
        c = c + arm_dir * (a - (c - wrist).dot(arm_dir))   # on this vertex's slice
        r = p - c
        r -= arm_dir * r.dot(arm_dir)
        side = max(r.normalized().dot(back), 0.0) if r.length > 1e-6 else 0.0
        f = 1.0 + (FORE_THICK - 1.0) * t * (1.0 + (FORE_BACK - 1.0) * side)
        v.co = c + r * f
    print("FPHAND forearm thickened x", FORE_THICK)


def bake_pose(hand, rig):
    bpy.context.view_layer.objects.active = hand
    for o in bpy.context.selected_objects:
        o.select_set(False)
    hand.select_set(True)
    bpy.ops.object.modifier_apply(modifier="arm")


# ---------------------------------------------------------------- the skeleton kept with the hand

def grip_rotations(rig):
    """The closed-round-the-handle pose of every kept bone (bone-local quaternions), before it becomes the rest."""
    out = {}
    for n in KEEP_BONES:
        pb = rig.pose.bones[n]
        pb.rotation_mode = "QUATERNION"
        out[n] = pb.rotation_quaternion.copy()
    return out


def pose_to_rest(rig):
    """The grip becomes the skeleton's rest pose (the mesh was baked in it): the game's default is the grip."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def rig_to_item_space(rig, M):
    rig.matrix_world = M @ rig.matrix_world
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def fold_groups(obj, rig):
    """Only the kept bones deform the hand: weights of any other bone (forearm twist, clavicle) go to the forearm or
    the upper arm. Groups that are not bones at all (MPFB tags every skin vertex "body", weight 1) are dropped, not
    folded: folded, they tied every vertex of the hand half to the forearm."""
    bones = {b.name for b in rig.data.bones}
    keep = {obj.vertex_groups[n].index for n in KEEP_BONES if n in obj.vertex_groups}
    not_bones = {g.index for g in obj.vertex_groups if g.name not in bones}
    fore = obj.vertex_groups.get("lowerarm_r") or obj.vertex_groups.new(name="lowerarm_r")
    upper = obj.vertex_groups.get("upperarm_r") if "upperarm_r" in KEEP_BONES else None
    keep.add(fore.index)
    for v in obj.data.vertices:
        extra = sum(g.weight for g in v.groups if g.group not in keep and g.group not in not_bones)
        if extra > 0.0:
            wf = sum(g.weight for g in v.groups if g.group == fore.index)
            wu = sum(g.weight for g in v.groups if upper is not None and g.group == upper.index)
            (upper if upper is not None and wu > wf else fore).add([v.index], extra, "ADD")
    for g in list(obj.vertex_groups):
        if g.name not in KEEP_BONES:
            obj.vertex_groups.remove(g)
    # normalise; a vertex left with nothing follows the forearm
    for v in obj.data.vertices:
        tot = sum(g.weight for g in v.groups)
        if tot <= 1e-6:
            fore.add([v.index], 1.0, "REPLACE")
            continue
        for g in v.groups:
            g.weight /= tot


def prune_bones(rig):
    """Only the arm, hand and finger bones are exported; the upper arm (or the forearm) becomes the root."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    ebs = rig.data.edit_bones
    for eb in ebs:
        if eb.name in KEEP_BONES:
            p = eb.parent
            while p is not None and p.name not in KEEP_BONES:
                p = p.parent
            eb.use_connect = False
            eb.parent = p
    for eb in list(ebs):
        if eb.name not in KEEP_BONES:
            ebs.remove(eb)
    bpy.ops.object.mode_set(mode="OBJECT")
    rig.name = "FP_Arm_R"
    rig.data.name = "FP_Arm_R"


def fist_pose(rig, grip, grip_q):
    """A closed fist (bone-local quaternions against the original rest): the fingers curled into the palm, the thumb
    laid across the middle bones of the index and middle fingers, outside them, as a fist is made. The grip is put
    back afterwards."""
    for f in FINGERS:
        for j in range(3):
            n = f"{f}_0{j + 1}_r"
            pb = rig.pose.bones[n]
            pb.rotation_quaternion = Quaternion(CURL_AXIS[n], math.radians(max(CURL_ANG[n], FIST[j])))
    bpy.context.view_layer.update()
    mw = rig.matrix_world
    mid = (mw @ rig.pose.bones["index_02_r"].head + mw @ rig.pose.bones["index_02_r"].tail
           + mw @ rig.pose.bones["middle_02_r"].head + mw @ rig.pose.bones["middle_02_r"].tail) / 4
    out = mid - grip.point
    out = (out - grip.axis * out.dot(grip.axis)).normalized()
    tgt = bpy.data.objects.new("fist_thumb_target", None)
    bpy.context.scene.collection.objects.link(tgt)
    tgt.location = mid + out * 0.013
    pb = rig.pose.bones["thumb_03_r"]
    ik = pb.constraints.new("IK")
    ik.target = tgt
    ik.chain_count = 3
    ik.iterations = 800
    bpy.context.view_layer.update()
    chain = ("thumb_01_r", "thumb_02_r", "thumb_03_r")
    mats = {n: rig.pose.bones[n].matrix.copy() for n in chain}
    pb.constraints.remove(ik)
    for n in chain:
        rig.pose.bones[n].matrix = mats[n]
        bpy.context.view_layer.update()
    print("FPHAND fist thumb off target", round(((mw @ pb.tail) - tgt.location).length, 4))
    bpy.data.objects.remove(tgt, do_unlink=True)
    out_q = {n: rig.pose.bones[n].rotation_quaternion.copy() for n in KEEP_BONES}
    for n, q in grip_q.items():
        rig.pose.bones[n].rotation_quaternion = q
    bpy.context.view_layer.update()
    return out_q


PARTIAL_K = 0.6   # the ready hand (the guide's "Partial"): this much of the grip's curl, fingers half closed


def pose_targets(grip_q, fist_abs):
    """Open, Partial and Fist relative to the grip rest: q_rel = grip⁻¹ · target (bone-local, the rest the grip)."""
    open_q, partial_q, fist_q = {}, {}, {}
    for n, g in grip_q.items():
        if n in ("upperarm_r", "lowerarm_r", "hand_r"):
            continue
        ident = Quaternion()
        t_open = ident.slerp(g, OPEN_K if not n.startswith("thumb") else 0.45)
        t_partial = ident.slerp(g, PARTIAL_K if not n.startswith("thumb") else 0.7)
        t_fist = fist_abs[n]
        gi = g.inverted()
        open_q[n] = gi @ t_open
        partial_q[n] = gi @ t_partial
        fist_q[n] = gi @ t_fist
    return open_q, partial_q, fist_q


def make_actions(rig, poses):
    """One NLA track per pose (exported as glTF animations of the same names)."""
    rig.animation_data_create()
    for name, qs in poses.items():
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        for pb in rig.pose.bones:
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = qs.get(pb.name, Quaternion())
            # the arm and hand bones are not keyed: the game's ArmIK poses them, and a clip keying their rotations
            # (but not their positions) would fight it
            if pb.name in ("upperarm_r", "lowerarm_r", "hand_r"):
                continue
            for f in (1, 2):
                pb.keyframe_insert("rotation_quaternion", frame=f)
        rig.animation_data.action = None
        tr = rig.animation_data.nla_tracks.new()
        tr.name = name
        tr.strips.new(name, 1, act)
    for pb in rig.pose.bones:
        pb.rotation_quaternion = Quaternion()


def bind(objs, rig):
    for o in objs:
        mw = o.matrix_world.copy()
        o.parent = rig
        o.matrix_world = mw
        m = o.modifiers.new("Armature", "ARMATURE")
        m.object = rig


def to_item_space(hand, grip):
    """Grip centre to the origin, handle along Blender +Z (glTF +Y), forearm along Blender -Y (glTF +Z)."""
    wrist = grip.wrist
    a = grip.axis
    centre = grip.point + a * a.dot(bone_head(grip.rig, "middle_01_r") - grip.point)
    arm = (grip.elbow - wrist).normalized()
    arm_p = (arm - a * arm.dot(a)).normalized()
    side = a.cross(arm_p).normalized()
    R = Matrix((side, -arm_p, a)).to_4x4()
    hand.data.transform(R @ Matrix.Translation(-centre) @ hand.matrix_world)
    hand.matrix_world = Matrix.Identity(4)
    return R @ Matrix.Translation(-centre)


# ---------------------------------------------------------------- preview

def preview(objs, path, handle=True):
    sc = bpy.context.scene
    if handle:
        bpy.ops.mesh.primitive_cylinder_add(radius=HANDLE_R, depth=0.5, location=(0, 0, 0.1))
        h = bpy.context.object
        m = bpy.data.materials.new("wood"); m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.25, 0.15, 0.08, 1)
        h.data.materials.append(m)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5; sun.rotation_euler = (math.radians(40), math.radians(10), math.radians(140))
    sc.collection.objects.link(sun)
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.6, 0.75, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    sc.render.engine = "CYCLES"; sc.cycles.samples = 32; sc.cycles.device = "CPU"
    sc.render.resolution_x, sc.render.resolution_y = 900, 900
    sc.view_settings.view_transform = "AgX"
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    views = [("a", (0.38, -0.18, 0.12)), ("b", (-0.3, 0.1, 0.25)), ("c", (0.05, -0.42, -0.05)), ("d", (0.25, 0.35, 0.1)), ("e", (0.15, -0.45, 0.3)), ("f", (-0.1, -0.45, 0.3))]
    for tag, loc in views:
        cam.location = loc
        d = Vector((0, -0.04, 0.02)) - Vector(loc)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = path.replace(".png", f"_{tag}.png")
        bpy.ops.render.render(write_still=True)


# ---------------------------------------------------------------- main

# ---------------------------------------------------------------- detail maps (per-vertex inputs of the skin shader)

def bone_data(rig, T):
    """Posed finger bones in item space: name -> (head, tail)."""
    out = {}
    mw = rig.matrix_world
    for pb in rig.pose.bones:
        if pb.name.endswith("_r"):
            out[pb.name] = (T @ (mw @ pb.head), T @ (mw @ pb.tail))
    return out


def handle_dist_dir(p):
    """Item space: the handle is the Z axis. Unit vector from the handle out to p (in the XY plane)."""
    d = Vector((p.x, p.y, 0.0))
    return d.normalized() if d.length > 1e-6 else Vector((1, 0, 0))


def detail_attributes(obj, bones, dom_of, palm_n, wrist, arm_dir):
    """Float attributes the skin shader reads: nail, nailtip, wrinkle weight/phase, palm, red, forearm."""
    me = obj.data
    names = ["nail", "nailtip", "wr_w", "wr_ph", "palm", "red", "fore"]
    vals = {n: [0.0] * len(me.vertices) for n in names}
    distal = [f"{f}_03_r" for f in FINGERS + ["thumb"]]
    seg = {}
    for b in distal:
        h, t = bones[b]
        ix = [i for i, d in enumerate(dom_of) if d == b]
        if not ix:
            continue
        dirv = (t - h).normalized()
        c = (h + t) * 0.5
        dorsal = handle_dist_dir(c)
        if b == "thumb_03_r":  # the thumb's pad lies on the index finger: its nail faces away from it
            ih, it = bones["index_02_r"]
            dorsal = c - (ih + it) * 0.5
        dorsal = (dorsal - dirv * dorsal.dot(dirv)).normalized()
        lat = dirv.cross(dorsal)
        rad = float(np.median([((me.vertices[i].co - h) - dirv * (me.vertices[i].co - h).dot(dirv)).length for i in ix]))
        stip = max((me.vertices[i].co - h).dot(dirv) for i in ix)
        seg[b] = (h, dirv, dorsal, lat, rad, stip)
    joints = []
    for f in FINGERS + ["thumb"]:
        for k in (1, 2, 3):
            n = f"{f}_0{k}_r"
            if n in bones and not (f == "thumb" and k == 1):
                h, t = bones[n]
                dirv = (t - h).normalized()
                dorsal = handle_dist_dir(h)
                dorsal = (dorsal - dirv * dorsal.dot(dirv)).normalized()
                joints.append((h, dirv, dorsal, 0.0065 if k == 1 else 0.0052))
    for i, v in enumerate(me.vertices):
        p, nrm, d = v.co, v.normal, dom_of[i]
        if d in seg:
            h, dirv, dorsal, lat, rad, stip = seg[d]
            q = p - h
            s0 = stip * 0.42
            vv = (q.dot(dirv) - s0) / max(stip - s0, 1e-4)
            u = q.dot(lat) / (0.66 * rad)
            top = q.dot(dorsal) / max(rad, 1e-4)
            def sm(a, b, x):
                t = min(max((x - a) / (b - a), 0.0), 1.0)
                return t * t * (3 - 2 * t)
            facing = nrm.dot(dorsal)
            nail = sm(1.0, 0.8, abs(u)) * sm(0.0, 0.14, vv) * sm(0.3, 0.6, top) * sm(0.25, 0.55, facing) * (1.0 if vv < 1.08 else 0.0)
            vals["nail"][i] = nail
            vals["nailtip"][i] = nail * sm(0.82, 0.95, vv)
            vals["red"][i] = max(vals["red"][i], sm(0.2, 0.9, vv) * (1.0 - nail) * 0.8)
        best, bph = 0.0, 0.0
        for h, dirv, dorsal, size in joints:
            q = p - h
            dd = q.length
            if dd > size * 2.6:
                continue
            w = math.exp(-(dd / size) ** 2) * min(max(q.normalized().dot(dorsal) * 2.0, 0.0), 1.0)
            if w > best:
                best, bph = w, q.dot(dirv)
            vals["red"][i] = max(vals["red"][i], 0.6 * math.exp(-(dd / (size * 2.0)) ** 2) * min(max(q.normalized().dot(dorsal) * 2.0, 0.0), 1.0))
        vals["wr_w"][i] = best
        vals["wr_ph"][i] = bph
        along = (p - wrist).dot(arm_dir)
        fore = min(max(along / 0.03, 0.0), 1.0)
        vals["fore"][i] = fore
        pn = nrm.dot(palm_n)
        vals["palm"][i] = min(max((pn - 0.1) / 0.6, 0.0), 1.0) * (0.55 if fore > 0.5 else 1.0)
    for n in names:
        a = me.attributes.get(n) or me.attributes.new(n, "FLOAT", "POINT")
        a.data.foreach_set("value", vals[n])


def dominant_after(obj):
    gidx = {g.index: g.name for g in obj.vertex_groups}
    out = []
    for v in obj.data.vertices:
        best, bw = None, 0.0
        for g in v.groups:
            n = gidx.get(g.group, "")
            if n.endswith("_r") and g.weight > bw:
                best, bw = n, g.weight
        out.append(best)
    return out


# ---------------------------------------------------------------- shaders

def N(nt, kind, **kw):
    n = nt.nodes.new(kind)
    for k, v in kw.items():
        setattr(n, k, v)
    return n


def attr(nt, name):
    a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = name
    return a.outputs["Fac"]


def math_node(nt, op, a, b=None, clamp=False):
    m = nt.nodes.new("ShaderNodeMath"); m.operation = op; m.use_clamp = clamp
    for k, x in enumerate([a, b]):
        if x is None:
            continue
        if isinstance(x, (int, float)):
            m.inputs[k].default_value = x
        else:
            nt.links.new(x, m.inputs[k])
    return m.outputs[0]


def mix_col(nt, fac, a, b, blend="MIX"):
    m = nt.nodes.new("ShaderNodeMix"); m.data_type = "RGBA"; m.blend_type = blend; m.clamp_result = True
    for sock, x in (("Factor", fac), ("A", a), ("B", b)):
        if isinstance(x, (int, float)):
            m.inputs[sock].default_value = x
        elif isinstance(x, tuple):
            m.inputs[sock].default_value = (*x, 1.0) if len(x) == 3 else x
        else:
            nt.links.new(x, m.inputs[sock])
    return m.outputs["Result"]


def skin_shader():
    """Procedural detailed skin (the high-res source of the bake)."""
    m = bpy.data.materials.new("M_SkinSource"); m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = N(nt, "ShaderNodeTexCoord")
    obj = tc.outputs["Object"]
    def noise(scale, detail=4.0, rough=0.55):
        n = N(nt, "ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail; n.inputs["Roughness"].default_value = rough
        nt.links.new(obj, n.inputs["Vector"])
        return n.outputs["Fac"]
    def voronoi(scale):
        v = N(nt, "ShaderNodeTexVoronoi"); v.inputs["Scale"].default_value = scale
        nt.links.new(obj, v.inputs["Vector"])
        return v.outputs["Distance"]
    # contact shadow of the fist itself and the handle in it, worked out live while baking
    aon = N(nt, "ShaderNodeAmbientOcclusion"); aon.samples = 24
    aon.inputs["Distance"].default_value = 0.018
    ao = aon.outputs["AO"]
    nail, nailtip, wr_w, wr_ph = attr(nt, "nail"), attr(nt, "nailtip"), attr(nt, "wr_w"), attr(nt, "wr_ph")
    palm, red, fore = attr(nt, "palm"), attr(nt, "red"), attr(nt, "fore")
    base = SKIN
    # albedo
    c = mix_col(nt, noise(45, 6), tuple(x * 0.86 for x in base), tuple(x * 1.1 for x in base))
    c = mix_col(nt, math_node(nt, "MULTIPLY", noise(7, 3), 0.5), c, (base[0] * 1.08, base[1] * 0.93, base[2] * 0.9))
    c = mix_col(nt, math_node(nt, "MULTIPLY", palm, 0.45), c, lin((0.55, 0.4, 0.32)))
    # weathering read from arm's length: sun-darkened, uneven patches over the back of the hand and the forearm
    back = math_node(nt, "SUBTRACT", 1.0, palm, clamp=True)
    tan = math_node(nt, "MULTIPLY", math_node(nt, "GREATER_THAN", noise(3.5, 4), 0.47), math_node(nt, "MULTIPLY", back, 0.4))
    c = mix_col(nt, tan, c, (base[0] * 0.72, base[1] * 0.62, base[2] * 0.55))
    c = mix_col(nt, math_node(nt, "MULTIPLY", red, 0.55), c, (base[0] * 1.2, base[1] * 0.78, base[2] * 0.74))
    # freckles and small moles on the back of the hand and the forearm (sun)
    frk = math_node(nt, "LESS_THAN", voronoi(220), 0.16)
    frk = math_node(nt, "MULTIPLY", frk, math_node(nt, "GREATER_THAN", noise(18, 2), 0.56))
    frk = math_node(nt, "MULTIPLY", frk, math_node(nt, "SUBTRACT", 1.0, palm, clamp=True))
    c = mix_col(nt, math_node(nt, "MULTIPLY", frk, 0.35), c, (base[0] * 0.62, base[1] * 0.5, base[2] * 0.42))
    # forearm hair: fine dark streaks along the arm on its back
    hair_n = N(nt, "ShaderNodeTexNoise"); hair_n.inputs["Scale"].default_value = 1.0
    hair_n.inputs["Detail"].default_value = 2.0
    mp = N(nt, "ShaderNodeMapping"); mp.inputs["Scale"].default_value = (900.0, 60.0, 900.0)
    nt.links.new(obj, mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], hair_n.inputs["Vector"])
    hair = math_node(nt, "GREATER_THAN", hair_n.outputs["Fac"], 0.585)
    hair_mask = math_node(nt, "MULTIPLY", back, math_node(nt, "ADD", 0.3, math_node(nt, "MULTIPLY", fore, 0.7)))
    hair = math_node(nt, "MULTIPLY", hair, hair_mask)
    c = mix_col(nt, math_node(nt, "MULTIPLY", hair, 0.7), c, lin((0.12, 0.08, 0.06)))
    # veins and tendons: meandering raised cords running along the forearm and over the back of the hand
    vn = N(nt, "ShaderNodeTexNoise"); vn.inputs["Scale"].default_value = 1.0; vn.inputs["Detail"].default_value = 3.0
    vmp = N(nt, "ShaderNodeMapping"); vmp.inputs["Scale"].default_value = (22.0, 3.0, 22.0)
    nt.links.new(obj, vmp.inputs["Vector"]); nt.links.new(vmp.outputs["Vector"], vn.inputs["Vector"])
    vein = math_node(nt, "ABSOLUTE", math_node(nt, "SUBTRACT", vn.outputs["Fac"], 0.5))
    vein = math_node(nt, "SUBTRACT", 1.0, math_node(nt, "DIVIDE", vein, 0.018), clamp=True)
    # on the forearm and faintly on the back of the hand, never on the fingers or the palm
    vein = math_node(nt, "MULTIPLY", vein, math_node(nt, "MULTIPLY", back, math_node(nt, "ADD", 0.25, math_node(nt, "MULTIPLY", fore, 0.75))))
    c = mix_col(nt, math_node(nt, "MULTIPLY", vein, 0.25), c, (base[0] * 0.8, base[1] * 0.78, base[2] * 0.9))
    # nails: pale keratin, whiter free edge, grime under it
    nail_c = mix_col(nt, noise(300, 2), lin((0.45, 0.33, 0.27)), lin((0.53, 0.4, 0.33)))
    nail_c = mix_col(nt, nailtip, nail_c, lin((0.3, 0.22, 0.15)))   # grime under the free edge
    c = mix_col(nt, nail, c, nail_c)
    rim = math_node(nt, "MULTIPLY", nailtip, math_node(nt, "SUBTRACT", 1.0, nailtip))
    # dirt worked into creases, round the nails and in patches (a hunter's hands, not a clean model)
    crev = math_node(nt, "SUBTRACT", 1.0, ao, clamp=True)
    dirt = math_node(nt, "MULTIPLY", crev, 1.4)
    dirt = math_node(nt, "ADD", dirt, math_node(nt, "MULTIPLY", math_node(nt, "GREATER_THAN", noise(9, 5), 0.55), 0.3))
    dirt = math_node(nt, "ADD", dirt, math_node(nt, "MULTIPLY", math_node(nt, "GREATER_THAN", noise(25, 6), 0.58), 0.25))
    dirt = math_node(nt, "ADD", dirt, math_node(nt, "MULTIPLY", rim, 2.5))
    dirt = math_node(nt, "MINIMUM", dirt, 0.75)
    c = mix_col(nt, dirt, c, lin((0.2, 0.14, 0.09)))
    c = mix_col(nt, math_node(nt, "MULTIPLY", crev, 0.5), c, (0.0, 0.0, 0.0), "MULTIPLY")
    nt.links.new(c, bsdf.inputs["Base Color"])
    # roughness
    r = math_node(nt, "ADD", 0.5, math_node(nt, "MULTIPLY", noise(60, 3), 0.12))
    r = math_node(nt, "ADD", r, math_node(nt, "MULTIPLY", palm, 0.08))
    r = math_node(nt, "ADD", r, math_node(nt, "MULTIPLY", dirt, 0.35))
    r = math_node(nt, "SUBTRACT", r, math_node(nt, "MULTIPLY", nail, 0.25), clamp=True)
    nt.links.new(r, bsdf.inputs["Roughness"])
    # height: pores, micro grain, knuckle wrinkles, raised nails with a groove round them
    pores = math_node(nt, "SUBTRACT", 1.0, math_node(nt, "DIVIDE", voronoi(950), 0.22), clamp=True)
    h = math_node(nt, "MULTIPLY", pores, -0.3)
    h = math_node(nt, "ADD", h, math_node(nt, "MULTIPLY", noise(1400, 2), 0.25))
    # knuckle folds: a few uneven creases across the joint (the phase is warped so they wander and break up)
    warped = math_node(nt, "ADD", wr_ph, math_node(nt, "MULTIPLY", math_node(nt, "SUBTRACT", noise(180, 3), 0.5), 0.0022))
    wave = math_node(nt, "SINE", math_node(nt, "MULTIPLY", warped, 2 * math.pi / 0.0019))
    wave = math_node(nt, "MULTIPLY", wave, math_node(nt, "GREATER_THAN", noise(120, 2), 0.38))
    h = math_node(nt, "ADD", h, math_node(nt, "MULTIPLY", math_node(nt, "MULTIPLY", wave, wr_w), 0.7))
    h = math_node(nt, "ADD", h, math_node(nt, "MULTIPLY", vein, 0.7))
    h = math_node(nt, "ADD", h, math_node(nt, "MULTIPLY", math_node(nt, "SUBTRACT", noise(70, 5, 0.6), 0.5), 0.3))
    groove = math_node(nt, "MULTIPLY", nail, math_node(nt, "SUBTRACT", 1.0, nail))
    h = math_node(nt, "ADD", h, math_node(nt, "MULTIPLY", nail, 1.6))
    h = math_node(nt, "SUBTRACT", h, math_node(nt, "MULTIPLY", groove, 4.0))
    h = math_node(nt, "MULTIPLY", h, math_node(nt, "SUBTRACT", 1.0, math_node(nt, "MULTIPLY", nail, 0.8)))
    bump = N(nt, "ShaderNodeBump"); bump.inputs["Distance"].default_value = 0.0005
    bump.inputs["Strength"].default_value = 1.0
    nt.links.new(h, bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def new_image(name, size, color=True, hdr=False):
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=hdr)
    img.colorspace_settings.name = "sRGB" if color else "Non-Color"
    return img


def bake(kind, obj, img, **kw):
    """Bakes on obj itself into img (an image node in its material). No selected-to-active rays: where fingers
    touch, rays cast from one would pick up the other."""
    nt = obj.active_material.node_tree
    node = next((n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image == img), None)
    if node is None:
        node = nt.nodes.new("ShaderNodeTexImage"); node.image = img
    nt.nodes.active = node
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    sc = bpy.context.scene
    sc.render.bake.use_selected_to_active = False
    sc.render.bake.margin = 6   # well under the gap between islands (0.014 = 28 px): no bleeding into a neighbour
    bpy.ops.object.bake(type=kind, **kw)


# ---------------------------------------------------------------- wrist wrap

def make_wrap(hand, wrist, arm_dir, leather):
    """Rawhide strips wound round the wrist: a shell off the skin with a spiral of raised bands, open ends closed."""
    me = hand.data
    keep = set()
    for v in me.vertices:
        a = (v.co - wrist).dot(arm_dir)
        if 0.028 < a < 0.105:
            keep.add(v.index)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(v.index in keep for v in f.verts)], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    wm = bpy.data.meshes.new("SM_FP_Wrap")
    bm.to_mesh(wm)
    bm.free()
    wrap = bpy.data.objects.new("SM_FP_Wrap", wm)
    bpy.context.scene.collection.objects.link(wrap)
    for g in list(wrap.vertex_groups):
        wrap.vertex_groups.remove(g)
    sub = wrap.modifiers.new("s", "SUBSURF"); sub.levels = 2
    bpy.context.view_layer.objects.active = wrap
    bpy.ops.object.modifier_apply(modifier="s")
    # cylindrical frame round the forearm
    centre = sum((v.co for v in wm.vertices), Vector()) / len(wm.vertices)
    ref = (Vector((1, 0, 0)) - arm_dir * arm_dir.x).normalized()
    ref2 = arm_dir.cross(ref)
    wm.calc_normals() if hasattr(wm, "calc_normals") else None
    uv = wm.uv_layers.new(name="UVMap")
    ang = {}
    for v in wm.vertices:
        q = v.co - centre
        a = math.atan2(q.dot(ref2), q.dot(ref))
        along = (v.co - wrist).dot(arm_dir)
        ang[v.index] = (a, along)
        ph = along / 0.017 + a / (2 * math.pi) * 1.0
        band = 0.5 + 0.5 * math.cos(ph * 2 * math.pi)
        band = band ** 0.35
        edge = min((along - 0.028) / 0.008, (0.105 - along) / 0.008, 1.0)
        v.co += v.normal * (0.0022 + 0.0016 * band) * max(edge, 0.35)
    for poly in wm.polygons:
        a0 = ang[wm.loops[poly.loop_start].vertex_index][0]
        for li in poly.loop_indices:
            a, along = ang[wm.loops[li].vertex_index]
            if abs(a - a0) > math.pi:
                a += 2 * math.pi if a < a0 else -2 * math.pi
            uv.data[li].uv = (a / (2 * math.pi) * 1.6, along / 0.08)
    sol = wrap.modifiers.new("t", "SOLIDIFY"); sol.thickness = 0.0025; sol.offset = -1.0
    bpy.ops.object.modifier_apply(modifier="t")
    for p in wm.polygons:
        p.use_smooth = True
    wm.materials.append(leather)
    return wrap


def _leather_tex(name):
    """Poly Haven's brown_leather from art_source, or the copy already installed beside the hand."""
    p = os.path.join(TEXSRC, "brown_leather", name)
    return p if os.path.exists(p) else os.path.join(HUM, "textures", name)


def leather_material():
    m = bpy.data.materials.new("M_FP_Wrap"); m.use_nodes = True
    m.use_backface_culling = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    d = N(nt, "ShaderNodeTexImage"); d.image = bpy.data.images.load(_leather_tex("brown_leather_diff_1k.jpg"))
    n = N(nt, "ShaderNodeTexImage"); n.image = bpy.data.images.load(_leather_tex("brown_leather_nor_gl_1k.jpg"))
    n.image.colorspace_settings.name = "Non-Color"
    nt.links.new(d.outputs["Color"], b.inputs["Base Color"])
    nm = N(nt, "ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = 0.45
    nt.links.new(n.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    b.inputs["Roughness"].default_value = 0.78
    return m


# ---------------------------------------------------------------- fur sleeve

# The sleeve of the player's fur mantle over the forearm, as in the holding guide: a shaggy pelt from a few
# centimetres behind the wrist to the cut end, its hair lying back along the arm and hanging over the cuff.
# Same strands as the mantle (T_Human_SapiensMMantleFur_hair: RGBA hair cards, root at the bottom).
SLEEVE_START = _arg("--sleeve", 0.055)   # m behind the wrist where the fur begins
# Fine strands (the bear's coat strands, made by tools/blender/fauna_lib.py, RGBA, root at the bottom): the mantle's
# own strand cards are too coarse this close to the eye and read as straw.
SLEEVE_TEX = os.path.join(ROOT, "assets", "models", "animals", "textures", "T_Bear_fur.png")


def _pelt_image():
    """The pelt under the hair cards: the strand texture made opaque, brightened and warmed (screen blend), saved as
    its own texture (glTF carries a plain texture, not a node mix). Its dark gaps would otherwise read as cloth."""
    src = bpy.data.images.load(SLEEVE_TEX, check_existing=True)
    w, h = src.size
    px = np.array(src.pixels[:], dtype=np.float32).reshape(h, w, 4)
    # only the rows where the strands are dense (their fading tips are mostly the dark bleed colour), repeated
    full = px[px[..., 3].mean(axis=1) > 0.85]
    if len(full) > 8:
        px = np.concatenate([full] * (h // len(full) + 1))[:h]
    tint = np.array(lin((0.42, 0.29, 0.18)), dtype=np.float32) * PELT_K
    rgb = 1.0 - (1.0 - px[..., :3]) * (1.0 - tint)
    out = np.dstack([rgb, np.ones((h, w, 1), np.float32)])
    im = bpy.data.images.new("T_FP_Sleeve_pelt", w, h, alpha=False)
    im.pixels[:] = out.ravel()
    im.filepath_raw = os.path.join(tempfile.gettempdir(), "T_FP_Sleeve_pelt.png")
    im.file_format = "PNG"
    im.save()
    return im


PELT_K = _arg("--pelt", 0.8)


def _sleeve_material(name, cards):
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    t = N(nt, "ShaderNodeTexImage")
    t.image = bpy.data.images.load(SLEEVE_TEX, check_existing=True) if cards else _pelt_image()
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.85
    if cards:
        nt.links.new(t.outputs["Alpha"], b.inputs["Alpha"])
    return m


def make_sleeve(hand, wrist, arm_dir, seed=7):
    """The pelt shell round the forearm plus hair cards rooted on it. Returns (shell, cards)."""
    rng = np.random.default_rng(seed)
    me = hand.data
    keep = {v.index for v in me.vertices if (v.co - wrist).dot(arm_dir) > SLEEVE_START}
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(v.index in keep for v in f.verts)], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    sm = bpy.data.meshes.new("SM_FP_Sleeve")
    bm.to_mesh(sm)
    bm.free()
    shell = bpy.data.objects.new("SM_FP_Sleeve", sm)
    bpy.context.scene.collection.objects.link(shell)
    for g in hand.vertex_groups:   # the same groups in the same order: the copied weights follow the arm
        shell.vertex_groups.new(name=g.name)
    centre = sum((v.co for v in sm.vertices), Vector()) / len(sm.vertices)
    ref = (Vector((1, 0, 0)) - arm_dir * arm_dir.x).normalized()
    ref2 = arm_dir.cross(ref)
    # puffed off the skin (thicker toward the elbow), lumpy like a pelt, the cuff rolled outward
    for v in sm.vertices:
        along = (v.co - wrist).dot(arm_dir)
        q = v.co - centre
        a = math.atan2(q.dot(ref2), q.dot(ref))
        lump = 0.5 + 0.5 * math.sin(a * 5 + along * 90) * math.cos(a * 3 - along * 55)
        off = 0.008 + 0.006 * min((along - SLEEVE_START) / 0.08, 1.0) + 0.004 * lump
        v.co += v.normal * off
    uv = sm.uv_layers.new(name="UVMap")
    for poly in sm.polygons:
        angs = []
        for li in poly.loop_indices:
            co = sm.vertices[sm.loops[li].vertex_index].co
            q = co - centre
            angs.append((math.atan2(q.dot(ref2), q.dot(ref)), (co - wrist).dot(arm_dir)))
        a0 = angs[0][0]
        for li, (a, along) in zip(poly.loop_indices, angs):
            if abs(a - a0) > math.pi:
                a += 2 * math.pi if a < a0 else -2 * math.pi
            uv.data[li].uv = (a / (2 * math.pi) * 5.0, along / 0.05)
    for p_ in sm.polygons:
        p_.use_smooth = True
    sm.materials.append(_sleeve_material("M_FP_Sleeve", False))
    # hair cards: quads rooted on the shell, lying back along the arm and out; the cuff's hang forward over it
    verts, faces, uvs = [], [], []
    pts = [(v.co.copy(), v.normal.copy()) for v in sm.vertices]
    n_cards = int(_arg("--fur", 4200))
    for k in range(n_cards):
        co, nrm = pts[int(rng.integers(len(pts)))]
        along = (co - wrist).dot(arm_dir)
        cuff = along < SLEEVE_START + 0.03
        around = arm_dir.cross(nrm).normalized()
        if cuff:
            d = (-arm_dir * 0.6 + nrm * 0.55 + around * float(rng.normal(0, 0.3))).normalized()
            length = float(rng.uniform(0.025, 0.042))
        else:
            # lying along the arm, close to the pelt
            d = (arm_dir * 0.9 + nrm * 0.38 + around * float(rng.normal(0, 0.25))).normalized()
            length = float(rng.uniform(0.016, 0.03))
        w = float(rng.uniform(0.006, 0.011))
        side = d.cross(nrm).normalized() * (w / 2)
        root = co - nrm * 0.002
        tip = root + d * length
        i0 = len(verts)
        verts += [root - side, root + side, tip + side, tip - side]
        faces.append((i0, i0 + 1, i0 + 2, i0 + 3))
        u0 = float(rng.uniform(0.0, 0.94))
        # the upper part of the strand texture only: its foot is a solid band that reads as a flat quad up close
        uvs += [(u0, 0.0), (u0 + 0.06, 0.0), (u0 + 0.06, 1.0), (u0, 1.0)]
    cm = bpy.data.meshes.new("SM_FP_SleeveFur")
    cm.from_pydata([tuple(v) for v in verts], [], faces)
    cuv = cm.uv_layers.new(name="UVMap")
    for li, l in enumerate(cm.loops):
        cuv.data[li].uv = uvs[l.vertex_index]
    cards = bpy.data.objects.new("SM_FP_SleeveFur", cm)
    bpy.context.scene.collection.objects.link(cards)
    # each card follows the shell vertex it grows from
    from mathutils.kdtree import KDTree
    kd = KDTree(len(sm.vertices))
    for v in sm.vertices:
        kd.insert(v.co, v.index)
    kd.balance()
    gnames = [g.name for g in shell.vertex_groups]
    groups = {n: cards.vertex_groups.new(name=n) for n in gnames}
    for k in range(len(verts) // 4):
        root = (verts[4 * k] + verts[4 * k + 1]) * 0.5
        _, idx, _ = kd.find(root)
        for ge in sm.vertices[idx].groups:
            groups[gnames[ge.group]].add([4 * k + j for j in range(4)], ge.weight, "REPLACE")
    cm.materials.append(_sleeve_material("M_FP_Sleeve_Fur", True))
    print("FPHAND sleeve", len(sm.vertices), "shell verts,", n_cards, "fur cards")
    return shell, cards


# ---------------------------------------------------------------- export

def export(objs, name, tmp):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=os.path.join(tmp, name + ".gltf"), export_format="GLTF_SEPARATE",
                              export_texture_dir="textures", use_selection=True, export_yup=True, export_animations=True,
                              export_animation_mode="NLA_TRACKS", export_skins=True, export_def_bones=True,
                              export_image_format="AUTO")


def install(name, tmp):
    g = json.load(open(os.path.join(tmp, name + ".gltf")))
    os.makedirs(os.path.join(HUM, "textures"), exist_ok=True)
    for im in g.get("images", []):
        src = os.path.join(tmp, im["uri"])
        base = os.path.basename(im["uri"])
        stem = os.path.splitext(base)[0]
        if not os.path.exists(os.path.join(HUM, "textures", base)) or base.startswith("T_FP_"):
            shutil.copy(src, os.path.join(HUM, "textures", base))
        im["uri"] = "textures/" + base
    for m in g.get("materials", []):
        if m.get("name", "").endswith("_Fur"):
            m["alphaMode"] = "MASK"
            m["alphaCutoff"] = 0.42
            m["doubleSided"] = True
    for b in g.get("buffers", []):
        b["uri"] = name + ".bin"
    json.dump(g, open(os.path.join(HUM, name + ".gltf"), "w"), indent=1)
    shutil.copy(os.path.join(tmp, name + ".bin"), os.path.join(HUM, name + ".bin"))


# ---------------------------------------------------------------- main

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for o in list(bpy.context.scene.objects):
        bpy.data.objects.remove(o)
    body, rig = make_body()
    hand = cut_arm(body, rig)
    add_palm_bones(rig, hand)
    grip = Grip(rig, hand)
    cup_palm(rig, grip)
    close_hand(rig, hand, grip)
    grip_q = grip_rotations(rig)
    fist_abs = fist_pose(rig, grip, grip_q)
    bake_pose(hand, rig)
    pose_to_rest(rig)
    if SHORT_ARM:
        extend_forearm(hand, grip.wrist, grip.elbow)
    T = to_item_space(hand, grip)
    bones = bone_data(rig, T)
    rig_to_item_space(rig, T)
    fold_groups(hand, rig)
    R3 = T.to_3x3().normalized()
    palm_n = (R3 @ grip.n).normalized()
    wrist = T @ grip.wrist
    arm_dir = (R3 @ (grip.elbow - grip.wrist)).normalized()
    elbow_at = (T @ grip.elbow - wrist).dot(arm_dir)
    thicken_forearm(hand, wrist, arm_dir, palm_n, elbow_at)
    for p in hand.data.polygons:
        p.use_smooth = True
    for o in list(bpy.data.objects):
        if o is not hand and o is not rig:
            bpy.data.objects.remove(o, do_unlink=True)
    # the skin the fur sleeve hides is cut away before the UVs (the texture goes to the hand); the sleeve is built
    # later from a copy of it, which keeps the arm's weights so it bends at the elbow
    sleeve_src = hand.copy(); sleeve_src.data = hand.data.copy(); sleeve_src.name = "sleeve_src"
    bpy.context.scene.collection.objects.link(sleeve_src)
    hide_from = SLEEVE_START + 0.05
    bm = bmesh.new(); bm.from_mesh(hand.data)
    gone = [f for f in bm.faces if all((v.co - wrist).dot(arm_dir) > hide_from for v in f.verts)]
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(hand.data); bm.free()
    print("FPHAND skin under the sleeve cut away:", len(gone), "faces")
    print("FPHAND verts", len(hand.data.vertices), "dims", [round(x, 3) for x in hand.dimensions])
    if STAGE == "pose":
        sub = hand.modifiers.new("smooth", "SUBSURF"); sub.levels = sub.render_levels = 1
        m = bpy.data.materials.new("skin"); m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*SKIN, 1)
        hand.data.materials.append(m)
        if PREVIEW:
            preview([hand], PREVIEW)
        return
    # game mesh: one level of smoothing, its own UVs over the whole texture
    for o in (sleeve_src, hand):
        bpy.context.view_layer.objects.active = o
        sub = o.modifiers.new("smooth", "SUBSURF"); sub.levels = 1; sub.boundary_smooth = "PRESERVE_CORNERS"
        bpy.ops.object.modifier_apply(modifier="smooth")
    # out of the scene until the sleeve is built: it lies on the skin and would shade the whole bake
    bpy.context.scene.collection.objects.unlink(sleeve_src)
    bpy.ops.object.select_all(action="DESELECT")
    hand.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    # islands from a smart projection, then each one unwrapped properly (a planar projection folds over itself
    # on curled fingers: two parts of the hand would share texels) and packed with room between them
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.014, scale_to_bounds=True)
    bpy.ops.uv.seams_from_islands()
    bpy.context.scene.tool_settings.use_uv_select_sync = True
    for it in range(8):
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.014)
        bpy.ops.uv.pack_islands(margin=0.014, rotate=True)
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.uv.select_overlap()
        bpy.ops.object.mode_set(mode="OBJECT")
        over = [p for p in hand.data.polygons if p.select]
        print("FPHAND uv overlapping faces", len(over), "of", len(hand.data.polygons))
        if not over:
            bpy.ops.object.mode_set(mode="EDIT")
            break
        # cut the folding faces loose along all their edges, then unwrap again
        keys = {e for p in over for e in p.edge_keys}
        for e in hand.data.edges:
            if e.key in keys:
                e.use_seam = True
        bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    # bake source: three more levels, detail attributes
    high = hand.copy(); high.data = hand.data.copy(); high.name = "high"
    bpy.context.scene.collection.objects.link(high)
    bpy.context.view_layer.objects.active = high
    sub = high.modifiers.new("smooth", "SUBSURF"); sub.levels = 2
    sub.uv_smooth = "NONE"   # its UVs map exactly onto the game mesh's: the maps are baked on it directly
    bpy.ops.object.modifier_apply(modifier="smooth")
    detail_attributes(high, bones, dominant_after(high), palm_n, wrist, arm_dir)
    print("FPHAND high verts", len(high.data.vertices))
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"
    # maps on the game mesh
    img_alb = new_image("T_FP_Hand_albedo", TEX)
    img_nrm = new_image("T_FP_Hand_normal", TEX, False)
    img_rgh = new_image("T_FP_Hand_rough", 1024, False)
    low_m = bpy.data.materials.new("M_FP_Hand_Skin"); low_m.use_nodes = True
    low_m.use_backface_culling = True
    hand.data.materials.clear(); hand.data.materials.append(low_m)
    lnt = low_m.node_tree
    nodes = {}
    for img in (img_alb, img_nrm, img_rgh):
        t = lnt.nodes.new("ShaderNodeTexImage"); t.image = img; nodes[img.name] = t
    # the handle in the fist casts its contact shadow into the bake; the game mesh is hidden (it coincides)
    bpy.ops.mesh.primitive_cylinder_add(radius=HANDLE_R, depth=0.6, vertices=48)
    stick = bpy.context.object
    # out of the scene, not just hidden: a render-hidden object still blocks the bake's AO rays
    bpy.context.scene.collection.objects.unlink(hand)
    high.data.materials.clear(); high.data.materials.append(skin_shader())
    sc.cycles.samples = 16
    bake("DIFFUSE", high, img_alb, pass_filter={"COLOR"})
    bake("ROUGHNESS", high, img_rgh)
    bake("NORMAL", high, img_nrm, normal_space="TANGENT")
    bpy.context.scene.collection.objects.link(hand)
    bpy.data.objects.remove(stick, do_unlink=True)
    bpy.data.objects.remove(high, do_unlink=True)
    # the exported material: baked maps on a plain principled skin
    b = lnt.nodes["Principled BSDF"]
    lnt.links.new(nodes["T_FP_Hand_albedo"].outputs["Color"], b.inputs["Base Color"])
    lnt.links.new(nodes["T_FP_Hand_rough"].outputs["Color"], b.inputs["Roughness"])
    nm = lnt.nodes.new("ShaderNodeNormalMap")
    lnt.links.new(nodes["T_FP_Hand_normal"].outputs["Color"], nm.inputs["Color"])
    lnt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    tmp = tempfile.mkdtemp()
    for img in (img_alb, img_nrm, img_rgh):
        img.filepath_raw = os.path.join(tmp, img.name + ".png")
        img.file_format = "PNG"
        img.save()
    # the fur sleeve rides on the forearm
    shell, fur = make_sleeve(sleeve_src, wrist, arm_dir)
    bpy.data.objects.remove(sleeve_src, do_unlink=True)
    extra = [shell, fur]
    for o in [hand] + extra:
        for a in [a.name for a in o.data.attributes if a.name in ("nail", "nailtip", "wr_w", "wr_ph", "palm", "red", "fore")]:
            o.data.attributes.remove(o.data.attributes[a])
    if PREVIEW:
        preview([hand] + extra, PREVIEW)
        bpy.data.objects.remove(bpy.data.objects["Cylinder"], do_unlink=True) if "Cylinder" in bpy.data.objects else None
    hand.name = "SM_FP_Hand_R"
    prune_bones(rig)
    open_q, partial_q, fist_q = pose_targets(grip_q, fist_abs)
    make_actions(rig, {"Grip": {}, "Open": open_q, "Partial": partial_q, "Fist": fist_q})
    bind([hand] + extra, rig)
    export([rig, hand] + extra, "SM_FP_Hand_R", tmp)
    install("SM_FP_Hand_R", tmp)
    # the left hand is this one mirrored in the game (HandModels), skeleton and poses included
    print("FPHAND done tris", sum(len(p.vertices) - 2 for p in hand.data.polygons) + sum(len(p.vertices) - 2 for o in extra for p in o.data.polygons))


main()
