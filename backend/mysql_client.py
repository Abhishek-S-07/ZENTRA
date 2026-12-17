from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, List, Optional

from database import fetch_all, fetch_one

LOCAL_SCHEMES_PATH = Path(__file__).resolve().parent / "insurance_schemes.json"


def _load_local_schemes_json() -> Dict[str, Any]:
    with open(LOCAL_SCHEMES_PATH, "r", encoding="utf-8") as f:
        return json.load(f)


def fetch_all_schemes() -> Dict[str, Any]:
    """Return all schemes locally from insurance_schemes.json + SQLite CMCHIS count (no MySQL required)."""
    local_data = _load_local_schemes_json()
    cmchis_row = fetch_one("SELECT COUNT(*) AS cnt FROM cmchis_hospitals")
    cmchis_count = int(cmchis_row["cnt"]) if cmchis_row else 0

    schemes_list: List[Dict[str, Any]] = []
    for code, s in (local_data.get("schemes") or {}).items():
        schemes_list.append(
            {
                "code": s.get("code", code),
                "name": s.get("name", code),
                "eligibility_criteria": s.get("empanelment_rule", ""),
                "coverage_summary": f"{s.get('coverage_limit', '')} — {s.get('cashless_trauma_icu', '')}".strip(" —"),
                "terms_and_conditions": s.get("pre_auth_requirement", ""),
                "checklist": s.get("checklist", []),
                "exclusions": s.get("exclusions", []),
                "portal_url": s.get("source_url", ""),
                "reference_note": s.get("reference_note", local_data.get("reference_notice", "")),
                "cmchis_empanelled_count": cmchis_count if code == "CMCHIS" else None,
            }
        )
    return {"data_source": "local_sqlite_csv", "schemes": schemes_list}


def fetch_hospital_schemes(hospital_id: str) -> Dict[str, Any]:
    """Return which schemes a hospital accepts plus hospital-specific terms from local SQLite + JSON."""
    hosp = fetch_one("SELECT id, short_name, name, schemes_json FROM hospitals WHERE id = ?", (hospital_id,))
    accepted_codes = set(json.loads(hosp["schemes_json"] or "[]")) if hosp else set()
    local_data = _load_local_schemes_json()

    # Resolve the local demo hospital to the CSV empanelment registry.
    cmchis_matches = []
    if hosp:
        cmchis_matches = fetch_all(
            "SELECT entity_code, hospital_name, grade, pvt_govt, specialties_json FROM cmchis_hospitals WHERE LOWER(hospital_name) LIKE ? OR LOWER(entity_code) = LOWER(?) LIMIT 3",
            (f"%{hosp['short_name'].lower()}%", hospital_id),
        )
    if cmchis_matches:
        accepted_codes.add("CMCHIS")

    result: List[Dict[str, Any]] = []
    for code, s in (local_data.get("schemes") or {}).items():
        is_accepted = (code in accepted_codes) or (code == "SELF-PAY")
        result.append(
            {
                "code": code,
                "name": s.get("name", code),
                "accepted": is_accepted,
                "hospital_terms": s.get("pre_auth_requirement", ""),
                "portal_url": s.get("source_url", ""),
            }
        )
    return {
        "data_source": "local_sqlite_csv",
        "hospital_id": hospital_id,
        "cmchis_registry_matches": [
            {
                "entity_code": m["entity_code"],
                "hospital_name": m["hospital_name"],
                "grade": m["grade"],
                "pvt_govt": m["pvt_govt"],
                "specialties": json.loads(m["specialties_json"] or "[]"),
            }
            for m in cmchis_matches
        ],
        "schemes": result,
    }


def check_eligibility(
    income_band: Optional[str] = None,
    is_road_accident: bool = False,
    has_card: bool = False,
) -> Dict[str, Any]:
    """Return matching eligible schemes with reason and portal URL."""
    all_res = fetch_all_schemes()
    data_source = all_res["data_source"]
    schemes_by_code = {s["code"].upper(): s for s in all_res["schemes"]}

    eligible: List[Dict[str, Any]] = []
    band = (income_band or "").strip().lower()

    # 1. NK-48: First 48h road-accident emergency care, no prior card barrier
    if is_road_accident and "NK-48" in schemes_by_code:
        s = schemes_by_code["NK-48"]
        eligible.append(
            {
                "code": "NK-48",
                "name": s["name"],
                "reason": "Road traffic accident eligible for immediate 48h cashless stabilization without prior card barrier.",
                "portal_url": s["portal_url"],
            }
        )

    # 2. CMCHIS: Low/eligible income band or active CMCHIS card
    if (has_card or band in ("low", "bpl", "below_72k", "cmchis", "")) and "CMCHIS" in schemes_by_code:
        s = schemes_by_code["CMCHIS"]
        reason = (
            "Active CMCHIS card / URN verified for ₹5L cashless trauma & ICU."
            if has_card
            else "Potentially eligible under CMCHIS income criteria; verify URN/ration card at ER helpdesk."
        )
        eligible.append(
            {
                "code": "CMCHIS",
                "name": s["name"],
                "reason": reason,
                "portal_url": s["portal_url"],
            }
        )

    # 3. PM-JAY: BPL / SECC / Ayushman card
    if (has_card or band in ("low", "bpl", "secc", "pmjay")) and "PM-JAY" in schemes_by_code:
        s = schemes_by_code["PM-JAY"]
        eligible.append(
            {
                "code": "PM-JAY",
                "name": s["name"],
                "reason": "AB PM-JAY ₹5L/family/year cashless HBP trauma coverage (verify e-KYC).",
                "portal_url": s["portal_url"],
            }
        )

    # 4. Always include SELF-PAY emergency stabilization fallback
    if "SELF-PAY" in schemes_by_code:
        s = schemes_by_code["SELF-PAY"]
        eligible.append(
            {
                "code": "SELF-PAY",
                "name": s["name"],
                "reason": "Emergency stabilization fallback; hospital helpdesk can screen for retrospective scheme coverage.",
                "portal_url": s["portal_url"],
            }
        )

    return {
        "data_source": data_source,
        "query": {
            "income_band": income_band,
            "is_road_accident": is_road_accident,
            "has_card": has_card,
        },
        "eligible_schemes": eligible,
    }
