(() => {
  const LS_URL = "bin_supabase_url";
  const LS_KEY = "bin_supabase_key";

  const state = {
    sb: null,
    adminUser: null,
    groups: [],
    users: [],
    bins: [],
    logs: [],
    filteredLogs: [],
    deviceRequests: [],
    userDevices: [],
    map: null,
    markersLayer: null,
  };

  const $ = (id) => document.getElementById(id);

  function esc(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function getConfig() {
    const base = window.APP_CONFIG || {};
    const url = localStorage.getItem(LS_URL) || base.SUPABASE_URL || "";
    const key = localStorage.getItem(LS_KEY) || base.SUPABASE_ANON_KEY || "";
    const domain = base.AUTH_EMAIL_DOMAIN || "bin-app.local";
    return { url: url.trim(), key: key.trim(), domain };
  }

  function initSupabase() {
    const { url, key } = getConfig();
    if (!url || !key || url.includes("YOUR-PROJECT-ID")) {
      return null;
    }
    state.sb = window.supabase.createClient(url, key);
    return state.sb;
  }

  function fmtDate(iso) {
    if (!iso) return "-";
    return new Date(iso).toLocaleString("id-ID", {
      dateStyle: "short",
      timeStyle: "short",
    });
  }

  // ----------------------------------------------------------------
  // AUTH & INIT
  // ----------------------------------------------------------------
  async function checkSession() {
    const cfg = getConfig();
    $("cfg-url").value = cfg.url.includes("YOUR-PROJECT-ID") ? "" : cfg.url;
    $("cfg-key").value = cfg.key.includes("YOUR-ANON") ? "" : cfg.key;

    if (!initSupabase()) {
      $("supabase-setup-details").open = true;
      return;
    }

    const { data } = await state.sb.auth.getSession();
    if (data?.session) {
      await loadAdminProfileAndEnter(data.session.user.id);
    }
  }

  async function loadAdminProfileAndEnter(userId) {
    const { data: profile, error } = await state.sb
      .from("users")
      .select("id, nip, full_name, role, is_active")
      .eq("id", userId)
      .single();

    if (error || !profile || profile.role !== "admin" || !profile.is_active) {
      await state.sb.auth.signOut();
      $("login-error").textContent = "Akses ditolak. Hanya akun Admin aktif yang dapat masuk.";
      return;
    }

    state.adminUser = profile;
    $("admin-name-label").textContent = `${profile.full_name} (${profile.nip})`;
    $("login-view").classList.add("hidden");
    $("app-view").classList.remove("hidden");

    initDefaultLogDates();
    await refreshAll();
  }

  function initDefaultLogDates() {
    const today = new Date().toISOString().slice(0, 10);
    $("log-date-from").value = today;
    $("log-date-to").value = today;
  }

  // ----------------------------------------------------------------
  // DATA LOADING
  // ----------------------------------------------------------------
  async function refreshAll() {
    await Promise.all([
      loadGroups(),
      loadUsers(),
      loadBins(),
      loadLogs(),
      loadDeviceRequests(),
      loadUserDevices(),
    ]);
    populateGroupSelects();
    renderKPIs();
    renderMapMarkers();
    renderBinsTable();
    renderDeviceRequestsTable();
    renderUserDevicesTable();
    renderGroupsAndUsers();
  }

  async function loadGroups() {
    const { data } = await state.sb.from("groups").select("*").order("group_name");
    state.groups = data || [];
  }

  async function loadUsers() {
    const { data } = await state.sb.from("users").select("*").order("nip");
    state.users = data || [];
  }

  async function loadBins() {
    const { data } = await state.sb.from("bins").select("*").order("qr_code");
    state.bins = data || [];
  }

  async function loadLogs() {
    const from = $("log-date-from").value;
    const to = $("log-date-to").value;

    let query = state.sb
      .from("pickup_logs")
      .select("*")
      .order("scanned_at", { ascending: false })
      .limit(500);

    if (from) query = query.gte("scanned_at", `${from}T00:00:00`);
    if (to) query = query.lte("scanned_at", `${to}T23:59:59`);

    const { data } = await query;
    state.logs = data || [];
    applyLogFilters();
  }

  async function loadDeviceRequests() {
    const { data } = await state.sb
      .from("device_requests")
      .select("*")
      .order("created_at", { ascending: false });
    state.deviceRequests = data || [];
  }

  async function loadUserDevices() {
    const { data } = await state.sb
      .from("user_devices")
      .select("*")
      .eq("is_active", true)
      .order("registered_at", { ascending: false });
    state.userDevices = data || [];
  }

  // ----------------------------------------------------------------
  // HELPERS LOOKUP
  // ----------------------------------------------------------------
  const groupName = (id) => state.groups.find((g) => g.id === id)?.group_name || "-";
  const userObj = (id) => state.users.find((u) => u.id === id);
  const binObj = (id) => state.bins.find((b) => b.id === id);

  function populateGroupSelects() {
    const selects = [$("map-filter-group"), $("log-filter-group")];
    for (const sel of selects) {
      const current = sel.value;
      sel.innerHTML = `<option value="">Semua Kelompok</option>`;
      state.groups.forEach((g) => {
        const opt = document.createElement("option");
        opt.value = g.id;
        opt.textContent = g.group_name;
        sel.appendChild(opt);
      });
      sel.value = current;
    }
  }

  // ----------------------------------------------------------------
  // KPI
  // ----------------------------------------------------------------
  function renderKPIs() {
    const registered = state.bins.filter((b) => b.status !== "unregistered").length;
    const damaged = state.bins.filter((b) => b.status === "damaged").length;
    const pendingReq = state.deviceRequests.filter((r) => r.status === "pending").length;

    const todayStr = new Date().toISOString().slice(0, 10);
    const todayBinIds = new Set(
      state.logs
        .filter((l) => (l.scanned_at || "").slice(0, 10) === todayStr)
        .map((l) => l.bin_id)
    );

    $("kpi-registered").textContent = registered;
    $("kpi-today").textContent = todayBinIds.size;
    $("kpi-damaged").textContent = damaged;
    $("kpi-devreq").textContent = pendingReq;
  }

  // ----------------------------------------------------------------
  // TAB 1: MAP (LEAFLET)
  // ----------------------------------------------------------------
  function ensureMap() {
    if (state.map) return;
    state.map = L.map("map").setView([-6.2, 106.816666], 12);
    L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
      attribution: "&copy; OpenStreetMap",
      maxZoom: 19,
    }).addTo(state.map);
    state.markersLayer = L.layerGroup().addTo(state.map);
  }

  function renderMapMarkers() {
    ensureMap();
    state.markersLayer.clearLayers();

    const fGroup = $("map-filter-group").value;
    const fStatus = $("map-filter-status").value;
    const todayStr = new Date().toISOString().slice(0, 10);
    const todayBinIds = new Set(
      state.logs
        .filter((l) => (l.scanned_at || "").slice(0, 10) === todayStr)
        .map((l) => l.bin_id)
    );

    const points = [];
    state.bins.forEach((b) => {
      if (b.latitude == null || b.longitude == null) return;
      if (fGroup && b.group_id !== fGroup) return;
      if (fStatus && b.status !== fStatus) return;

      let color = "#2563eb"; // active belum diangkut
      if (b.status === "damaged") color = "#d97706";
      else if (b.status === "missing") color = "#475569";
      else if (todayBinIds.has(b.id)) color = "#16a34a";

      const marker = L.circleMarker([b.latitude, b.longitude], {
        radius: 8,
        fillColor: color,
        color: "#ffffff",
        weight: 2,
        fillOpacity: 0.9,
      });

      marker.bindPopup(`
        <strong>${esc(b.qr_code)}</strong><br/>
        Status: <b>${esc(b.status)}</b>${b.repair_status ? ` (${esc(b.repair_status)})` : ""}<br/>
        Kelompok: ${esc(groupName(b.group_id))}<br/>
        Lokasi: ${esc(b.district || "-")} / ${esc(b.landmark || "-")}<br/>
        Warna/Kapasitas: ${esc(b.color || "-")} / ${esc(b.capacity || "-")}
      `);

      marker.addTo(state.markersLayer);
      points.push([b.latitude, b.longitude]);
    });

    if (points.length > 0) {
      state.map.fitBounds(points, { padding: [30, 30], maxZoom: 16 });
    }
  }

  // ----------------------------------------------------------------
  // TAB 2: LOGS & EXPORT CSV
  // ----------------------------------------------------------------
  function applyLogFilters() {
    const fGroup = $("log-filter-group").value;
    const fFlag = $("log-filter-flag").value;

    state.filteredLogs = state.logs.filter((l) => {
      if (fGroup && l.group_id !== fGroup) return false;
      if (fFlag === "out_of_range" && !l.is_out_of_range) return false;
      if (fFlag === "cross_route" && !l.is_cross_route) return false;
      if (fFlag === "offline" && !l.is_offline_sync) return false;
      if (fFlag === "damaged" && !(l.quick_tags || []).includes("Bin Rusak")) return false;
      return true;
    });

    renderLogsTable();
  }

  function renderLogsTable() {
    const tbody = $("logs-tbody");
    if (state.filteredLogs.length === 0) {
      tbody.innerHTML = `<tr><td colspan="8" style="text-align:center;color:var(--muted)">Tidak ada data pengangkutan.</td></tr>`;
      return;
    }

    tbody.innerHTML = state.filteredLogs
      .map((l) => {
        const b = binObj(l.bin_id);
        const u = userObj(l.driver_id);
        const tags = (l.quick_tags || [])
          .map((t) => {
            const cls = t === "Bin Rusak" ? "badge-danger" : "badge-info";
            return `<span class="badge ${cls}">${esc(t)}</span>`;
          })
          .join("");

        const flags = [
          l.is_out_of_range ? `<span class="badge badge-warning">&gt;50m</span>` : "",
          l.is_cross_route ? `<span class="badge badge-warning">Lintas Rute</span>` : "",
          l.is_offline_sync ? `<span class="badge">Offline</span>` : "",
        ].join("");

        const photoBtn = l.photo_url
          ? `<button class="btn btn-secondary btn-sm" onclick="window.__showPhoto('${esc(l.photo_url)}','${esc(b?.qr_code || "")}')">Lihat</button>`
          : "-";

        return `
          <tr>
            <td>${esc(fmtDate(l.scanned_at))}</td>
            <td><strong>${esc(b?.qr_code || "-")}</strong></td>
            <td>${esc(groupName(l.group_id))}</td>
            <td>${esc(u ? `${u.full_name} (${u.nip})` : "-")}</td>
            <td>${l.distance_meters != null ? `${Math.round(l.distance_meters)} m` : "-"}</td>
            <td>${tags}${flags}</td>
            <td>${esc(l.note || "-")}</td>
            <td>${photoBtn}</td>
          </tr>
        `;
      })
      .join("");
  }

  function exportLogsCsv() {
    const rows = [
      ["Waktu Scan", "QR Bin", "Kelompok", "NIP Driver", "Nama Driver", "Jarak (m)", "Out of Range", "Lintas Rute", "Offline Sync", "Quick Tags", "Catatan", "Foto URL"],
      ...state.filteredLogs.map((l) => {
        const b = binObj(l.bin_id);
        const u = userObj(l.driver_id);
        return [
          fmtDate(l.scanned_at),
          b?.qr_code || "",
          groupName(l.group_id),
          u?.nip || "",
          u?.full_name || "",
          l.distance_meters != null ? Math.round(l.distance_meters) : "",
          l.is_out_of_range ? "YA" : "TIDAK",
          l.is_cross_route ? "YA" : "TIDAK",
          l.is_offline_sync ? "YA" : "TIDAK",
          (l.quick_tags || []).join("; "),
          l.note || "",
          l.photo_url || "",
        ];
      }),
    ];

    const csvContent =
      "\uFEFF" +
      rows
        .map((r) => r.map((v) => `"${String(v).replace(/"/g, '""')}"`).join(","))
        .join("\r\n");

    const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `riwayat-bin-${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  }

  // ----------------------------------------------------------------
  // TAB 3: BINS & REPAIR STATUS
  // ----------------------------------------------------------------
  function renderBinsTable() {
    const fStatus = $("bin-filter-status").value;
    const list = state.bins.filter((b) => !fStatus || b.status === fStatus);
    const tbody = $("bins-tbody");

    if (list.length === 0) {
      tbody.innerHTML = `<tr><td colspan="6" style="text-align:center;color:var(--muted)">Tidak ada data bin.</td></tr>`;
      return;
    }

    tbody.innerHTML = list
      .map((b) => {
        const statusCls =
          b.status === "active"
            ? "badge-success"
            : b.status === "damaged"
            ? "badge-warning"
            : b.status === "missing"
            ? "badge-danger"
            : "";

        const repairCtrl =
          b.status === "damaged" || b.repair_status
            ? `
            <select onchange="window.__updateRepair('${b.id}', this.value)">
              <option value="">-- Pilih --</option>
              <option value="on_review" ${b.repair_status === "on_review" ? "selected" : ""}>On Review</option>
              <option value="penanganan" ${b.repair_status === "penanganan" ? "selected" : ""}>Penanganan</option>
              <option value="selesai_ditangani" ${b.repair_status === "selesai_ditangani" ? "selected" : ""}>Selesai Ditangani (Aktifkan)</option>
            </select>
          `
            : "-";

        return `
          <tr>
            <td><strong>${esc(b.qr_code)}</strong></td>
            <td><span class="badge ${statusCls}">${esc(b.status)}</span></td>
            <td>${repairCtrl}</td>
            <td>${esc(groupName(b.group_id))}</td>
            <td>${esc(b.district || "-")} / ${esc(b.landmark || "-")}</td>
            <td>${esc(b.color || "-")} / ${esc(b.capacity || "-")}</td>
          </tr>
        `;
      })
      .join("");
  }

  window.__updateRepair = async (binId, repairStatus) => {
    if (!repairStatus) return;
    const { error } = await state.sb
      .from("bins")
      .update({ repair_status: repairStatus })
      .eq("id", binId);

    if (error) {
      alert("Gagal memperbarui status perbaikan: " + error.message);
      return;
    }
    await loadBins();
    renderKPIs();
    renderBinsTable();
    renderMapMarkers();
  };

  // ----------------------------------------------------------------
  // TAB 4: DEVICE APPROVAL
  // ----------------------------------------------------------------
  function renderDeviceRequestsTable() {
    const tbody = $("devreq-tbody");
    if (state.deviceRequests.length === 0) {
      tbody.innerHTML = `<tr><td colspan="6" style="text-align:center;color:var(--muted)">Belum ada permohonan ganti perangkat.</td></tr>`;
      return;
    }

    tbody.innerHTML = state.deviceRequests
      .map((r) => {
        const u = userObj(r.user_id);
        const userDevs = state.userDevices.filter((d) => d.user_id === r.user_id);

        let replaceSelect = "-";
        let actionHtml = `<span class="badge ${r.status === "approved" ? "badge-success" : "badge-danger"}">${esc(r.status)}</span>`;

        if (r.status === "pending") {
          replaceSelect = `
            <select id="replace-dev-${r.id}">
              <option value="">Otomatis (yang terlama)</option>
              ${userDevs
                .map(
                  (d) =>
                    `<option value="${d.id}">${esc(d.device_model || "HP")} (${esc(d.device_id.slice(0, 8))}...)</option>`
                )
                .join("")}
            </select>
          `;
          actionHtml = `
            <button class="btn btn-sm" onclick="window.__approveDevice('${r.id}')">Approve</button>
            <button class="btn btn-danger btn-sm" onclick="window.__rejectDevice('${r.id}')">Reject</button>
          `;
        }

        return `
          <tr>
            <td>${esc(fmtDate(r.created_at))}</td>
            <td>${esc(u ? `${u.full_name} (${u.nip})` : r.user_id)}</td>
            <td>${esc(r.new_device_model || "-")}<br/><small>${esc(r.new_device_id)}</small></td>
            <td>${esc(r.reason || "-")}</td>
            <td>${replaceSelect}</td>
            <td>${actionHtml}</td>
          </tr>
        `;
      })
      .join("");
  }

  function renderUserDevicesTable() {
    const tbody = $("devices-tbody");
    if (state.userDevices.length === 0) {
      tbody.innerHTML = `<tr><td colspan="5" style="text-align:center;color:var(--muted)">Belum ada perangkat terdaftar.</td></tr>`;
      return;
    }

    tbody.innerHTML = state.userDevices
      .map((d) => {
        const u = userObj(d.user_id);
        return `
          <tr>
            <td>${esc(u ? `${u.full_name} (${u.nip})` : d.user_id)}</td>
            <td>${esc(d.device_model || "-")}</td>
            <td><small>${esc(d.device_id)}</small></td>
            <td>${esc(fmtDate(d.registered_at))}</td>
            <td>
              <button class="btn btn-danger btn-sm" onclick="window.__deactivateDevice('${d.id}')">Nonaktifkan</button>
            </td>
          </tr>
        `;
      })
      .join("");
  }

  window.__approveDevice = async (reqId) => {
    const sel = document.getElementById(`replace-dev-${reqId}`);
    const replaceId = sel?.value || null;
    const { error } = await state.sb.rpc("approve_device_request", {
      p_request_id: reqId,
      p_replace_device_id: replaceId,
    });
    if (error) {
      alert("Gagal approve: " + error.message);
      return;
    }
    await Promise.all([loadDeviceRequests(), loadUserDevices()]);
    renderKPIs();
    renderDeviceRequestsTable();
    renderUserDevicesTable();
  };

  window.__rejectDevice = async (reqId) => {
    const { error } = await state.sb
      .from("device_requests")
      .update({
        status: "rejected",
        reviewed_by: state.adminUser.id,
        reviewed_at: new Date().toISOString(),
      })
      .eq("id", reqId);
    if (error) {
      alert("Gagal reject: " + error.message);
      return;
    }
    await loadDeviceRequests();
    renderKPIs();
    renderDeviceRequestsTable();
  };

  window.__deactivateDevice = async (devId) => {
    if (!confirm("Nonaktifkan perangkat ini?")) return;
    const { error } = await state.sb
      .from("user_devices")
      .update({ is_active: false })
      .eq("id", devId);
    if (error) {
      alert("Gagal menonaktifkan: " + error.message);
      return;
    }
    await loadUserDevices();
    renderUserDevicesTable();
  };

  // ----------------------------------------------------------------
  // TAB 5: QR GENERATOR
  // ----------------------------------------------------------------
  function generateQrBatch() {
    const prefix = $("qr-prefix").value || "BIN-";
    const start = parseInt($("qr-start").value || "1", 10);
    const end = parseInt($("qr-end").value || "20", 10);
    const grid = $("qr-grid");
    grid.innerHTML = "";

    for (let i = start; i <= end; i++) {
      const code = `${prefix}${String(i).padStart(3, "0")}`;
      const item = document.createElement("div");
      item.className = "qr-item";

      const box = document.createElement("div");
      box.className = "qr-code-box";
      const label = document.createElement("div");
      label.className = "qr-label";
      label.textContent = code;

      item.appendChild(box);
      item.appendChild(label);
      grid.appendChild(item);

      new window.QRCode(box, {
        text: code,
        width: 110,
        height: 110,
        correctLevel: window.QRCode.CorrectLevel.M,
      });
    }
  }

  // ----------------------------------------------------------------
  // TAB 6: GROUPS & USERS
  // ----------------------------------------------------------------
  function renderGroupsAndUsers() {
    $("groups-tbody").innerHTML = state.groups
      .map(
        (g) => `
      <tr>
        <td><strong>${esc(g.group_name)}</strong></td>
        <td>${esc(g.vehicle_plate || "-")}</td>
        <td>${esc(g.route_area || "-")}</td>
        <td>${g.driver_only ? '<span class="badge badge-info">Driver Only</span>' : "Dengan Kru"}</td>
      </tr>
    `
      )
      .join("");

    $("users-tbody").innerHTML = state.users
      .map(
        (u) => `
      <tr>
        <td><strong>${esc(u.nip)}</strong></td>
        <td>${esc(u.full_name)}</td>
        <td>${esc(u.role)}</td>
        <td>${esc(groupName(u.group_id))}</td>
        <td>${u.is_active ? '<span class="badge badge-success">Aktif</span>' : '<span class="badge badge-danger">Nonaktif</span>'}</td>
      </tr>
    `
      )
      .join("");
  }

  // ----------------------------------------------------------------
  // MODAL FOTO & EVENTS
  // ----------------------------------------------------------------
  window.__showPhoto = (url, title) => {
    $("modal-title").textContent = `Foto Bukti - ${title}`;
    $("modal-img").src = url;
    $("photo-modal").classList.remove("hidden");
  };

  function bindEvents() {
    $("btn-save-cfg").addEventListener("click", () => {
      const url = $("cfg-url").value.trim();
      const key = $("cfg-key").value.trim();
      if (!url || !key) return alert("Isi Project URL dan Anon Key.");
      localStorage.setItem(LS_URL, url);
      localStorage.setItem(LS_KEY, key);
      initSupabase();
      alert("Koneksi Supabase disimpan di browser.");
    });

    $("login-form").addEventListener("submit", async (e) => {
      e.preventDefault();
      $("login-error").textContent = "";
      if (!state.sb && !initSupabase()) {
        $("login-error").textContent = "Isi Pengaturan Koneksi Supabase terlebih dahulu.";
        return;
      }
      const nip = $("login-nip").value.trim();
      const password = $("login-password").value;
      const { domain } = getConfig();
      const email = `${nip}@${domain}`;

      const { data, error } = await state.sb.auth.signInWithPassword({ email, password });
      if (error) {
        $("login-error").textContent = "Login gagal: " + error.message;
        return;
      }
      await loadAdminProfileAndEnter(data.user.id);
    });

    $("btn-logout").addEventListener("click", async () => {
      await state.sb.auth.signOut();
      location.reload();
    });

    $("btn-refresh-all").addEventListener("click", refreshAll);

    document.querySelectorAll(".tab-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        document.querySelectorAll(".tab-btn").forEach((b) => b.classList.remove("active"));
        document.querySelectorAll(".tab-panel").forEach((p) => p.classList.add("hidden"));
        btn.classList.add("active");
        $(btn.dataset.tab).classList.remove("hidden");
        if (btn.dataset.tab === "tab-map" && state.map) {
          setTimeout(() => state.map.invalidateSize(), 150);
        }
      });
    });

    $("map-filter-group").addEventListener("change", renderMapMarkers);
    $("map-filter-status").addEventListener("change", renderMapMarkers);
    $("btn-filter-logs").addEventListener("click", loadLogs);
    $("log-filter-group").addEventListener("change", applyLogFilters);
    $("log-filter-flag").addEventListener("change", applyLogFilters);
    $("btn-export-csv").addEventListener("click", exportLogsCsv);
    $("bin-filter-status").addEventListener("change", renderBinsTable);
    $("btn-gen-qr").addEventListener("click", generateQrBatch);
    $("btn-print-qr").addEventListener("click", () => window.print());
    $("btn-close-modal").addEventListener("click", () => $("photo-modal").classList.add("hidden"));
  }

  document.addEventListener("DOMContentLoaded", () => {
    bindEvents();
    checkSession();
  });
})();
