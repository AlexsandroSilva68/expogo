// Alinhamento planta ↔ grafo (painel administrativo).
//
// Desenha a cópia do grafo sobre a planta com a similaridade calculada no
// servidor (escala, rotação e deslocamento) e grava pontos de referência:
// "este nó fica aqui na planta". A cada ponto, o servidor refaz o ajuste e
// devolve a precisão. As coordenadas originais do grafo nunca mudam aqui:
// a transformação só é aplicada no desenho.
(() => {
  "use strict";

  const root = document.getElementById("alignment");
  if (!root) return;
  const data = JSON.parse(document.getElementById("editor-data").textContent);
  const csrf = root.dataset.csrf;
  const W = data.plan.width;
  const H = data.plan.height;
  const editable = data.editable;
  const SVG = "http://www.w3.org/2000/svg";

  const $ = (id) => document.getElementById(id);
  const viewport = $("viewport");
  const overlay = $("overlay");
  const edgesPath = $("edges");
  const nodesGroup = $("nodes");
  const linksGroup = $("links");
  const targetsGroup = $("targets");
  const message = $("message");
  const search = $("search");
  const results = $("search-results");
  const pointList = $("point-list");
  const panel = {
    box: $("selected"), title: $("selected-title"), label: $("selected-label"),
    help: $("selected-help"), close: $("deselect"),
  };

  // nodes: [id, tipo, rotulo, x, y] nas coordenadas originais do CSV.
  const nodes = data.nodes;
  const indexById = new Map(nodes.map((n, i) => [n[0], i]));
  let state = data.state;
  let selected = null; // índice do nó escolhido
  let saving = false;

  const viewer = window.ExpoGoPlanViewer({
    viewport, stage: $("stage"), zoomLevel: $("zoom-level"), width: W, height: H,
    controls: root,
    onTap: (target, x, y) => handleTap(target, x, y),
    onEscape: () => select(null),
  });

  // Grafo → pixel da planta, com a transformação atual.
  function project(x, y) {
    const t = state.transform;
    return [t.a * x - t.b * y + t.tx, t.b * x + t.a * y + t.ty];
  }

  // ------------------------------------------------------------ desenho

  function svg(tag, attrs) {
    const el = document.createElementNS(SVG, tag);
    for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v);
    return el;
  }

  function drawGraph() {
    const parts = [];
    for (const [from, to, middle] of data.edges) {
      const a = project(nodes[from][3], nodes[from][4]);
      parts.push(`M${a[0].toFixed(2)} ${a[1].toFixed(2)}`);
      for (const [x, y] of middle) {
        const p = project(x, y);
        parts.push(`L${p[0].toFixed(2)} ${p[1].toFixed(2)}`);
      }
      const b = project(nodes[to][3], nodes[to][4]);
      parts.push(`L${b[0].toFixed(2)} ${b[1].toFixed(2)}`);
    }
    edgesPath.setAttribute("d", parts.join(""));

    const anchored = new Set(state.points.map((p) => p.nodeId));
    nodesGroup.replaceChildren();
    nodes.forEach((n, i) => {
      const [cx, cy] = project(n[3], n[4]);
      const c = svg("circle", {
        cx: cx.toFixed(2), cy: cy.toFixed(2),
        class: `node t-${n[1]}` + (anchored.has(n[0]) ? " anchored" : "")
          + (i === selected ? " chosen" : ""),
        "data-index": i,
      });
      const title = svg("title", {});
      title.textContent = `${n[0]} — ${n[2]}`;
      c.append(title);
      nodesGroup.append(c);
    });
  }

  function drawPoints() {
    linksGroup.replaceChildren();
    targetsGroup.replaceChildren();
    for (const p of state.points) {
      const [nx, ny] = project(p.graph[0], p.graph[1]);
      linksGroup.append(svg("line", {
        x1: nx, y1: ny, x2: p.plan[0], y2: p.plan[1], class: "residual",
      }));
      const ok = p.checkErrorPx === null || p.checkErrorPx <= state.tolerancePx;
      const g = svg("g", {
        class: "target" + (ok ? "" : " bad"),
        transform: `translate(${p.plan[0]} ${p.plan[1]})`,
      });
      // Glifo de raio 1, escalado por CSS para ~10 px na tela em qualquer zoom.
      const glyph = svg("g", { class: "glyph" });
      glyph.append(svg("circle", { class: "ring", r: 1 }));
      glyph.append(svg("path", { class: "cross", d: "M-1.4 0H1.4M0 -1.4V1.4" }));
      g.append(glyph);
      targetsGroup.append(g);
    }
  }

  const fmt = (v, digits = 1) =>
    v === null || v === undefined ? "—" : Number(v).toFixed(digits).replace(".", ",");

  function renderStatus() {
    const badge = $("status-badge");
    badge.textContent = state.statusLabel;
    badge.className = `badge st-${state.status}`;
    const list = $("status-messages");
    list.replaceChildren(...state.messages.map((m) => {
      const li = document.createElement("li");
      li.textContent = m;
      return li;
    }));
    const t = state.transform;
    const facts = [
      ["Pontos", `${state.points.length} (mínimo ${state.minPoints} para medir)`],
      ["Escala", `${fmt(t.scale, 4)} px da planta por unidade do grafo`],
      ["Rotação", `${fmt(t.rotationDeg, 2)}° (sentido horário)`],
      ["Deslocamento", `${fmt(t.tx)} px, ${fmt(t.ty)} px`],
      ["Resíduo (RMS)", state.rmsPx === null ? "—" : `${fmt(state.rmsPx, 2)} px`],
      ["Maior erro de verificação",
       state.maxCheckPx === null ? "—" : `${fmt(state.maxCheckPx, 2)} px`],
      ["Tolerância", `${fmt(state.tolerancePx)} px`],
      ["Espalhamento",
       state.spreadRatio === null ? "—" : `${fmt(state.spreadRatio * 100, 0)}% da diagonal`],
    ];
    const dl = $("status-facts");
    dl.replaceChildren();
    for (const [k, v] of facts) {
      const dt = document.createElement("dt");
      dt.textContent = k;
      const dd = document.createElement("dd");
      dd.textContent = v;
      dl.append(dt, dd);
    }
  }

  function renderPoints() {
    pointList.replaceChildren();
    if (!state.points.length) {
      const li = document.createElement("li");
      li.className = "empty";
      li.textContent = "Nenhum ponto ainda.";
      pointList.append(li);
      return;
    }
    for (const p of state.points) {
      const li = document.createElement("li");
      li.className = "point-row";
      const info = document.createElement("button");
      info.type = "button";
      const name = document.createElement("span");
      const strong = document.createElement("strong");
      strong.textContent = p.nodeId;
      const small = document.createElement("small");
      small.textContent = `${p.label} · resíduo ${fmt(p.residualPx, 2)} px`
        + (p.checkErrorPx === null ? "" : ` · verificação ${fmt(p.checkErrorPx, 2)} px`);
      name.append(strong, small);
      const ok = p.checkErrorPx === null || p.checkErrorPx <= state.tolerancePx;
      const badge = document.createElement("span");
      badge.className = p.checkErrorPx === null ? "badge rascunho" : ok ? "badge com" : "badge erro";
      badge.textContent = p.checkErrorPx === null ? "Sem medida" : ok ? "Dentro" : "Fora";
      info.append(name, badge);
      info.addEventListener("click", () => {
        viewer.centerOn(p.plan[0] / W, p.plan[1] / H);
        select(indexById.get(p.nodeId), { center: false });
      });
      li.append(info);
      if (editable) {
        const remove = document.createElement("button");
        remove.type = "button";
        remove.className = "link-dark";
        remove.textContent = "Remover";
        remove.setAttribute("aria-label", `Remover o ponto do nó ${p.nodeId}`);
        remove.addEventListener("click", () => removePoint(p.id));
        li.append(remove);
      }
      pointList.append(li);
    }
  }

  function renderPanel() {
    panel.box.hidden = selected === null;
    viewport.classList.toggle("placing", selected !== null && editable);
    if (selected === null) return;
    const n = nodes[selected];
    panel.title.textContent = `Nó ${n[0]}`;
    panel.label.textContent = `${n[2]} · ${n[1]} · grafo (${n[3]}, ${n[4]})`;
    const existing = state.points.find((p) => p.nodeId === n[0]);
    panel.help.textContent = !editable
      ? "Somente leitura."
      : existing
        ? "Clique na planta para mover o ponto de referência deste nó."
        : "Agora clique no lugar onde este nó fica de verdade na planta.";
  }

  function render() {
    drawGraph();
    drawPoints();
    renderStatus();
    renderPoints();
    renderPanel();
  }

  // ------------------------------------------------------------ interação

  function showMessage(text) {
    message.hidden = !text;
    message.textContent = text || "";
  }

  function select(index, { center = true } = {}) {
    selected = index === undefined ? null : index;
    showMessage(null);
    if (center && selected !== null) {
      const [x, y] = project(nodes[selected][3], nodes[selected][4]);
      viewer.centerOn(x / W, y / H);
    }
    render();
  }

  function handleTap(target, clientX, clientY) {
    // Com um nó escolhido, o clique marca o lugar real (os nós não
    // respondem ao clique nesse passo, ver CSS .placing).
    if (selected !== null && editable) {
      if (saving) return;
      const p = viewer.toRelative(clientX, clientY);
      if (p.x < 0 || p.x > 1 || p.y < 0 || p.y > 1) {
        showMessage("Clique dentro da planta.");
        return;
      }
      savePoint(nodes[selected][0], p.x, p.y);
      return;
    }
    const node = target.closest && target.closest("circle.node");
    if (node) select(Number(node.dataset.index), { center: false });
  }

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

  async function run(action) {
    saving = true;
    showMessage(null);
    viewport.classList.add("busy");
    try {
      state = await action();
      selected = null;
      render();
    } catch (err) {
      showMessage(err.message);
    } finally {
      saving = false;
      viewport.classList.remove("busy");
    }
  }

  const savePoint = (nodeId, x, y) =>
    run(() => post(data.saveUrl, { node_id: nodeId, x, y }));
  const removePoint = (id) => run(() => post(`${data.saveUrl}/${id}/remover`, {}));

  function renderSearch() {
    const q = search.value.trim().toLowerCase();
    results.replaceChildren();
    results.hidden = !q;
    if (!q) return;
    const found = [];
    for (let i = 0; i < nodes.length && found.length < 20; i++) {
      if (`${nodes[i][0]} ${nodes[i][2]}`.toLowerCase().includes(q)) found.push(i);
    }
    for (const i of found) {
      const li = document.createElement("li");
      const b = document.createElement("button");
      b.type = "button";
      const name = document.createElement("span");
      const strong = document.createElement("strong");
      strong.textContent = nodes[i][0];
      const small = document.createElement("small");
      small.textContent = `${nodes[i][2]} · ${nodes[i][1]}`;
      name.append(strong, small);
      b.append(name);
      b.addEventListener("click", () => {
        search.value = "";
        renderSearch();
        select(i);
      });
      li.append(b);
      results.append(li);
    }
    if (!found.length) {
      const li = document.createElement("li");
      li.className = "empty";
      li.textContent = "Nenhum nó encontrado.";
      results.append(li);
    }
  }

  search.addEventListener("input", renderSearch);
  panel.close.addEventListener("click", () => select(null));
  $("show-edges").addEventListener("change", (e) =>
    overlay.classList.toggle("hide-edges", !e.target.checked));
  $("show-nodes").addEventListener("change", (e) =>
    overlay.classList.toggle("hide-nodes", !e.target.checked));
  $("opacity").addEventListener("input", (e) =>
    overlay.style.setProperty("--graph-opacity", e.target.value));

  render();
})();
