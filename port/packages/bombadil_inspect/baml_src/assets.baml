// Embedded static web assets served by `bombadil_cli`'s inspect server.
// Self-contained in the binary; all trace decoding, layout, formatting, SVG
// rendering, and state transitions run client-side in WebAssembly compiled
// from `bombadil_inspect` (`baml build --wasm --wasm-embed`).

const INDEX_HTML: string = `
    <!DOCTYPE html>
    <html>
      <head>
        <meta charset="utf-8" />
        <title>Bombadil Inspect</title>
        <link rel="stylesheet" href="/style.css" />
        <script type="module" src="/inspect.js"></script>
      </head>
      <body>
        <p class="loading"><span>Loading <strong>bombadil inspect</strong>...</span></p>
      </body>
    </html>
`;

const CLIENT_JS: string = `
    import { instantiate } from "/inspect_wasm.mjs";

    const lastSizes = {}, lastNatural = {}, lastOpen = {};
    let dragging = false, sseStarted = false, sseSeen = 0, lastCount = 0;
    let rt = null;
    let inflight = Promise.resolve();

    const ro = new ResizeObserver((entries) => {
      const batch = [];
      for (const e of entries) {
        const el = e.target, w = e.contentRect.width, h = e.contentRect.height;
        if (w <= 0 || h <= 0) continue;
        const cid = el.getAttribute("data-observe-size");
        if (cid && lastSizes["c:" + cid] !== w + "x" + h) {
          lastSizes["c:" + cid] = w + "x" + h;
          batch.push({ type: "resize_container", container_id: cid, width: w, height: h });
        }
        const idx = el.getAttribute("data-action-index");
        if (idx !== null && lastSizes["a:" + idx] !== w + "x" + h) {
          lastSizes["a:" + idx] = w + "x" + h;
          batch.push({ type: "resize_action_item", index: Number(idx), width: w, height: h });
        }
      }
      if (batch.length) dispatch(batch);
    });

    function mount(data) {
      ro.disconnect();
      lastCount = data.entry_count || 0;
      document.body.innerHTML = data.html;
      document.querySelectorAll("[data-observe-size]").forEach((el) => ro.observe(el));
      const selBtn = document.querySelector(".actions li.selected button");
      if (selBtn) ro.observe(selBtn);
      document.querySelectorAll("img[data-screenshot-role]").forEach((img) => {
        const role = img.getAttribute("data-screenshot-role");
        const send = () => {
          if (img.naturalWidth <= 0 || img.naturalHeight <= 0) return;
          const sig = img.naturalWidth + "x" + img.naturalHeight;
          if (lastNatural[role] === sig) return;
          lastNatural[role] = sig;
          dispatch({ type: "screenshot_loaded", role: role, natural_width: img.naturalWidth, natural_height: img.naturalHeight });
        };
        img.addEventListener("load", send);
        if (img.complete) send();
      });
      document.querySelectorAll("details[data-details-pane]").forEach((el) => {
        const pane = el.getAttribute("data-details-pane"), section = el.getAttribute("data-details-section");
        const key = pane + ":" + section;
        lastOpen[key] = el.open;
        el.addEventListener("toggle", () => {
          if (lastOpen[key] === el.open) return;
          lastOpen[key] = el.open;
          dispatch({ type: "toggle_details_section", pane: pane, section: section, open: el.open });
        });
      });
      if (data.autoscroll_index !== null && data.autoscroll_index !== undefined) {
        const list = document.querySelector(".actions ol");
        const box = list && list.parentElement;
        const item = list && list.querySelector('button[data-action-index="' + data.autoscroll_index + '"]');
        if (box && item) {
          const c = box.getBoundingClientRect(), r = item.getBoundingClientRect();
          if (!(r.top >= c.top && r.bottom <= c.bottom)) box.scrollTop += (r.top + r.height / 2) - (c.top + c.height / 2);
        }
      }
      if (data.unfinished && !sseStarted && typeof EventSource !== "undefined") {
        sseStarted = true;
        const es = new EventSource("/api/trace/stream");
        es.onmessage = (ev) => { sseSeen += 1; if (sseSeen > lastCount) dispatch({ type: "append_entry", entry_json: ev.data }); };
        es.onerror = () => es.close();
      }
    }

    function dispatch(payload) {
      if (!rt) return;
      const body = JSON.stringify(payload);
      inflight = inflight
        .then(() => rt.call("wasm_dispatch", { actions_json: body }))
        .then(mount)
        .catch((err) => console.error("bombadil inspect wasm_dispatch:", err));
    }

    async function boot() {
      rt = await instantiate();
      document.body.addEventListener("click", (ev) => {
        const jsonEl = ev.target.closest("[data-json-path]");
        if (jsonEl) { ev.stopPropagation(); dispatch({ type: "toggle_json_path", path: jsonEl.getAttribute("data-json-path") }); return; }
        const btn = ev.target.closest("button[data-action-index]");
        if (btn) dispatch({ type: "select_index", index: Number(btn.getAttribute("data-action-index")) });
      });
      document.body.addEventListener("mousedown", (ev) => {
        const svg = ev.target.closest("svg.timeline");
        if (svg) { dragging = true; dispatch({ type: "timeline_mouse_down", client_x: ev.clientX - svg.getBoundingClientRect().left }); }
      });
      document.body.addEventListener("mousemove", (ev) => {
        const svg = dragging && ev.target.closest("svg.timeline");
        if (svg) dispatch({ type: "timeline_mouse_move", client_x: ev.clientX - svg.getBoundingClientRect().left });
      });
      window.addEventListener("mouseup", () => { if (dragging) { dragging = false; dispatch({ type: "timeline_mouse_up" }); } });
      window.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowUp") dispatch({ type: "select_prev" });
        else if (ev.key === "ArrowDown") dispatch({ type: "select_next" });
      });
      try {
        const r = await fetch("/api/trace");
        if (!r.ok) {
          mount(await rt.call("wasm_load_error", { message: "HTTP " + r.status }));
          return;
        }
        const unfinished = r.headers.get("x-bombadil-trace-unfinished") === "1";
        const traceError = r.headers.get("x-bombadil-trace-error");
        const rawJson = await r.text();
        mount(await rt.call("wasm_load_trace", { raw_json: rawJson, unfinished, trace_error: traceError }));
      } catch (err) {
        mount(await rt.call("wasm_load_error", { message: String(err && err.message ? err.message : err) }));
      }
    }

    boot().catch((err) => console.error("bombadil inspect boot failed:", err));
`;

const STYLE_CSS: string = `
    /* Bombadil Inspect stylesheet — bundled from lib/bombadil-inspect/src/*.css */

    /* === colors.css === */
    /* Palette */
    :root {
        --color-heritage-purple: #D78FF1;
        --color-purple-2: #E4B6F4;
        --color-purple-3: #EBCAF5;

        --color-anti-white: #FCFBF9;

        --color-gray-1: #E5E2E3;
        --color-gray-2: #CEC9CD;
        --color-gray-3: #726674;

        --color-plum: #250B30;
        --color-plum-2: #310834;
        --color-plum-3: #3F0B40;

        --color-true-magenta: #C029BA;
        --color-true-magenta-40: #E4A7E0;
        --color-true-magenta-15: #F1D7F2;

        --color-tangerine: #FF9F91;
        --color-tangerine-40: #FDD6CF;
        --color-tangerine-15: #FEEDE7;

        --color-kelly: #18C198;
        --color-kelly-40: #A1E4D2;
        --color-kelly-15: #D5F4EB;

        --color-citron: #BDF479;
        --color-citron-40: #E3F8C6;
        --color-citron-15: #F4FCE6;
    }

    /* Light mode */
    :root {
        --color-danger: #d92d42;
        --color-selected: color-mix(in srgb, var(--color-tangerine) 50%, var(--color-fg));

        --color-fg: color-mix(in srgb, var(--color-gray-3) 10%, #000000);
        --color-fg-muted: var(--color-gray-3);

        --color-bg: #fcfbf9;
        --color-bg-muted: color-mix(in srgb, var(--color-bg) 60%, var(--color-gray-1));
        --color-border: var(--color-gray-2);

        --color-value: color-mix(in srgb, var(--color-kelly) 60%, var(--color-fg));
        --color-overlay: #000;
        --color-text-selection: var(--color-kelly);
    }

    /* Dark mode */
    @media (prefers-color-scheme: dark) {
        :root {
            --color-danger: #f6384f;
            --color-selected: var(--color-kelly-40);

            --color-bg: color-mix(in srgb, var(--color-fg) 6%, #000000);
            --color-bg-muted: color-mix(in srgb, var(--color-fg) 12%, #000000);
            --color-fg: #FF9F91;
            --color-fg-muted: color-mix(in srgb, var(--color-bg) 50%, var(--color-fg));
            --color-border: color-mix(in srgb, var(--color-bg) 70%, var(--color-fg));

            --color-value: color-mix(in srgb, var(--color-gray-1) 50%, var(--color-fg));
            --color-overlay: var(--color-bg);
            --color-text-selection: color-mix(in srgb, var(--color-bg) 50%, var(--color-selected));
        }
    }


    /* === base.css === */
    * {
        box-sizing: border-box;
    }

    ::selection,
    ::-moz-selection {
        background: var(--color-text-selection);
        color: var(--color-fg);
        text-shadow: none;
    }

    :focus {
        outline: 2px solid;
        border-radius: var(--border-radius);
        outline-color: var(--color-selected);
        z-index: 1;
    }

    html {
        font-family: var(--font-family);
        font-size: var(--font-size-base);
        line-height: var(--line-height-relative);
    }

    body {
        margin: 0;
        padding: 0;
        display: flex;
        width: 100%;
        height: 100vh;
        background-color: var(--color-bg);
        color: var(--color-fg);
    }

    hr {
        background-color: var(--color-fg);
        height: 1px;
        border: 0;
        margin: 1rem 0;
    }


    /* before app WASM has loaded and run */
    .loading {
      display: flex;
      justify-content: center;
      align-items: center;
      flex: 1 1 auto;
      width: 100%;
      height: 100%;
    }



    /* === typography.css === */
    @import url('https://fonts.googleapis.com/css2?family=JetBrains+Mono:ital,wght@0,100..800;1,100..800&display=swap');

    :root {
        --font-size-base: 12px;
        --font-family: "JetBrains Mono", monospace;
        --font-family-code: "JetBrains Mono", monospace;
        --line-height-relative: 1.4;
        --line-height: 1.4rem;

        --spacing-vertical: calc(var(--line-height) / 4);
        --spacing-horizontal: .5ch;
    }

    h1,
    h2,
    h3,
    h4,
    h5,
    h6 {
        font-size: 1rem;
        font-family: var(--font-family);
        font-weight: 700;
        text-transform: uppercase;
        margin: 0;
    }

    p,
    ul,
    ol,
    details,
    pre {
        margin: 0;
    }

    li {
        margin: 0;
        padding: 0;
        line-height: var(--line-height);
    }

    ul {
        padding: 0 0 0 2rem;
    }

    ol {
        padding: 0;
        list-style-type: none;
        counter-reset: item;
    }

    ol > li {
        display: flex;
        flex-direction: row;
        gap: 1ch;
    }

    ol > li:before {
        content: counters(item, ".") ". ";
        counter-increment: item;
    }

    a {
        color: inherit;
        text-decoration: underline;
    }

    pre,
    code {
        font-family: var(--font-family-code);
    }

    pre {
        padding: 1rem;
        overflow-x: auto;
        border: 1px solid var(--color-border);
        background-color: var(--color-bg-muted);
    }

    kbd {
        display: inline-block;
        padding: .25em .375em;
        line-height: 1;
        border: 1px solid var(--color-border);
        background-color: var(--color-bg-muted);
        font-size: .75em;
        font-family: var(--font-family-code);
        font-weight: 600;
        text-transform: uppercase;
    }


    /* === details.css === */
    details {
      margin: 0;
    }

    li details {
      flex: 1 1 auto;
    }

    summary {
      display: flex;
      justify-content: space-between;
      align-items: center;
      list-style-type: "";
      cursor: pointer;
      padding-right: 1ch;
      line-height: var(--line-height);
      margin: 0;
      padding: 0;
      font-weight: 500;
    }

    summary:after {
      display: flex;
      justify-content: center;
      align-items: center;
      content: "❯";
      font-size: .675rem;
      width: 1rem;
      height: 1rem;
      font-weight: normal;
    }

    details[open] summary:after {
      transform: rotate(90deg);
    }

    details[open]::details-content {
      padding: 0;
      overflow-x: auto;
    }


    /* === tables.css === */
    /* Tables */
    table {
        border-collapse: collapse;
        width: 100%;
        margin: 0;
    }

    th {
        padding: 0;
        text-align: left;
        font-weight: 600;
    }

    td {
        padding: 0;
    }

    table .right {
        text-align: right;
    }

    tbody td {
        border-left: 1px solid var(--color-border);
        border-right: 1px solid var(--color-border);
        background-color: var(--color-bg-muted);
    }

    col {
        width: auto !important;
    }


    /* === layout.css === */
    main {
        display: flex;
        flex-direction: column;
        justify-content: stretch;
        align-items: stretch;
        width: 100%;
        height: 100%;
        overflow: hidden;
        background-color: var(--color-bg);
    }

    .grid {
        display: grid;
        grid-template-rows: auto 1fr auto minmax(15%, calc(var(--line-height) * 8));
        grid-template-columns: 1fr 2fr 2fr;
        background-color: var(--color-border);
        gap: 1px;
        height: 100%;
        min-height: 100vh;
        width: 100%;
    }

    .pane {
        display: flex;
        flex-direction: column;
        width: 100%;
        height: 100%;
        background-color: var(--color-bg);
        overflow: hidden;
    }

    .pane>h2 {
        background-color: var(--color-bg-muted);
        border-bottom: 1px solid var(--color-border);
        padding: var(--spacing-vertical) var(--spacing-horizontal);
    }

    .pane .content {
        padding: var(--spacing-vertical) var(--spacing-horizontal);
        overflow-y: auto;
    }

    header.pane {
        grid-row: 1;
        grid-column: 1 / -1;

        display: flex;
        flex-direction: row;
        justify-content: space-between;
        padding: var(--spacing-vertical) var(--spacing-horizontal);
        text-transform: uppercase;
        background: var(--color-bg-muted);
    }

    header.pane h1 {
        font-weight: normal;
    }

    .pane.actions {
        grid-row: 2 / 4;
        grid-column: 1;
        min-width: 28ch;
    }

    .pane.state-screenshot.before {
        grid-row: 2;
        grid-column: 2;
    }

    .pane.state-screenshot.after {
        grid-row: 2;
        grid-column: 3;
    }

    .pane.state-details.before {
        grid-row: 3;
        grid-column: 2;
    }

    .pane.state-details.after {
        grid-row: 3;
        grid-column: 3;
    }

    .screenshot {
        flex: 1 1 auto;
        display: flex;
        align-items: center;
        justify-content: center;
        overflow: hidden;
        background-color: var(--color-bg);
        background-image:
            linear-gradient(to right, var(--color-bg-muted) 1px, transparent 1px),
            linear-gradient(to bottom, var(--color-bg-muted) 1px, transparent 1px);
        background-size: 1ch 1ch;
        background-position: -1px -1px;
        padding: 3ch;
    }

    .screenshot .img-container {
        position: relative;
        border: 1px solid var(--color-border);
    }

    .screenshot .img-container img {
        display: block;
        width: 100%;
        height: 100%;
    }

    .img-container svg.annotation {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        pointer-events: none;
        transition: opacity 0.2s;
    }

    .img-container:hover svg.annotation {
        opacity: 0;
    }

    footer.pane {
        grid-row: 4;
        grid-column: 1 / -1;

        display: flex;
        flex-direction: column;
        justify-content: space-between;
        padding: 0;

    }

    svg {
        user-select: none;
    }

    svg pattern#violation rect {
        fill: var(--color-danger);
    }

    svg pattern#dither circle {
        fill: var(--color-selected);
    }


    /* === scrollbar.css === */
    /* Scrollbar styling */

    /* Firefox */
    * {
      scrollbar-width: auto;
      scrollbar-color: var(--color-border) var(--color-bg-muted);
    }

    /* Chrome, Edge, Safari */
    ::-webkit-scrollbar {
      width: 0.75rem;
      height: 0.75rem;
    }

    ::-webkit-scrollbar-track {
      background: var(--color-bg-muted);
    }

    ::-webkit-scrollbar-thumb {
      background: var(--color-border);
      border-radius: var(--border-radius);
      border: 0.125rem solid var(--color-bg-muted);
    }

    ::-webkit-scrollbar-thumb:hover {
      background: var(--color-fg-muted);
    }

    ::-webkit-scrollbar-corner {
      background: var(--color-bg-muted);
    }


    /* === timeline.css === */
    .timeline {
        width: 100%;
        height: 100%;
        background: var(--color-bg);
    }

    .timeline path,
    .timeline polyline {
        stroke: var(--color-fg);
        fill: none;
    }

    .timeline text {
        fill: var(--color-fg);
    }

    .timeline .label {
        font-size: .875rem;
    }

    .timeline .tick-label {
        font-size: .75rem;
        fill: var(--color-fg-muted);
    }

    .timeline .tick-label.min {
        dominant-baseline: alphabetic;
    }

    .timeline .tick-label.max {
        dominant-baseline: hanging;
    }

    .timeline .border {
        stroke: var(--color-fg-muted);
        stroke-width: .5;
    }

    .timeline .label {
        text-anchor: middle;
        dominant-baseline: middle;
        text-transform: uppercase;
        font-weight: 500;
    }

    .timeline .time text {
        text-anchor: middle;
        dominant-baseline: middle;
        font-size: .5rem;
    }

    .timeline .time-label {
        text-anchor: middle;
        dominant-baseline: middle;
        font-size: .875rem;
    }

    .timeline .cursor line {
        stroke: var(--color-selected);
        stroke-width: 1;
        color: var(--color-selected);
    }

    .timescale .violation .background {
        fill: var(--color-bg-muted);
    }

    .timescale .violation .pattern {
        stroke: var(--color-danger);
        stroke-width: 1;
    }

    .timescale .violation .icon {
        fill: var(--color-danger);
        text-anchor: middle;
        dominant-baseline: middle;
        font-size: .875rem;
        font-weight: 800;
    }

    .timeline .line-chart .background {
        fill: var(--color-bg-muted);
    }



    /* === actions.css === */
    .actions .content {
        padding: 0;
    }

    .actions ol {
        list-style-type: none;
    }

    .actions li {
      margin: 0;
    }

    .actions .background {
        position: absolute;
        top: 0;
        left: 0;
        right: 0;
        bottom: 0;
        width: 100%;
    }

    .actions li:before {
      display: none;
    }
    .actions li button:before {
        content: counters(item, ".") ". ";
        counter-increment: item;
        color: var(--color-fg-muted);
        padding: var(--spacing-vertical) var(--spacing-horizontal);
    }
    .actions li button {
      border: none;
      background: none;
      font: inherit;
      color: inherit;
      padding: 0;
      margin: 0;

      position: relative;
      display: grid;
      grid-template-rows: auto auto;
      grid-template-columns: auto 1fr auto;
      width: 100%;
      cursor: pointer;
      gap: 0;
      overflow: hidden;
    }

    .actions header {
        flex: 1 1 auto;
        display: flex;
        justify-content: space-between;
        gap: 1ch;
        overflow: hidden;
        padding: var(--spacing-vertical) var(--spacing-horizontal);
    }

    .actions header time {
        flex: 0 0 auto;
        color: var(--color-fg-muted);
    }

    .actions .action-header {
        flex: 1 1 auto;
        display: flex;
        gap: 1ch;
        overflow: hidden;
    }

    .actions .action-name {
        flex: 0 0 auto;
        overflow: hidden;
        font-weight: 500;
    }

    .actions .element-tag {
        flex: 0 1 auto;
        display: flex;
        white-space: nowrap;
        overflow: hidden;
    }

    .actions .text,
    .actions .element-name {
        flex: 0 1 auto;
        text-transform: lowercase;
        overflow: hidden;
        text-overflow: ellipsis;
    }

    .actions .selected:before,
    .actions .selected time,
    .actions .selected {
        color: var(--color-selected);
    }

    .actions table {
        grid-row: 2;
        grid-column: 1/4;
        margin: 0;
        overflow: hidden;
    }

    .actions table th,
    .actions table td {
        padding-top: var(--spacing-vertical);
        padding: var(--spacing-vertical) var(--spacing-horizontal);
    }

    .actions table th {
        font-weight: normal;
        vertical-align: top;
    }

    .actions table tr:last-child th {
        padding-bottom: 0;
    }

    .actions table td {
        vertical-align: top;
        text-align: right;
    }


    /* === state-details.css === */
    .state-details {
      max-height: 30vh;
    }

    .state-details .content {
      padding: 0;
    }

    .state-details details {
      position: relative;
    }

    .state-details .has-violations {
      color: var(--color-danger);
    }
    .state-details details .background {
        position: absolute;
        top: 0;
        left: 0;
        right: 0;
        bottom: 0;
        width: 100%;
        height: calc(var(--line-height) * 1.5);
    }

    .state-details summary {
      padding: var(--spacing-vertical) var(--spacing-horizontal);
      text-transform: uppercase;
    }

    .state-details table th,
    .state-details table td {
      padding: var(--spacing-vertical) var(--spacing-horizontal);
    }

    .state-details table th {
      font-weight: bold;
      vertical-align: top;
    }

    details[open]::details-content {
      padding: var(--spacing-vertical) calc(var(--spacing-horizontal) * 2);
      overflow-x: auto;
    }

    .state-details .violation-entry {
      display: flex;
      flex-direction: column;
      gap: var(--line-height);
      max-width: 100%;
    }

    .state-details .violation-name {
      font-weight: 700;
    }

    .state-details pre {
      margin: 0;
      padding: 0;
      border: none;
      background: none;
    }
    .state-details code {
      background: none;
      font-style: italic;
    }

    .state-details dl {
      margin: 0;
      padding: 0;
    }

    .state-details dl.snapshots > .json-entry > dt::after,
    .state-details dl.snapshot-values > .json-entry > dt::after {
      content: " =";
    }

    .state-details dl dd {
      margin: 0;
      padding-left: 2ch;
    }

    .state-details dl.inline {
      display: inline;
    }

    .state-details dl.inline > .json-entry {
      display: inline;
    }

    .state-details dl.inline > .json-entry > dt,
    .state-details dl.inline > .json-entry > dd {
      display: inline;
      padding-left: 0;
    }

    .state-details dl.inline > .json-entry > dt::before {
      content: " ";
    }

    .state-details dl.inline > .json-entry > dt::after {
      content: " = ";
    }

    .state-details div.formula {
      display: flex;
      flex-direction: column;
      gap: var(--line-height);
    }

    .state-details .violation.always {
      display: flex;
      flex-direction: column;
      gap: var(--line-height);
    }

    .state-details time {
      font-weight: bold;
    }

    .json-array {
      list-style-type: none;
      padding: 0;
      margin: 0;
    }

    .json-array > li {
      display: flex;
    }

    .json-array > li::before {
      content: "-";
      margin-right: 1ch;
    }

    .json-array > li > .json-array {
      flex-basis: 100%;
      padding-left: 2ch;
    }

    .json-object {
      padding-left: 0;
    }

    .json-object > .json-entry > dt {
      font-weight: 400;
    }

    .json-object > .json-entry > dt::after {
      content: ":";
    }

    .state-details .json-entry {
      display: flex;
      flex-wrap: wrap;
      column-gap: 1ch;
    }

    .state-details .json-entry > dd {
      margin: 0;
      padding-left: 0;
    }

    .state-details .json-entry.inline {
      flex-wrap: initial;
    }

    .state-details .json-entry:not(.inline) > dd {
      flex-basis: 100%;
      padding-left: 2ch;
    }

    .snapshots .json-string,
    .snapshots .json-literal {
      color: var(--color-value);
    }

    .json-string {
      font-style: italic;
      white-space: pre;
    }


    /* === interactive JSON tree collapse === */
    .state-details [data-json-path] {
      cursor: pointer;
    }

    .state-details .json-collapsed {
      cursor: pointer;
      opacity: 0.8;
      text-decoration: underline dotted;
    }
`;
