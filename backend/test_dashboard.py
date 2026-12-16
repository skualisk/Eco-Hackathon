"""Run: python -m unittest   (needs: pip install httpx)"""
import os
import tempfile
import unittest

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


if __name__ == "__main__":
    unittest.main()
