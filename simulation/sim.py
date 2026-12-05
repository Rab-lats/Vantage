import math, random, json, heapq
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates
from datetime import date

plt.rcParams.update({"font.family": "serif", "font.serif": ["Times New Roman", "DejaVu Serif"], "font.size": 10,
                     "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True, "grid.alpha": 0.3,
                     "savefig.bbox": "tight"})
BLUE, GREEN, ORANGE, RED, PURPLE, GRAY = "#4A63E8", "#22A34E", "#E0973F", "#D64545", "#8A5BFF", "#8E8E93"
OUT = "figs/"
results = {}

WINDOW, OFFICIAL_WINDOW, HALF_LIFE, VERIFY = 90, 45, 15.0, 0.9
SEV = {"clear": 0, "busy": 1, "full": 2, "closed": 3}

def base_trust(r):
    if r["org"]: return 1.0
    if r.get("pass"): return 0.8
    if r.get("guest"): return 0.3
    return 0.5

def reputation(uid, reports):
    official = [r for r in reports if r["org"]]
    agree = disagree = 0
    for r in reports:
        if r["uid"] != uid or r["org"]: continue
        near = [o for o in official if o["pin"] == r["pin"] and abs(o["t"] - r["t"]) < 15]
        if not near: continue
        ref = min(near, key=lambda o: abs(o["t"] - r["t"]))
        if abs(SEV[ref["level"]] - SEV[r["level"]]) <= 1: agree += 1
        else: disagree += 1
    return min(1.5, max(0.2, 1 + 0.1 * agree - 0.25 * disagree))

def status(pin, reports, now):
    recent = [r for r in reports if r["pin"] == pin and 0 <= now - r["t"] < WINDOW]
    if not recent: return None, 0, False, 0
    off = [r for r in recent if r["org"] and now - r["t"] < OFFICIAL_WINDOW]
    if off:
        o = max(off, key=lambda r: r["t"])
        return o["level"], 1.0, True, 1.0
    latest = {}
    for r in recent:
        if r["org"]: continue
        if r["uid"] in latest and latest[r["uid"]]["t"] >= r["t"]: continue
        latest[r["uid"]] = r
    weights, total = {}, 0.0
    for r in latest.values():
        decay = 0.5 ** (max(0, now - r["t"]) / HALF_LIFE)
        w = base_trust(r) * reputation(r["uid"], reports) * decay
        weights[r["level"]] = weights.get(r["level"], 0) + w
        total += w
    if total <= 0: return None, 0, False, 0
    lvl, w = max(weights.items(), key=lambda kv: kv[1])
    return lvl, w / total, w >= VERIFY, w

# ---------- Fig A: weight decay by tier
t = [i * 0.5 for i in range(0, 181)]
fig, ax = plt.subplots(figsize=(6.2, 3.2))
for name, b, c in [("Verified pass holder (0.8)", 0.8, BLUE), ("Signed-in attendee (0.5)", 0.5, GREEN), ("Guest (0.3)", 0.3, ORANGE)]:
    ax.plot(t, [b * 0.5 ** (x / HALF_LIFE) for x in t], color=c, lw=2, label=name)
ax.plot([0, 45], [1, 1], color=PURPLE, lw=2, label="Organizer (official, 45-min window)")
ax.axhline(VERIFY, ls="--", color=RED, lw=1.2, label="Verification threshold (0.9)")
ax.set_xlabel("Age of report (minutes)"); ax.set_ylabel("Effective weight")
ax.set_xlim(0, 90); ax.set_ylim(0, 1.1); ax.legend(fontsize=8, frameon=False, loc="upper right")
fig.savefig(OUT + "plot_decay.pdf"); plt.close(fig)

# ---------- Fig B: reports needed to verify
def needed(base, rep):
    w = base * rep
    return math.ceil(VERIFY / w - 1e-9)
reps = [1.5, 1.0, 0.6, 0.2]
tiers = [("Pass holder", 0.8), ("Signed-in", 0.5), ("Guest", 0.3)]
table_b = {}
fig, ax = plt.subplots(figsize=(6.2, 3.0))
width = 0.2
for i, rep in enumerate(reps):
    vals = [needed(b, rep) for _, b in tiers]
    table_b[str(rep)] = vals
    xs = [j + (i - 1.5) * width for j in range(len(tiers))]
    bars = ax.bar(xs, vals, width, label=f"reputation ×{rep}", color=[BLUE, GREEN, ORANGE, RED][i], alpha=0.85)
    for x, v in zip(xs, vals): ax.text(x, v + 0.2, str(v), ha="center", fontsize=8)
ax.set_xticks(range(len(tiers))); ax.set_xticklabels([n for n, _ in tiers])
ax.set_ylabel("Fresh agreeing reports needed"); ax.legend(fontsize=8, frameon=False, ncol=2)
fig.savefig(OUT + "plot_needed.pdf"); plt.close(fig)
results["needed"] = table_b

# ---------- Fig C: attackers needed to flip a gate to CLOSED (guests) vs honest pass holders reporting CLEAR
def flip_needed(H, weighted=True):
    for k in range(0, 200):
        reports = [{"uid": f"h{i}", "pin": "g", "level": "clear", "t": 0, "org": False, "pass": True} for i in range(H)]
        reports += [{"uid": f"a{i}", "pin": "g", "level": "closed", "t": 0, "org": False, "guest": True} for i in range(k)]
        if weighted:
            lvl, conf, ver, w = status("g", reports, 0)
            if lvl == "closed" and ver: return k
        else:
            if k > H: return k
    return None
H = list(range(1, 11))
vw = [flip_needed(h) for h in H]
vm = [flip_needed(h, False) for h in H]
results["flip"] = {"H": H, "vantage": vw, "majority": vm}
fig, ax = plt.subplots(figsize=(6.2, 3.0))
ax.plot(H, vm, "o--", color=GRAY, label="Unweighted majority vote")
ax.plot(H, vw, "s-", color=BLUE, lw=2, label="Vantage trust-weighted (guest attackers)")
ax.set_xlabel("Honest pass holders reporting 'Clear'"); ax.set_ylabel("Fake 'Closed' reports needed to flip")
ax.legend(fontsize=8, frameon=False); ax.set_xticks(H)
fig.savefig(OUT + "plot_flip.pdf"); plt.close(fig)

# ---------- Fig D: freshness — crowded at t=0 by 3 pass holders, gate clears at t=20 (1 pass holder)
scenario = [{"uid": f"p{i}", "pin": "g", "level": "full", "t": 0, "org": False, "pass": True} for i in range(3)]
scenario += [{"uid": f"q{i}", "pin": "g", "level": "clear", "t": 20, "org": False, "pass": True} for i in range(2)]
times = list(range(0, 61))
full_w, clear_w, labels = [], [], []
for now in times:
    vis = [r for r in scenario if r["t"] <= now]
    wf = sum(0.8 * 0.5 ** ((now - r["t"]) / HALF_LIFE) for r in vis if r["level"] == "full")
    wc = sum(0.8 * 0.5 ** ((now - r["t"]) / HALF_LIFE) for r in vis if r["level"] == "clear")
    full_w.append(wf); clear_w.append(wc)
    labels.append(status("g", vis, now)[0])
flip_t = next(t for t, l in zip(times, labels) if l == "clear")
single = [{"uid": f"p{i}", "pin": "g", "level": "full", "t": 0, "org": False, "pass": True} for i in range(3)] + [{"uid": "q", "pin": "g", "level": "clear", "t": 20, "org": False, "pass": True}]
results["single_clear_never_wins"] = all(status("g", [r for r in single if r["t"] <= n], n)[0] != "clear" for n in range(0, 90))
unverify_t = next(t for t, w in zip(times, full_w) if w < VERIFY)
results["freshness"] = {"flip_minute": flip_t, "crowded_unverified_minute": unverify_t}
fig, ax = plt.subplots(figsize=(6.2, 3.0))
ax.plot(times, full_w, color=RED, lw=2, label="Weight of 'Crowded' (3 reports at t = 0)")
ax.plot(times, clear_w, color=GREEN, lw=2, label="Weight of 'Clear' (2 reports at t = 20)")
ax.axhline(VERIFY, ls="--", color=GRAY, lw=1, label="Verification threshold")
ax.axvline(flip_t, ls=":", color=BLUE, lw=1.2)
ax.text(flip_t + 8, 1.35, f"status flips to Clear at t = {flip_t} min", fontsize=8, color=BLUE)
ax.set_xlabel("Time (minutes)"); ax.set_ylabel("Aggregated weight"); ax.legend(fontsize=8, frameon=False, loc="upper right")
fig.savefig(OUT + "plot_fresh.pdf"); plt.close(fig)

# ---------- Venue routing on the seeded lawn blueprint
class P:
    def __init__(s, x, y): s.x, s.y = x, y
    def __add__(s, o): return P(s.x + o.x, s.y + o.y)
    def __sub__(s, o): return P(s.x - o.x, s.y - o.y)
    def __mul__(s, k): return P(s.x * k, s.y * k)
    def d(s, o): return math.hypot(s.x - o.x, s.y - o.y)
    def norm(s):
        l = math.hypot(s.x, s.y); return P(s.x / l, s.y / l) if l else P(0, 1)

def centroid(poly): return P(sum(p.x for p in poly) / len(poly), sum(p.y for p in poly) / len(poly))
def candidates(poly): return poly + [(poly[i] + poly[(i + 1) % len(poly)]) * 0.5 for i in range(len(poly))]

def hall(width, depth, blocks, tiers, rise, sections, stage_name):
    aisle = 2.0; count = blocks; columns = min(count, 2 if count <= 4 else 3)
    rows = math.ceil(count / columns); front = depth / 2; stage_depth = max(4, depth * 0.14)
    zones = [{"name": stage_name, "kind": "stage", "poly": [P(-width * .35, front), P(width * .35, front), P(width * .35, front - stage_depth), P(-width * .35, front - stage_depth)], "tiers": 0, "rise": 1.2}]
    seat_front = front - stage_depth - 3; seat_back = -depth / 2 + 3
    bw = (width - (columns + 1) * aisle) / columns; bd = (seat_front - seat_back - (rows - 1) * aisle) / rows
    xs = [-width / 2 + aisle / 2 + c * (bw + aisle) for c in range(columns + 1)]
    ys = [seat_front + aisle / 2] + [seat_front - r * (bd + aisle) + aisle / 2 for r in range(1, rows)] + [seat_back - aisle / 2]
    i = 0
    for r in range(rows):
        for c in range(columns):
            if i >= count: break
            left = -width / 2 + aisle + c * (bw + aisle); top = seat_front - r * (bd + aisle)
            zones.append({"name": sections[i], "kind": "block", "section": sections[i], "poly": [P(left, top), P(left + bw, top), P(left + bw, top - bd), P(left, top - bd)], "tiers": tiers, "rise": rise * (r + 1) / rows})
            i += 1
    paths = [{"pts": [P(x, y) for y in ys], "closed": False} for x in xs] + [{"pts": [P(x, y) for x in xs], "closed": False} for y in ys]
    return zones, paths

def seg_dist(p, a, b):
    ab = b - a; l2 = ab.x ** 2 + ab.y ** 2
    if l2 == 0: return p.d(a)
    t = max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2)); return p.d(a + ab * t)

def route(start, zone, row, seat, zones, paths):
    nodes, adj, segs = [], {}, []
    def idx(p):
        for i, n in enumerate(nodes):
            if n.d(p) < 3: return i
        nodes.append(p); return len(nodes) - 1
    def con(a, b):
        if a == b: return
        c = nodes[a].d(nodes[b]); adj.setdefault(a, []).append((b, c)); adj.setdefault(b, []).append((a, c))
    for pth in paths:
        ids = [idx(p) for p in pth["pts"]]
        for k in range(len(ids) - 1): con(ids[k], ids[k + 1]); segs.append((ids[k], ids[k + 1]))
    for n in range(len(nodes)):
        for a, b in segs:
            if n not in (a, b) and seg_dist(nodes[n], nodes[a], nodes[b]) < 3: con(n, a); con(n, b)
    entry = min(candidates(zone["poly"]), key=lambda c: min(n.d(c) for n in nodes))
    s = min(range(len(nodes)), key=lambda i: nodes[i].d(start)); e = min(range(len(nodes)), key=lambda i: nodes[i].d(entry))
    dist = {s: 0}; prev = {}; pq = [(0, s)]; visited = set()
    while pq:
        dcur, u = heapq.heappop(pq)
        if u in visited: continue
        visited.add(u)
        if u == e: break
        for v, c in adj.get(u, []):
            if dcur + c < dist.get(v, 1e18): dist[v] = dcur + c; prev[v] = u; heapq.heappush(pq, (dist[v], v))
    chain = [e]
    while chain[-1] != s: chain.append(prev[chain[-1]])
    pts = [start] + [nodes[i] for i in reversed(chain)] + [entry]
    stage = [z for z in zones if z["kind"] == "stage"][0]["poly"]; sc = centroid(stage)
    cand = candidates(zone["poly"]); front = min(cand, key=lambda c: c.d(sc)); back = max(cand, key=lambda c: c.d(sc))
    share = min(0.92, max(0.08, (min(row, zone["tiers"]) - 0.5) / zone["tiers"]))
    base = front + (back - front) * share
    axis = (back - front).norm(); perp = P(-axis.y, axis.x)
    proj = [(p.x - base.x) * perp.x + (p.y - base.y) * perp.y for p in zone["poly"]]
    lo, hi = min(proj), max(proj); ss = min(0.9, max(0.1, seat / 30))
    seatp = base + perp * (lo + (hi - lo) * ss)
    walk = sum(a.d(b) for a, b in zip(pts, pts[1:])) + entry.d(seatp)
    return walk, start.d(seatp), len(nodes), len(visited), pts, seatp

sections = ["Lawn Block A", "Lawn Block B", "Balcony", "VIP Lounge"]
zones, paths = hall(60, 60, 4, 12, 0.4, sections, "Screen / Stage")
gates = {"Gate A - North": P(10, 45), "Gate B - South": P(-10, -45)}
rows = []
for gname, g in gates.items():
    for z in zones:
        if z["kind"] != "block": continue
        walk, straight, nn, vis, pts, seatp = route(g, z, 7, 14, zones, paths)
        rows.append({"gate": gname, "block": z["name"], "walk": round(walk, 1), "straight": round(straight, 1),
                     "detour": round(walk / straight, 2), "nodes": nn, "expanded": vis, "minutes": max(1, math.ceil(walk / 75))})
results["routes"] = rows
fig, ax = plt.subplots(figsize=(6.4, 3.0))
labels = [f"{r['block']}\n({'A' if 'A -' in r['gate'] else 'B'})" for r in rows]
xs = range(len(rows))
ax.bar([x - 0.2 for x in xs], [r["straight"] for r in rows], 0.4, color=GRAY, label="Straight line (gate → seat)")
ax.bar([x + 0.2 for x in xs], [r["walk"] for r in rows], 0.4, color=BLUE, label="Vantage walkway route")
ax.set_xticks(list(xs)); ax.set_xticklabels(labels, fontsize=7.5); ax.set_ylabel("Distance (m)")
ax.legend(fontsize=8, frameon=False)
fig.savefig(OUT + "plot_routes.pdf"); plt.close(fig)

fig, ax = plt.subplots(figsize=(5.2, 5.2))
for z in zones:
    xs_ = [p.x for p in z["poly"]] + [z["poly"][0].x]; ys_ = [p.y for p in z["poly"]] + [z["poly"][0].y]
    ax.fill(xs_, ys_, color=ORANGE if z["kind"] == "stage" else "#C9D2FF", alpha=0.7, ec="#555", lw=0.8)
    c = centroid(z["poly"]); ax.text(c.x, c.y, z["name"], ha="center", va="center", fontsize=7.5)
for pth in paths:
    ax.plot([p.x for p in pth["pts"]], [p.y for p in pth["pts"]], color="#999", lw=1, ls="--")
walk, straight, nn, vis, pts, seatp = route(gates["Gate B - South"], [z for z in zones if z.get("section") == "Lawn Block B"][0], 7, 23, zones, paths)
ax.plot([p.x for p in pts] + [seatp.x], [p.y for p in pts] + [seatp.y], color=GREEN, lw=2.5, label=f"Gate B → Lawn Block B, Row 7 Seat 23 ({walk:.0f} m)")
ax.scatter([seatp.x], [seatp.y], color="#FFD60A", ec="k", s=60, zorder=5)
for n, g in gates.items(): ax.scatter([g.x], [g.y], color=GREEN, marker="s", s=60, zorder=5); ax.text(g.x + 3, g.y - 1, n, fontsize=8)
ax.set_aspect("equal"); ax.set_xlabel("East (m)"); ax.set_ylabel("North (m)"); ax.legend(fontsize=7.5, frameon=False, loc="upper center", bbox_to_anchor=(0.5, -0.12))
fig.savefig(OUT + "plot_blueprint.pdf"); plt.close(fig)

# ---------- Local projection vs haversine
O = (30.3564, 76.3647)
def hav(a, b):
    R = 6371000; la1, la2 = math.radians(a[0]), math.radians(b[0]); dl = math.radians(b[0] - a[0]); dn = math.radians(b[1] - a[1])
    h = math.sin(dl / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin(dn / 2) ** 2
    return 2 * R * math.asin(min(1, math.sqrt(h)))
def proj(c):
    return ((c[1] - O[1]) * 111320 * math.cos(math.radians(O[0])), (c[0] - O[0]) * 110574)
random.seed(7)
ds, errs = [], []
for _ in range(1500):
    r = random.uniform(5, 3000); th = random.uniform(0, 2 * math.pi)
    c = (O[0] + r * math.sin(th) / 110574, O[1] + r * math.cos(th) / (111320 * math.cos(math.radians(O[0]))))
    h = hav(O, c); x, y = proj(c); p = math.hypot(x, y)
    ds.append(h); errs.append(abs(p - h) / h * 100)
results["projection"] = {"max_err_pct": round(max(errs), 3), "mean_err_pct": round(sum(errs) / len(errs), 3),
                         "max_abs_m_at_3km": round(max(abs(e / 100 * d) for e, d in zip(errs, ds)), 2)}
fig, ax = plt.subplots(figsize=(6.2, 2.8))
ax.scatter(ds, errs, s=4, color=BLUE, alpha=0.5)
ax.set_xlabel("Haversine distance from venue origin (m)"); ax.set_ylabel("Relative error (%)")
fig.savefig(OUT + "plot_projection.pdf"); plt.close(fig)

# ---------- Gate load balancing during bulk import
def allocate(n, gate_names, existing):
    load = dict(existing); out = []
    for _ in range(n):
        g = min(gate_names, key=lambda k: load[k]); load[g] += 1; out.append(g)
    return load
bal = allocate(300, ["Gate A", "Gate B", "Gate C"], {"Gate A": 40, "Gate B": 5, "Gate C": 0})
naive = {"Gate A": 340, "Gate B": 5, "Gate C": 0}
results["balance"] = {"balanced": bal, "naive": naive}
fig, ax = plt.subplots(figsize=(5.6, 2.8))
ks = list(bal)
ax.bar([i - 0.2 for i in range(3)], [naive[k] for k in ks], 0.4, color=GRAY, label="All to nearest/main gate")
ax.bar([i + 0.2 for i in range(3)], [bal[k] for k in ks], 0.4, color=GREEN, label="Vantage least-loaded allocation")
for i, k in enumerate(ks):
    ax.text(i + 0.2, bal[k] + 6, str(bal[k]), ha="center", fontsize=8); ax.text(i - 0.2, naive[k] + 6, str(naive[k]), ha="center", fontsize=8)
ax.set_xticks(range(3)); ax.set_xticklabels(ks); ax.set_ylabel("Passes per gate"); ax.legend(fontsize=8, frameon=False)
fig.savefig(OUT + "plot_balance.pdf"); plt.close(fig)

# ---------- Gantt chart
tasks = [("1.0 Requirements, SRS & design", date(2026, 8, 1), date(2026, 8, 28), BLUE),
         ("HTML wallet prototype (mid-sem)", date(2026, 8, 15), date(2026, 9, 12), BLUE),
         ("Mid-semester evaluation", date(2026, 9, 14), date(2026, 9, 19), RED),
         ("2.0 Smart scanning (QR, claim)", date(2026, 9, 21), date(2026, 10, 17), GREEN),
         ("3.0 Gate-aware routing (MapKit)", date(2026, 10, 5), date(2026, 10, 31), GREEN),
         ("4.0 Firebase backend & trust engine", date(2026, 10, 19), date(2026, 11, 21), ORANGE),
         ("SwiftUI native port", date(2026, 11, 9), date(2026, 12, 5), PURPLE),
         ("5.0 3D venue, 360° and AR navigation", date(2026, 11, 23), date(2026, 12, 5), PURPLE),
         ("6.0 Testing & field trials", date(2026, 11, 30), date(2026, 12, 10), GRAY),
         ("Report, PPT, poster & video", date(2026, 12, 1), date(2026, 12, 14), GRAY)]
fig, ax = plt.subplots(figsize=(6.6, 3.3))
for i, (n, s, e, c) in enumerate(tasks):
    ax.barh(i, (e - s).days, left=mdates.date2num(s), color=c, alpha=0.85, height=0.6)
ax.set_yticks(range(len(tasks))); ax.set_yticklabels([t[0] for t in tasks], fontsize=8); ax.invert_yaxis()
ax.xaxis_date(); ax.xaxis.set_major_formatter(mdates.DateFormatter("%d %b")); ax.xaxis.set_major_locator(mdates.WeekdayLocator(interval=2))
plt.setp(ax.get_xticklabels(), fontsize=7.5, rotation=30)
fig.savefig(OUT + "gantt.pdf"); plt.close(fig)

json.dump(results, open("results.json", "w"), indent=1)
print(json.dumps(results, indent=1))
