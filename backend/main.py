"""
Intelligent Water Leak Detection & Network Monitoring - Backend v2 (pure Python)

Digital twin of a 1 km pipeline (N1..N6, 200 m apart).
  * Live simulation   : demand cycle + sensor noise, ticking every 2 s
  * Hydraulic model   : friction ~ Q^2, so pressure responds to flow and leaks
  * Rule-based detect : flow loss AND pressure drop above normal per segment
  * Localisation      : distance (m) from reservoir via pressure-drop matching
  * ML detection      : IsolationForest trained on simulated healthy data
  * SQLite history    : every tick stored for trend charts
  * Severity + cost   : minor / moderate / critical, and Rupees wasted per day
  * Role-based login  : corporate (view everything, cannot repair) and
                        employee (view everything AND repair broken pipes)

Run :  uvicorn main:app --reload --host 0.0.0.0 --port 8000
Docs:  http://localhost:8000/docs
"""
from __future__ import annotations

import asyncio
import math
import os
import random
import sqlite3
import threading
import time
from contextlib import asynccontextmanager, closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

import numpy as np
from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from auth import router as auth_router, require_employee, require_user

try:
    from sklearn.ensemble import IsolationForest
    SKLEARN_OK = True
except ImportError:  # backend still works, ML block reports unavailable
    SKLEARN_OK = False

# ==========================================================================
# Configuration  (tweak these for tuning / demo)
# ==========================================================================
NODE_IDS = ["N1", "N2", "N3", "N4", "N5", "N6"]
N_SEG = len(NODE_IDS) - 1
SEG_LEN_M = 200
PIPE_LEN_M = SEG_LEN_M * N_SEG                 # 1000 m

BASE_FLOW = 100.0                              # L/min entering at N1
DEMAND_LOSS_PER_M = 0.005                      # L/min consumed per metre (1 L/min per segment)
BASE_PRESSURE = 5.0                            # bar at N1
K_FRICTION = 1.0e-7                            # bar per (L/min)^2 per metre  -> ~0.2 bar/segment
LEAK_SAG_PER_LPM = 0.02                        # local pressure sag (bar) per L/min of leak

FLOW_THRESHOLD = 3.0                           # L/min above normal segment loss
PRESSURE_THRESHOLD = 0.05                      # bar above expected segment drop

FLOW_NOISE = 0.2                               # +/- L/min sensor noise
PRESSURE_NOISE = 0.005                         # +/- bar sensor noise
DEMAND_AMPLITUDE = 0.05                        # +/-5 % demand swing
DEMAND_PERIOD_S = 120                          # one demand cycle (short so it is visible in a demo)
TICK_SECONDS = 2.0                             # simulation / storage interval

MINUTES_PER_DAY = 1440
WATER_COST_INR_PER_KL = 20.0                   # Rupees per 1000 litres (edit to taste)

DB_PATH = os.environ.get("LEAK_DB_PATH", str(Path(__file__).with_name("leak_history.db")))
_M = np.arange(SEG_LEN_M, dtype=float)

SCENARIOS = {
    "healthy":     [],
    "small_leak":  [("N2-N3", 5.0, 0.3)],
    "burst_pipe":  [("N4-N5", 35.0, 0.6)],
    "double_leak": [("N2-N3", 8.0, 0.5), ("N5-N6", 12.0, 0.4)],
    "slow_seep":   [("N1-N2", 3.5, 0.5)],
}


def now_iso() -> str:                                #THIS USER DEFINED FUNCTION IS USED TO ADD TIME
    return datetime.now(timezone.utc).isoformat()


def segment_names() -> list[str]:                     #BUILDS THE LIST OF SEGMENT NAMES ..EG:N1,N2,N3...,N6.
    return [f"{NODE_IDS[i]}-{NODE_IDS[i + 1]}" for i in range(N_SEG)]


# ==========================================================================
# Hydraulic helpers (shared by the simulator and the localiser)
# ==========================================================================
def segment_drop(q0: float, rate: float = 0.0, x_leak: float = 0.0) -> float: #IS USED TO PREDICT PRESSURE LOST ACROSS 200m SEGMENT WITH OR WITHOUT LEAK
    """Pressure drop (bar) across one 200 m segment.
    q0 = flow entering the segment, rate = leak size, x_leak = leak position in segment (m)."""
    q = q0 - DEMAND_LOSS_PER_M * _M - rate * (_M >= x_leak)
    return float(K_FRICTION * np.sum(q ** 2) + LEAK_SAG_PER_LPM * rate)


def locate_in_segment(q0: float, rate: float, observed_dp: float) -> float:    #FINDS LEAK POSITION IN SEGMENT BY MATCHING PREDICTED TO MEASURED PRESSURE DROP.
    """Find the leak position (m from segment start) whose predicted pressure drop
    best matches the observed drop. Leaks nearer the end of the segment keep flow
    (and so friction) higher over a longer stretch, which is what makes this work."""
    xs = np.arange(1, SEG_LEN_M)
    q = q0 - DEMAND_LOSS_PER_M * _M[None, :] - rate * (_M[None, :] >= xs[:, None])
    drops = K_FRICTION * np.sum(q ** 2, axis=1) + LEAK_SAG_PER_LPM * rate
    return float(xs[int(np.argmin(np.abs(drops - observed_dp)))])


# ==========================================================================
# Simulated network (digital twin)
# ==========================================================================
class Network:
    def __init__(self, noise_enabled: bool = True) -> None:      #Creates a healthy network with an empty leaks dictionary
        self.noise_enabled = noise_enabled
        self.leaks: dict[int, dict] = {}   # segment index -> {"rate", "x_m"}

    def reset(self) -> None:                           #Removes all leaks
        self.leaks.clear()

    def repair(self, seg_idx: int) -> Optional[dict]:     #Removes the leak in one segment and returns it, or None
        """Fix the leak in one segment. Returns the leak that was fixed, or None."""
        return self.leaks.pop(seg_idx, None)

    def inject(self, seg_idx: int, rate: float, position: float) -> float:      #Adds a leak inside a segment and returns its position in metres
        position = min(max(position, 0.02), 0.98)  # keep the leak strictly inside the segment
        x_m = int(round((seg_idx + position) * SEG_LEN_M))
        self.leaks[seg_idx] = {"rate": float(rate), "x_m": x_m}
        return x_m

    @staticmethod
    def demand_factor(t: float) -> float:
        return 1 + DEMAND_AMPLITUDE * math.sin(2 * math.pi * t / DEMAND_PERIOD_S)

    @staticmethod
    def inlet_pressure(t: float) -> float:
        return BASE_PRESSURE + 0.05 * math.sin(2 * math.pi * t / (DEMAND_PERIOD_S * 1.7))

    def profile(self, t: Optional[float] = None) -> tuple[np.ndarray, np.ndarray]:    #Computes the true flow and pressure at every metre of the pipe
        """True (noise-free) flow and pressure at every metre, 0..1000."""
        t = time.time() if t is None else t
        q_in = BASE_FLOW * self.demand_factor(t)
        leak_ind = np.zeros(PIPE_LEN_M)
        sag = np.zeros(PIPE_LEN_M)
        for lk in self.leaks.values():
            leak_ind[lk["x_m"]] += lk["rate"]
            sag[lk["x_m"]] += lk["rate"] * LEAK_SAG_PER_LPM
        cum_interval = np.cumsum(leak_ind)                        # leaks with x_leak <= m
        cum_node = np.concatenate(([0.0], np.cumsum(leak_ind)))   # leaks with x_leak <  x
        m = np.arange(PIPE_LEN_M)
        interval_flow = q_in - DEMAND_LOSS_PER_M * m - cum_interval
        drops = K_FRICTION * interval_flow ** 2 + sag
        pressure = self.inlet_pressure(t) - np.concatenate(([0.0], np.cumsum(drops)))
        flow = q_in - DEMAND_LOSS_PER_M * np.arange(PIPE_LEN_M + 1) - cum_node
        return flow, pressure

    def read_nodes(self, t: Optional[float] = None) -> list[dict]:
        flow, pressure = self.profile(t)
        ts = now_iso()
        out = []
        for i, node in enumerate(NODE_IDS):
            x = i * SEG_LEN_M
            f, p = float(flow[x]), float(pressure[x])
            if self.noise_enabled:
                f += random.uniform(-FLOW_NOISE, FLOW_NOISE)
                p += random.uniform(-PRESSURE_NOISE, PRESSURE_NOISE)
            out.append({"node": node, "position_m": float(x), "flow": round(max(f, 0.0), 2),
                        "pressure": round(max(p, 0.0), 3), "timestamp": ts})
        return out


# ==========================================================================
# Machine-learning anomaly detector
# ==========================================================================
def feature_vector(readings: list[dict]) -> np.ndarray:
    """Per segment: flow loss and pressure drop *relative to what a healthy segment
    would show* (residuals), so demand swings do not look like anomalies."""
    feats = []
    for i in range(N_SEG):
        a, b = readings[i], readings[i + 1]
        feats += [a["flow"] - b["flow"] - DEMAND_LOSS_PER_M * SEG_LEN_M,
                  a["pressure"] - b["pressure"] - segment_drop(a["flow"])]
    return np.array(feats)


class LeakAnomalyModel:
    """IsolationForest trained on simulated *healthy* snapshots."""

    def __init__(self) -> None:
        self.ready = False

    def train(self, n_healthy: int = 2000, n_leaky: int = 200) -> None:
        """Unsupervised training on simulated history: mostly healthy snapshots plus a
        few leaky ones (real historical data always contains some incidents).
        IsolationForest cannot extrapolate beyond its training range, so including
        rare leak samples lets it learn that those regions are sparse = anomalous."""
        if not SKLEARN_OK:
            return
        healthy = Network(noise_enabled=True)
        Xh = np.array([feature_vector(healthy.read_nodes(random.uniform(0, DEMAND_PERIOD_S * 2)))
                       for _ in range(n_healthy)])
        Xl = []
        for _ in range(n_leaky):
            twin = Network(noise_enabled=True)
            twin.inject(random.randrange(N_SEG), random.uniform(2, 40), random.random())
            Xl.append(feature_vector(twin.read_nodes(random.uniform(0, DEMAND_PERIOD_S * 2))))
        X = np.vstack([Xh, np.array(Xl)])
        self.mean, self.std = Xh.mean(axis=0), np.maximum(Xh.std(axis=0), 1e-6)
        self.model = IsolationForest(n_estimators=200, contamination=n_leaky / len(X),
                                     random_state=42).fit(X)
        # alarm threshold: just below the lowest score seen on healthy data
        self.threshold = float(self.model.decision_function(Xh).min()) - 0.01
        self.ready = True

    def assess(self, readings: list[dict]) -> dict:
        if not self.ready:
            return {"available": False}
        x = feature_vector(readings)
        score = float(self.model.decision_function(x.reshape(1, -1))[0])
        anomaly = score < self.threshold
        seg = None
        if anomaly:
            z = np.abs((x - self.mean) / self.std).reshape(N_SEG, 2).max(axis=1)
            seg = segment_names()[int(np.argmax(z))]
        return {"available": True, "anomaly": bool(anomaly), "score": round(score, 4),
                "suspected_segment": seg}


# ==========================================================================
# Analysis (rule-based detection + metrics)
# ==========================================================================
def severity_for(loss_pct: float) -> str:
    if loss_pct <= 0:
        return "none"
    if loss_pct < 5:
        return "minor"
    if loss_pct < 15:
        return "moderate"
    return "critical"


def analyse(readings: list[dict], ml: Optional[LeakAnomalyModel] = None) -> dict:
    q_in = readings[0]["flow"]
    suspects = []
    for i in range(N_SEG):
        a, b = readings[i], readings[i + 1]
        q0 = a["flow"]
        flow_loss = q0 - b["flow"]                       # Leak(i) = Qi - Qi+1
        dp = a["pressure"] - b["pressure"]               # dP = Pi - Pi+1
        excess_flow = flow_loss - DEMAND_LOSS_PER_M * SEG_LEN_M
        excess_dp = dp - segment_drop(q0)
        if excess_flow > FLOW_THRESHOLD and excess_dp > PRESSURE_THRESHOLD:
            f_score = min(1.0, excess_flow / (2 * FLOW_THRESHOLD))
            p_score = min(1.0, excess_dp / (2 * PRESSURE_THRESHOLD))
            x_local = locate_in_segment(q0, excess_flow, dp)
            suspects.append({
                "location": f"{a['node']}-{b['node']}",
                "segment_start_m": a["position_m"],
                "segment_end_m": b["position_m"],
                "estimated_position_m": round(a["position_m"] + x_local, 1),
                "loss_rate": round(excess_flow, 2),
                "pressure_drop": round(dp, 3),
                "severity": severity_for(excess_flow / q_in * 100 if q_in > 0 else 0),
                "confidence": round(100 * (0.6 * f_score + 0.4 * p_score)),
            })
    suspects.sort(key=lambda s: s["loss_rate"], reverse=True)

    q_leak = sum(s["loss_rate"] for s in suspects)
    loss_pct = q_leak / q_in * 100 if q_in > 0 else 0.0
    daily_l = q_leak * MINUTES_PER_DAY
    sev = severity_for(loss_pct)
    top = suspects[0] if suspects else None
    ml_res = ml.assess(readings) if ml else {"available": False}
    if ml_res.get("available"):
        ml_res["agrees"] = (ml_res["anomaly"] == bool(top)) and (
            not top or ml_res["suspected_segment"] == top["location"])

    if top:
        message = (f"{sev.upper()} leak suspected in {top['location']} "
                   f"(~{top['estimated_position_m']:.0f} m from reservoir), "
                   f"losing {top['loss_rate']} L/min")
    else:
        message = "Network healthy - no leaks detected"

    return {
        "detected": bool(top),
        "location": top["location"] if top else None,
        "loss_rate": top["loss_rate"] if top else 0,
        "confidence": top["confidence"] if top else 0,
        "severity": sev,
        "message": message,
        "estimated_position_m": top["estimated_position_m"] if top else None,
        "all_leaks": suspects,
        "ml": ml_res,
        "metrics": {
            "q_in": q_in,
            "q_out": readings[-1]["flow"],
            "q_leak": round(q_leak, 2),
            "loss_percent": round(loss_pct, 2),
            "network_health": round(max(0.0, 100 - loss_pct), 2),
            "daily_loss_liters": round(daily_l, 1),
            "daily_loss_kl": round(daily_l / 1000, 2),
            "daily_cost_inr": round(daily_l / 1000 * WATER_COST_INR_PER_KL, 2),
        },
        "timestamp": readings[0]["timestamp"],
    }


# ==========================================================================
# SQLite history
# ==========================================================================
class Store:
    def __init__(self, path: str) -> None:
        self.path, self.lock, self.saves = path, threading.Lock(), 0
        self._exec("""CREATE TABLE IF NOT EXISTS readings(
                        ts TEXT, node TEXT, flow REAL, pressure REAL)""")
        self._exec("""CREATE TABLE IF NOT EXISTS analyses(
                        ts TEXT, detected INTEGER, location TEXT, loss_rate REAL,
                        confidence INTEGER, severity TEXT, loss_percent REAL,
                        network_health REAL, ml_anomaly INTEGER)""")
        self._exec("""CREATE TABLE IF NOT EXISTS repairs(
                        ts TEXT, segment TEXT, leak_rate REAL, position_m REAL, employee TEXT,
                        description TEXT)""")
        columns = [r[1] for r in self._exec("PRAGMA table_info(repairs)", fetch=True)]
        if "description" not in columns:  # database created before descriptions existed
            self._exec("ALTER TABLE repairs ADD COLUMN description TEXT")

    def _exec(self, sql: str, params=(), many=None, fetch=False):
        with self.lock, closing(sqlite3.connect(self.path, timeout=10)) as conn:
            if many is not None:
                conn.executemany(sql, many)
            else:
                cur = conn.execute(sql, params)
                if fetch:
                    return cur.fetchall()
            conn.commit()

    def save(self, readings: list[dict], a: dict) -> None:
        self._exec("INSERT INTO readings VALUES (?,?,?,?)",
                   many=[(r["timestamp"], r["node"], r["flow"], r["pressure"]) for r in readings])
        ml = a["ml"].get("anomaly") if a["ml"].get("available") else None
        self._exec("INSERT INTO analyses VALUES (?,?,?,?,?,?,?,?,?)",
                   (a["timestamp"], int(a["detected"]), a["location"], a["loss_rate"],
                    a["confidence"], a["severity"], a["metrics"]["loss_percent"],
                    a["metrics"]["network_health"], None if ml is None else int(ml)))
        self.saves += 1
        if self.saves % 200 == 0:  # keep the DB small
            self._exec("DELETE FROM readings WHERE rowid < (SELECT MAX(rowid) FROM readings) - 60000")
            self._exec("DELETE FROM analyses WHERE rowid < (SELECT MAX(rowid) FROM analyses) - 10000")

    def analyses(self, limit: int) -> list[dict]:
        rows = self._exec("SELECT * FROM analyses ORDER BY rowid DESC LIMIT ?", (limit,), fetch=True)
        keys = ["timestamp", "detected", "location", "loss_rate", "confidence", "severity",
                "loss_percent", "network_health", "ml_anomaly"]
        out = [dict(zip(keys, r)) for r in rows][::-1]
        for o in out:
            o["detected"] = bool(o["detected"])
            if o["ml_anomaly"] is not None:
                o["ml_anomaly"] = bool(o["ml_anomaly"])
        return out

    def node_series(self, node: str, limit: int) -> list[dict]:
        rows = self._exec("SELECT ts, flow, pressure FROM readings WHERE node=? "
                          "ORDER BY rowid DESC LIMIT ?", (node, limit), fetch=True)
        return [{"timestamp": r[0], "flow": r[1], "pressure": r[2]} for r in rows][::-1]

    def add_repair(self, segment: str, rate: float, pos: float, employee: str,
                   description: Optional[str] = None) -> None:
        self._exec("INSERT INTO repairs (ts, segment, leak_rate, position_m, employee, description) "
                   "VALUES (?,?,?,?,?,?)",
                   (now_iso(), segment, rate, pos, employee, description))

    def repairs(self, limit: int, q: Optional[str] = None) -> list[dict]:
        """Newest first. `q` keeps only repairs where every word appears in the
        segment, employee, description or date (case-insensitive)."""
        columns = ["ts", "segment", "employee", "description"]
        where, params = [], []
        for word in (q or "").split():
            like = "%" + word.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
            where.append("(" + " OR ".join(f"{c} LIKE ? ESCAPE '\\'" for c in columns) + ")")
            params += [like] * len(columns)
        sql = "SELECT ts, segment, leak_rate, position_m, employee, description FROM repairs"
        if where:
            sql += " WHERE " + " AND ".join(where)
        rows = self._exec(sql + " ORDER BY rowid DESC LIMIT ?", (*params, limit), fetch=True)
        keys = ["timestamp", "segment", "leak_rate", "position_m", "employee", "description"]
        return [dict(zip(keys, r)) for r in rows]

    def clear(self) -> None:
        self._exec("DELETE FROM readings")
        self._exec("DELETE FROM analyses")


# ==========================================================================
# Application state + background simulation loop
# ==========================================================================
network = Network()
ml_model = LeakAnomalyModel()
store = Store(DB_PATH)
latest: dict = {"readings": None, "analysis": None}
state_lock = threading.Lock()


def tick() -> None:
    """Generate readings, analyse, store. Called by the loop and after any change."""
    with state_lock:
        readings = network.read_nodes()
        analysis = analyse(readings, ml_model)
        latest["readings"], latest["analysis"] = readings, analysis
        store.save(readings, analysis)


async def ticker() -> None:
    while True:
        try:
            await asyncio.to_thread(tick)
        except Exception as exc:  # never let the loop die during a demo
            print("tick error:", exc)
        await asyncio.sleep(TICK_SECONDS)


@asynccontextmanager
async def lifespan(app: FastAPI):
    ml_model.train()
    tick()
    task = asyncio.create_task(ticker())
    yield
    task.cancel()


# Every endpoint needs a login (see auth.py) except "/", "/login" and the API docs.
app = FastAPI(title="Water Leak Detection API", version="2.1.0", lifespan=lifespan,
              dependencies=[Depends(require_user)])
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])
app.include_router(auth_router)


class LeakRequest(BaseModel):
    segment: Optional[str] = Field(None, description='e.g. "N3-N4". Random if omitted.',
                                   examples=["N3-N4"])
    leak_rate: float = Field(14.0, gt=0, le=50, description="Leak size in L/min")
    position: float = Field(0.5, ge=0, le=1, description="Fraction along the segment (0-1)")


class RepairNote(BaseModel):
    description: Optional[str] = Field(None, max_length=500,
                                       description="Optional note about the leak or its repair")


def clean_description(text: Optional[str]) -> Optional[str]:
    """Trim the note; blank means no description."""
    return (text or "").strip() or None


# ==========================================================================
# Endpoints
# ==========================================================================
@app.get("/")
def root():
    return {"service": "Water Leak Detection API v2.1", "docs": "/docs",
            "login": "POST /login with role 'corporate' or 'employee'",
            "segments": segment_names(), "scenarios": list(SCENARIOS),
            "ml_available": ml_model.ready}


@app.get("/nodes")
def get_nodes():
    """Latest flow (L/min) and pressure (bar) for every node."""
    return latest["readings"]


@app.get("/leak")
def get_leak():
    """Latest leak analysis (rule-based + ML + metrics)."""
    return latest["analysis"]


@app.get("/metrics")
def get_metrics():
    return latest["analysis"]["metrics"]


@app.get("/history")
def get_history(limit: int = Query(100, ge=1, le=2000)):
    """Past analysis results for trend charts (oldest first)."""
    return store.analyses(limit)


@app.get("/history/node/{node}")
def get_node_history(node: str, limit: int = Query(100, ge=1, le=2000)):
    """Flow and pressure time-series for one node."""
    if node not in NODE_IDS:
        raise HTTPException(404, f"Unknown node. Valid: {NODE_IDS}")
    return store.node_series(node, limit)


@app.get("/profile")
def get_profile(step: int = Query(10, ge=1, le=100)):
    """True flow/pressure along the pipe every `step` metres (for a digital-twin chart)."""
    flow, pressure = network.profile()
    return [{"x_m": x, "flow": round(float(flow[x]), 2), "pressure": round(float(pressure[x]), 3)}
            for x in range(0, PIPE_LEN_M + 1, step)]


@app.get("/leaks/active")
def active_leaks():
    """Ground truth: leaks currently injected."""
    return [{"segment": segment_names()[i], "leak_rate": lk["rate"], "position_m": lk["x_m"]}
            for i, lk in sorted(network.leaks.items())]


@app.get("/evaluate")
def evaluate():
    """Compare detection with ground truth (great for the report / demo)."""
    detected = {l["location"]: l for l in latest["analysis"]["all_leaks"]}
    rows = []
    for i, lk in sorted(network.leaks.items()):
        seg = segment_names()[i]
        d = detected.get(seg)
        rows.append({
            "segment": seg,
            "true_rate": lk["rate"], "true_position_m": lk["x_m"],
            "found": bool(d),
            "estimated_rate": d["loss_rate"] if d else None,
            "estimated_position_m": d["estimated_position_m"] if d else None,
            "position_error_m": round(abs(d["estimated_position_m"] - lk["x_m"]), 1) if d else None,
        })
    false_alarms = [s for s in detected if s not in [segment_names()[i] for i in network.leaks]]
    return {"leaks": rows, "false_alarms": false_alarms}


@app.post("/inject-leak")
def inject_leak(req: LeakRequest = LeakRequest()):
    segs = segment_names()
    if req.segment is None:
        segment = random.choice(segs)
    elif req.segment in segs:
        segment = req.segment
    else:
        raise HTTPException(400, f"Unknown segment '{req.segment}'. Valid: {segs}")
    x_m = network.inject(segs.index(segment), req.leak_rate, req.position)
    tick()
    return {"status": "leak injected", "segment": segment,
            "leak_rate": req.leak_rate, "position_m": x_m}


@app.get("/scenarios")
def list_scenarios():
    return {name: [{"segment": s, "leak_rate": r, "position": p} for s, r, p in leaks]
            for name, leaks in SCENARIOS.items()}


@app.post("/scenario/{name}")
def run_scenario(name: str, user: dict = Depends(require_employee)):
    """EMPLOYEE ONLY (it replaces current leaks, so it could hide a broken pipe).
    Presets: healthy, small_leak, burst_pipe, double_leak, slow_seep."""
    if name not in SCENARIOS:
        raise HTTPException(404, f"Unknown scenario. Valid: {list(SCENARIOS)}")
    network.reset()
    segs = segment_names()
    for seg, rate, pos in SCENARIOS[name]:
        network.inject(segs.index(seg), rate, pos)
    tick()
    return {"status": f"scenario '{name}' applied", "leaks": active_leaks()}


@app.post("/repair/{segment}")
def repair_pipe(segment: str, user: dict = Depends(require_employee),
                note: Optional[RepairNote] = None):
    """EMPLOYEE ONLY: fix the leak in a segment and log who did it.
    The body is optional: {"description": "..."} adds a note to the log."""
    segs = segment_names()
    if segment not in segs:
        raise HTTPException(400, f"Unknown segment '{segment}'. Valid: {segs}")
    leak = network.repair(segs.index(segment))
    if leak is None:
        raise HTTPException(404, f"No active leak in {segment}")
    description = clean_description(note.description if note else None)
    store.add_repair(segment, leak["rate"], leak["x_m"], user["name"], description)
    tick()
    return {"status": "pipe repaired", "segment": segment, "repaired_by": user["name"],
            "leak_rate": leak["rate"], "position_m": leak["x_m"], "description": description}


@app.get("/repairs")
def repair_log(limit: int = Query(50, ge=1, le=500),
               q: Optional[str] = Query(None, max_length=100,
                                        description="Search words (segment, employee, description, date)")):
    """Repair history (both roles can view it). Add ?q=word to search it."""
    return store.repairs(limit, q)


@app.post("/reset")
def reset(user: dict = Depends(require_employee)):
    """EMPLOYEE ONLY: return the network to a healthy state (history is kept)."""
    network.reset()
    tick()
    return {"status": "network reset to healthy condition"}


@app.post("/history/clear")
def clear_history():
    store.clear()
    return {"status": "history cleared"}


@app.post("/noise/{enabled}")
def set_noise(enabled: bool):
    """Turn sensor noise on/off (off gives clean demo numbers)."""
    network.noise_enabled = enabled
    tick()
    return {"noise_enabled": enabled}
