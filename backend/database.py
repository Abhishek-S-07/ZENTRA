from __future__ import annotations

import csv
import hashlib
import json
import os
import sqlite3
import threading
import time
from typing import Any, Dict, List, Optional

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DB_PATH = os.path.join(BASE_DIR, "pranalink.db")
_db_lock = threading.RLock()


def get_connection() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL;")
    return conn


def _make_digest(text: str) -> str:
    h = hashlib.sha256(text.encode("utf-8")).hexdigest()
    return f"0x{h[:4]}..{h[-4:]}"


def init_db() -> None:
    with _db_lock:
        conn = get_connection()
        try:
            cur = conn.cursor()
            cur.executescript(
                """
                CREATE TABLE IF NOT EXISTS hospitals (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    short_name TEXT NOT NULL,
                    lat REAL NOT NULL,
                    lon REAL NOT NULL,
                    icu_free_sensor INTEGER NOT NULL DEFAULT 0,
                    icu_total INTEGER NOT NULL DEFAULT 12,
                    icu_free_staff INTEGER NOT NULL DEFAULT 0,
                    o2_pct REAL NOT NULL DEFAULT 0.0,
                    sensor_ts REAL NOT NULL DEFAULT 0.0,
                    last_updated REAL NOT NULL DEFAULT 0.0,
                    bed_proxy INTEGER NOT NULL DEFAULT 0,
                    staff_confirm INTEGER NOT NULL DEFAULT 0,
                    mismatch INTEGER NOT NULL DEFAULT 0,
                    dist_cm REAL NOT NULL DEFAULT 0.0,
                    staff_confirmed_at REAL NOT NULL DEFAULT 0.0,
                    ttl_sec INTEGER NOT NULL DEFAULT 15,
                    specialist_on_call TEXT NOT NULL DEFAULT '',
                    schemes_json TEXT NOT NULL DEFAULT '[]',
                    blood_stock_json TEXT NOT NULL DEFAULT '{}',
                    blood_ts REAL NOT NULL DEFAULT 0.0,
                    staff_mismatch INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE IF NOT EXISTS ambulances (
                    id TEXT PRIMARY KEY,
                    case_id TEXT NOT NULL,
                    triage_level INTEGER NOT NULL DEFAULT 1,
                    hr INTEGER NOT NULL DEFAULT 0,
                    spo2 INTEGER NOT NULL DEFAULT 0,
                    perfusion REAL NOT NULL DEFAULT 0.0,
                    blood_group TEXT NOT NULL DEFAULT 'UNKNOWN',
                    scheme TEXT NOT NULL DEFAULT 'CMCHIS',
                    specialist_needed TEXT NOT NULL DEFAULT 'Trauma',
                    lat REAL NOT NULL,
                    lon REAL NOT NULL,
                    target_hospital_id TEXT,
                    hold_id TEXT,
                    eta_min INTEGER NOT NULL DEFAULT 14,
                    status TEXT NOT NULL DEFAULT 'IDLE',
                    updated_at REAL NOT NULL DEFAULT 0.0
                );

                CREATE TABLE IF NOT EXISTS bed_holds (
                    hold_id TEXT PRIMARY KEY,
                    hospital_id TEXT NOT NULL,
                    ambulance_id TEXT NOT NULL,
                    triage_level INTEGER NOT NULL,
                    expires_at REAL NOT NULL,
                    status TEXT NOT NULL DEFAULT 'ACTIVE',
                    created_at REAL NOT NULL DEFAULT 0.0
                );

                CREATE TABLE IF NOT EXISTS hold_audit_log (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    timestamp REAL NOT NULL,
                    event_type TEXT NOT NULL,
                    category TEXT NOT NULL DEFAULT 'hold',
                    hold_id TEXT,
                    hospital_id TEXT,
                    actor TEXT NOT NULL DEFAULT 'System',
                    from_amb TEXT,
                    to_amb TEXT,
                    reason TEXT NOT NULL,
                    digest TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS abha_mock_profiles (
                    abha_id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    blood_group TEXT NOT NULL,
                    scheme TEXT NOT NULL,
                    allergies TEXT NOT NULL DEFAULT 'None'
                );

                CREATE TABLE IF NOT EXISTS consent_receipts (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    abha_id TEXT NOT NULL,
                    accessor_id TEXT NOT NULL,
                    purpose TEXT NOT NULL,
                    timestamp REAL NOT NULL,
                    acknowledged INTEGER NOT NULL DEFAULT 1
                );

                CREATE TABLE IF NOT EXISTS blood_transfers (
                    xfer_id TEXT PRIMARY KEY,
                    from_hospital TEXT NOT NULL,
                    to_hospital TEXT NOT NULL,
                    blood_group TEXT NOT NULL,
                    units INTEGER NOT NULL,
                    eta_min INTEGER NOT NULL,
                    status TEXT NOT NULL DEFAULT 'REQUESTED',
                    created_at REAL NOT NULL DEFAULT 0.0
                );

                CREATE TABLE IF NOT EXISTS donor_alert_counts (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    blood_group TEXT NOT NULL,
                    zone TEXT NOT NULL,
                    radius_km INTEGER NOT NULL DEFAULT 5,
                    below_threshold_groups TEXT NOT NULL DEFAULT '[]',
                    alerts_sent INTEGER NOT NULL DEFAULT 0,
                    responses_count INTEGER NOT NULL DEFAULT 0,
                    timestamp REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS scheme_confirmations (
                    case_id TEXT PRIMARY KEY,
                    scheme_code TEXT NOT NULL,
                    hospital_id TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'PENDING',
                    notes TEXT NOT NULL DEFAULT '',
                    staff_actor TEXT NOT NULL DEFAULT '',
                    updated_at REAL NOT NULL DEFAULT 0.0
                );

                CREATE TABLE IF NOT EXISTS cmchis_hospitals (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    entity_code TEXT NOT NULL,
                    hospital_name TEXT NOT NULL,
                    address TEXT NOT NULL DEFAULT '',
                    district TEXT NOT NULL DEFAULT '',
                    subentities TEXT NOT NULL DEFAULT '',
                    single_multi TEXT NOT NULL DEFAULT '',
                    pvt_govt TEXT NOT NULL DEFAULT '',
                    grade TEXT NOT NULL DEFAULT '',
                    specialties_json TEXT NOT NULL DEFAULT '[]'
                );

                CREATE INDEX IF NOT EXISTS idx_cmchis_district ON cmchis_hospitals(district);
                CREATE INDEX IF NOT EXISTS idx_cmchis_pvt_govt ON cmchis_hospitals(pvt_govt);
                """
            )
            # Upgrade existing SQLite databases without requiring a rebuild.
            hospital_columns = {
                row["name"] for row in cur.execute("PRAGMA table_info(hospitals)").fetchall()
            }
            for column, definition in {
                "last_updated": "REAL NOT NULL DEFAULT 0.0",
                "bed_proxy": "INTEGER NOT NULL DEFAULT 0",
                "staff_confirm": "INTEGER NOT NULL DEFAULT 0",
                "mismatch": "INTEGER NOT NULL DEFAULT 0",
                "dist_cm": "REAL NOT NULL DEFAULT 0.0",
            }.items():
                if column not in hospital_columns:
                    cur.execute(f"ALTER TABLE hospitals ADD COLUMN {column} {definition}")
            conn.commit()
        finally:
            conn.close()


def seed_initial_data(force: bool = False) -> None:
    now = time.time()
    with _db_lock:
        conn = get_connection()
        try:
            cur = conn.cursor()
            if not force:
                count = cur.execute("SELECT COUNT(*) FROM hospitals").fetchone()[0]
                if count > 0:
                    return

            cur.executescript(
                """
                DELETE FROM hospitals;
                DELETE FROM ambulances;
                DELETE FROM bed_holds;
                DELETE FROM hold_audit_log;
                DELETE FROM abha_mock_profiles;
                DELETE FROM consent_receipts;
                DELETE FROM blood_transfers;
                DELETE FROM donor_alert_counts;
                DELETE FROM scheme_confirmations;
                """
            )

            hospitals = [
                (
                    "RGGGH",
                    "Rajiv Gandhi Govt General Hospital",
                    "RGGGH",
                    13.0819,
                    80.2756,
                    4,
                    12,
                    4,
                    86.0,
                    now,
                    now,
                    15,
                    "Trauma & Neuro On-Call",
                    json.dumps(["CMCHIS", "PM-JAY", "NK-48"]),
                    json.dumps({"O-Neg": 4, "O-Pos": 14, "A-Pos": 11, "AB-Neg": 2, "B-Pos": 9}),
                    now,
                    0,
                ),
                (
                    "ROYAPETTAH",
                    "Govt Royapettah Hospital",
                    "Royapettah",
                    13.0539,
                    80.2640,
                    3,
                    10,
                    3,
                    89.0,
                    now,
                    now,
                    15,
                    "Trauma & General Surgery",
                    json.dumps(["CMCHIS", "PM-JAY", "NK-48"]),
                    json.dumps({"O-Neg": 5, "O-Pos": 12, "A-Pos": 8, "AB-Neg": 4, "B-Pos": 7}),
                    now,
                    0,
                ),
                (
                    "KMC",
                    "Kilpauk Medical College Hospital",
                    "Kilpauk MC",
                    13.0785,
                    80.2432,
                    2,
                    8,
                    2,
                    84.0,
                    now,
                    now,
                    15,
                    "Trauma & Burns",
                    json.dumps(["CMCHIS", "PM-JAY", "NK-48"]),
                    json.dumps({"O-Neg": 3, "O-Pos": 10, "A-Pos": 6, "AB-Neg": 1, "B-Pos": 5}),
                    now,
                    0,
                ),
                (
                    "PRIV_X",
                    "Private Hospital X",
                    "Private Hosp X",
                    13.0480,
                    80.2480,
                    3,
                    10,
                    3,
                    92.0,
                    now,
                    now,
                    15,
                    "Trauma & Cardiac",
                    json.dumps([]),
                    json.dumps({"O-Neg": 6, "O-Pos": 8, "A-Pos": 5, "AB-Neg": 2}),
                    now,
                    0,
                ),
            ]
            cur.executemany(
                """
                INSERT INTO hospitals (
                    id, name, short_name, lat, lon, icu_free_sensor, icu_total,
                    icu_free_staff, o2_pct, sensor_ts, staff_confirmed_at, ttl_sec,
                    specialist_on_call, schemes_json, blood_stock_json, blood_ts, staff_mismatch
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                hospitals,
            )

            ambulances = [
                (
                    "108-TN01",
                    "A1",
                    1,
                    124,
                    88,
                    1.4,
                    "O-Neg",
                    "CMCHIS",
                    "Trauma",
                    13.0517,
                    80.2517,
                    "RGGGH",
                    "HOLD-105",
                    14,
                    "CORRIDOR_ACTIVE",
                    now,
                ),
                (
                    "108-TN07",
                    "A2",
                    2,
                    98,
                    94,
                    2.1,
                    "A-Pos",
                    "CMCHIS",
                    "Trauma",
                    13.0680,
                    80.2412,
                    "KMC",
                    "HOLD-108",
                    19,
                    "EN_ROUTE",
                    now,
                ),
                (
                    "108-TN14",
                    "B4",
                    2,
                    104,
                    93,
                    1.9,
                    "UNKNOWN",
                    "PM-JAY",
                    "Trauma",
                    13.0335,
                    80.2360,
                    "ROYAPETTAH",
                    "HOLD-112",
                    24,
                    "FILTERED_AND_LOCKED",
                    now,
                ),
            ]
            cur.executemany(
                """
                INSERT INTO ambulances (
                    id, case_id, triage_level, hr, spo2, perfusion, blood_group,
                    scheme, specialist_needed, lat, lon, target_hospital_id,
                    hold_id, eta_min, status, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                ambulances,
            )

            holds = [
                ("HOLD-105", "RGGGH", "108-TN01", 1, now + 522, "ACTIVE", now - 78),
                ("HOLD-108", "KMC", "108-TN07", 2, now + 675, "ACTIVE", now - 45),
                ("HOLD-112", "ROYAPETTAH", "108-TN14", 2, now + 930, "ACTIVE", now - 20),
            ]
            cur.executemany(
                """
                INSERT INTO bed_holds (hold_id, hospital_id, ambulance_id, triage_level, expires_at, status, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                holds,
            )

            audit_entries = [
                (now - 220, "HANDSHAKE", "consent", "HOLD-105", "RGGGH", "108-Dispatch", None, "108-TN01", "Telemetry stream linked to RGGGH Emergency Command (PII redacted)."),
                (now - 180, "LOCK", "hold", "HOLD-105", "RGGGH", "Match-Solver", None, "108-TN01", "Triage 1 priority lock assigned to RGGGH Trauma Bay 2 (TTL 15s)."),
                (now - 150, "BYPASSED", "hold", "HOLD-105", "PRIV_X", "Match-Solver", None, "108-TN01", "Private Hospital X rejected: CMCHIS not empanelled."),
                (now - 110, "CONSENT", "consent", "HOLD-105", "RGGGH", "RGGGH-ER-Lead", None, "108-TN01", "CMCHIS 24x7 Cashless Trauma/ICU pre-auth verified (PII redacted)."),
                (now - 60, "CORRIDOR", "corridor", "HOLD-105", "RGGGH", "Hysteresis-Engine", None, "108-TN01", "4/4 traffic signals along Guindy -> RGGGH set to priority green (45s lock)."),
            ]
            for ts, ev, cat, hid, hosp, actor, f_amb, t_amb, reason in audit_entries:
                digest = _make_digest(f"{ts}:{ev}:{hid}:{reason}")
                cur.execute(
                    """
                    INSERT INTO hold_audit_log (timestamp, event_type, category, hold_id, hospital_id, actor, from_amb, to_amb, reason, digest)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (ts, ev, cat, hid, hosp, actor, f_amb, t_amb, reason, digest),
                )

            abha_profiles = [
                ("91-4820-1192-3041", "Citizen Token #3041", "O-Neg", "CMCHIS", "Penicillin"),
                ("91-7731-5504-8820", "Citizen Token #8820", "A-Pos", "PM-JAY", "None"),
                ("91-1094-6628-4419", "Citizen Token #4419", "UNKNOWN", "CMCHIS", "Sulfa drugs"),
            ]
            cur.executemany(
                "INSERT INTO abha_mock_profiles (abha_id, name, blood_group, scheme, allergies) VALUES (?, ?, ?, ?, ?)",
                abha_profiles,
            )

            cur.execute(
                """
                INSERT INTO consent_receipts (abha_id, accessor_id, purpose, timestamp, acknowledged)
                VALUES (?, ?, ?, ?, ?)
                """,
                ("91-4820-1192-3041", "RGGGH-ER-Lead", "CMCHIS 24x7 Cashless Trauma/ICU Pre-Auth", now - 110, 1),
            )

            transfers = [
                ("XFER-401", "KMC", "RGGGH", "O-Neg", 3, 11, "IN_TRANSIT", now - 240),
                ("XFER-402", "ROYAPETTAH", "RGGGH", "AB-Neg", 2, 18, "PACKING", now - 120),
                ("XFER-400", "Egmore Regional Blood Center", "RGGGH", "O-Neg", 2, 0, "STAGED", now - 600),
            ]
            cur.executemany(
                """
                INSERT INTO blood_transfers (xfer_id, from_hospital, to_hospital, blood_group, units, eta_min, status, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                transfers,
            )

            cur.execute(
                """
                INSERT INTO donor_alert_counts (blood_group, zone, radius_km, below_threshold_groups, alerts_sent, responses_count, timestamp)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                ("O-Neg", "Anna University / Guindy", 5, json.dumps(["O-Neg", "AB-Neg"]), 38, 6, now - 300),
            )

            scheme_confs = [
                ("A1", "CMCHIS", "RGGGH", "PENDING", "Awaiting ER desk pre-auth", "Pending", now),
                ("A2", "CMCHIS", "KMC", "PENDING", "Awaiting ER desk verification", "Pending", now),
                ("B4", "PM-JAY", "ROYAPETTAH", "PENDING", "Awaiting Ayushman e-KYC", "Pending", now),
            ]
            cur.executemany(
                """
                INSERT INTO scheme_confirmations (case_id, scheme_code, hospital_id, status, notes, staff_actor, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                scheme_confs,
            )

            conn.commit()
        finally:
            conn.close()


def append_audit_log(
    event_type: str,
    reason: str,
    category: str = "hold",
    hold_id: Optional[str] = None,
    hospital_id: Optional[str] = None,
    actor: str = "System",
    from_amb: Optional[str] = None,
    to_amb: Optional[str] = None,
) -> Dict[str, Any]:
    ts = time.time()
    digest = _make_digest(f"{ts}:{event_type}:{hold_id}:{reason}")
    with _db_lock:
        conn = get_connection()
        try:
            cur = conn.cursor()
            cur.execute(
                """
                INSERT INTO hold_audit_log (timestamp, event_type, category, hold_id, hospital_id, actor, from_amb, to_amb, reason, digest)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (ts, event_type, category, hold_id, hospital_id, actor, from_amb, to_amb, reason, digest),
            )
            row_id = cur.lastrowid
            conn.commit()
            return {
                "id": row_id,
                "timestamp": ts,
                "event_type": event_type,
                "category": category,
                "hold_id": hold_id,
                "hospital_id": hospital_id,
                "actor": actor,
                "from_amb": from_amb,
                "to_amb": to_amb,
                "reason": reason,
                "digest": digest,
            }
        finally:
            conn.close()


def fetch_all(query: str, params: tuple = ()) -> List[Dict[str, Any]]:
    with _db_lock:
        conn = get_connection()
        try:
            rows = conn.execute(query, params).fetchall()
            return [dict(r) for r in rows]
        finally:
            conn.close()


def fetch_one(query: str, params: tuple = ()) -> Optional[Dict[str, Any]]:
    with _db_lock:
        conn = get_connection()
        try:
            row = conn.execute(query, params).fetchone()
            return dict(row) if row else None
        finally:
            conn.close()


def execute_write(query: str, params: tuple = ()) -> int:
    with _db_lock:
        conn = get_connection()
        try:
            cur = conn.cursor()
            cur.execute(query, params)
            conn.commit()
            return cur.rowcount
        finally:
            conn.close()


_METADATA_COLS = {
    "s_no",
    "tpa",
    "entity_code",
    "hospital_name",
    "address",
    "district",
    "subentities",
    "single_multi",
    "pvt_govt",
    "directrate",
    "edc",
    "edc_date",
    "year",
    "grade",
}


def load_cmchis_csv() -> int:
    """Load backend/hospital_report.csv (or backend/data/hospital_report.csv) into cmchis_hospitals if empty."""
    with _db_lock:
        conn = get_connection()
        try:
            existing = conn.execute("SELECT COUNT(*) FROM cmchis_hospitals").fetchone()[0]
            if existing > 0:
                return int(existing)

            candidates = [
                os.path.join(BASE_DIR, "data", "hospital_report.csv"),
                os.path.join(BASE_DIR, "hospital_report.csv"),
            ]
            csv_path = next((p for p in candidates if os.path.exists(p)), None)
            if not csv_path:
                return 0

            rows_to_insert: List[tuple] = []
            with open(csv_path, "r", encoding="utf-8-sig", newline="") as f:
                reader = csv.DictReader(f)
                fieldnames = reader.fieldnames or []
                specialty_cols = [c for c in fieldnames if c and c not in _METADATA_COLS]
                for row in reader:
                    enabled_specs = [
                        col
                        for col in specialty_cols
                        if str(row.get(col, "")).strip().lower() == "true"
                    ]
                    rows_to_insert.append(
                        (
                            (row.get("entity_code") or "").strip(),
                            (row.get("hospital_name") or "").strip(),
                            (row.get("address") or "").strip(),
                            (row.get("district") or "").strip(),
                            (row.get("subentities") or "").strip(),
                            (row.get("single_multi") or "").strip(),
                            (row.get("pvt_govt") or "").strip(),
                            (row.get("grade") or "").strip(),
                            json.dumps(enabled_specs),
                        )
                    )

            if rows_to_insert:
                conn.executemany(
                    """
                    INSERT INTO cmchis_hospitals (
                        entity_code, hospital_name, address, district,
                        subentities, single_multi, pvt_govt, grade, specialties_json
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    rows_to_insert,
                )
                conn.commit()
            return len(rows_to_insert)
        finally:
            conn.close()
