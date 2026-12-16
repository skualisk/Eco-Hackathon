"""Extra endpoints for the dashboard. main.py is used as it is.

Run:  uvicorn dashboard_api:app --port 8000
"""
import threading
import time
from typing import Optional

from fastapi import Depends, HTTPException, Query

import main
from auth import require_employee
from main import app, now_iso

POSSIBLE_FLOW = 1.0   # L/min above normal loss = "might have" (sensor noise is +/-0.4)
SETTLE_TICKS = 3      # ticks needed before a status is lowered or a repair judged
RANK = {"ok": 0, "suspect": 1, "leak": 2}
LEVEL_WORDS = {"leak": "leak detected", "suspect": "possible leak"}  # as the app words them


class Tracker:
    """Remembers what main.py does not: detection times, repairs, water saved."""

    def __init__(self):
        self.lock = threading.Lock()
        self.status = ["ok"] * main.N_SEG
        self.lower = [0] * main.N_SEG
        self.open = {}          # segment index -> event
        self.events = []
        self.repairs = []       # (L/min stopped, time the repair was verified)
        self.lost_litres = 0.0
        self.last = None

    def raw_status(self, i, readings, analysis):
        name = main.segment_names()[i]
        excess = (readings[i]["flow"] - readings[i + 1]["flow"]
                  - main.DEMAND_LOSS_PER_M * main.SEG_LEN_M)
        found = next((s for s in analysis["all_leaks"] if s["location"] == name), None)
        ml = analysis["ml"]
        if found:
            return "leak", excess, found
        if excess > POSSIBLE_FLOW or (ml.get("anomaly") and
                                      ml.get("suspected_segment") == name):
            return "suspect", excess, None
        return "ok", excess, None

    def update(self, readings, analysis):
        with self.lock:
            now = time.time()
            minutes = 0 if self.last is None else (now - self.last) / 60
            self.last = now
            for i in range(main.N_SEG):
                raw, excess, found = self.raw_status(i, readings, analysis)
                # Raise at once; lower only after it stays low (stops flicker).
                if RANK[raw] >= RANK[self.status[i]]:
                    self.status[i], self.lower[i] = raw, 0
                else:
                    self.lower[i] += 1
                    if self.lower[i] >= SETTLE_TICKS:
                        self.status[i], self.lower[i] = raw, 0
                self._record(i, max(excess, 0.0), found, readings[0]["flow"],
                             minutes, now)

    def _record(self, i, excess, found, q_in, minutes, now):
        status, event = self.status[i], self.open.get(i)
        if status == "ok":
            if event:
                if event["state"] == "verifying":
                    event["state"] = "plugged"
                    self.repairs.append((event["loss_rate"], now))
                else:
                    event["state"] = "cleared"
                event["closed_at"] = now_iso()
                del self.open[i]
            return
        if event is None:
            event = {"id": len(self.events) + 1, "segment": main.segment_names()[i],
                     "detected_at": now_iso(), "confirmed_at": None,
                     "closed_at": None, "state": "open", "level": status,
                     "loss_rate": 0.0, "wait": 0, "repaired_by": None,
                     "description": None}
            self.open[i] = event
            self.events.append(event)
        if event["state"] == "verifying":
            event["wait"] += 1
            if event["wait"] > SETTLE_TICKS:  # still leaking: repair failed
                event["state"] = "open"
                event["repaired_by"] = None
                event["description"] = None
            return  # keep the pre-repair loss rate for the savings figure
        if excess > 0:
            event["loss_rate"] = round(excess, 2)
        self.lost_litres += event["loss_rate"] * minutes
        if status == "leak":
            event["level"] = "leak"
            event["confirmed_at"] = event["confirmed_at"] or now_iso()

    def plug(self, i, who=None, description=None):
        with self.lock:
            event = self.open.get(i)
            if event is None or event["state"] == "verifying":
                return False
            event.update(state="verifying", wait=0, repaired_by=who,
                         description=description)
            return True

    def can_plug(self, i):
        with self.lock:
            event = self.open.get(i)
            return event is not None and event["state"] != "verifying"

    @staticmethod
    def _public(event):
        return {k: v for k, v in event.items() if k != "wait"}

    @staticmethod
    def _text(event):
        """Everything a person might type to find this event, lower case."""
        parts = [event["segment"], event["state"], event["level"],
                 LEVEL_WORDS.get(event["level"], ""), event["repaired_by"],
                 event["description"], event["detected_at"]]
        return " ".join(p for p in parts if p).lower()

    def search(self, q, limit=200):
        """Newest first. Every word in `q` must appear somewhere in the event."""
        words = (q or "").lower().split()
        with self.lock:
            hits = [self._public(e) for e in reversed(self.events)
                    if all(w in self._text(e) for w in words)]
        return hits[:limit]

    def state(self, readings, analysis):
        with self.lock:
            names = main.segment_names()
            q_in = readings[0]["flow"]
            found = {s["location"]: s for s in analysis["all_leaks"]}
            segments = []
            for i, name in enumerate(names):
                a, b = readings[i], readings[i + 1]
                status, event = self.status[i], self.open.get(i)
                excess = (a["flow"] - b["flow"]
                          - main.DEMAND_LOSS_PER_M * main.SEG_LEN_M)
                loss = max(excess, 0.0) if status != "ok" else 0.0
                hit = found.get(name, {})
                segments.append({
                    "index": i, "name": name, "status": status,
                    "start_m": a["position_m"], "end_m": b["position_m"],
                    "verifying": bool(event and event["state"] == "verifying"),
                    "loss_rate": round(loss, 2),
                    "pressure_drop": round(a["pressure"] - b["pressure"], 3),
                    "expected_drop": round(main.segment_drop(a["flow"]), 3),
                    "severity": main.severity_for(loss / q_in * 100) if q_in else "none",
                    "confidence": hit.get("confidence"),
                    "estimated_position_m": hit.get("estimated_position_m"),
                    "detected_at": event and event["detected_at"]})
            saved = sum(rate * (time.time() - since) / 60
                        for rate, since in self.repairs)
            events = [self._public(e) for e in reversed(self.events)]
        metrics = analysis["metrics"]
        return {
            "segments": segments,
            "nodes": readings,
            "events": events,
            "message": analysis["message"],
            "health": metrics["network_health"],
            "loss_lpm": metrics["q_leak"],
            "daily_cost_inr": metrics["daily_cost_inr"],
            "saved_litres": round(saved, 1),
            "saved_inr": round(saved / 1000 * main.WATER_COST_INR_PER_KL, 2),
            "lost_litres": round(self.lost_litres, 1),
            "noise": main.network.noise_enabled,
            "health_history": [h["network_health"] for h in main.store.analyses(60)],
        }


tracker = Tracker()
_engine_tick = main.tick


def tracked_tick():
    _engine_tick()
    with main.state_lock:
        readings, analysis = main.latest["readings"], main.latest["analysis"]
    tracker.update(readings, analysis)


main.tick = tracked_tick  # the background loop and every endpoint now use this
_add_repair = main.store.add_repair


def tracked_add_repair(segment, rate, pos, employee, description=None):
    """Runs for every repair, from /repair or /dashboard/plug."""
    _add_repair(segment, rate, pos, employee, description)
    tracker.plug(main.segment_names().index(segment), employee, description)


main.store.add_repair = tracked_add_repair


@app.get("/dashboard/state")
def dashboard_state():
    with main.state_lock:
        readings, analysis = main.latest["readings"], main.latest["analysis"]
    if readings is None:
        raise HTTPException(503, "Still starting up")
    return tracker.state(readings, analysis)


@app.get("/dashboard/events")
def dashboard_events(q: str = Query("", max_length=100),
                     limit: int = Query(200, ge=1, le=1000)):
    """Leak log, newest first. ?q=words keeps events matching every word in the
    zone, status, who repaired it, its description or the detection date."""
    return tracker.search(q, limit)


@app.post("/dashboard/plug/{segment}")
def plug(segment: str, note: Optional[main.RepairNote] = None,
         user: dict = Depends(require_employee)):
    names = main.segment_names()
    if segment not in names:
        raise HTTPException(404, "Unknown segment")
    if not tracker.can_plug(names.index(segment)):
        raise HTTPException(409, "Nothing to plug, or already verifying")
    # logs who did it (and the optional description); readings must confirm it
    main.repair_pipe(segment, user, note)
    return {"status": "verifying"}
