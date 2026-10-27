// Visualizador de planta do painel: zoom, movimentação e conversão entre a
// tela e a imagem. Usado pelo editor de posições e pelo de alinhamento.
//
// A imagem fica num "palco" do tamanho natural da planta (largura × altura
// em pixels), deslocado e escalado por CSS. `--inv` (1 / escala) deixa
// marcadores do mesmo tamanho na tela em qualquer zoom.
(() => {
  "use strict";

  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

  // opts: { viewport, stage, zoomLevel, width, height, controls,
  //         onTap(target, clientX, clientY), onEscape(), onZoom(scale) }
  window.ExpoGoPlanViewer = function PlanViewer(opts) {
    const { viewport, stage, zoomLevel, width: W, height: H } = opts;
    let scale = 1;
    let tx = 0;
    let ty = 0;

    // Área interna do viewport (sem a borda), em coordenadas da tela: é
    // nela que o palco é posicionado. Usar a caixa externa deslocaria cada
    // clique pela largura da borda.
    const area = () => {
      const r = viewport.getBoundingClientRect();
      return {
        left: r.left + viewport.clientLeft,
        top: r.top + viewport.clientTop,
        width: viewport.clientWidth,
        height: viewport.clientHeight,
      };
    };
    const fitScale = () => {
      const r = area();
      return Math.min(r.width / W, r.height / H);
    };
    const minScale = () => fitScale() * 0.5;
    const maxScale = () => Math.max(4, fitScale() * 2);

    function apply() {
      stage.style.transform = `translate(${tx}px, ${ty}px) scale(${scale})`;
      stage.style.setProperty("--inv", String(1 / scale));
      if (zoomLevel) zoomLevel.textContent = `${Math.round(scale * 100)}%`;
      if (opts.onZoom) opts.onZoom(scale);
    }

    function fit() {
      const r = area();
      scale = fitScale();
      tx = (r.width - W * scale) / 2;
      ty = (r.height - H * scale) / 2;
      apply();
    }

    // Zoom mantendo fixo o ponto (cx, cy) do viewport.
    function zoomAt(factor, cx, cy) {
      const next = clamp(scale * factor, minScale(), maxScale());
      const k = next / scale;
      tx = cx - (cx - tx) * k;
      ty = cy - (cy - ty) * k;
      scale = next;
      apply();
    }

    function zoomCenter(factor) {
      const r = area();
      zoomAt(factor, r.width / 2, r.height / 2);
    }

    // Centraliza o ponto (fração da imagem) no viewport.
    function centerOn(x, y) {
      const r = area();
      tx = r.width / 2 - x * W * scale;
      ty = r.height / 2 - y * H * scale;
      apply();
    }

    // Ponto da tela → fração da imagem.
    function toRelative(clientX, clientY) {
      const r = area();
      return {
        x: (clientX - r.left - tx) / (scale * W),
        y: (clientY - r.top - ty) / (scale * H),
      };
    }

    // ---------------------------------------------------------- ponteiro

    const pointers = new Map();
    let gesture = null; // { moved, target, startX, startY, pinch }

    viewport.addEventListener("pointerdown", (e) => {
      if (e.button !== undefined && e.button > 0) return;
      viewport.setPointerCapture(e.pointerId);
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (pointers.size === 1) {
        gesture = { moved: false, target: e.target, startX: e.clientX,
                    startY: e.clientY, pinch: false };
      } else if (gesture) {
        gesture.pinch = true;
      }
    });

    viewport.addEventListener("pointermove", (e) => {
      const previous = pointers.get(e.pointerId);
      if (!previous || !gesture) return;
      if (pointers.size === 1) {
        if (!gesture.moved &&
            Math.hypot(e.clientX - gesture.startX, e.clientY - gesture.startY) > 4) {
          gesture.moved = true;
          viewport.classList.add("dragging");
        }
        if (gesture.moved) {
          tx += e.clientX - previous.x;
          ty += e.clientY - previous.y;
          apply();
        }
        pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
        return;
      }
      // Dois dedos: pinça (zoom) em torno do ponto médio.
      const [a, b] = [...pointers.values()];
      const other = a === previous ? b : a;
      const before = Math.hypot(previous.x - other.x, previous.y - other.y);
      const after = Math.hypot(e.clientX - other.x, e.clientY - other.y);
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (before > 0) {
        const r = area();
        const mx = (e.clientX + other.x) / 2 - r.left;
        const my = (e.clientY + other.y) / 2 - r.top;
        zoomAt(after / before, mx, my);
      }
      gesture.moved = true;
    });

    function endPointer(e) {
      if (!pointers.has(e.pointerId)) return;
      pointers.delete(e.pointerId);
      if (pointers.size > 0) return;
      viewport.classList.remove("dragging");
      const g = gesture;
      gesture = null;
      if (g && !g.moved && !g.pinch && e.type === "pointerup" && opts.onTap) {
        opts.onTap(g.target, e.clientX, e.clientY);
      }
    }
    viewport.addEventListener("pointerup", endPointer);
    viewport.addEventListener("pointercancel", endPointer);

    viewport.addEventListener("wheel", (e) => {
      e.preventDefault();
      const r = area();
      zoomAt(Math.exp(-e.deltaY * 0.0015), e.clientX - r.left, e.clientY - r.top);
    }, { passive: false });

    viewport.addEventListener("keydown", (e) => {
      const step = 60;
      const keys = {
        "+": () => zoomCenter(1.25), "=": () => zoomCenter(1.25),
        "-": () => zoomCenter(0.8), "0": fit,
        ArrowLeft: () => { tx += step; apply(); },
        ArrowRight: () => { tx -= step; apply(); },
        ArrowUp: () => { ty += step; apply(); },
        ArrowDown: () => { ty -= step; apply(); },
        Escape: () => opts.onEscape && opts.onEscape(),
      };
      if (keys[e.key]) {
        e.preventDefault();
        keys[e.key]();
      }
    });

    (opts.controls || document).querySelectorAll("[data-zoom]").forEach((button) => {
      button.addEventListener("click", () => {
        const action = button.dataset.zoom;
        if (action === "in") zoomCenter(1.25);
        else if (action === "out") zoomCenter(0.8);
        else fit();
      });
    });

    fit();
    return {
      fit,
      zoomCenter,
      centerOn,
      toRelative,
      get scale() { return scale; },
    };
  };
})();
