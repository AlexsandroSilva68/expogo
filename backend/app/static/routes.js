// Teste de rota sobre a planta (painel administrativo).
//
// A rota é calculada no servidor, com as mesmas regras do app; aqui só se
// escolhem origem e destino e se desenha o resultado. O grafo é levado à
// planta pela transformação do alinhamento, apenas para o desenho. Nada é
// gravado.
(() => {
  "use strict";

  const root = document.getElementById("routes");
  if (!root) return;
  const data = JSON.parse(document.getElementById("editor-data").textContent);
  const W = data.plan.width;
  const H = data.plan.height;
  const SVG = "http://www.w3.org/2000/svg";
  const $ = (id) => document.getElementById(id);

  const nodes = data.nodes; // [id, tipo, rótulo, x, y]
  const nodeIndex = new Map(nodes.map((n, i) => [n[0], i]));
  const t = data.transform;
  const project = (x, y) => [t.a * x - t.b * y + t.tx, t.b * x + t.a * y + t.ty];
  const TYPE_LABELS = {
    CONTROLE: "Entrada", POI: "POI", POI_WC: "Banheiro",
    CRUZAMENTO: "Cruzamento", APROXIMACAO: "Ponto de aproximação",
  };

  const fields = {
    origin: { search: $("origin-search"), chosen: $("origin-chosen"),
              results: $("origin-results"), value: null },
    destination: { search: $("destination-search"), chosen: $("destination-chosen"),
                   results: $("destination-results"), value: null },
  };
  const message = $("message");
  const result = $("result");
  const computeButton = $("compute");
  let route = null;

  window.ExpoGoPlanViewer({
    viewport: $("viewport"), stage: $("stage"), zoomLevel: $("zoom-level"),
    width: W, height: H, controls: root,
    onTap: (target) => {
      const circle = target.closest && target.closest("circle.node");
      if (!circle) return;
      const field = document.querySelector('input[name="target"]:checked').value;
      choose(field, nodeOption(Number(circle.dataset.index)));
    },
  });

  // ------------------------------------------------------------ desenho

  function svg(tag, attrs) {
    const el = document.createElementNS(SVG, tag);
    for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v);
    return el;
  }

  function drawGraph() {
    const parts = [];
    for (const [from, to, middle] of data.edges) {
      const pts = [nodes[from].slice(3, 5), ...middle, nodes[to].slice(3, 5)];
      pts.forEach(([x, y], i) => {
        const [px, py] = project(x, y);
        parts.push(`${i ? "L" : "M"}${px.toFixed(1)} ${py.toFixed(1)}`);
      });
    }
    $("edges").setAttribute("d", parts.join(""));
    const group = $("nodes");
    // Entradas (CONTROLE) por último, para ficarem por cima e clicáveis
    // mesmo quando há cruzamentos colados a elas.
    const order = nodes.map((n, i) => i)
      .sort((i, j) => (nodes[i][1] === "CONTROLE") - (nodes[j][1] === "CONTROLE"));
    order.forEach((i) => {
      const n = nodes[i];
      const [cx, cy] = project(n[3], n[4]);
      const c = svg("circle", {
        cx: cx.toFixed(1), cy: cy.toFixed(1), class: `node t-${n[1]}`, "data-index": i,
      });
      const title = svg("title", {});
      title.textContent = `${n[0]} — ${n[2]}`;
      c.append(title);
      group.append(c);
    });
  }

  function drawRoute() {
    const line = $("route-line");
    const ends = $("route-ends");
    ends.replaceChildren();
    line.setAttribute("d", "");
    for (const key of ["origin", "destination"]) {
      const v = fields[key].value;
      if (!v) continue;
      const n = nodes[nodeIndex.get(v.nodeId)];
      if (!n) continue;
      const [x, y] = project(n[3], n[4]);
      const g = svg("g", { class: `route-end ${key}`, transform: `translate(${x} ${y})` });
      const glyph = svg("g", { class: "glyph" });
      glyph.append(svg("circle", { r: 1 }));
      g.append(glyph);
      ends.append(g);
    }
    if (route && route.found) {
      line.setAttribute("d", route.points
        .map(([fx, fy], i) => `${i ? "L" : "M"}${(fx * W).toFixed(1)} ${(fy * H).toFixed(1)}`)
        .join(""));
    }
  }

  // ------------------------------------------------------------ escolha

  function nodeOption(i) {
    const n = nodes[i];
    return { kind: "node", nodeId: n[0], title: n[2] || n[0],
             detail: `${TYPE_LABELS[n[1]] || n[1]} · ${n[0]}`, query: n[0] };
  }

  function standOption(s) {
    return { kind: "stand", nodeId: s.nodeId, title: `Estande ${s.code}`,
             detail: (s.exhibitors.join(", ") || "sem expositor") + ` · chega em ${s.nodeId}`,
             query: `estande:${s.id}` };
  }

  function search(key) {
    const field = fields[key];
    const q = field.search.value.trim().toLowerCase();
    field.results.replaceChildren();
    field.results.hidden = !q;
    if (!q) return;
    const found = [];
    if (key === "destination") {
      for (const s of data.stands) {
        if (found.length >= 12) break;
        if (`${s.code} ${s.exhibitors.join(" ")}`.toLowerCase().includes(q)) {
          found.push(standOption(s));
        }
      }
    }
    for (let i = 0; i < nodes.length && found.length < 12; i++) {
      if (`${nodes[i][0]} ${nodes[i][2]}`.toLowerCase().includes(q)) found.push(nodeOption(i));
    }
    for (const option of found) {
      const li = document.createElement("li");
      const b = document.createElement("button");
      b.type = "button";
      const name = document.createElement("span");
      const strong = document.createElement("strong");
      strong.textContent = option.title;
      const small = document.createElement("small");
      small.textContent = option.detail;
      name.append(strong, small);
      b.append(name);
      b.addEventListener("click", () => choose(key, option));
      li.append(b);
      field.results.append(li);
    }
    if (!found.length) {
      const li = document.createElement("li");
      li.className = "empty";
      li.textContent = "Nada encontrado.";
      field.results.append(li);
    }
  }

  function choose(key, option) {
    const field = fields[key];
    field.value = option;
    field.search.value = "";
    field.results.hidden = true;
    field.chosen.hidden = false;
    field.chosen.replaceChildren();
    const text = document.createElement("span");
    const strong = document.createElement("strong");
    strong.textContent = option.title;
    const small = document.createElement("small");
    small.textContent = option.detail;
    text.append(strong, small);
    const clear = document.createElement("button");
    clear.type = "button";
    clear.className = "link-dark";
    clear.textContent = "Trocar";
    clear.addEventListener("click", () => {
      field.value = null;
      field.chosen.hidden = true;
      route = null;
      result.hidden = true;
      update();
      field.search.focus();
    });
    field.chosen.append(text, clear);
    // Depois de escolher a origem, o clique no mapa passa a definir o destino.
    if (key === "origin") {
      document.querySelector('input[name="target"][value="destination"]').checked = true;
    }
    route = null;
    result.hidden = true;
    update();
  }

  function update() {
    computeButton.disabled = !(fields.origin.value && fields.destination.value);
    drawRoute();
  }

  // ------------------------------------------------------------ cálculo

  const fmt = (v, d = 1) => Number(v).toFixed(d).replace(".", ",");

  async function compute() {
    const o = fields.origin.value;
    const d = fields.destination.value;
    if (!o || !d) return;
    message.hidden = true;
    computeButton.disabled = true;
    try {
      const url = `${data.computeUrl}&origem=${encodeURIComponent(o.nodeId)}` +
        `&destino=${encodeURIComponent(d.query)}`;
      const response = await fetch(url, { headers: { Accept: "application/json" },
                                          credentials: "same-origin" });
      const json = await response.json();
      if (!response.ok) throw new Error(json.error || "Não foi possível calcular.");
      route = json;
      showResult();
    } catch (err) {
      message.hidden = false;
      message.textContent = err.message;
    } finally {
      computeButton.disabled = false;
      drawRoute();
    }
  }

  function showResult() {
    result.hidden = false;
    result.replaceChildren();
    const h = document.createElement("h2");
    const facts = document.createElement("dl");
    facts.className = "facts";
    const add = (k, v) => {
      const dt = document.createElement("dt");
      dt.textContent = k;
      const dd = document.createElement("dd");
      dd.textContent = v;
      facts.append(dt, dd);
    };
    if (!route.found) {
      h.innerHTML = '<span class="chip bad">Sem rota</span>';
      result.append(h);
      const p = document.createElement("p");
      p.textContent = `Não há rota de ${route.origin.label || route.origin.id} até ` +
        `${route.destination.stand || route.destination.label || route.destination.id}: ` +
        `${route.reason}.`;
      result.append(p);
      return;
    }
    h.innerHTML = '<span class="chip ok">Rota encontrada</span>';
    result.append(h);
    add("Custo relativo", `${fmt(route.totalWeight)} (menor possível: ${fmt(route.dmin)}; limite de 2%: ${fmt(route.limit)})`);
    add("Mudanças de via", String(route.viaChanges));
    add("Vias", route.vias.join(" → ") || "—");
    add("Nós", `${route.nodes.length} (${route.edgeIds.length} aresta(s))`);
    add("Chegada", route.destination.stand
      ? `${route.destination.stand} · ${route.destination.id}`
      : route.destination.id);
    result.append(facts);
    const details = document.createElement("details");
    const summary = document.createElement("summary");
    summary.textContent = "Ver o caminho nó a nó";
    const ol = document.createElement("ol");
    ol.className = "path-list";
    for (const n of route.nodes) {
      const li = document.createElement("li");
      li.textContent = `${n.label || n.id} (${n.id})`;
      ol.append(li);
    }
    details.append(summary, ol);
    result.append(details);
    const note = document.createElement("p");
    note.className = "hint";
    note.textContent = "O custo é relativo à planta, não é distância em metros.";
    result.append(note);
  }

  // ------------------------------------------------------------ início

  for (const key of Object.keys(fields)) {
    let timer = null;
    fields[key].search.addEventListener("input", () => {
      clearTimeout(timer);
      timer = setTimeout(() => search(key), 150);
    });
  }
  computeButton.addEventListener("click", compute);
  $("show-graph").addEventListener("change", (e) =>
    $("overlay").classList.toggle("hide-graph", !e.target.checked));

  // Atalhos: as entradas (nós CONTROLE) como origem.
  const quick = $("origin-quick");
  nodes.forEach((n, i) => {
    if (n[1] !== "CONTROLE") return;
    const b = document.createElement("button");
    b.type = "button";
    b.className = "chip-button";
    b.textContent = n[2] || n[0];
    b.addEventListener("click", () => choose("origin", nodeOption(i)));
    quick.append(b);
  });

  drawGraph();
  update();
})();
