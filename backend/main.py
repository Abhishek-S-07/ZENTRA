from __future__ import annotations

import asyncio
import json
import os
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Set

from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from database import (
    append_audit_log,
    execute_write,
    fetch_all,
    fetch_one,
    init_db,
    load_cmchis_csv,
    seed_initial_data,
)
from matcher import (
    check_hysteresis_and_reroute,
    evaluate_hospital_for_ambulance,
    match_and_lock,
)
from mqtt_client import PranaMQTTClient
from mysql_client import check_eligibility, fetch_all_schemes, fetch_hospital_schemes

BASE_DIR = Path(__file__).resolve().parent
ROOT_DIR = BASE_DIR.parent
WEB_DIR = ROOT_DIR / "web_pranagrid"
ROUTES_PATH = BASE_DIR / "routes_cache.json"
SCHEMES_PATH = BASE_DIR / "insurance_schemes.json"

with open(ROUTES_PATH, "r", encoding="utf-8") as f:
    ROUTES_CACHE: Dict[str, Any] = json.load(f)

with open(SCHEMES_PATH, "r", encoding="utf-8") as f:
    INSURANCE_SCHEMES: Dict[str, Any] = json.load(f)

app = FastAPI(title="PranaLink PranaGrid Core API", version="1.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

connected_ws: Set[WebSocket] = set()
mqtt_client: Optional[PranaMQTTClient] = None
_app_event_loop: Optional[asyncio.AbstractEventLoop] = None

demo_state: Dict[str, Any] = {
    "active": False,
    "paused": False,
    "step": 0,
    "phase": "IDLE",
    "rerouted": False,
}

_scheme_source_cache: Dict[str, Any] = {"data_source": "local_sqlite_csv", "ts": 0.0}


def _get_cached_scheme_source() -> str:
    now = time.time()
    if now - _scheme_source_cache["ts"] > 30.0:
        res = fetch_all_schemes()
        _scheme_source_cache["data_source"] = res.get("data_source", "local_fallback")
        _scheme_source_cache["ts"] = now
    return _scheme_source_cache["data_source"]


def _schedule_state_broadcast() -> None:
    """Schedule an immediate WebSocket update from the MQTT worker thread."""
    loop = _app_event_loop
    if loop and loop.is_running():
        loop.call_soon_threadsafe(lambda: asyncio.create_task(broadcast_state()))


# ---------------- Pydantic Request Models ----------------

class DispatchRequest(BaseModel):
    ambulance_id: str = "108-TN01"
    triage_level: int = 1
    blood_group: str = "UNKNOWN"
    scheme: str = "CMCHIS"
    specialist_needed: str = "Trauma"
    lat: float = 13.0067
    lon: float = 80.2206


class AbhaLookupRequest(BaseModel):
    abha_id: str
    accessor_id: str = "RGGGH-ER-Lead"
    purpose: str = "Emergency Trauma Pre-Auth"


class StaffConfirmRequest(BaseModel):
    icu_free_staff: Optional[int] = None
    confirm_ready: bool = True
    actor: str = "Hospital-Staff"


class BloodConfirmRequest(BaseModel):
    blood_group: str = "O-Neg"
    units: int = 4
    actor: str = "Blood-Bank-Staff"


class TransferRequest(BaseModel):
    from_hospital: str = "KMC"
    to_hospital: str = "RGGGH"
    blood_group: str = "O-Neg"
    units: int = 2


class DonorOptInRequest(BaseModel):
    blood_group: str = "O-Neg"
    sex: str = "M"
    age: int = 26
    last_donated_days: int = 110
    hb_g_dl: float = 13.8
    is_ems_worker: bool = False
    hours_to_shift: int = 48
    zone: str = "Anna University / Guindy"
    radius_km: int = 5
    trigger_alert: bool = False


class RoadBlockedRequest(BaseModel):
    ambulance_id: str = "108-TN01"
    junction_id: str = "J2"
    reason: str = "Road blocked at Teynampet / Gemini Flyover"


class DemoToggleRequest(BaseModel):
    action: str = "toggle"  # "toggle" | "play" | "pause" | "reset"


class SchemeConfirmRequest(BaseModel):
    status: str = "APPROVED"  # "APPROVED" | "FLAGGED" | "PENDING"
    scheme_code: str = "CMCHIS"
    hospital_id: str = "RGGGH"
    notes: str = ""
    staff_actor: str = "ER-Desk-Staff"


class BloodStockUpdateRequest(BaseModel):
    blood_group: str
    units: int


# ---------------- State Builder ----------------

def build_full_state() -> Dict[str, Any]:
    now = time.time()
    hospitals_raw = fetch_all("SELECT * FROM hospitals ORDER BY id")
    hospitals: List[Dict[str, Any]] = []
    for h in hospitals_raw:
        age = max(0.0, now - float(h["sensor_ts"]))
        ttl = int(h["ttl_sec"] or 15)
        is_stale = age > ttl
        hospitals.append(
            {
                "id": h["id"],
                "name": h["name"],
                "short_name": h["short_name"],
                "lat": h["lat"],
                "lon": h["lon"],
                "icu_free_sensor": h["icu_free_sensor"],
                "icu_total": h["icu_total"],
                "icu_free_staff": h["icu_free_staff"],
                "effective_icu": h["icu_free_staff"] if is_stale else h["icu_free_sensor"],
                "o2_pct": h["o2_pct"],
                "bed_proxy": h["bed_proxy"],
                "staff_confirm": h["staff_confirm"],
                "mismatch": bool(h["mismatch"]),
                "dist_cm": h["dist_cm"],
                "last_updated": h["last_updated"],
                "sensor_age_sec": round(age, 1),
                "ttl_sec": ttl,
                "is_stale": is_stale,
                "staff_mismatch": bool(h["staff_mismatch"]),
                "specialist_on_call": h["specialist_on_call"],
                "schemes": json.loads(h["schemes_json"] or "[]"),
                "blood_stock": json.loads(h["blood_stock_json"] or "{}"),
            }
        )

    ambulances = fetch_all("SELECT * FROM ambulances ORDER BY case_id")
    holds_raw = fetch_all("SELECT * FROM bed_holds ORDER BY created_at DESC")
    holds: List[Dict[str, Any]] = []
    for hd in holds_raw:
        rem = max(0, int(round(float(hd["expires_at"]) - now)))
        holds.append({**hd, "remaining_sec": rem})

    audit_log = fetch_all(
        "SELECT * FROM hold_audit_log ORDER BY timestamp DESC, id DESC LIMIT 60"
    )
    blood_transfers = fetch_all("SELECT * FROM blood_transfers ORDER BY created_at DESC")
    donor_counts_raw = fetch_all("SELECT * FROM donor_alert_counts ORDER BY timestamp DESC LIMIT 10")
    donor_counts = [
        {
            **d,
            "below_threshold_groups": json.loads(d.get("below_threshold_groups") or "[]"),
        }
        for d in donor_counts_raw
    ]
    consent_receipts = fetch_all("SELECT * FROM consent_receipts ORDER BY timestamp DESC LIMIT 20")
    scheme_confirmations = fetch_all("SELECT * FROM scheme_confirmations")

    # Determine primary ambulance (108-TN01) and its route + match explanation
    primary_amb = next((a for a in ambulances if a["id"] == "108-TN01"), ambulances[0] if ambulances else None)
    active_route_key = "guindy_to_rgggh"
    if primary_amb and primary_amb.get("target_hospital_id") == "ROYAPETTAH":
        active_route_key = "guindy_to_royapettah"
    elif primary_amb and primary_amb.get("target_hospital_id") == "KMC":
        active_route_key = "guindy_to_kmc"

    active_route = ROUTES_CACHE["routes"].get(active_route_key, ROUTES_CACHE["routes"]["guindy_to_rgggh"])

    match_explanation: Dict[str, Any] = {"selected": None, "rejected": []}
    if primary_amb:
        evals = [
            evaluate_hospital_for_ambulance(
                h_raw,
                float(primary_amb["lat"]),
                float(primary_amb["lon"]),
                primary_amb["blood_group"],
                primary_amb["scheme"],
                primary_amb["specialist_needed"],
                now=now,
            )
            for h_raw in hospitals_raw
        ]
        sel = next((e for e in evals if e["hospital_id"] == primary_amb.get("target_hospital_id")), None)
        rej = [e for e in evals if not e["qualified"]]
        match_explanation = {"selected": sel, "rejected": rej}

    corridor_active = bool(
        primary_amb and primary_amb.get("hold_id") and primary_amb.get("status") in ("CORRIDOR_ACTIVE", "REROUTED", "EN_ROUTE")
    )
    junctions = []
    for j in ROUTES_CACHE.get("junctions", []):
        sig = "GREEN" if corridor_active else "YELLOW"
        if demo_state["rerouted"] and j["id"] in ("J3", "J4"):
            sig = "YELLOW"
        junctions.append({**j, "signal": sig})

    mqtt_ok = bool(mqtt_client and mqtt_client.connected)
    node1_ok = bool(mqtt_client and (now - mqtt_client.last_node1_ts) < 20)
    node2_ok = bool(mqtt_client and (now - mqtt_client.last_node2_ts) < 20)
    node3_ok = bool(mqtt_client and mqtt_client.last_node3_ts > 0 and (now - mqtt_client.last_node3_ts) < 60)

    return {
        "timestamp": now,
        "demo": demo_state,
        "corridor": {
            "state": "ACTIVE" if corridor_active else "STANDBY",
            "route_key": active_route_key,
            "route_label": active_route["label"],
            "polyline": active_route["polyline"],
            "alternate_polyline": ROUTES_CACHE["routes"]["guindy_to_royapettah"]["polyline"],
            "junctions": junctions,
        },
        "hospitals": hospitals,
        "ambulances": ambulances,
        "holds": holds,
        "audit_log": audit_log,
        "blood_transfers": blood_transfers,
        "donor_alert_counts": donor_counts,
        "consent_receipts": consent_receipts,
        "scheme_confirmations": scheme_confirmations,
        "insurance_schemes": INSURANCE_SCHEMES,
        "scheme_data_source": _get_cached_scheme_source(),
        "match_explanation": match_explanation,
        "health": {
            "mqtt_connected": mqtt_ok,
            "node1_online": node1_ok,
            "node2_online": node2_ok,
            "node3_online": node3_ok,
        },
    }


async def broadcast_state() -> None:
    if not connected_ws:
        return
    payload = json.dumps(build_full_state())
    stale: List[WebSocket] = []
    for ws in list(connected_ws):
        try:
            await ws.send_text(payload)
        except Exception:
            stale.append(ws)
    for ws in stale:
        connected_ws.discard(ws)


# ---------------- Lifecycle & Background Tasks ----------------

async def _ws_broadcaster_loop() -> None:
    while True:
        await asyncio.sleep(1.0)
        await broadcast_state()


async def _demo_replay_loop() -> None:
    poly_rgggh = ROUTES_CACHE["routes"]["guindy_to_rgggh"]["polyline"]
    poly_roya = ROUTES_CACHE["routes"]["guindy_to_royapettah"]["polyline"]

    while True:
        await asyncio.sleep(2.0)
        if not demo_state["active"] or demo_state["paused"]:
            continue

        step = demo_state["step"]
        now = time.time()

        if step == 0:
            demo_state["phase"] = "DISPATCHED -> RGGGH"
            execute_write(
                "UPDATE ambulances SET lat = ?, lon = ?, eta_min = ?, hr = ?, spo2 = ?, status = 'CORRIDOR_ACTIVE', updated_at = ? WHERE id = '108-TN01'",
                (poly_rgggh[1][0], poly_rgggh[1][1], 14, 124, 88, now),
            )
            execute_write("UPDATE hospitals SET sensor_ts = ? WHERE id IN ('RGGGH', 'ROYAPETTAH', 'KMC')", (now,))
            append_audit_log("DEMO_STEP", "Demo Mode: 108-TN01 departed Guindy toward RGGGH (Corridor ACTIVE).", category="corridor", hold_id="HOLD-105", hospital_id="RGGGH", actor="Demo-Replay")
        elif step in (1, 2):
            idx = min(len(poly_rgggh) - 1, step * 2 + 1)
            pt = poly_rgggh[idx]
            eta = max(8, 14 - step * 2)
            spo2 = 88 - step * 2
            hr = 124 + step * 4
            execute_write(
                "UPDATE ambulances SET lat = ?, lon = ?, eta_min = ?, hr = ?, spo2 = ?, updated_at = ? WHERE id = '108-TN01'",
                (pt[0], pt[1], eta, hr, spo2, now),
            )
            execute_write("UPDATE hospitals SET sensor_ts = ? WHERE id IN ('RGGGH', 'ROYAPETTAH', 'KMC')", (now,))
        elif step == 3:
            # Simulate O2 drop at RGGGH (< 80%) -> triggers hysteresis reroute to Royapettah
            demo_state["phase"] = "RGGGH O2 DROP -> REROUTE"
            demo_state["rerouted"] = True
            execute_write("UPDATE hospitals SET o2_pct = 76.0, sensor_ts = ? WHERE id = 'RGGGH'", (now,))
            execute_write("UPDATE hospitals SET sensor_ts = ? WHERE id IN ('ROYAPETTAH', 'KMC')", (now,))
            res = check_hysteresis_and_reroute("108-TN01", force_reason="RGGGH HX711 O2 dropped to 76% (< 80% threshold)")
            if res.get("rerouted") and mqtt_client:
                mqtt_client.publish_corridor_cmd("J1", "NORMAL")
        elif step in (4, 5, 6):
            demo_state["phase"] = "REROUTED -> ROYAPETTAH"
            roya_idx = min(len(poly_roya) - 1, step + 1)
            pt = poly_roya[roya_idx]
            eta = max(2, 10 - (step - 3) * 3)
            execute_write(
                "UPDATE ambulances SET lat = ?, lon = ?, eta_min = ?, hr = ?, spo2 = ?, updated_at = ? WHERE id = '108-TN01'",
                (pt[0], pt[1], eta, 130, 85, now),
            )
            execute_write("UPDATE hospitals SET sensor_ts = ? WHERE id IN ('ROYAPETTAH', 'KMC')", (now,))
        elif step == 7:
            demo_state["phase"] = "ARRIVED ROYAPETTAH"
            pt = poly_roya[-1]
            execute_write(
                "UPDATE ambulances SET lat = ?, lon = ?, eta_min = 0, status = 'ARRIVED', updated_at = ? WHERE id = '108-TN01'",
                (pt[0], pt[1], now),
            )
            append_audit_log("ARRIVED", "108-TN01 arrived safely at Govt Royapettah Hospital ER.", category="corridor", hospital_id="ROYAPETTAH", actor="Demo-Replay", to_amb="108-TN01")
        else:
            demo_state["paused"] = True
            demo_state["phase"] = "COMPLETED (Click Reset)"
            await broadcast_state()
            continue

        demo_state["step"] = step + 1
        await broadcast_state()


@app.on_event("startup")
async def on_startup() -> None:
    global mqtt_client, _app_event_loop
    _app_event_loop = asyncio.get_running_loop()
    init_db()
    seed_initial_data(force=False)
    load_cmchis_csv()
    mqtt_client = PranaMQTTClient(on_state_change=_schedule_state_broadcast)
    mqtt_client.start()
    asyncio.create_task(_ws_broadcaster_loop())
    asyncio.create_task(_demo_replay_loop())


@app.on_event("shutdown")
async def on_shutdown() -> None:
    global _app_event_loop
    if mqtt_client:
        mqtt_client.stop()
    _app_event_loop = None


# ---------------- REST Endpoints ----------------

@app.get("/api/health")
def health_check() -> Dict[str, Any]:
    return {"status": "ok", "service": "pranagrid-backend", "time": time.time()}


@app.get("/api/state")
def get_state() -> Dict[str, Any]:
    return build_full_state()


@app.get("/api/insurance-schemes")
def get_insurance_schemes() -> Dict[str, Any]:
    return INSURANCE_SCHEMES


@app.get("/api/schemes")
def api_get_schemes() -> Dict[str, Any]:
    res = fetch_all_schemes()
    _scheme_source_cache["data_source"] = res.get("data_source", "local_fallback")
    _scheme_source_cache["ts"] = time.time()
    return res


@app.get("/api/schemes/eligible")
def api_get_eligible_schemes(
    income_band: Optional[str] = None,
    is_road_accident: bool = False,
    has_card: bool = False,
) -> Dict[str, Any]:
    return check_eligibility(
        income_band=income_band,
        is_road_accident=is_road_accident,
        has_card=has_card,
    )


@app.get("/api/hospitals/{hospital_id}/schemes")
def api_get_hospital_schemes(hospital_id: str) -> Dict[str, Any]:
    return fetch_hospital_schemes(hospital_id)


@app.get("/api/cmchis/hospitals")
def api_get_cmchis_hospitals(
    district: Optional[str] = None,
    specialty: Optional[str] = None,
    pvt_govt: Optional[str] = None,
    limit: int = 100,
) -> Dict[str, Any]:
    clauses: List[str] = []
    params: List[Any] = []
    if district:
        clauses.append("LOWER(district) = LOWER(?)")
        params.append(district.strip())
    if pvt_govt:
        clauses.append("LOWER(pvt_govt) = LOWER(?)")
        params.append(pvt_govt.strip())

    where_sql = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    rows = fetch_all(
        f"SELECT entity_code, hospital_name, address, district, subentities, single_multi, pvt_govt, grade, specialties_json FROM cmchis_hospitals {where_sql}",
        tuple(params),
    )

    spec_filter = specialty.strip().lower() if specialty else None
    results: List[Dict[str, Any]] = []
    for r in rows:
        specs = json.loads(r["specialties_json"] or "[]")
        if spec_filter and spec_filter not in [s.lower() for s in specs]:
            continue
        results.append(
            {
                "entity_code": r["entity_code"],
                "hospital_name": r["hospital_name"],
                "address": r["address"],
                "district": r["district"],
                "subentities": r["subentities"],
                "single_multi": r["single_multi"],
                "pvt_govt": r["pvt_govt"],
                "grade": r["grade"],
                "specialties": specs,
            }
        )
        if len(results) >= limit:
            break

    return {
        "data_source": "local_sqlite_csv",
        "count": len(results),
        "hospitals": results,
    }


@app.post("/api/case/{case_id}/scheme-confirm")
async def api_scheme_confirm(case_id: str, req: SchemeConfirmRequest) -> Dict[str, Any]:
    status_norm = req.status.strip().upper()
    if status_norm not in ("APPROVED", "FLAGGED", "PENDING"):
        raise HTTPException(status_code=400, detail="status must be APPROVED, FLAGGED, or PENDING")

    now = time.time()
    execute_write(
        """
        INSERT INTO scheme_confirmations (case_id, scheme_code, hospital_id, status, notes, staff_actor, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(case_id) DO UPDATE SET
            scheme_code = excluded.scheme_code,
            hospital_id = excluded.hospital_id,
            status = excluded.status,
            notes = excluded.notes,
            staff_actor = excluded.staff_actor,
            updated_at = excluded.updated_at
        """,
        (case_id, req.scheme_code.strip().upper(), req.hospital_id, status_norm, req.notes, req.staff_actor, now),
    )
    append_audit_log(
        event_type="SCHEME_CONFIRM",
        reason=f"Case {case_id} scheme {req.scheme_code} marked {status_norm} at {req.hospital_id}. {req.notes}".strip(),
        category="consent",
        hospital_id=req.hospital_id,
        actor=req.staff_actor,
    )
    await broadcast_state()
    return {
        "case_id": case_id,
        "scheme_code": req.scheme_code.strip().upper(),
        "hospital_id": req.hospital_id,
        "status": status_norm,
        "notes": req.notes,
        "staff_actor": req.staff_actor,
        "updated_at": now,
    }


def _normalize_blood_group(bg: str) -> str:
    b = bg.strip().upper()
    mapping = {
        "O-": "O-Neg",
        "O-NEG": "O-Neg",
        "O+": "O-Pos",
        "O-POS": "O-Pos",
        "A+": "A-Pos",
        "A-POS": "A-Pos",
        "A-": "A-Neg",
        "A-NEG": "A-Neg",
        "B+": "B-Pos",
        "B-POS": "B-Pos",
        "B-": "B-Neg",
        "B-NEG": "B-Neg",
        "AB-": "AB-Neg",
        "AB-NEG": "AB-Neg",
        "AB+": "AB-Pos",
        "AB-POS": "AB-Pos",
    }
    return mapping.get(b, bg.strip())


@app.put("/api/hospital/{hospital_id}/blood-stock")
@app.patch("/api/hospital/{hospital_id}/blood-stock")
async def api_update_blood_stock(hospital_id: str, req: BloodStockUpdateRequest) -> Dict[str, Any]:
    hosp = fetch_one("SELECT * FROM hospitals WHERE id = ?", (hospital_id,))
    if not hosp:
        raise HTTPException(status_code=404, detail="Hospital not found")
    if req.units < 0:
        raise HTTPException(status_code=400, detail="units must be >= 0")

    now = time.time()
    bg_key = _normalize_blood_group(req.blood_group)
    stock = json.loads(hosp["blood_stock_json"] or "{}")
    stock[bg_key] = int(req.units)

    execute_write(
        "UPDATE hospitals SET blood_stock_json = ?, blood_ts = ? WHERE id = ?",
        (json.dumps(stock), now, hospital_id),
    )

    below_groups = sorted([g for g, cnt in stock.items() if int(cnt) <= 2])
    alert_triggered = int(req.units) <= 2

    latest = fetch_one("SELECT * FROM donor_alert_counts ORDER BY timestamp DESC LIMIT 1")
    alerts_sent = int(latest["alerts_sent"]) if latest else 38
    responses = int(latest["responses_count"]) if latest else 6

    if alert_triggered:
        alerts_sent += 8
        execute_write(
            """
            INSERT INTO donor_alert_counts (blood_group, zone, radius_km, below_threshold_groups, alerts_sent, responses_count, timestamp)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (bg_key, hosp["short_name"], 5, json.dumps(below_groups), alerts_sent, responses, now),
        )
        append_audit_log(
            event_type="REPLENISH_ALERT",
            reason=f"{hosp['short_name']} {bg_key} dropped to {req.units}u (<=2u threshold); aggregate replenishment alert updated.",
            category="hold",
            hospital_id=hospital_id,
            actor="Blood-Stock-Monitor",
        )
    else:
        append_audit_log(
            event_type="BLOOD_STOCK_EDIT",
            reason=f"{hosp['short_name']} updated {bg_key} stock to {req.units}u.",
            category="hold",
            hospital_id=hospital_id,
            actor="Blood-Bank-Staff",
        )

    await broadcast_state()
    return {
        "hospital_id": hospital_id,
        "blood_group": bg_key,
        "units": int(req.units),
        "blood_stock": stock,
        "below_threshold_groups": below_groups,
        "alert_triggered": alert_triggered,
    }


@app.post("/api/dispatch")
def api_dispatch(req: DispatchRequest) -> Dict[str, Any]:
    amb = fetch_one("SELECT * FROM ambulances WHERE id = ?", (req.ambulance_id,))
    if not amb:
        execute_write(
            """
            INSERT INTO ambulances (id, case_id, triage_level, hr, spo2, perfusion, blood_group, scheme, specialist_needed, lat, lon, status, updated_at)
            VALUES (?, ?, ?, 118, 90, 1.5, ?, ?, ?, ?, ?, 'DISPATCHED', ?)
            """,
            (req.ambulance_id, f"C-{req.ambulance_id[-2:]}", req.triage_level, req.blood_group, req.scheme, req.specialist_needed, req.lat, req.lon, time.time()),
        )

    res = match_and_lock(
        ambulance_id=req.ambulance_id,
        triage_level=req.triage_level,
        blood_group=req.blood_group,
        scheme=req.scheme,
        specialist_needed=req.specialist_needed,
        lat=req.lat,
        lon=req.lon,
    )

    # Lock-gated Green Corridor: MQTT command fires ONLY after bed lock confirmation
    if res["matched"] and res["hold_id"] and mqtt_client:
        mqtt_client.publish_corridor_cmd("J1", "GREEN", res["hold_id"])

    return res


@app.post("/api/abha/lookup")
def api_abha_lookup(req: AbhaLookupRequest) -> Dict[str, Any]:
    profile = fetch_one("SELECT * FROM abha_mock_profiles WHERE abha_id = ?", (req.abha_id,))
    if not profile:
        raise HTTPException(status_code=404, detail="ABHA ID not found in mock registry")

    now = time.time()
    execute_write(
        """
        INSERT INTO consent_receipts (abha_id, accessor_id, purpose, timestamp, acknowledged)
        VALUES (?, ?, ?, ?, 1)
        """,
        (req.abha_id, req.accessor_id, req.purpose, now),
    )
    append_audit_log(
        event_type="CONSENT",
        reason=f"ABHA lookup & consent receipt issued for {profile['name']} ({profile['scheme']}).",
        category="consent",
        actor=req.accessor_id,
    )
    return {"profile": profile, "consent_acknowledged": True, "timestamp": now}


@app.post("/api/hospital/{hospital_id}/staff-confirm")
def api_staff_confirm(hospital_id: str, req: StaffConfirmRequest) -> Dict[str, Any]:
    hosp = fetch_one("SELECT * FROM hospitals WHERE id = ?", (hospital_id,))
    if not hosp:
        raise HTTPException(status_code=404, detail="Hospital not found")

    now = time.time()
    new_staff_beds = req.icu_free_staff if req.icu_free_staff is not None else int(hosp["icu_free_sensor"])
    mismatch = 1 if int(hosp["icu_free_sensor"]) != int(new_staff_beds) else 0

    execute_write(
        """
        UPDATE hospitals
        SET icu_free_staff = ?, staff_confirmed_at = ?, staff_mismatch = ?
        WHERE id = ?
        """,
        (new_staff_beds, now, mismatch, hospital_id),
    )
    append_audit_log(
        event_type="STAFF_CONFIRM",
        reason=f"{hosp['short_name']} staff confirmed {new_staff_beds} ICU beds ready (mismatch={bool(mismatch)}).",
        category="hold",
        hospital_id=hospital_id,
        actor=req.actor,
    )
    return {"hospital_id": hospital_id, "icu_free_staff": new_staff_beds, "staff_mismatch": bool(mismatch)}


@app.post("/api/hospital/{hospital_id}/blood-confirm")
def api_blood_confirm(hospital_id: str, req: BloodConfirmRequest) -> Dict[str, Any]:
    hosp = fetch_one("SELECT * FROM hospitals WHERE id = ?", (hospital_id,))
    if not hosp:
        raise HTTPException(status_code=404, detail="Hospital not found")

    now = time.time()
    stock = json.loads(hosp["blood_stock_json"] or "{}")
    stock[req.blood_group] = req.units
    execute_write(
        "UPDATE hospitals SET blood_stock_json = ?, blood_ts = ? WHERE id = ?",
        (json.dumps(stock), now, hospital_id),
    )
    append_audit_log(
        event_type="BLOOD_CONFIRM",
        reason=f"{hosp['short_name']} confirmed {req.units} units of {req.blood_group} PRBC staged.",
        category="hold",
        hospital_id=hospital_id,
        actor=req.actor,
    )
    return {"hospital_id": hospital_id, "blood_stock": stock, "blood_ts": now}


@app.post("/api/blood/transfer-request")
def api_blood_transfer_request(req: TransferRequest) -> Dict[str, Any]:
    now = time.time()
    xfer_id = f"XFER-{int(now) % 900 + 100}"
    execute_write(
        """
        INSERT INTO blood_transfers (xfer_id, from_hospital, to_hospital, blood_group, units, eta_min, status, created_at)
        VALUES (?, ?, ?, ?, ?, 12, 'IN_TRANSIT', ?)
        """,
        (xfer_id, req.from_hospital, req.to_hospital, req.blood_group, req.units, now),
    )
    append_audit_log(
        event_type="XFER",
        reason=f"{xfer_id}: {req.units}u {req.blood_group} locked at {req.from_hospital} -> {req.to_hospital} (ETA 12 min).",
        category="hold",
        hospital_id=req.to_hospital,
        actor="Blood-Relay",
    )
    return {"xfer_id": xfer_id, "status": "IN_TRANSIT", "eta_min": 12}


@app.post("/api/donor/opt-in")
def api_donor_opt_in(req: DonorOptInRequest) -> Dict[str, Any]:
    # Enforce eligibility rules without storing any donor identity or GPS
    cooldown_req = 120 if req.sex.upper().startswith("F") else 90
    eligible = True
    reasons: List[str] = []

    if req.age < 18 or req.age > 65:
        eligible = False
        reasons.append("Age must be 18-65")
    if req.last_donated_days < cooldown_req:
        eligible = False
        reasons.append(f"Cooldown {cooldown_req} days not met")
    if req.hb_g_dl < 12.5:
        eligible = False
        reasons.append("Hb < 12.5 g/dL")
    if req.is_ems_worker and req.hours_to_shift < 24:
        eligible = False
        reasons.append("24h pre-shift exclusion for emergency workers")

    now = time.time()
    latest = fetch_one("SELECT * FROM donor_alert_counts ORDER BY timestamp DESC LIMIT 1")
    alerts_sent = int(latest["alerts_sent"]) if latest else 38
    responses = int(latest["responses_count"]) if latest else 6

    if req.trigger_alert:
        alerts_sent += 12
        append_audit_log(
            event_type="REPLENISH_ALERT",
            reason=f"Aggregate replenishment alert broadcast for {req.blood_group} in {req.zone} ({req.radius_km} km, coarse location purged).",
            category="hold",
            actor="Replenishment-Engine",
        )
    elif eligible:
        responses += 1
        append_audit_log(
            event_type="DONOR_OPT_IN",
            reason=f"Eligible anonymous donor response counted for {req.blood_group} in {req.zone} (no PII/GPS stored).",
            category="consent",
            actor="PranaCare-OptIn",
        )

    # Compute below-threshold blood groups across hospitals
    below_groups: Set[str] = set()
    for h in fetch_all("SELECT blood_stock_json FROM hospitals"):
        stock = json.loads(h["blood_stock_json"] or "{}")
        for bg, cnt in stock.items():
            if int(cnt) <= 2:
                below_groups.add(bg)

    execute_write(
        """
        INSERT INTO donor_alert_counts (blood_group, zone, radius_km, below_threshold_groups, alerts_sent, responses_count, timestamp)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        """,
        (req.blood_group, req.zone, req.radius_km, json.dumps(sorted(below_groups)), alerts_sent, responses, now),
    )

    return {
        "eligible": eligible,
        "reasons": reasons,
        "aggregate_counts": {
            "blood_group": req.blood_group,
            "zone": req.zone,
            "below_threshold_groups": sorted(below_groups),
            "alerts_sent": alerts_sent,
            "responses_count": responses,
        },
    }


@app.post("/api/driver/road-blocked")
def api_driver_road_blocked(req: RoadBlockedRequest) -> Dict[str, Any]:
    res = check_hysteresis_and_reroute(req.ambulance_id, force_reason=req.reason)
    if res.get("rerouted") and mqtt_client:
        mqtt_client.publish_corridor_cmd("J1", "NORMAL")
    return res


@app.post("/api/hold/{hold_id}/release")
def api_release_hold(hold_id: str) -> Dict[str, Any]:
    execute_write("UPDATE bed_holds SET status = 'RELEASED' WHERE hold_id = ?", (hold_id,))
    if mqtt_client:
        mqtt_client.publish_corridor_cmd("J1", "NORMAL")
    append_audit_log(
        event_type="RELEASE_MANUAL",
        reason=f"Manual dispatcher release of {hold_id}.",
        category="hold",
        hold_id=hold_id,
        actor="Command-Dispatcher",
    )
    return {"hold_id": hold_id, "status": "RELEASED"}


@app.post("/api/demo/toggle")
def api_demo_toggle(req: DemoToggleRequest) -> Dict[str, Any]:
    act = req.action.lower()
    if act == "reset":
        demo_state["active"] = False
        demo_state["paused"] = False
        demo_state["step"] = 0
        demo_state["phase"] = "IDLE"
        demo_state["rerouted"] = False
        seed_initial_data(force=True)
        append_audit_log("DEMO_RESET", "Demo baseline (Guindy -> RGGGH) restored.", category="corridor", actor="Demo-Replay")
    elif act == "play":
        demo_state["active"] = True
        demo_state["paused"] = False
        if demo_state["phase"].startswith("COMPLETED"):
            demo_state["step"] = 0
            demo_state["rerouted"] = False
            seed_initial_data(force=True)
        demo_state["phase"] = "RUNNING"
    elif act == "pause":
        demo_state["paused"] = True
        demo_state["phase"] = "PAUSED"
    else:
        # toggle
        if not demo_state["active"]:
            demo_state["active"] = True
            demo_state["paused"] = False
            demo_state["phase"] = "RUNNING"
        else:
            demo_state["paused"] = not demo_state["paused"]
            demo_state["phase"] = "PAUSED" if demo_state["paused"] else "RUNNING"

    return {"demo": demo_state}


# ---------------- WebSocket Live Stream ----------------

@app.websocket("/ws/live")
async def ws_live(websocket: WebSocket) -> None:
    await websocket.accept()
    connected_ws.add(websocket)
    try:
        await websocket.send_text(json.dumps(build_full_state()))
        while True:
            # Keep connection open; allow optional ping messages from client
            await websocket.receive_text()
    except WebSocketDisconnect:
        connected_ws.discard(websocket)
    except Exception:
        connected_ws.discard(websocket)


# ---------------- Static Frontend Serving ----------------

@app.get("/")
def serve_index() -> FileResponse:
    return FileResponse(WEB_DIR / "index.html")


if WEB_DIR.exists():
    app.mount("/", StaticFiles(directory=str(WEB_DIR), html=True), name="web_pranagrid")
