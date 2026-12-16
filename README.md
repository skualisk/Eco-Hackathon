# LeakWatch

## Run (Windows)

Backend:

    cd backend
    py -m pip install -r requirements.txt
    py -m uvicorn dashboard_api:app --port 8000

## Sign in

Set the two passwords before starting the backend (PowerShell):

    $env:LEAK_CORPORATE_PASSWORD = "choose-one"
    $env:LEAK_EMPLOYEE_PASSWORD = "choose-another"

If you skip this, temporary passwords are printed in the backend terminal.

- Corporate: view only.
- Employee: view, plug leaks, use the Demo lab.

Tests: `py -m pip install httpx`, then `py -m unittest` inside `backend`.

Frontend (second terminal):

    cd frontend
    flutter create . --platforms web
    flutter pub get
    flutter run -d chrome

Start `dashboard_api:app`, not `main:app`, or the dashboard gets no data.

## What is whose

- `backend/main.py`: your engine. Only the repair log changed: it now stores an optional
  description (existing databases are upgraded automatically on start) and `/repairs` can search.
- `backend/auth.py`: sign-in and roles that `main.py` imports.
- `backend/dashboard_api.py`: adds `/dashboard/state`, `/dashboard/plug/{segment}` and `/dashboard/events`.
  - Possible leak: more than 1 L/min above normal loss, or the ML flags the
    segment, but your rule does not.
  - Detection times, repairs and water saved live in memory (lost on restart).
  - Water saved = leak rate before plugging x real time since verified.
  - Plugging removes the simulated leak. It does not operate any hardware.
- Health index: your `network_health` (100 - loss percent), for the whole pipe.

## Before deploying

Sign-in is basic: one password per role, sent over plain HTTP, and `main.py`
allows any website to call it. Keep it on localhost (the default above).
The app hides the Demo lab from corporate users, but `main.py` still lets them
call `/inject-leak`, `/noise` and `/history/clear` directly.

## Map

The overview draws the pipe on a map (flutter_map). The browser needs internet
access for the tiles.

By default it uses OpenStreetMap tiles, darkened to match the dashboard. For
CARTO's dark basemap, get a free key at https://carto.com/basemaps/apikey and run:

    flutter run -d chrome --dart-define=CARTO_KEY=your_key

The pipe position is a placeholder: edit `originLat` / `originLng` in
`frontend/lib/pipe_geometry.dart` to put node N1 at your real site. The
route is a gentle S-curve of 1000 m, so "230 m along the pipe" from the engine
lands on the right spot on the map.

## Leak log: search and descriptions

- **Description**: when an employee plugs a leak, a box asks for an optional description (up to 500
  characters, e.g. what was repaired). Leave it empty to skip. It shows in the Leak log and is saved
  with the repair. API: `POST /dashboard/plug/{segment}` (or `/repair/{segment}`) with an optional
  JSON body `{"description": "..."}`. No body still works.
- **Search**: the Leak log has a search box. `GET /dashboard/events?q=valve+asha&limit=200` returns
  matching events, newest first. Every word must appear (any case) in the zone, status
  (open, verifying, plugged, cleared), "leak detected" / "possible leak", who repaired it, the
  description or the detection date (`2026-12-17`). An empty `q` returns everything.
  `GET /repairs?q=...` searches the saved repair history the same way.
- Both roles can search. Only employees can plug leaks, so only they can add descriptions.
