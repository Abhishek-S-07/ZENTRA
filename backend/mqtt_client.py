from __future__ import annotations

import json
import logging
import os
import threading
import time
from typing import Any, Callable, Dict, Optional

import paho.mqtt.client as mqtt

from database import append_audit_log, execute_write, fetch_all, fetch_one
from matcher import check_hysteresis_and_reroute

logger = logging.getLogger("pranalink.mqtt")

MQTT_HOST = os.getenv("MQTT_BROKER_HOST", "127.0.0.1")
MQTT_PORT = int(os.getenv("MQTT_BROKER_PORT", "1883"))


class PranaMQTTClient:
    def __init__(self, on_state_change: Optional[Callable[[], None]] = None) -> None:
        self.on_state_change = on_state_change
        self.connected = False
        self.last_node1_ts: float = time.time()
        self.last_node2_ts: float = time.time()
        self.last_node3_ts: float = 0.0
        self._stop_event = threading.Event()
        self._client = self._create_client()

    def _create_client(self) -> mqtt.Client:
        if hasattr(mqtt, "CallbackAPIVersion"):
            client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION1, client_id="pranagrid-backend")
        else:
            client = mqtt.Client(client_id="pranagrid-backend")
        client.on_connect = self._on_connect
        client.on_disconnect = self._on_disconnect
        client.on_message = self._on_message
        return client

    def start(self) -> None:
        thread = threading.Thread(target=self._connect_loop, daemon=True)
        thread.start()

    def _connect_loop(self) -> None:
        while not self._stop_event.is_set():
            if not self.connected:
                try:
                    self._client.connect(MQTT_HOST, MQTT_PORT, keepalive=30)
                    self._client.loop_start()
                    return
                except Exception as exc:
                    logger.debug("Mosquitto not reachable at %s:%s (%s); retrying in 5s", MQTT_HOST, MQTT_PORT, exc)
            time.sleep(5)

    def stop(self) -> None:
        self._stop_event.set()
        try:
            self._client.loop_stop()
            self._client.disconnect()
        except Exception:
            pass

    def _on_connect(self, client: Any, userdata: Any, flags: Any, rc: int) -> None:
        if rc == 0:
            self.connected = True
            logger.info("Connected to Mosquitto MQTT broker at %s:%s", MQTT_HOST, MQTT_PORT)
            client.subscribe("pranalink/hospital/+/status")
            client.subscribe("pranalink/ambulance/+/vitals")
        else:
            self.connected = False

    def _on_disconnect(self, client: Any, userdata: Any, rc: int) -> None:
        self.connected = False
        logger.warning("Disconnected from Mosquitto MQTT broker (rc=%s)", rc)

    def _on_message(self, client: Any, userdata: Any, msg: Any) -> None:
        payload_text = msg.payload.decode("utf-8", errors="replace")
        print(f"[MQTT RX] topic={msg.topic} payload={payload_text}", flush=True)
        try:
            payload = json.loads(payload_text)
        except (json.JSONDecodeError, UnicodeDecodeError):
            logger.warning("Ignoring invalid JSON MQTT message on %s", msg.topic)
            payload = None

        topic = msg.topic
        parts = topic.split("/")
        now = time.time()
        try:
            if isinstance(payload, dict) and len(parts) == 4 and parts[0].lower() == "pranalink" and parts[1].lower() == "hospital" and parts[3].lower() == "status":
                self.last_node2_ts = now
                self._handle_hospital_status(parts[2], payload, now)
            elif isinstance(payload, dict) and len(parts) == 4 and parts[0].lower() == "pranalink" and parts[1].lower() == "ambulance" and parts[3].lower() == "vitals":
                self.last_node1_ts = now
                self._handle_ambulance_vitals(parts[2], payload, now)
        except Exception:
            logger.exception("Failed to process MQTT message on %s", topic)
        finally:
            if self.on_state_change:
                self.on_state_change()

    @staticmethod
    def _as_bool(value: Any, default: bool = False) -> bool:
        if value is None:
            return default
        if isinstance(value, str):
            return value.strip().lower() in ("1", "true", "yes", "on")
        return bool(value)

    def _handle_hospital_status(self, hospital_id: str, payload: Dict[str, Any], now: float) -> None:
        payload_hospital_id = str(payload.get("hospital_id") or hospital_id).strip()
        topic_hospital_id = str(hospital_id).strip()
        if payload_hospital_id.casefold() != topic_hospital_id.casefold():
            logger.warning(
                "Hospital ID mismatch: topic=%s payload=%s; ignoring packet",
                topic_hospital_id,
                payload_hospital_id,
            )
            return

        hosp = fetch_one("SELECT * FROM hospitals WHERE LOWER(id) = LOWER(?)", (topic_hospital_id,))
        if not hosp:
            return

        icu_sensor = int(payload.get("icu_free", payload.get("icu_free_sensor", hosp["icu_free_sensor"])))
        o2_pct = float(payload.get("o2_pct", hosp["o2_pct"]))
        icu_staff = int(hosp["icu_free_staff"])
        bed_proxy = int(payload.get("bed_proxy", hosp["bed_proxy"]))
        staff_confirm = int(self._as_bool(payload.get("staff_confirm"), bool(hosp["staff_confirm"])))
        dist_cm = float(payload.get("dist_cm", hosp["dist_cm"]))
        mismatch = int(
            self._as_bool(payload.get("mismatch"), icu_sensor != icu_staff)
        )
        canonical_hospital_id = hosp["id"]

        execute_write(
            """
            UPDATE hospitals
            SET icu_free_sensor = ?, o2_pct = ?, sensor_ts = ?, last_updated = ?,
                bed_proxy = ?, staff_confirm = ?, mismatch = ?, dist_cm = ?, staff_mismatch = ?
            WHERE id = ?
            """,
            (icu_sensor, o2_pct, now, now, bed_proxy, staff_confirm, mismatch, dist_cm, mismatch, canonical_hospital_id),
        )

        if mismatch and not hosp["staff_mismatch"]:
            append_audit_log(
                event_type="MISMATCH",
                reason=f"Node 2 reported a bed/staff sensor mismatch at {hosp['short_name']} (ICU sensor={icu_sensor}, staff-confirmed beds={icu_staff}).",
                category="hold",
                hospital_id=canonical_hospital_id,
                actor="Node2-Telemetry",
            )

        # Check if any active ambulance targeting this hospital needs hysteresis reroute
        if o2_pct < 80.0 or icu_sensor <= 0:
            active_ambs = fetch_all(
                "SELECT id FROM ambulances WHERE target_hospital_id = ? AND status IN ('CORRIDOR_ACTIVE', 'EN_ROUTE', 'FILTERED_AND_LOCKED')",
                (canonical_hospital_id,),
            )
            for a in active_ambs:
                result = check_hysteresis_and_reroute(a["id"])
                if result.get("rerouted"):
                    self.publish_corridor_cmd("J1", "NORMAL")

    def _handle_ambulance_vitals(self, ambulance_id: str, payload: Dict[str, Any], now: float) -> None:
        amb = fetch_one("SELECT * FROM ambulances WHERE id = ?", (ambulance_id,))
        if not amb:
            return

        hr = int(payload.get("hr", amb["hr"]))
        spo2 = int(payload.get("spo2", amb["spo2"]))
        perfusion = float(payload.get("perfusion", amb["perfusion"]))
        lat = float(payload.get("lat", amb["lat"]))
        lon = float(payload.get("lon", amb["lon"]))

        execute_write(
            """
            UPDATE ambulances
            SET hr = ?, spo2 = ?, perfusion = ?, lat = ?, lon = ?, updated_at = ?
            WHERE id = ?
            """,
            (hr, spo2, perfusion, lat, lon, now, ambulance_id),
        )

    def publish_corridor_cmd(
        self,
        node: str,
        signal: str,
        hold_id: Optional[str] = None,
        ambulance_id: Optional[str] = None,
    ) -> bool:
        """Publish the compact Node 3 command contract to the named junction."""
        junction = node.upper()
        if junction.startswith("NODE3_"):
            junction = junction.removeprefix("NODE3_")
        topic = f"pranalink/corridor/{junction}/cmd"
        command = {"state": "GREEN", "hold_id": hold_id} if signal.upper() == "GREEN" else {"state": "NORMAL"}
        payload = json.dumps(command, separators=(",", ":"))
        if self.connected:
            try:
                self._client.publish(topic, payload, qos=1)
                self.last_node3_ts = time.time()
                return True
            except Exception:
                return False
        return False
