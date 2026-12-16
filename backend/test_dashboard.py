"""Run: python -m unittest   (needs: pip install httpx)"""
import os
import sqlite3
import tempfile
import unittest
from contextlib import closing

os.environ["LEAK_DB_PATH"] = os.path.join(tempfile.mkdtemp(), "test.db")
os.environ["LEAK_CORPORATE_PASSWORD"] = "test-corporate"
os.environ["LEAK_EMPLOYEE_PASSWORD"] = "test-employee"

from fastapi.testclient import TestClient  # noqa: E402

import dashboard_api as d  # noqa: E402
import main  # noqa: E402


def run(n=6):
    for _ in range(n):
        main.tick()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        main.ml_model.train()
        cls.client = TestClient(main.app)
        cls.client.headers.update(cls.auth("employee"))

    @staticmethod
    def auth(role):
        r = TestClient(main.app).post("/login", json={
            "role": role, "name": "Asha", "password": f"test-{role}"})
        return {"Authorization": "Bearer " + r.json()["token"]}

    def setUp(self):
        main.network.reset()
        d.tracker.__init__()
        run()

    def segments(self):
        return {s["name"]: s for s in
                self.client.get("/dashboard/state").json()["segments"]}

    def test_healthy_has_no_events(self):
        run(300)
        self.assertEqual(d.tracker.events, [])

    def test_small_leak_is_possible_and_large_is_leak(self):
        main.network.inject(0, 2.0, 0.5)
        main.network.inject(3, 20.0, 0.5)
        run()
        s = self.segments()
        self.assertEqual(s["N1-N2"]["status"], "suspect")
        self.assertEqual(s["N4-N5"]["status"], "leak")
        self.assertEqual(s["N2-N3"]["status"], "ok")
        self.assertIsNotNone(s["N4-N5"]["detected_at"])

    def test_plug_needs_proof_and_saves_water(self):
        self.client.post("/scenario/burst_pipe")
        run()
        url = "/dashboard/plug/N4-N5"
        self.assertEqual(self.client.post(url).status_code, 200)
        self.assertEqual(self.client.post(url).status_code, 409)
        self.assertEqual(d.tracker.repairs, [])
        run()
        self.assertEqual(self.segments()["N4-N5"]["status"], "ok")
        self.assertEqual(d.tracker.events[0]["state"], "plugged")
        self.assertAlmostEqual(d.tracker.repairs[0][0], 35, delta=1)

    def test_failed_repair_reopens(self):
        main.network.inject(2, 20.0, 0.5)
        run()
        d.tracker.plug(2)
        run()
        self.assertEqual(d.tracker.events[0]["state"], "open")
        self.assertEqual(d.tracker.repairs, [])

    def test_login_is_required(self):
        anon = TestClient(main.app)
        self.assertEqual(anon.get("/").status_code, 200)
        self.assertEqual(anon.get("/dashboard/state").status_code, 401)
        self.assertEqual(anon.post("/dashboard/plug/N4-N5").status_code, 401)
        bad = {"role": "employee", "name": "x", "password": "no"}
        self.assertEqual(anon.post("/login", json=bad).status_code, 401)

    def test_corporate_can_view_but_not_repair(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        h = self.auth("corporate")
        self.assertEqual(
            self.client.get("/dashboard/state", headers=h).status_code, 200)
        for url in ("/dashboard/plug/N4-N5", "/repair/N4-N5",
                    "/scenario/healthy", "/reset"):
            self.assertEqual(self.client.post(url, headers=h).status_code, 403, url)
        self.assertIn(3, main.network.leaks)

    def test_both_repair_routes_are_tracked(self):
        for url in ("/dashboard/plug/N4-N5", "/repair/N4-N5"):
            main.network.reset()
            d.tracker.__init__()
            main.network.inject(3, 20.0, 0.5)
            run()
            self.assertEqual(self.client.post(url).status_code, 200)
            run()
            event = d.tracker.events[0]
            self.assertEqual((event["state"], event["repaired_by"]), ("plugged", "Asha"))
            self.assertEqual(len(d.tracker.repairs), 1)
            self.assertEqual(self.client.get("/repairs").json()[0]["employee"], "Asha")

    def test_bad_requests(self):
        self.assertEqual(self.client.post("/dashboard/plug/X").status_code, 404)
        self.assertEqual(
            self.client.post("/dashboard/plug/N1-N2").status_code, 409)

    # ---- description (optional note on a repair) ----
    def plug(self, segment="N4-N5", body=None):
        return self.client.post(f"/dashboard/plug/{segment}", json=body) \
            if body is not None else self.client.post(f"/dashboard/plug/{segment}")

    def test_description_is_optional(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        self.assertEqual(self.plug().status_code, 200)  # no body at all
        self.assertIsNone(d.tracker.events[0]["description"])
        self.assertIsNone(self.client.get("/repairs").json()[0]["description"])

    def test_description_is_saved_trimmed(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        self.assertEqual(self.plug(body={"description": "  Replaced the valve  "}).status_code, 200)
        self.assertEqual(d.tracker.events[0]["description"], "Replaced the valve")
        self.assertEqual(self.client.get("/repairs").json()[0]["description"], "Replaced the valve")
        shown = self.client.get("/dashboard/state").json()["events"][0]
        self.assertEqual(shown["description"], "Replaced the valve")

    def test_blank_description_counts_as_none(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        self.assertEqual(self.plug(body={"description": "   "}).status_code, 200)
        self.assertIsNone(d.tracker.events[0]["description"])

    def test_description_too_long_is_rejected(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        self.assertEqual(self.plug(body={"description": "x" * 501}).status_code, 422)
        self.assertIn(3, main.network.leaks)  # nothing was repaired

    def test_old_repair_route_takes_a_description_too(self):
        main.network.inject(3, 20.0, 0.5)
        run()
        r = self.client.post("/repair/N4-N5", json={"description": "Clamp fitted"})
        self.assertEqual(r.json()["description"], "Clamp fitted")
        self.assertEqual(d.tracker.events[0]["description"], "Clamp fitted")

    def test_failed_repair_drops_the_description(self):
        main.network.inject(2, 20.0, 0.5)
        run()
        d.tracker.plug(2, "Asha", "Tried a patch")
        run()
        self.assertEqual(d.tracker.events[0]["state"], "open")
        self.assertIsNone(d.tracker.events[0]["description"])

    # ---- search ----
    def make_history(self):
        """Event 1: N2-N3 plugged with a note. Event 2: N4-N5 still open."""
        main.network.inject(1, 20.0, 0.5)
        run()
        self.plug("N2-N3", {"description": "Replaced cracked Valve"})
        run()
        main.network.inject(3, 20.0, 0.5)
        run()

    def found(self, q):
        r = self.client.get("/dashboard/events", params={"q": q})
        self.assertEqual(r.status_code, 200)
        return [e["segment"] for e in r.json()]

    def test_search_without_text_returns_everything_newest_first(self):
        self.make_history()
        self.assertEqual(self.found(""), ["N4-N5", "N2-N3"])

    def test_search_matches_zone_status_person_and_description(self):
        self.make_history()
        self.assertEqual(self.found("n4-n5"), ["N4-N5"])
        self.assertEqual(self.found("plugged"), ["N2-N3"])
        self.assertEqual(self.found("open"), ["N4-N5"])
        self.assertEqual(self.found("asha"), ["N2-N3"])
        self.assertEqual(self.found("valve"), ["N2-N3"])  # case-insensitive
        self.assertEqual(self.found("possible"), [])      # both are full leaks
        self.assertEqual(self.found("leak detected"), ["N4-N5", "N2-N3"])

    def test_search_needs_every_word_and_can_find_nothing(self):
        self.make_history()
        self.assertEqual(self.found("cracked valve"), ["N2-N3"])
        self.assertEqual(self.found("cracked n4-n5"), [])
        self.assertEqual(self.found("nothing like this"), [])

    def test_search_respects_limit_and_requires_login(self):
        self.make_history()
        r = self.client.get("/dashboard/events", params={"limit": 1})
        self.assertEqual(len(r.json()), 1)
        self.assertEqual(TestClient(main.app).get("/dashboard/events").status_code, 401)
        corp = self.client.get("/dashboard/events", headers=self.auth("corporate"))
        self.assertEqual(corp.status_code, 200)  # corporate may search

    def test_repairs_search_and_wildcards_are_literal(self):
        main.store._exec("DELETE FROM repairs")  # the test database is shared
        self.make_history()
        got = lambda q: [r["segment"] for r in self.client.get("/repairs", params={"q": q}).json()]
        self.assertEqual(got("valve"), ["N2-N3"])
        self.assertEqual(got("N2-N3 asha"), ["N2-N3"])
        self.assertEqual(got("zzz"), [])
        self.assertEqual(got("%"), [])   # % is not a wildcard
        self.assertEqual(got("_"), [])
        self.assertEqual(len(got("")), 1)

    def test_old_database_gets_the_description_column(self):
        path = os.path.join(tempfile.mkdtemp(), "old.db")
        with closing(sqlite3.connect(path)) as conn:  # the schema from before descriptions
            conn.execute("CREATE TABLE repairs(ts TEXT, segment TEXT, leak_rate REAL, "
                         "position_m REAL, employee TEXT)")
            conn.execute("INSERT INTO repairs VALUES ('2026-01-01', 'N1-N2', 5, 100, 'Ravi')")
            conn.commit()
        store = main.Store(path)
        store.add_repair("N3-N4", 9.0, 500.0, "Asha", "New note")
        rows = store.repairs(10)
        self.assertEqual([(r["employee"], r["description"]) for r in rows],
                         [("Asha", "New note"), ("Ravi", None)])


if __name__ == "__main__":
    unittest.main()
