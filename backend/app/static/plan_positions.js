// Editor de posição dos estandes na planta (painel administrativo).
//
// Zoom e movimentação vêm de `plan_viewer.js`. As posições são gravadas em
// fração da imagem (0 a 1): não dependem do tamanho da tela nem do zoom.
// Nada aqui calcula rotas nem toca nos grafos.
(() => {
  "use strict";

  const root = document.getElementById("positions");
  if (!root) return;
  const data = JSON.parse(document.getElementById("editor-data").textContent);
  const csrf = root.dataset.csrf;
  const W = data.plan.width;
  const H = data.plan.height;
  const editable = data.editable;

  const viewport = document.getElementById("viewport");
  const stage = document.getElementById("stage");
  const markers = document.getElementById("markers");
  const zoomLevel = document.getElementById("zoom-level");
  const list = document.getElementById("stand-list");
  const filter = document.getElementById("filter");
  const progress = document.getElementById("progress");
  const message = document.getElementById("message");
  const showLabels = document.getElementById("show-labels");
  const panel = {
    box: document.getElementById("selected"),
    title: document.getElementById("selected-title"),
    label: document.getElementById("selected-label"),
    status: document.getElementById("selected-status"),
    help: document.getElementById("selected-help"),
    clear: document.getElementById("clear-position"),
    close: document.getElementById("deselect"),
  };

  const stands = new Map(data.stands.map((s) => [s.id, s]));
  let selectedId = null;
  let saving = false;

  const viewer = window.ExpoGoPlanViewer({
    viewport, stage, zoomLevel, width: W, height: H,
    onTap: (target, x, y) => handleTap(target, x, y),
    onEscape: () => select(null),
  });

  function handleTap(target, clientX, clientY) {
    const marker = target.closest && target.closest(".marker");
    if (marker) {
      select(Number(marker.dataset.id));
      return;
    }
    if (!editable || selectedId === null || saving) return;
    const p = viewer.toRelative(clientX, clientY);
    if (p.x < 0 || p.x > 1 || p.y < 0 || p.y > 1) {
      showMessage("Clique dentro da planta.");
      return;
    }
    save(selectedId, p.x, p.y);
  }

  // ------------------------------------------------------------ servidor

  async function post(url, fields) {
    const body = new FormData();
    body.append("csrf", csrf);
    for (const [k, v] of Object.entries(fields)) body.append(k, String(v));
    let response;
    try {
      response = await fetch(url, {
        method: "POST", body, headers: { Accept: "application/json" },
        credentials: "same-origin",
      });
    } catch {
      throw new Error("Sem conexão com o painel. Nada foi gravado.");
    }
    if (response.status === 403) {
      throw new Error("Sessão expirada. Recarregue a página; nada foi gravado.");
    }
    let json = null;
    try { json = await response.json(); } catch { /* resposta sem JSON */ }
    if (!response.ok) {
      throw new Error((json && json.error) || `Não foi possível gravar (${response.status}).`);
    }
    return json;
  }

  async function save(id, x, y) {
    saving = true;
    showMessage(null);
    viewport.classList.add("busy");
    try {
      const updated = await post(data.saveUrl, { stand_id: id, x, y });
      Object.assign(stands.get(id), updated);
      render();
    } catch (err) {
      showMessage(err.message);
    } finally {
      saving = false;
      viewport.classList.remove("busy");
    }
  }

  async function clearPosition(id) {
    saving = true;
    showMessage(null);
    try {
      const updated = await post(`${data.saveUrl}/${id}/remover`, {});
      Object.assign(stands.get(id), updated);
      render();
    } catch (err) {
      showMessage(err.message);
    } finally {
      saving = false;
    }
  }

  // ------------------------------------------------------------ tela

  const positioned = (s) => s.x !== null && s.y !== null;

  function showMessage(text) {
    message.hidden = !text;
    message.textContent = text || "";
  }

  // Vindo da lista, centraliza o estande posicionado; vindo do mapa, não
  // mexe na vista.
  function select(id, { center = false } = {}) {
    selectedId = id;
    showMessage(null);
    const stand = id === null ? null : stands.get(id);
    if (center && stand && positioned(stand)) viewer.centerOn(stand.x, stand.y);
    render();
  }

  function renderMarkers() {
    markers.replaceChildren();
    for (const s of stands.values()) {
      if (!positioned(s)) continue;
      const m = document.createElement("div");
      m.className = "marker" + (s.id === selectedId ? " selected" : "");
      m.dataset.id = s.id;
      m.style.left = `${s.x * 100}%`;
      m.style.top = `${s.y * 100}%`;
      m.title = s.label ? `${s.code} — ${s.label}` : s.code;
      const dot = document.createElement("span");
      dot.className = "dot";
      const tag = document.createElement("span");
      tag.className = "tag";
      tag.textContent = s.code;
      m.append(dot, tag);
      markers.append(m);
    }
  }

  function renderList() {
    const query = filter.value.trim().toLowerCase();
    const mode = document.querySelector('input[name="show"]:checked').value;
    list.replaceChildren();
    let shown = 0;
    for (const s of stands.values()) {
      const done = positioned(s);
      if (mode === "sem" && done) continue;
      if (mode === "com" && !done) continue;
      if (query && !`${s.code} ${s.label}`.toLowerCase().includes(query)) continue;
      shown += 1;
      const li = document.createElement("li");
      const b = document.createElement("button");
      b.type = "button";
      b.dataset.id = s.id;
      b.setAttribute("aria-pressed", String(s.id === selectedId));
      const name = document.createElement("span");
      const code = document.createElement("strong");
      code.textContent = s.code;
      name.append(code);
      if (s.label) {
        const small = document.createElement("small");
        small.textContent = s.label;
        name.append(small);
      }
      const badge = document.createElement("span");
      badge.className = done ? "badge com" : "badge sem";
      badge.textContent = done ? "Posicionado" : "Sem posição";
      b.append(name, badge);
      b.addEventListener("click", () =>
        select(s.id === selectedId ? null : s.id, { center: true }));
      li.append(b);
      list.append(li);
    }
    if (shown === 0) {
      const li = document.createElement("li");
      li.className = "empty";
      li.textContent = stands.size ? "Nenhum estande neste filtro." : "Nenhum estande nesta planta.";
      list.append(li);
    }
  }

  function renderProgress() {
    const total = stands.size;
    const done = [...stands.values()].filter(positioned).length;
    progress.textContent =
      `${done} de ${total} estande(s) posicionado(s) · ${total - done} sem posição`;
  }

  function renderPanel() {
    const s = selectedId === null ? null : stands.get(selectedId);
    panel.box.hidden = !s;
    viewport.classList.toggle("placing", Boolean(s) && editable);
    if (!s) return;
    panel.title.textContent = `Estande ${s.code}`;
    panel.label.textContent = s.label || "";
    if (positioned(s)) {
      const px = Math.round(s.x * W);
      const py = Math.round(s.y * H);
      panel.status.textContent =
        `Posicionado em ${(s.x * 100).toFixed(2)}% × ${(s.y * 100).toFixed(2)}% ` +
        `(pixel ${px}, ${py} da imagem).`;
    } else {
      panel.status.textContent = "Ainda sem posição nesta planta.";
    }
    if (panel.help) {
      panel.help.textContent = positioned(s)
        ? "Clique em outro ponto da planta para mover o estande."
        : s.withoutPlan
          ? "Clique na planta para posicioná-lo. Ele está sem planta e passa a ser desta."
          : "Clique na planta para posicioná-lo.";
    }
    if (panel.clear) panel.clear.hidden = !positioned(s);
  }

  function render() {
    renderMarkers();
    renderList();
    renderProgress();
    renderPanel();
  }

  filter.addEventListener("input", renderList);
  document.querySelectorAll('input[name="show"]').forEach((r) =>
    r.addEventListener("change", renderList));
  showLabels.addEventListener("change", () =>
    viewport.classList.toggle("hide-labels", !showLabels.checked));
  panel.close.addEventListener("click", () => select(null));
  if (panel.clear) {
    panel.clear.addEventListener("click", () => {
      if (selectedId !== null && !saving) clearPosition(selectedId);
    });
  }

  render();
})();
