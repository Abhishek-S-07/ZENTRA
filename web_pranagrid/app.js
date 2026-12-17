(function () {
  "use strict";

  const API_BASE = window.location.origin;
  let latestState = null;
  let selectedCaseId = "A1";
  let selectedHospitalId = "RGGGH";
  let editingBloodGroup = null;
  let editingBloodUnits = 0;
  let ws = null;
  let map = null;
  let mapLayers = {
    routeLine: null,
    altRouteLine: null,
    hospitals: {},
    ambulances: {},
    junctions: {},
  };

  // ---------------- Inline SVG Icon Builders (Zero External CDN Icons) ----------------
  function svgAmbulance(color) {
    return `<svg width="20" height="20" viewBox="0 0 24 24" fill="${color}" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M10 10H6M8 8v4M14 18V6a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2v11a1 1 0 0 0 1 1h2"/><path d="M19 18h2a1 1 0 0 0 1-1v-3.28a1 1 0 0 0-.684-.948l-1.923-.641a1 1 0 0 1-.578-.502l-1.539-3.076A1 1 0 0 0 16.382 8H14"/><circle cx="7" cy="18" r="2"/><circle cx="17" cy="18" r="2"/></svg>`;
  }

  function svgTrafficSignal(signal) {
    const c = signal === "GREEN" ? "#16a34a" : signal === "RED" ? "#dc2626" : "#d97706";
    return `<svg width="18" height="18" viewBox="0 0 24 24" fill="#151D20" stroke="#ffffff" stroke-width="1.5"><rect x="6" y="2" width="12" height="20" rx="3"/><circle cx="12" cy="12" r="4" fill="${c}" stroke="none"/></svg>`;
  }

  // ---------------- 1. 3-Tab Navigation (ER Pre-Arrival Default) ----------------
  const navButtons = Array.from(document.querySelectorAll("[data-nav-tab]"));
  const tabPanels = Array.from(document.querySelectorAll("[data-tab-panel]"));

  function switchTab(tabName) {
    navButtons.forEach((btn) => {
      const active = btn.getAttribute("data-nav-tab") === tabName;
      if (active) {
        btn.setAttribute("aria-current", "page");
        btn.classList.add("bg-light-primary", "text-light-on-primary");
        btn.classList.remove("text-light-on-surface-variant");
      } else {
        btn.removeAttribute("aria-current");
        btn.classList.remove("bg-light-primary", "text-light-on-primary");
        btn.classList.add("text-light-on-surface-variant");
      }
    });

    tabPanels.forEach((panel) => {
      panel.hidden = panel.getAttribute("data-tab-panel") !== tabName;
    });

    if (tabName === "map" && map) {
      setTimeout(() => map.invalidateSize(), 60);
    }
  }

  navButtons.forEach((btn) => {
    btn.addEventListener("click", () => switchTab(btn.getAttribute("data-nav-tab")));
  });

  // ---------------- 2. Offline-Ready Leaflet Map ----------------
  function initMap() {
    if (typeof L === "undefined") return;
    map = L.map("map", { zoomControl: true, attributionControl: false }).setView([13.046, 80.248], 12);

    const OfflineClinicalGrid = L.GridLayer.extend({
      createTile: function (coords) {
        const tile = document.createElement("canvas");
        const size = this.getTileSize();
        tile.width = size.x;
        tile.height = size.y;
        const ctx = tile.getContext("2d");
        ctx.fillStyle = "#f3f8f9";
        ctx.fillRect(0, 0, size.x, size.y);
        ctx.strokeStyle = "rgba(15, 76, 92, 0.08)";
        ctx.lineWidth = 1;
        for (let i = 0; i <= size.x; i += 32) {
          ctx.beginPath();
          ctx.moveTo(i, 0);
          ctx.lineTo(i, size.y);
          ctx.stroke();
          ctx.beginPath();
          ctx.moveTo(0, i);
          ctx.lineTo(size.x, i);
          ctx.stroke();
        }
        ctx.fillStyle = "rgba(15, 76, 92, 0.25)";
        ctx.font = "10px monospace";
        ctx.fillText(`CHENNAI GRID ${coords.z}/${coords.x}/${coords.y}`, 8, 16);
        return tile;
      },
    });
    new OfflineClinicalGrid().addTo(map);

    L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 18,
      opacity: 0.45,
      errorTileUrl: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7",
    }).addTo(map);
  }

  function updateMap(state) {
    if (!map || !state) return;
    const corridor = state.corridor || {};
    const poly = corridor.polyline || [];
    const altPoly = corridor.alternate_polyline || [];

    if (altPoly.length > 1) {
      if (!mapLayers.altRouteLine) {
        mapLayers.altRouteLine = L.polyline(altPoly, {
          color: "#94a3b8",
          weight: 3,
          dashArray: "6, 8",
          opacity: 0.65,
        }).addTo(map);
      } else {
        mapLayers.altRouteLine.setLatLngs(altPoly);
      }
    }

    if (poly.length > 1) {
      const routeColor = corridor.state === "ACTIVE" ? "#16a34a" : "#0f4c5c";
      if (!mapLayers.routeLine) {
        mapLayers.routeLine = L.polyline(poly, { color: routeColor, weight: 6, opacity: 0.9 }).addTo(map);
      } else {
        mapLayers.routeLine.setLatLngs(poly);
        mapLayers.routeLine.setStyle({ color: routeColor });
      }
    }

    // Traffic Signal Junctions (Inline SVG divIcon)
    (corridor.junctions || []).forEach((j) => {
      const icon = L.divIcon({
        className: "prana-div-icon",
        html: svgTrafficSignal(j.signal),
        iconSize: [18, 18],
        iconAnchor: [9, 9],
      });
      if (!mapLayers.junctions[j.id]) {
        const marker = L.marker([j.lat, j.lon], { icon }).addTo(map);
        marker.bindTooltip(`${j.name} (${j.signal})`, { className: "prana-tooltip" });
        mapLayers.junctions[j.id] = marker;
      } else {
        mapLayers.junctions[j.id].setIcon(icon);
        mapLayers.junctions[j.id].setTooltipContent(`${j.name} (${j.signal})`);
      }
    });

    // Hospital Readiness Pins
    (state.hospitals || []).forEach((h) => {
      const ready = h.effective_icu > 0 && h.o2_pct >= 80 && !h.staff_mismatch && h.schemes.length > 0;
      const color = ready ? "#16a34a" : h.schemes.length === 0 ? "#6b7280" : "#dc2626";
      const label = `${h.short_name} | ICU: ${h.effective_icu}/${h.icu_total} | O2: ${Math.round(h.o2_pct)}%`;
      if (!mapLayers.hospitals[h.id]) {
        const marker = L.circleMarker([h.lat, h.lon], {
          radius: 10,
          color: "#0f4c5c",
          weight: 2.5,
          fillColor: color,
          fillOpacity: 0.95,
        }).addTo(map);
        marker.bindTooltip(label, { permanent: true, direction: "top", offset: [0, -8], className: "prana-tooltip" });
        mapLayers.hospitals[h.id] = marker;
      } else {
        mapLayers.hospitals[h.id].setStyle({ fillColor: color });
        mapLayers.hospitals[h.id].setTooltipContent(label);
      }
    });

    // Ambulance Markers (Inline SVG divIcon)
    (state.ambulances || []).forEach((a) => {
      const isSelected = a.case_id === selectedCaseId;
      const color = isSelected ? "#0f4c5c" : "#d97706";
      const icon = L.divIcon({
        className: "prana-div-icon",
        html: svgAmbulance(color),
        iconSize: [22, 22],
        iconAnchor: [11, 11],
      });
      const label = `${a.case_id} (${a.id}) • ETA ${a.eta_min}m`;
      if (!mapLayers.ambulances[a.id]) {
        const marker = L.marker([a.lat, a.lon], { icon }).addTo(map);
        marker.bindTooltip(label, { permanent: isSelected, direction: "right", offset: [10, 0], className: "prana-tooltip" });
        mapLayers.ambulances[a.id] = marker;
      } else {
        mapLayers.ambulances[a.id].setLatLng([a.lat, a.lon]);
        mapLayers.ambulances[a.id].setIcon(icon);
        mapLayers.ambulances[a.id].setTooltipContent(label);
      }
    });
  }

  // ---------------- 3. Helpers ----------------
  function formatTime(ts) {
    if (!ts) return "--:--:--";
    return new Date(ts * 1000).toTimeString().slice(0, 8);
  }

  function formatCountdown(sec) {
    const s = Math.max(0, Math.floor(sec || 0));
    const mm = String(Math.floor(s / 60)).padStart(2, "0");
    const ss = String(s % 60).padStart(2, "0");
    return `${mm}:${ss}`;
  }

  async function apiRequest(method, path, body) {
    const res = await fetch(`${API_BASE}${path}`, {
      method,
      headers: { "Content-Type": "application/json" },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    if (!res.ok) {
      throw new Error((await res.text()) || `HTTP ${res.status}`);
    }
    const data = await res.json();
    await fetchStateOnce();
    return data;
  }

  async function fetchStateOnce() {
    try {
      const res = await fetch(`${API_BASE}/api/state`);
      if (res.ok) renderState(await res.json());
    } catch (_) {}
  }

  // ---------------- 4. Case Switcher Renderer (Shared & Synced) ----------------
  function renderCaseCards(containerId, ambulances, holds, hospitals) {
    const el = document.getElementById(containerId);
    if (!el) return;
    el.innerHTML = ambulances
      .map((a) => {
        const isSel = a.case_id === selectedCaseId;
        const hold = holds.find((h) => h.hold_id === a.hold_id);
        const remText = hold ? formatCountdown(hold.remaining_sec) : "--:--";
        const hObj = hospitals.find((h) => h.id === a.target_hospital_id);
        const hospLabel = hObj ? hObj.short_name : a.target_hospital_id || "Unassigned";
        const triageBadge =
          a.triage_level === 1
            ? "bg-critical-red-container text-on-critical-red-container"
            : "bg-alert-amber-container text-on-alert-amber-container";
        return `
          <button type="button" data-case-select="${a.case_id}" class="w-full text-left bg-light-surface-container-lowest ${isSel ? "border-2 border-light-primary" : "border border-light-outline-variant"} rounded p-gutter-md flex flex-col gap-gutter-xs hover:bg-light-surface-container-low">
            <div class="flex items-center justify-between gap-gutter-xs">
              <span class="font-headline text-title-md text-light-on-surface">Case ${a.case_id} • ${a.id}</span>
              <span class="px-gutter-sm py-gutter-xs rounded-full ${triageBadge} font-label text-label-sm">Triage ${a.triage_level}</span>
            </div>
            <div class="flex items-center justify-between font-mono text-mono-sm text-light-on-surface-variant">
              <span>${a.hold_id || "NO-HOLD"}</span>
              <span class="text-light-primary">${remText}</span>
            </div>
            <div class="flex items-center justify-between">
              <span class="font-body text-body-sm text-light-on-surface">${hospLabel} • ETA <strong>${a.eta_min} min</strong></span>
              <span class="px-gutter-sm py-gutter-xs rounded-full bg-corridor-green-container text-on-corridor-green-container font-label text-label-sm">${a.status}</span>
            </div>
          </button>`;
      })
      .join("");

    el.querySelectorAll("[data-case-select]").forEach((btn) => {
      btn.addEventListener("click", () => {
        selectedCaseId = btn.getAttribute("data-case-select");
        if (latestState) renderState(latestState);
      });
    });
  }

  // ---------------- 5. Render Full State ----------------
  function renderState(state) {
    latestState = state;
    updateMap(state);

    const ambulances = state.ambulances || [];
    const hospitals = state.hospitals || [];
    const holds = state.holds || [];
    const auditLog = state.audit_log || [];

    const selectedAmb = ambulances.find((a) => a.case_id === selectedCaseId) || ambulances[0] || null;
    const targetHosp = selectedAmb
      ? hospitals.find((h) => h.id === selectedAmb.target_hospital_id) || hospitals[0]
      : hospitals[0];
    const staffHosp = hospitals.find((h) => h.id === selectedHospitalId) || targetHosp || hospitals[0];
    const activeHold = selectedAmb
      ? holds.find((h) => h.hold_id === selectedAmb.hold_id) || holds[0]
      : holds[0];

    // Header status pill & Demo SIMULATED banner
    const statusText = document.getElementById("status-bar-text");
    const corridorState = state.corridor?.state || "STANDBY";
    if (selectedAmb && targetHosp) {
      statusText.textContent = `${selectedAmb.hold_id || "NO-HOLD"} | ${targetHosp.short_name} | ${corridorState}`;
    }

    const simBanner = document.getElementById("simulated-banner");
    const demoPhase = document.getElementById("demo-phase-badge");
    if (state.demo && state.demo.active) {
      simBanner.hidden = false;
      demoPhase.textContent = `PHASE: ${state.demo.phase || "RUNNING"}`;
    } else {
      simBanner.hidden = true;
    }

    // Synced Active Cases Switchers (ER Pre-Arrival & Command Map)
    document.getElementById("er-live-count").textContent = `${ambulances.length} LIVE`;
    document.getElementById("live-cases-count").textContent = `${ambulances.length} LIVE`;
    renderCaseCards("er-cases-switcher", ambulances, holds, hospitals);
    renderCaseCards("active-cases-list", ambulances, holds, hospitals);

    // ---- ER Pre-Arrival Cards ----
    if (selectedAmb) {
      const destName = targetHosp ? targetHosp.short_name : selectedAmb.target_hospital_id;
      document.getElementById("er-summary-title").textContent = `Case ${selectedAmb.case_id} • ${selectedAmb.id}`;
      document.getElementById("er-summary-dest").textContent = `Destination: ${destName}`;
      const triageBadge = document.getElementById("er-triage-badge");
      triageBadge.textContent = `Triage ${selectedAmb.triage_level}`;
      triageBadge.className = `px-gutter-md py-gutter-xs rounded-full font-label text-label-sm ${
        selectedAmb.triage_level === 1
          ? "bg-critical-red-container text-on-critical-red-container"
          : "bg-alert-amber-container text-on-alert-amber-container"
      }`;

      document.getElementById("er-eta-value").textContent = `${selectedAmb.eta_min} min`;
      document.getElementById("er-hold-countdown").textContent = activeHold
        ? `${activeHold.hold_id} • ${formatCountdown(activeHold.remaining_sec)}`
        : "No Hold";

      const isUnknownBlood = String(selectedAmb.blood_group).toUpperCase() === "UNKNOWN";
      document.getElementById("unknown-blood-banner").hidden = !isUnknownBlood;
      document.getElementById("er-blood-group").textContent = isUnknownBlood
        ? "UNKNOWN — Cross-match on arrival"
        : selectedAmb.blood_group;

      document.getElementById("er-hr-value").textContent = String(selectedAmb.hr);
      document.getElementById("er-spo2-value").textContent = `${selectedAmb.spo2}%`;
    }

    // Bed & Blood Readiness Card (for targetHosp)
    if (targetHosp) {
      document.getElementById("er-mismatch-badge").hidden = !targetHosp.staff_mismatch;
      document.getElementById("er-bed-status-text").textContent =
        `${targetHosp.icu_free_sensor} Sensor / ${targetHosp.icu_free_staff} Staff Free (of ${targetHosp.icu_total})`;
      const erTtl = document.getElementById("er-ttl-badge");
      erTtl.textContent = targetHosp.is_stale
        ? `STALE (${targetHosp.sensor_age_sec}s)`
        : `TTL Fresh (${Math.round(targetHosp.sensor_age_sec)}s)`;
      erTtl.className = `px-gutter-sm py-gutter-xs rounded-full font-mono text-mono-sm ${
        targetHosp.is_stale
          ? "bg-alert-amber-container text-on-alert-amber-container"
          : "bg-corridor-green-container text-on-corridor-green-container"
      }`;
    }

    // Insurance Scheme Verification & Approval Card
    if (selectedAmb && state.insurance_schemes) {
      const schemeCode = String(selectedAmb.scheme || "CMCHIS").toUpperCase();
      const schemesMap = state.insurance_schemes.schemes || {};
      const schemeInfo = schemesMap[schemeCode] || schemesMap["CMCHIS"];
      const empanelled =
        schemeCode === "SELF-PAY" ||
        (targetHosp && (targetHosp.schemes || []).map((s) => s.toUpperCase()).includes(schemeCode));

      document.getElementById("scheme-name-label").textContent = `${schemeInfo.code} — ${schemeInfo.name}`;
      const empLabel = document.getElementById("scheme-empanel-label");
      empLabel.textContent = empanelled
        ? `${targetHosp ? targetHosp.short_name : "Hospital"} Empanelled • ${schemeInfo.coverage_limit}`
        : `${targetHosp ? targetHosp.short_name : "Hospital"} NOT Empanelled for ${schemeCode}`;
      empLabel.className = `font-body text-body-sm ${empanelled ? "text-corridor-green-text" : "text-critical-red"}`;

      document.getElementById("scheme-ref-notice").textContent = schemeInfo.reference_note || state.insurance_schemes.reference_notice;
      document.getElementById("scheme-preauth-text").textContent = schemeInfo.pre_auth_requirement;
      document.getElementById("scheme-checklist-ul").innerHTML = (schemeInfo.checklist || [])
        .map((item) => `<li>• ${item}</li>`)
        .join("");
      const srcLink = document.getElementById("scheme-source-link");
      srcLink.href = schemeInfo.source_url || "#";

      const srcBadge = document.getElementById("scheme-source-badge");
      if (srcBadge) {
        const ds = state.scheme_data_source || "local_fallback";
        srcBadge.textContent = ds === "mysql" ? "MySQL Live" : "local_fallback";
        srcBadge.className = `px-gutter-sm py-gutter-xs rounded-full font-mono text-mono-sm ${
          ds === "mysql"
            ? "bg-corridor-green-container text-on-corridor-green-container"
            : "bg-light-surface-container text-light-on-surface-variant"
        }`;
      }

      const conf = (state.scheme_confirmations || []).find((c) => c.case_id === selectedAmb.case_id);
      const confStatus = conf ? conf.status : "PENDING";
      const badgeEl = document.getElementById("scheme-approval-badge");
      badgeEl.textContent = confStatus;
      badgeEl.className = `px-gutter-sm py-gutter-xs rounded-full font-label text-label-sm ${
        confStatus === "APPROVED"
          ? "bg-corridor-green-container text-on-corridor-green-container"
          : confStatus === "FLAGGED"
          ? "bg-critical-red-container text-on-critical-red-container"
          : "bg-alert-amber-container text-on-alert-amber-container"
      }`;
    }

    // ---- Command Map Sidebar & Reroute Feed ----
    const greenCount = (state.corridor?.junctions || []).filter((j) => j.signal === "GREEN").length;
    document.getElementById("junction-title").textContent =
      `Corridor: ${greenCount}/${(state.corridor?.junctions || []).length} Signals Green`;
    document.getElementById("junction-sub").textContent = state.corridor?.route_label || "Guindy → RGGGH";

    if (selectedAmb && targetHosp) {
      document.getElementById("selected-case-banner").textContent =
        `${selectedAmb.case_id} (Triage ${selectedAmb.triage_level}) • ${targetHosp.short_name} • ${selectedAmb.hold_id || "PENDING"}`;
    }

    const rerouteEvents = auditLog.filter((e) =>
      ["REROUTED", "RELEASE_HARD_FAIL", "BYPASSED", "PREEMPT"].includes(e.event_type)
    ).slice(0, 2);
    document.getElementById("reroute-timeline-strip").innerHTML = (rerouteEvents.length ? rerouteEvents : auditLog.slice(0, 2))
      .map(
        (ev) => `
        <div class="p-gutter-sm rounded-sm bg-light-surface border border-light-outline-variant flex flex-col gap-gutter-xs">
          <div class="flex items-center justify-between gap-gutter-xs">
            <span class="font-label text-label-sm ${ev.event_type === "REROUTED" || ev.event_type === "BYPASSED" ? "text-critical-red" : "text-alert-amber-text"}">${ev.event_type}</span>
            <span class="font-mono text-mono-sm tabular-nums text-light-on-surface-variant">${formatTime(ev.timestamp)}</span>
          </div>
          <p class="font-body text-body-sm text-light-on-surface">${ev.reason}</p>
        </div>`
      )
      .join("");

    if (targetHosp) {
      document.getElementById("hosp-card-title").textContent = `${targetHosp.short_name} • Trauma ER`;
      document.getElementById("hosp-card-subtitle").textContent = targetHosp.name;
      const ttlBadge = document.getElementById("hosp-ttl-badge");
      ttlBadge.textContent = targetHosp.is_stale
        ? `STALE (${targetHosp.sensor_age_sec}s)`
        : `TTL: ${targetHosp.ttl_sec}s (${Math.round(targetHosp.sensor_age_sec)}s)`;
      document.getElementById("hosp-mismatch-badge").hidden = !targetHosp.staff_mismatch;
      document.getElementById("hosp-icu-metric").textContent =
        `${targetHosp.icu_free_sensor} (S) / ${targetHosp.icu_free_staff} (Staff) of ${targetHosp.icu_total}`;

      const bgKey = selectedAmb && selectedAmb.blood_group !== "UNKNOWN" ? selectedAmb.blood_group : "O-Neg";
      document.getElementById("hosp-blood-metric").textContent = `${bgKey}: ${(targetHosp.blood_stock || {})[bgKey] ?? 0}u`;

      const o2 = Math.round(targetHosp.o2_pct);
      const o2Label = document.getElementById("hosp-o2-label");
      const o2Bar = document.getElementById("hosp-o2-bar");
      o2Label.textContent = `${o2}% • ${o2 >= 80 ? "READY" : "LOW (<80%)"}`;
      o2Label.className = `font-mono text-mono-sm tabular-nums ${o2 >= 80 ? "text-corridor-green-text" : "text-critical-red"}`;
      o2Bar.style.width = `${Math.min(100, Math.max(0, o2))}%`;
      o2Bar.className = `h-full rounded-full ${o2 >= 80 ? "bg-corridor-green" : "bg-critical-red"}`;
    }

    const me = state.match_explanation || {};
    if (me.selected) {
      document.getElementById("match-score-badge").textContent = `Score ${me.selected.score}/100`;
      document.getElementById("match-constraints-list").innerHTML = (me.selected.constraints || [])
        .map((c) => {
          const badgeCls =
            c.status === "PASS" ? "text-corridor-green-text" : c.status === "RELAXED" ? "text-alert-amber-text" : "text-critical-red";
          return `<li class="pt-gutter-xs flex items-center justify-between gap-gutter-xs"><span class="font-body text-body-sm">${c.name}</span><span class="font-label text-label-sm ${badgeCls}">${c.status}</span></li>`;
        })
        .join("");
    }
    const rejBox = document.getElementById("match-rejected-box");
    const firstRej = (me.rejected || [])[0];
    if (firstRej) {
      rejBox.hidden = false;
      rejBox.innerHTML = `<div class="flex flex-col"><span class="font-label text-label-sm text-on-critical-red-container">${firstRej.short_name} (Score ${firstRej.score}/100)</span><span class="font-body text-body-sm text-on-critical-red-container">${(firstRej.fail_reasons || []).join(", ")}</span></div><span class="font-label text-label-sm text-on-critical-red-container shrink-0">FAIL</span>`;
    } else {
      rejBox.hidden = true;
    }

    if (activeHold) {
      document.getElementById("hold-countdown-text").textContent =
        `${activeHold.hold_id} • ${formatCountdown(activeHold.remaining_sec)}`;
    }

    // ---- Replenishment Tab (Editable Blood Stock for Selected Hospital) ----
    if (staffHosp) {
      document.getElementById("blood-hosp-title").textContent = staffHosp.short_name;
      const stock = staffHosp.blood_stock || {};
      const groups = Array.from(new Set(["O-Neg", "O-Pos", "A-Pos", "B-Pos", "AB-Neg", ...Object.keys(stock)]));
      const grid = document.getElementById("blood-stock-grid");
      grid.innerHTML = groups
        .map((g) => {
          const u = stock[g] ?? 0;
          const low = u <= 2;
          const isEditing = editingBloodGroup === g;
          const badgeCls = low
            ? "bg-critical-red-container text-on-critical-red-container"
            : "bg-corridor-green-container text-on-corridor-green-container";
          const barCls = low ? "bg-critical-red" : "bg-corridor-green";
          const pct = Math.min(100, Math.round((u / 16) * 100));

          if (isEditing) {
            return `
              <article class="bg-light-surface-container-lowest border-2 border-light-primary rounded p-gutter-md flex flex-col gap-gutter-sm">
                <div class="flex items-center justify-between">
                  <span class="font-headline text-headline-sm">${g}</span>
                  <span class="font-label text-label-sm text-light-primary">EDITING</span>
                </div>
                <div class="flex items-center gap-gutter-xs">
                  <button type="button" data-blood-dec="${g}" class="w-9 h-9 rounded border border-light-outline-variant bg-light-surface font-headline text-headline-sm">-</button>
                  <input type="number" min="0" data-blood-input="${g}" value="${editingBloodUnits}" class="w-full text-center rounded border border-light-outline-variant font-mono text-mono-md py-1" />
                  <button type="button" data-blood-inc="${g}" class="w-9 h-9 rounded border border-light-outline-variant bg-light-surface font-headline text-headline-sm">+</button>
                </div>
                <div class="grid grid-cols-2 gap-gutter-xs">
                  <button type="button" data-blood-save="${g}" class="min-h-[36px] rounded bg-light-primary text-white font-label text-label-sm">Save</button>
                  <button type="button" data-blood-cancel="${g}" class="min-h-[36px] rounded border border-light-outline-variant bg-white font-label text-label-sm">Cancel</button>
                </div>
              </article>`;
          }

          return `
            <article class="bg-light-surface-container-lowest border ${low ? "border-critical-red" : "border-light-outline-variant"} rounded p-gutter-md flex flex-col justify-between gap-gutter-sm">
              <div class="flex items-center justify-between">
                <span class="font-headline text-headline-sm">${g}</span>
                <span class="px-gutter-sm py-gutter-xs rounded-full ${badgeCls} font-label text-label-sm">${low ? "LOW (≤2)" : "READY"}</span>
              </div>
              <div class="flex items-baseline justify-between">
                <p class="font-headline text-headline-lg tabular-nums">${u} Units</p>
                <button type="button" data-blood-edit="${g}" data-blood-val="${u}" class="px-gutter-sm py-gutter-xs rounded border border-light-outline-variant bg-light-surface text-light-primary font-label text-label-sm hover:bg-light-primary-container">Edit</button>
              </div>
              <div class="w-full h-1.5 rounded-full bg-light-surface-container overflow-hidden">
                <div class="h-full ${barCls} rounded-full" style="width:${pct}%"></div>
              </div>
            </article>`;
        })
        .join("");

      // Wire inline Edit / - / + / Save / Cancel
      grid.querySelectorAll("[data-blood-edit]").forEach((btn) => {
        btn.addEventListener("click", () => {
          editingBloodGroup = btn.getAttribute("data-blood-edit");
          editingBloodUnits = parseInt(btn.getAttribute("data-blood-val"), 10) || 0;
          if (latestState) renderState(latestState);
        });
      });
      grid.querySelectorAll("[data-blood-dec]").forEach((btn) => {
        btn.addEventListener("click", () => {
          editingBloodUnits = Math.max(0, editingBloodUnits - 1);
          const inp = grid.querySelector(`[data-blood-input="${editingBloodGroup}"]`);
          if (inp) inp.value = String(editingBloodUnits);
        });
      });
      grid.querySelectorAll("[data-blood-inc]").forEach((btn) => {
        btn.addEventListener("click", () => {
          editingBloodUnits += 1;
          const inp = grid.querySelector(`[data-blood-input="${editingBloodGroup}"]`);
          if (inp) inp.value = String(editingBloodUnits);
        });
      });
      grid.querySelectorAll("[data-blood-cancel]").forEach((btn) => {
        btn.addEventListener("click", () => {
          editingBloodGroup = null;
          if (latestState) renderState(latestState);
        });
      });
      grid.querySelectorAll("[data-blood-save]").forEach((btn) => {
        btn.addEventListener("click", async () => {
          const g = btn.getAttribute("data-blood-save");
          const inp = grid.querySelector(`[data-blood-input="${g}"]`);
          const units = Math.max(0, parseInt(inp ? inp.value : editingBloodUnits, 10) || 0);
          editingBloodGroup = null;
          await apiRequest("PATCH", `/api/hospital/${staffHosp.id}/blood-stock`, {
            blood_group: g,
            units,
          });
        });
      });
    }

    document.getElementById("xfer-table-body").innerHTML = (state.blood_transfers || [])
      .map(
        (x) => `
        <tr>
          <td class="px-gutter-lg py-gutter-md font-mono text-mono-sm text-light-primary">${x.xfer_id}</td>
          <td class="px-gutter-lg py-gutter-md font-body text-body-sm">${x.from_hospital} → ${x.to_hospital}</td>
          <td class="px-gutter-lg py-gutter-md font-mono text-mono-sm">${x.blood_group} x${x.units}</td>
          <td class="px-gutter-lg py-gutter-md font-mono text-mono-sm">${x.eta_min > 0 ? x.eta_min + " min" : "Arrived"}</td>
          <td class="px-gutter-lg py-gutter-md"><span class="px-gutter-sm py-gutter-xs rounded-full bg-corridor-green-container text-on-corridor-green-container font-label text-label-sm">${x.status}</span></td>
        </tr>`
      )
      .join("");

    const latestDonor = (state.donor_alert_counts || [])[0];
    if (latestDonor) {
      const below = latestDonor.below_threshold_groups || [];
      document.getElementById("agg-below-count").textContent = String(below.length);
      document.getElementById("agg-below-groups").textContent = below.join(", ") || "None";
      document.getElementById("agg-alerts-sent").textContent = String(latestDonor.alerts_sent);
      document.getElementById("agg-responses-count").textContent = String(latestDonor.responses_count);
    }

    // Connection Health Footer
    const health = state.health || {};
    document.getElementById("health-mqtt").textContent = `Mosquitto MQTT: ${health.mqtt_connected ? "CONNECTED" : "STANDBY"}`;
    document.getElementById("health-node1").textContent = `Node 1 (Vitals): ${health.node1_online ? "ONLINE" : "STALE"}`;
    document.getElementById("health-node2").textContent = `Node 2 (Beds/O2): ${health.node2_online ? "ONLINE" : "STALE"}`;
    document.getElementById("health-node3").textContent = `Node 3 (Signals): ${health.node3_online ? "ACTIVE" : "STANDBY"}`;
  }

  // ---------------- 6. WebSocket Live Stream ----------------
  function connectWS() {
    const proto = window.location.protocol === "https:" ? "wss:" : "ws:";
    const wsPill = document.getElementById("health-ws");
    ws = new WebSocket(`${proto}//${window.location.host}/ws/live`);

    ws.onopen = () => {
      wsPill.textContent = "WS /ws/live: CONNECTED";
    };
    ws.onmessage = (event) => {
      try {
        renderState(JSON.parse(event.data));
      } catch (_) {}
    };
    ws.onclose = () => {
      wsPill.textContent = "WS /ws/live: RECONNECTING";
      setTimeout(connectWS, 2000);
    };
  }

  // ---------------- 7. Button & Control Wiring ----------------
  function wireControls() {
    // Hospital Selector Dropdown
    document.getElementById("hospital-selector").addEventListener("change", (e) => {
      selectedHospitalId = e.target.value;
      editingBloodGroup = null;
      if (latestState) renderState(latestState);
    });

    // Demo Mode Play / Pause / Reset
    document.getElementById("demo-play-btn").addEventListener("click", () =>
      apiRequest("POST", "/api/demo/toggle", { action: "play" })
    );
    document.getElementById("demo-pause-btn").addEventListener("click", () =>
      apiRequest("POST", "/api/demo/toggle", { action: "pause" })
    );
    document.getElementById("demo-reset-btn").addEventListener("click", () =>
      apiRequest("POST", "/api/demo/toggle", { action: "reset" })
    );

    // ER Pre-Arrival: Confirm Bed & Confirm Blood
    document.getElementById("btn-confirm-bed").addEventListener("click", async () => {
      const amb = (latestState?.ambulances || []).find((a) => a.case_id === selectedCaseId);
      const hospId = amb?.target_hospital_id || selectedHospitalId;
      const hosp = (latestState?.hospitals || []).find((h) => h.id === hospId);
      await apiRequest("POST", `/api/hospital/${hospId}/staff-confirm`, {
        icu_free_staff: hosp ? hosp.icu_free_sensor : 4,
        confirm_ready: true,
        actor: "ER-Staff",
      });
      document.getElementById("status-bed").textContent = "Bed Confirmed";
    });

    document.getElementById("btn-confirm-blood").addEventListener("click", async () => {
      const amb = (latestState?.ambulances || []).find((a) => a.case_id === selectedCaseId);
      const hospId = amb?.target_hospital_id || selectedHospitalId;
      const bg = amb && amb.blood_group !== "UNKNOWN" ? amb.blood_group : "O-Neg";
      await apiRequest("POST", `/api/hospital/${hospId}/blood-confirm`, {
        blood_group: bg,
        units: 4,
        actor: "ER-BloodBank",
      });
      document.getElementById("status-blood").textContent = "Blood Confirmed";
    });

    // Insurance Scheme T&C Drawer + Approve / Flag
    const tcBtn = document.getElementById("toggle-scheme-tc");
    const tcDrawer = document.getElementById("scheme-tc-drawer");
    tcBtn.addEventListener("click", () => {
      const expanded = tcBtn.getAttribute("aria-expanded") === "true";
      tcBtn.setAttribute("aria-expanded", expanded ? "false" : "true");
      tcDrawer.hidden = expanded;
    });

    document.getElementById("btn-approve-scheme").addEventListener("click", async () => {
      const amb = (latestState?.ambulances || []).find((a) => a.case_id === selectedCaseId);
      if (!amb) return;
      await apiRequest("POST", `/api/case/${amb.case_id}/scheme-confirm`, {
        status: "APPROVED",
        scheme_code: amb.scheme || "CMCHIS",
        hospital_id: amb.target_hospital_id || selectedHospitalId,
        notes: "Verified by ER Desk",
        staff_actor: "ER-Desk-Staff",
      });
    });

    document.getElementById("btn-flag-scheme").addEventListener("click", async () => {
      const amb = (latestState?.ambulances || []).find((a) => a.case_id === selectedCaseId);
      if (!amb) return;
      await apiRequest("POST", `/api/case/${amb.case_id}/scheme-confirm`, {
        status: "FLAGGED",
        scheme_code: amb.scheme || "CMCHIS",
        hospital_id: amb.target_hospital_id || selectedHospitalId,
        notes: "Requires helpdesk document check",
        staff_actor: "ER-Desk-Staff",
      });
    });

    // Command Map Actions
    document.getElementById("btn-dispatch-unknown").addEventListener("click", () =>
      apiRequest("POST", "/api/dispatch", {
        ambulance_id: "108-TN01",
        triage_level: 1,
        blood_group: "UNKNOWN",
        scheme: "CMCHIS",
        specialist_needed: "Trauma",
        lat: 13.0067,
        lon: 80.2206,
      })
    );

    document.getElementById("btn-road-blocked").addEventListener("click", () =>
      apiRequest("POST", "/api/driver/road-blocked", {
        ambulance_id: "108-TN01",
        junction_id: "J2",
        reason: "Road blocked at Teynampet / Gemini Flyover",
      })
    );

    document.getElementById("btn-release-hold").addEventListener("click", () => {
      const holdId = latestState?.holds?.[0]?.hold_id || "HOLD-105";
      return apiRequest("POST", `/api/hold/${holdId}/release`, {});
    });

    // Replenishment Actions
    document.getElementById("btn-blood-new-xfer").addEventListener("click", () =>
      apiRequest("POST", "/api/blood/transfer-request", {
        from_hospital: "ROYAPETTAH",
        to_hospital: selectedHospitalId,
        blood_group: "O-Neg",
        units: 2,
      })
    );

    document.getElementById("btn-trigger-replenish").addEventListener("click", () => {
      const bg = document.getElementById("donor-group-select").value;
      const zone = document.getElementById("donor-zone-select").value;
      return apiRequest("POST", "/api/donor/opt-in", {
        blood_group: bg,
        zone,
        radius_km: 5,
        trigger_alert: true,
      });
    });
  }

  // ---------------- Boot ----------------
  initMap();
  wireControls();
  fetchStateOnce();
  connectWS();
})();
