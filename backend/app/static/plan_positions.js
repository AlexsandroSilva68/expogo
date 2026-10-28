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

  const arrivalBox = {
    section: document.getElementById("arrival"),
    current: document.getElementById("arrival-current"),
    alignment: document.getElementById("arrival-alignment"),
    help: document.getElementById("arrival-help"),
    options: document.getElementById("arrival-options"),
    search: document.getElementById("arrival-search"),
    clear: document.getElementById("arrival-clear"),
    review: document.getElementById("arrival-review"),
    confirm: document.getElementById("arrival-confirm"),
  };
  // Destino de rota com nó de chegada ausente ou a revisar.
  const arrivalPending = (s) => s.navigable && (!s.arrivalNodeId || s.arrivalNeedsReview);
  const lines = document.getElementById("arrival-lines");

  const stands = new Map(data.stands.map((s) => [s.id, s]));
  let selectedId = null;
  let saving = false;
  // Opções de nó de chegada do estande selecionado (vindas do servidor).
  let arrival = null;
  let arrivalRequest = 0;

  const viewer = window.ExpoGoPlanViewer({
    viewport, stage, zoomLevel, width: W, height: H,
    onTap: (target, x, y) => handleTap(target, x, y),
    onEscape: () => select(null),
  });

  function handleTap(target, clientX, clientY) {
    // Candidato no mapa: só destaca na lista. A escolha é sempre pelo
    // botão "Escolher", nunca por proximidade ou por um clique no mapa.
    const candidate = target.closest && target.closest(".candidate");
    if (candidate) {
      const button = arrivalBox.options.querySelector(
        `[data-node="${CSS.escape(candidate.dataset.node)}"]`);
      if (button) button.focus();
      return;
    }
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
      if (id === selectedId) loadArrival();  // as distâncias mudaram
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
      if (id === selectedId) loadArrival();
    } catch (err) {
      showMessage(err.message);
    } finally {
      saving = false;
    }
  }

  // ------------------------------------------------------------ chegada

  async function loadArrival() {
    const s = selectedId === null ? null : stands.get(selectedId);
    if (!s || !data.hasGraph) {
      arrival = null;
      renderArrival();
      renderMarkers();
      return;
    }
    const ticket = ++arrivalRequest;
    const q = arrivalBox.search.value.trim();
    const url = `${data.arrivalUrl}/opcoes?stand_id=${s.id}&q=${encodeURIComponent(q)}`;
    try {
      const response = await fetch(url, { headers: { Accept: "application/json" },
                                          credentials: "same-origin" });
      const json = await response.json();
      if (ticket !== arrivalRequest) return;  // resposta antiga
      if (!response.ok) throw new Error(json.error || "Não foi possível carregar.");
      arrival = { standId: s.id, ...json };
    } catch (err) {
      if (ticket !== arrivalRequest) return;
      arrival = null;
      showMessage(err.message);
    }
    renderArrival();
    renderMarkers();
  }

  async function changeArrival(url, fields) {
    if (saving || selectedId === null) return;
    saving = true;
    showMessage(null);
    try {
      const updated = await post(url, fields);
      Object.assign(stands.get(selectedId), updated);
      render();
      await loadArrival();
    } catch (err) {
      showMessage(err.message);
    } finally {
      saving = false;
    }
  }

  const chooseArrival = (nodeId) =>
    changeArrival(data.arrivalUrl, { stand_id: selectedId, node_id: nodeId });
  const clearArrival = () =>
    changeArrival(`${data.arrivalUrl}/${selectedId}/remover`, {});
  const confirmArrival = () =>
    changeArrival(`${data.arrivalUrl}/${selectedId}/confirmar`, {});

  const px = (v) => `${Math.round(v)} px`;

  function describe(option) {
    const parts = [option.label];
    if (option.distancePx !== null) parts.push(`a ${px(option.distancePx)} na planta`);
    if (option.usedBy.length) parts.push(`também usado por ${option.usedBy.join(", ")}`);
    return parts.join(" · ");
  }

  function renderArrival() {
    const s = selectedId === null ? null : stands.get(selectedId);
    const box = arrivalBox;
    box.section.hidden = !s;
    if (!s) return;
    box.options.replaceChildren();
    if (!data.hasGraph) {
      box.current.textContent = "Esta revisão ainda não tem cópia do grafo.";
      box.alignment.hidden = true;
      box.help.textContent = "Envie a cópia em “Grafo e alinhamento” para associar o estande.";
      box.search.hidden = true;
      if (box.clear) box.clear.hidden = true;
      box.review.hidden = true;
      if (box.confirm) box.confirm.hidden = true;
      return;
    }
    box.search.hidden = false;
    const required = s.navigable
      ? " Obrigatório para publicar: o estande tem expositores."
      : "";
    if (arrival && arrival.current) {
      box.current.textContent =
        `Definido: ${arrival.current.nodeId} — ${describe(arrival.current)}.`;
    } else if (s.arrivalNodeId) {
      box.current.textContent = `Definido: ${s.arrivalNodeId}.`;
    } else {
      box.current.textContent = `Não definido.${required}`;
    }
    if (box.clear) box.clear.hidden = !s.arrivalNodeId;
    box.review.hidden = !(s.arrivalNodeId && s.arrivalNeedsReview);
    if (box.confirm) box.confirm.hidden = box.review.hidden;
    box.alignment.hidden = !arrival || arrival.alignmentValid;
    if (arrival && !arrival.alignmentValid) {
      box.alignment.textContent =
        `Alinhamento da planta: ${arrival.alignmentLabel}. As distâncias usam o ` +
        "alinhamento atual e podem estar deslocadas.";
    }
    if (!arrival) {
      box.help.textContent = "Carregando…";
      return;
    }
    box.help.textContent = arrival.query
      ? `${arrival.options.length} nó(s) de aproximação encontrado(s).`
      : arrival.positioned
        ? "Nós de aproximação mais próximos, pelo alinhamento. Confira na planta e escolha um."
        : "Posicione o estande para ver os nós mais próximos, ou procure pelo id.";
    arrival.options.forEach((o, i) => {
      const li = document.createElement("li");
      const text = document.createElement("span");
      const strong = document.createElement("strong");
      strong.textContent = arrival.query ? o.nodeId : `${i + 1}. ${o.nodeId}`;
      const small = document.createElement("small");
      small.textContent = describe(o);
      text.append(strong, small);
      li.append(text);
      if (o.nodeId === s.arrivalNodeId) {
        const badge = document.createElement("span");
        badge.className = "badge com";
        badge.textContent = "Atual";
        li.append(badge);
      } else if (editable) {
        const b = document.createElement("button");
        b.type = "button";
        b.dataset.node = o.nodeId;
        b.textContent = "Escolher";
        b.setAttribute("aria-label", `Escolher ${o.nodeId} como nó de chegada de ${s.code}`);
        b.addEventListener("click", () => chooseArrival(o.nodeId));
        li.append(b);
      }
      box.options.append(li);
    });
  }

  function renderArrivalLines(s) {
    lines.replaceChildren();
    if (!s || !arrival || arrival.standId !== s.id || !positioned(s)) return;
    const NS = "http://www.w3.org/2000/svg";
    const targets = [...arrival.options];
    if (arrival.current && !targets.some((o) => o.nodeId === arrival.current.nodeId)) {
      targets.push(arrival.current);
    }
    for (const o of targets) {
      const line = document.createElementNS(NS, "line");
      line.setAttribute("x1", s.x * W);
      line.setAttribute("y1", s.y * H);
      line.setAttribute("x2", o.x * W);
      line.setAttribute("y2", o.y * H);
      const current = o.nodeId === s.arrivalNodeId;
      line.setAttribute("class", current ? "arrival-line current" : "arrival-line");
      lines.append(line);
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
    const changed = id !== selectedId;
    selectedId = id;
    showMessage(null);
    const stand = id === null ? null : stands.get(id);
    if (center && stand && positioned(stand)) viewer.centerOn(stand.x, stand.y);
    if (changed) {
      arrival = null;
      arrivalBox.search.value = "";
    }
    render();
    if (changed) loadArrival();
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
    // Candidatos a nó de chegada do estande selecionado (numerados como na
    // lista) e o nó atual.
    const s = selectedId === null ? null : stands.get(selectedId);
    renderArrivalLines(s);
    if (!s || !arrival || arrival.standId !== s.id) return;
    const items = arrival.options.map((o, i) => [o, arrival.query ? "•" : String(i + 1)]);
    if (arrival.current && !arrival.options.some((o) => o.nodeId === arrival.current.nodeId)) {
      items.push([arrival.current, "✓"]);
    }
    for (const [o, mark] of items) {
      const c = document.createElement("div");
      const current = o.nodeId === s.arrivalNodeId;
      c.className = "candidate" + (current ? " current" : "");
      c.dataset.node = o.nodeId;
      c.style.left = `${o.x * 100}%`;
      c.style.top = `${o.y * 100}%`;
      c.title = `${o.nodeId} — ${describe(o)}`;
      const dot = document.createElement("span");
      dot.className = "dot";
      dot.textContent = current ? "✓" : mark;
      c.append(dot);
      markers.append(c);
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
      if (mode === "chegada" && !arrivalPending(s)) continue;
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
      if (arrivalPending(s)) {
        const missing = document.createElement("span");
        missing.className = "badge sem";
        missing.textContent = s.arrivalNodeId ? "Revisar chegada" : "Sem chegada";
        b.append(missing);
      }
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
    const all = [...stands.values()];
    const noArrival = all.filter((s) => s.navigable && !s.arrivalNodeId).length;
    const toReview = all.filter((s) => s.navigable && s.arrivalNodeId && s.arrivalNeedsReview).length;
    progress.textContent =
      `${done} de ${total} estande(s) posicionado(s) · ${total - done} sem posição` +
      (noArrival ? ` · ${noArrival} destino(s) sem nó de chegada` : "") +
      (toReview ? ` · ${toReview} chegada(s) a revisar` : "");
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
    renderArrival();
  }

  // Filtro vindo do endereço (links "Resolver" das pendências), por
  // exemplo ?mostrar=sem ou ?mostrar=chegada.
  const wanted = new URLSearchParams(location.search).get("mostrar");
  const radio = wanted && document.querySelector(
    `input[name="show"][value="${CSS.escape(wanted)}"]`);
  if (radio) radio.checked = true;

  let searchTimer = null;
  arrivalBox.search.addEventListener("input", () => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(loadArrival, 250);
  });
  if (arrivalBox.clear) arrivalBox.clear.addEventListener("click", clearArrival);
  if (arrivalBox.confirm) arrivalBox.confirm.addEventListener("click", confirmArrival);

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
