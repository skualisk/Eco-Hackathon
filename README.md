LeakWatch

LeakWatch works by splitting a long water pipe into sections and comparing the flow and pressure measured at each end of every section. It then, flags if any section has any irregularities as a big loss in pressure would indicate a leak. It tells you *where* the leak is, *which section* needs replacing, and how much water is being lost.

This repository is a working prototype: 
As we do not have access to sensors we have used a Python backend running a simulation of 1 km pipeline, an engine coded in Python to detect leaks in the simulation and a Flutter web dashboard for the frontend.

---

## Table of contents

1. [Problems we are solving](#problems-we-are-solving)
2. [Our approach](#our-approach)
3. [Key features](#key-features)
4. [How the prototype works](#how-the-prototype-works)
5. [Project structure](#project-structure)
6. [Getting started](#getting-started)
7. [Signing in and roles](#signing-in-and-roles)
8. [API overview](#api-overview)
9. [Map setup](#map-setup)
10. [Leak log: search and descriptions](#leak-log-search-and-descriptions)
11. [Future scope](#future-scope)
12. [Known limitations and security notes](#known-limitations-and-security-notes)
13. [AI Usage](#AI-Usage).
14. [References](#References)
---

## Problems we are solving

- **Undetected leakages cause long-term damage.** A slow leak can run for months unnoticed, eroding soil, weakening foundations and roads, and wasting treated water, before it ever shows up on the surface.
- **Maintenance is hard.** Technicians often don't know which part of a long pipe is failing, so they dig in the wrong place or replace far more pipe than necessary, this can lead to disruptions in traffic, water supply and also irritates the public
- **High Non-Revenue Water (NRW).** A large share of the water utilities is never billed, because of leaks, illegal connections and metering errors.
  Reference: [ISUW 2022 Technical Paper Compendium (p. 141)](https://isuw.in/public/uploads/images/ISUW%202022%20Technical%20Paper%20Compendium_Final%20%281%29.pdf#page=141)
- **Threats to the public.** Ageing pipes that burst without warning put people at risk.
  Example: in **Guwahati, India (May 2023)**, a water supply main-line pipe burst caused a massive gush of water that killed one woman and injured around 30 people. Thus, they pose a threat to the public and also to the technicians sent to fix them

## Our approach

We use the **Pressure difference and continuity equation** to find leaks:
continuity equation for flow in a pipe:

A1 · v1 = A2 · v2        (volumetric flow  Q = A · v)
```

As stated previously, a substantial change in pressure is a valid reason to believe there is a leak

In a healthy, sealed section, the flow entering at one end equals the flow leaving at the other, apart from normal customer demand. Pressure falls in a predictable way along the pipe because of friction. By measuring **pressure and flow** at each section we can:

1. Divide a long pipe into multiple sections between sensor nodes.
2. Compare the pressure drop across it and also compare the flow in and flow out.
3. Flag any section whose loss is more than normal demand and friction can explain.

To apply this to a real network, all we need is the **volume / radius (cross-section) of each installed pipe**, so that expected velocity, friction and demand can be modelled for every section.

## Key features

| Feature | Status in this prototype |
|---|---|
| Detect where there is a leak | Implemented: flow + pressure comparison per section |
| Pinpoint the exact section that needs replacing | Implemented: section ID plus estimated distance in metres from the reservoir, shown on a map |
| See how efficiently water is being distributed | Implemented: network health index, loss percentage, daily loss in kL|
| Machine-learning cross-check | Implemented: Isolation Forest flags anomalous sections and reports whether it agrees with the rule-based result |
| Role-based sign-in (corporate / employee) | Implemented |
| Leak log with search and repair notes | Implemented |
| Maintenance actions that update the dashboard live | Partly implemented: employees can mark leaks as plugged from the dashboard, and the status updates dynamically (detected, verifying, plugged, cleared). A standalone mobile worker app is planned. |
| Weekly report | Planned|

## How the prototype works

The backend simulates a **1000 m pipe with six sensor nodes (N1 to N6), 200 m apart**, ticking every 2 seconds with demand swings and sensor noise. Each node reports flow (L/min) and pressure (bar).

**Rule-based detection.** For each section the engine computes:

- *Flow loss* = Q(i) − Q(i+1), minus the normal demand for that section
- *Pressure drop* = P(i) − P(i+1), compared with the drop a healthy section would show for that flow

A section is flagged when **both** the excess flow loss and the excess pressure drop pass their thresholds (3 L/min and 0.05 bar by default) [this is set by isolated forest, however the actual values would differ if an actual dataset was fed] .

**Localisation inside a section.** A leak nearer the downstream end keeps flow, and therefore friction, higher over a longer stretch. The engine searches for the leak position whose predicted pressure drop best matches the measured one, and reports it as metres from the reservoir.

**Severity and cost.** Loss as a share of inflow is classed as minor (<5 %), moderate (<15 %) or critical, and converted to litres, kilolitres and rupees per day.

**ML detection.** An Isolation Forest, trained on simulated healthy readings, scores each snapshot. The dashboard flags a section as a *possible leak* when the model flags it but the rule does not (more than 1 L/min above normal loss).

**Presets.** The Demo lab can inject `small_leak`, `burst_pipe`, `double_leak` and `slow_seep` scenarios, or reset to `healthy`. This is done so as to simulate a leak and demonstrate hoe the employee web app can fix the leak.

## Project structure

```
leakwatch_v8/
├── README.md
├── backend/
│   ├── main.py             Detection engine, digital twin, ML model, SQLite history, core API
│   ├── dashboard_api.py    Dashboard endpoints (state, plug, events); run this one
│   ├── auth.py             Sign-in and roles (default password for employee: employee123 and for corporate is corporate123
│   ├── test_dashboard.py   Backend tests
│   ├── requirements.txt
│   └── leak_history.db     SQLite history (created/updated automatically)
└── frontend/
    ├── pubspec.yaml
    ├── web/                Web shell, icons, manifest
    └── lib/
        ├── main.dart            App entry and navigation
        ├── api.dart             Backend client
        ├── models.dart          Data models
        ├── theme.dart           Theme
        ├── widgets.dart         Shared widgets
        ├── charts.dart          Charts
        ├── map_pipe.dart        Pipe drawn on a map (flutter_map)
        ├── pipe_geometry.dart   Pipe route and map coordinates
        └── screens/
            ├── login.dart
            ├── overview.dart
            ├── segment_detail.dart
            ├── leak_log.dart
            └── demo_lab.dart
```

## Getting started

**Requirements:** Python 3.10+, Flutter SDK (3.x, Dart 3), Chrome.

### 1. Backend (Windows)

```powershell
cd backend (filepath to backend)
py -m pip install -r requirements.txt
py -m uvicorn dashboard_api:app --port 8000
```

Start `dashboard_api:app`, **not** `main:app`, or the dashboard gets no data. Interactive API docs are at <http://localhost:8000/docs>.

On macOS or Linux, use `python3` in place of `py`.

### 2. Frontend (second terminal)

```powershell
cd frontend (file path to frontend)
flutter create . --platforms web
flutter pub get
flutter run -d chrome
```

### 3. Tests

```powershell
cd backend
py -m pip install httpx
py -m unittest
```

## Signing in and roles

Set the two passwords before starting the backend (PowerShell):

```powershell
$env:LEAK_CORPORATE_PASSWORD = "choose-one"
$env:LEAK_EMPLOYEE_PASSWORD  = "choose-another"
```

If you skip this, temporary passwords are printed in the backend terminal.

| Role | Can do |
|---|---|
| **Corporate** | View everything (read-only) |
| **Employee** | View everything, plug leaks, add repair notes, use the Demo lab |

## API overview

| Endpoint | Purpose |
|---|---|
| `GET /dashboard/state` | Full dashboard snapshot |
| `GET /dashboard/events?q=...&limit=...` | Leak events, newest first, searchable |
| `POST /dashboard/plug/{segment}` | Plug a leak (employee only), optional `{"description": "..."}` |
| `GET /leak` | Latest leak analysis (rule-based + ML + metrics) |
| `GET /nodes` | Latest flow and pressure at every node |
| `GET /history`, `GET /history/node/{node}` | Trend data |
| `GET /profile` | True flow and pressure along the pipe |
| `GET /evaluate` | Compare detection against simulated ground truth |
| `GET /repairs?q=...` | Saved repair history |
| `POST /scenario/{name}`, `POST /reset` | Demo scenarios (employee only) |

## Map setup

The overview draws the pipe on a map using `flutter_map`. The browser needs internet access to load tiles.

By default it uses OpenStreetMap tiles, darkened to match the dashboard. To use CARTO's dark basemap, get a free key at <https://carto.com/basemaps/apikey> and run:

```powershell
flutter run -d chrome --dart-define=CARTO_KEY=your_key
```

The pipe position is a placeholder. Edit `originLat` / `originLng` in `frontend/lib/pipe_geometry.dart` to put node N1 at your real site. The route is a gentle S-curve of 1000 m, so "230 m along the pipe" from the engine lands on the right spot on the map.

## Leak log: search and descriptions

- **Description:** when an employee plugs a leak, a box asks for an optional description (up to 500 characters, for example what was repaired). Leave it empty to skip. It shows in the Leak log and is saved with the repair.
- **Search:** the Leak log has a search box. Every word must appear (any case) in the zone, status (open, verifying, plugged, cleared), "leak detected" / "possible leak", who repaired it, the description, or the detection date (`2026-12-17`). An empty query returns everything.
- Both roles can search. Only employees can plug leaks, so only they can add descriptions.

Detection times, repairs and water saved on the dashboard live in memory and are lost on restart. The repair history itself is stored in SQLite. Water saved is the leak rate before plugging multiplied by the real time since the repair was verified. Plugging removes the *simulated* leak; it does not operate any hardware.

## Future scope

- **Finding illegal connections.** Not all NRW is caused by leaks. Unexplained, persistent demand within a section can point to unauthorised tapping.
- **Sensor fault detection.** Tell a failing or drifting sensor apart from a real leak, to cut false alarms.
- **Predictive maintenance.** Use pressure, flow and repair history to estimate which sections are likely to fail next, and schedule work before they do.
- **Pipe installation module.** Capture each pipe's radius, length and location at installation time, which is exactly the data the flow model needs.
- **Weekly report** generation, and a dedicated **worker maintenance app** that dynamically updates leaks as they are fixed in the field.
- Connecting to real sensors in place of the simulator.

## Known limitations and security notes

- This is a **prototype running on simulated data**. The network is a fixed 1 km, six-node pipe; thresholds are tuned for that simulation, not for a live network.
- Sign-in is basic: one password per role, sent over plain HTTP, and `main.py` allows any website to call it. **Keep it on localhost.**
- The app hides the Demo lab from corporate users, but `main.py` still lets them call `/inject-leak`, `/noise` and `/history/clear` directly.

## AI Usage

- AI was used in the making of this project. models used were: Sonnet 5.5, GPT-6 and GPT-6.2 Sol (through Copilot)
- **GPT-6 and GPT-6.2 Sol** were used in the initial phases for research. The project originally started by assuming lasers would pass through pipes and use a deviation in the laser's path that there was turbulent flow/ a leak. However, through research with these models, we found the shortcomings of this approach and moved our approach to the sensor and section way mentioned earlier.
- **Sonnet 5.5** was used for syntax queries and for assistance with writing the flutter dashboard

##References
For the Pitch:
-Slide 8:
   • Amar Ujala. (n.d.). [Article title needed]. [Link needed]
• Coastal Digest. (2026, November 24). Highway clearance delays Rs 780-cr drinking water project in Dakshina Kannada. https://coastaldigest.com/highway-clearance-delays-rs-780-cr-drinking-water-project-in-dakshina-kannada/
• Free Press Journal. (2025, September 24). Mumbai news: 12 days after water pipeline burst, Mantralaya road remains closed for traffic movement. https://www.freepressjournal.in/mumbai/mumbai-news-12-days-after-water-pipeline-burst-mantralaya-road-remains-closed-for-traffic-movement
• Free Press Journal. (2026). Mumbai traffic alert: Andheri East road beneath Vijaynagar Bridge to remain closed for over six months; check diversions. https://www.freepressjournal.in/mumbai/mumbai-traffic-alert-andheri-east-road-beneath-vijaynagar-bridge-to-remain-closed-for-over-six-months-check-diversions

-code:

A. Hydraulic Modelling and Water Distribution Systems

1. U.S. Environmental Protection Agency (2020). EPANET 2.2 User Manual.

2. Machine learning model and strategy for fast and accurate detection of leaks in water supply network. (2021). Journal of Infrastructure Preservation and Resilience.

B. Machine Learning and Anomaly Detection

3. Liu, F. T., Ting, K. M., & Zhou, Z.-H. (2008). Isolation Forest. 2008 Eighth IEEE International Conference on Data Mining, 413–422.

4. Liu, F. T., Ting, K. M., & Zhou, Z.-H. (2012). Isolation-based anomaly detection. ACM Transactions on Knowledge Discovery from Data, 6(1).

5. Scikit-learn Developers. IsolationForest Documentation. https://scikit-learn.org/stable/modules/generated/sklearn.ensemble.IsolationForest.html

C. Software Development and Implementation

6. FastAPI Developers. FastAPI Documentation. https://fastapi.tiangolo.com/

7. Flutter Developers. Flutter Documentation. https://docs.flutter.dev/

8. SQLite Developers. SQLite Documentation. https://www.sqlite.org/docs.html
