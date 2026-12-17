from __future__ import annotations

import json
import math
import time
from typing import Any, Dict, List, Optional, Tuple

from database import append_audit_log, execute_write, fetch_all, fetch_one

HYSTERESIS_WINDOW_SEC = 45.0
DEFAULT_HOLD_DURATION_SEC = 600.0  # 10 minutes soft hold
W1_ETA = 0.45
W2_O2 = 0.35
W3_TTL = 0.20


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    dlat = math.radians(lat2 - lat1)
    dlon = math.radians(lon2 - lon1)
    a = (
        math.sin(dlat / 2) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(dlon / 2) ** 2
    )
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def estimate_eta_min(lat1: float, lon1: float, lat2: float, lon2: float) -> int:
    dist_km = _haversine_km(lat1, lon1, lat2, lon2)
    # Urban Chennai emergency corridor average ~30 km/h -> 2 min/km, min 4 min
    return max(4, int(round(dist_km * 2.0)))


def evaluate_hospital_for_ambulance(
    hosp: Dict[str, Any],
    amb_lat: float,
    amb_lon: float,
    blood_group: str,
    scheme: str,
    specialist_needed: str,
    now: Optional[float] = None,
) -> Dict[str, Any]:
    now = now or time.time()
    ttl_sec = int(hosp.get("ttl_sec") or 15)
    sensor_ts = float(hosp.get("sensor_ts") or 0.0)
    age_sec = max(0.0, now - sensor_ts)
    is_stale = age_sec > ttl_sec

    icu_sensor = int(hosp.get("icu_free_sensor") or 0)
    icu_staff = int(hosp.get("icu_free_staff") or 0)
    staff_mismatch = (not is_stale) and (icu_sensor != icu_staff)
    effective_icu = icu_staff if is_stale else icu_sensor

    o2_pct = float(hosp.get("o2_pct") or 0.0)
    schemes = json.loads(hosp.get("schemes_json") or "[]")
    blood_stock = json.loads(hosp.get("blood_stock_json") or "{}")
    specialist_on_call = str(hosp.get("specialist_on_call") or "")

    # 1. ICU Bed Capacity (> 0) and no unresolved sensor-staff mismatch
    icu_pass = effective_icu > 0 and not staff_mismatch
    icu_note = f"{effective_icu} open" + (" (STALE fallback)" if is_stale else "")
    if staff_mismatch:
        icu_note = f"MISMATCH (Sensor:{icu_sensor} vs Staff:{icu_staff})"

    # 2. HX711 O2 Level >= 80%
    o2_pass = o2_pct >= 80.0

    # 3. Blood Stock (> 0 unless blood_group == "UNKNOWN")
    bg_norm = (blood_group or "UNKNOWN").strip()
    if bg_norm.upper() == "UNKNOWN":
        blood_pass = True
        blood_status = "RELAXED"
        blood_note = "UNKNOWN group — cross-match on arrival"
        crossmatch_required = True
    else:
        units = int(blood_stock.get(bg_norm, 0))
        blood_pass = units > 0
        blood_status = "PASS" if blood_pass else "FAIL"
        blood_note = f"{bg_norm}: {units}u"
        crossmatch_required = False

    # 4. Specialist On-Call
    spec_needed = (specialist_needed or "Trauma").strip().lower()
    spec_pass = spec_needed in specialist_on_call.lower()

    # 5. Accepted Insurance Scheme (CMCHIS / PM-JAY / NK-48 / SELF-PAY)
    scheme_norm = (scheme or "CMCHIS").strip().upper()
    if scheme_norm == "SELF-PAY":
        scheme_pass = True
    else:
        scheme_pass = any(s.upper() == scheme_norm for s in schemes)

    all_pass = icu_pass and o2_pass and blood_pass and spec_pass and scheme_pass
    eta_min = estimate_eta_min(amb_lat, amb_lon, float(hosp["lat"]), float(hosp["lon"]))

    # Weighted Scoring: Score = w1 * (1 / ETA) + w2 * O2_margin + w3 * TTL_confidence
    inv_eta_norm = min(1.0, 6.0 / max(eta_min, 1))
    o2_margin_norm = max(0.0, min(1.0, (o2_pct - 75.0) / 25.0))
    ttl_confidence = 0.40 if is_stale else 1.0
    raw_score = W1_ETA * inv_eta_norm + W2_O2 * o2_margin_norm + W3_TTL * ttl_confidence
    score_100 = int(round(raw_score * 100))

    constraints = [
        {"name": f"1. ICU Bed Capacity ({icu_note})", "status": "PASS" if icu_pass else "FAIL"},
        {"name": f"2. HX711 O2 Level ({o2_pct:.0f}%)", "status": "PASS" if o2_pass else "FAIL"},
        {"name": f"3. Blood Stock ({blood_note})", "status": blood_status},
        {"name": f"4. Specialist ({specialist_on_call})", "status": "PASS" if spec_pass else "FAIL"},
        {"name": f"5. {scheme_norm} Empanelled", "status": "PASS" if scheme_pass else "FAIL"},
    ]

    fail_reasons: List[str] = []
    if not icu_pass:
        fail_reasons.append("Sensor/Staff mismatch" if staff_mismatch else "No free ICU beds")
    if not o2_pass:
        fail_reasons.append(f"O2 below 80% ({o2_pct:.0f}%)")
    if not blood_pass:
        fail_reasons.append(f"No {bg_norm} blood stock")
    if not spec_pass:
        fail_reasons.append(f"No {specialist_needed} specialist")
    if not scheme_pass:
        fail_reasons.append(f"{scheme_norm} not empanelled")

    return {
        "hospital_id": hosp["id"],
        "short_name": hosp["short_name"],
        "name": hosp["name"],
        "eta_min": eta_min,
        "score": score_100,
        "qualified": all_pass,
        "is_stale": is_stale,
        "age_sec": round(age_sec, 1),
        "ttl_sec": ttl_sec,
        "staff_mismatch": staff_mismatch,
        "effective_icu": effective_icu,
        "o2_pct": o2_pct,
        "crossmatch_required": crossmatch_required,
        "constraints": constraints,
        "fail_reasons": fail_reasons,
    }


def match_and_lock(
    ambulance_id: str,
    triage_level: int = 1,
    blood_group: str = "UNKNOWN",
    scheme: str = "CMCHIS",
    specialist_needed: str = "Trauma",
    lat: float = 13.0067,
    lon: float = 80.2206,
    exclude_hospital_ids: Optional[List[str]] = None,
) -> Dict[str, Any]:
    now = time.time()
    exclude = set(exclude_hospital_ids or [])
    hospitals = fetch_all("SELECT * FROM hospitals")

    evaluations: List[Dict[str, Any]] = []
    for h in hospitals:
        if h["id"] in exclude:
            continue
        ev = evaluate_hospital_for_ambulance(
            h, lat, lon, blood_group, scheme, specialist_needed, now=now
        )
        evaluations.append(ev)

    qualified = [e for e in evaluations if e["qualified"]]
    qualified.sort(key=lambda x: x["score"], reverse=True)
    rejected = [e for e in evaluations if not e["qualified"]]

    # Log rejected candidates for explainability
    for r in rejected:
        if r["hospital_id"] == "PRIV_X":
            append_audit_log(
                event_type="BYPASSED",
                reason=f"{r['short_name']} rejected: {', '.join(r['fail_reasons'])}.",
                category="hold",
                hospital_id=r["hospital_id"],
                actor="Match-Solver",
                to_amb=ambulance_id,
            )

    chosen: Optional[Dict[str, Any]] = qualified[0] if qualified else None
    preempted_info: Optional[Dict[str, Any]] = None

    # Triage-1 Preemption: if no qualified hospital has free beds, check if Triage 1 can preempt a Triage 2 hold
    if not chosen and triage_level == 1:
        t2_holds = fetch_all(
            """
            SELECT bh.*, h.short_name
            FROM bed_holds bh
            JOIN hospitals h ON h.id = bh.hospital_id
            WHERE bh.status = 'ACTIVE' AND bh.triage_level > 1
            ORDER BY bh.created_at DESC
            """
        )
        for h_hold in t2_holds:
            if h_hold["hospital_id"] in exclude:
                continue
            hosp_row = fetch_one("SELECT * FROM hospitals WHERE id = ?", (h_hold["hospital_id"],))
            if not hosp_row:
                continue
            # Temporarily treat as +1 bed available if preempted
            hosp_copy = dict(hosp_row)
            hosp_copy["icu_free_sensor"] = int(hosp_copy["icu_free_sensor"]) + 1
            hosp_copy["icu_free_staff"] = int(hosp_copy["icu_free_staff"]) + 1
            ev = evaluate_hospital_for_ambulance(
                hosp_copy, lat, lon, blood_group, scheme, specialist_needed, now=now
            )
            if ev["qualified"]:
                execute_write(
                    "UPDATE bed_holds SET status = 'PREEMPTED' WHERE hold_id = ?",
                    (h_hold["hold_id"],),
                )
                execute_write(
                    "UPDATE ambulances SET status = 'PREEMPTED_REROUTE' WHERE id = ?",
                    (h_hold["ambulance_id"],),
                )
                append_audit_log(
                    event_type="PREEMPT",
                    reason=(
                        f"Triage 1 ({ambulance_id}) preempted {h_hold['hold_id']} "
                        f"({h_hold['ambulance_id']}) at {h_hold['short_name']}."
                    ),
                    category="hold",
                    hold_id=h_hold["hold_id"],
                    hospital_id=h_hold["hospital_id"],
                    actor="Preemption-Engine",
                    from_amb=h_hold["ambulance_id"],
                    to_amb=ambulance_id,
                )
                preempted_info = h_hold
                chosen = ev
                break

    if not chosen:
        append_audit_log(
            event_type="NO_MATCH",
            reason=f"Zero qualifying hospitals for {ambulance_id}; manual dispatcher override required.",
            category="hold",
            actor="Match-Solver",
            to_amb=ambulance_id,
        )
        return {
            "matched": False,
            "manual_override_required": True,
            "selected": None,
            "rejected": rejected,
            "hold_id": None,
            "preempted": preempted_info,
        }

    # Create or update soft bed hold
    hold_id = f"HOLD-{int(now) % 900 + 100}"
    expires_at = now + DEFAULT_HOLD_DURATION_SEC
    execute_write(
        "UPDATE bed_holds SET status = 'RELEASED' WHERE ambulance_id = ? AND status = 'ACTIVE'",
        (ambulance_id,),
    )
    execute_write(
        """
        INSERT OR REPLACE INTO bed_holds (hold_id, hospital_id, ambulance_id, triage_level, expires_at, status, created_at)
        VALUES (?, ?, ?, ?, ?, 'ACTIVE', ?)
        """,
        (hold_id, chosen["hospital_id"], ambulance_id, triage_level, expires_at, now),
    )

    execute_write(
        """
        UPDATE ambulances
        SET triage_level = ?, blood_group = ?, scheme = ?, specialist_needed = ?,
            lat = ?, lon = ?, target_hospital_id = ?, hold_id = ?, eta_min = ?,
            status = 'CORRIDOR_ACTIVE', updated_at = ?
        WHERE id = ?
        """,
        (
            triage_level,
            blood_group,
            scheme,
            specialist_needed,
            lat,
            lon,
            chosen["hospital_id"],
            hold_id,
            chosen["eta_min"],
            now,
            ambulance_id,
        ),
    )

    crossmatch_msg = " [FLAG: Cross-match on arrival — UNKNOWN blood]" if chosen["crossmatch_required"] else ""
    append_audit_log(
        event_type="LOCK",
        reason=(
            f"Triage {triage_level} soft lock {hold_id} at {chosen['short_name']} "
            f"(Score {chosen['score']}/100, ETA {chosen['eta_min']} min).{crossmatch_msg}"
        ),
        category="hold",
        hold_id=hold_id,
        hospital_id=chosen["hospital_id"],
        actor="Match-Solver",
        to_amb=ambulance_id,
    )

    return {
        "matched": True,
        "manual_override_required": False,
        "selected": chosen,
        "rejected": rejected,
        "hold_id": hold_id,
        "preempted": preempted_info,
    }


def check_hysteresis_and_reroute(
    ambulance_id: str,
    force_reason: Optional[str] = None,
    exclude_hospital_id: Optional[str] = None,
) -> Dict[str, Any]:
    now = time.time()
    amb = fetch_one("SELECT * FROM ambulances WHERE id = ?", (ambulance_id,))
    if not amb or not amb.get("target_hospital_id"):
        return {"rerouted": False, "reason": "No active target"}

    current_hosp = fetch_one("SELECT * FROM hospitals WHERE id = ?", (amb["target_hospital_id"],))
    if not current_hosp:
        return {"rerouted": False, "reason": "Target hospital not found"}

    ev = evaluate_hospital_for_ambulance(
        current_hosp,
        float(amb["lat"]),
        float(amb["lon"]),
        amb["blood_group"],
        amb["scheme"],
        amb["specialist_needed"],
        now=now,
    )

    hold = fetch_one("SELECT * FROM bed_holds WHERE hold_id = ?", (amb.get("hold_id"),))
    hold_age = (now - float(hold["created_at"])) if hold else 999.0

    # Hysteresis: only break an active lock if hard filter fails or forced (road blocked / preemption)
    if ev["qualified"] and not force_reason:
        if hold_age < HYSTERESIS_WINDOW_SEC:
            return {
                "rerouted": False,
                "hysteresis_held": True,
                "reason": f"Hysteresis 45s lock active at {current_hosp['short_name']}",
            }
        return {"rerouted": False, "hysteresis_held": False, "reason": "Current target still qualified"}

    reason_text = force_reason or "; ".join(ev["fail_reasons"]) or "Hard filter failure"
    if amb.get("hold_id"):
        execute_write(
            "UPDATE bed_holds SET status = 'RELEASE_HARD_FAIL' WHERE hold_id = ?",
            (amb["hold_id"],),
        )
        append_audit_log(
            event_type="RELEASE_HARD_FAIL",
            reason=f"Released {amb['hold_id']} at {current_hosp['short_name']}: {reason_text}.",
            category="corridor",
            hold_id=amb["hold_id"],
            hospital_id=current_hosp["id"],
            actor="Hysteresis-Engine",
            from_amb=ambulance_id,
        )

    excludes = [current_hosp["id"]]
    if exclude_hospital_id and exclude_hospital_id not in excludes:
        excludes.append(exclude_hospital_id)

    res = match_and_lock(
        ambulance_id=ambulance_id,
        triage_level=int(amb["triage_level"]),
        blood_group=amb["blood_group"],
        scheme=amb["scheme"],
        specialist_needed=amb["specialist_needed"],
        lat=float(amb["lat"]),
        lon=float(amb["lon"]),
        exclude_hospital_ids=excludes,
    )
    if res["matched"] and res["selected"]:
        execute_write(
            "UPDATE ambulances SET status = 'REROUTED' WHERE id = ?",
            (ambulance_id,),
        )
        append_audit_log(
            event_type="REROUTED",
            reason=(
                f"{ambulance_id} rerouted {current_hosp['short_name']} -> "
                f"{res['selected']['short_name']} ({reason_text})."
            ),
            category="corridor",
            hold_id=res["hold_id"],
            hospital_id=res["selected"]["hospital_id"],
            actor="Hysteresis-Engine",
            to_amb=ambulance_id,
        )
    return {
        "rerouted": True,
        "previous_hospital": current_hosp["id"],
        "reason": reason_text,
        "match_result": res,
    }
