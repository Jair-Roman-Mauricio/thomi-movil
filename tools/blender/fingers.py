"""Detección automática de las articulaciones de los dedos en una malla de Meshy.

Sobre la superficie de la mano se calcula la distancia geodésica desde la muñeca (Dijkstra por
aristas); las puntas de los dedos son los máximos locales, y recorriendo el camino de vuelta se
ubican las falanges. El pulgar se busca aparte (nace junto a la muñeca).
"""
import heapq
from mathutils import Vector, kdtree

# Largo aproximado (m) desde la punta hasta cada articulación: DIP, PIP, MCP
PHALANX = {"finger": (0.022, 0.048, 0.092), "thumb": (0.03, 0.06, 0.095)}


def _center_near(coords, region, p, r=0.011):
    pts = [coords[i] for i in region if (coords[i] - p).length < r]
    return sum(pts, Vector()) / len(pts) if pts else p


def detect_fingers(bm, wrist, hand_end, side):
    """Devuelve {nombre: [mcp, pip, dip, tip]} para thumb/index/middle/ring/pinky."""
    axis = (hand_end - wrist).normalized()
    center = (wrist + hand_end) / 2
    radius = max(0.13, (hand_end - wrist).length * 0.9)
    coords = {v.index: v.co.copy() for v in bm.verts}
    region = {i for i, c in coords.items() if (c - center).length < radius and (c - wrist).dot(axis) > -0.01}
    sources = [i for i in region if abs((coords[i] - wrist).dot(axis) + 0.005) < 0.006]
    dist = {i: float("inf") for i in region}
    prev = {}
    heap = []
    for s in sources:
        dist[s] = 0.0
        heap.append((0.0, s))
    heapq.heapify(heap)
    vmap = {v.index: v for v in bm.verts}
    while heap:
        d, i = heapq.heappop(heap)
        if d > dist[i]:
            continue
        for e in vmap[i].link_edges:
            j = e.other_vert(vmap[i]).index
            if j not in region:
                continue
            nd = d + e.calc_length()
            if nd < dist[j]:
                dist[j] = nd
                prev[j] = i
                heapq.heappush(heap, (nd, j))
    reach = {i: d for i, d in dist.items() if d < float("inf")}
    def path(tip):
        out = [tip]
        while out[-1] in prev:
            out.append(prev[out[-1]])
        return out

    # Puntas: se recorren los vértices más lejanos; uno es un dedo nuevo solo si su camino a la
    # muñeca se une a los caminos ya aceptados a ≥6 cm de su punta (si no, es el mismo dedo o el borde de la palma).
    tips, claimed_pts = [], []
    tree = None
    for i in sorted(reach, key=lambda k: -reach[k]):
        if reach[i] < 0.06 or len(tips) == 4:
            break
        p = path(i)
        merge = None
        if tree:
            # Caminos de dedos vecinos corren paralelos: "unirse" = pasar a < 6 mm de otro camino
            merge = next((j for j in p if tree.find(coords[j])[2] < 0.006), None)
        if merge is not None and reach[i] - reach[merge] < 0.06:
            continue
        tips.append(i)
        claimed_pts += [coords[j] for j in p]
        tree = kdtree.KDTree(len(claimed_pts))
        for n, c in enumerate(claimed_pts):
            tree.insert(c, n)
        tree.balance()
    if len(tips) < 4:
        raise RuntimeError(f"mano {side}: solo {len(tips)} dedos detectados")
    # El pulgar nace junto a la muñeca (geodésica corta): es el punto de la mano más alejado
    # de los caminos de los otros cuatro dedos.
    thumb = max((i for i in reach if reach[i] > 0.04), key=lambda i: tree.find(coords[i])[2])

    def point_at(p, length):
        acc = 0.0
        for a, b in zip(p, p[1:]):
            seg = (coords[b] - coords[a]).length
            if acc + seg >= length:
                t = (length - acc) / seg
                return coords[a].lerp(coords[b], t)
            acc += seg
        return coords[p[-1]]

    others = tips
    thumb_pos = coords[thumb]
    others.sort(key=lambda t: (coords[t] - thumb_pos).length)  # índice = más cercano al pulgar
    names = ["thumb", "index", "middle", "ring", "pinky"]
    result = {}
    for name, tip in zip(names, [thumb] + others):
        p = path(tip)
        lens = PHALANX["thumb" if name == "thumb" else "finger"]
        if name == "pinky":
            lens = tuple(l * 0.82 for l in lens)
        total = reach[tip]
        lens = tuple(min(l, total * f) for l, f in zip(lens, (0.22, 0.5, 0.8)))
        joints = [point_at(p, l) for l in reversed(lens)] + [coords[tip]]
        joints = [_center_near(coords, region, j) for j in joints[:3]] + [joints[3]]
        result[name] = joints
    return result
