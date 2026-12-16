import Foundation

// The page served at GET / by a playback surface: the browser control page.
// GENERATED FILE. The source of truth is app/web/control.html; edit that, never this file.
// To refresh after changing control.html, rebuild this file so that `page` holds the HTML byte for byte,
// inside a raw multi-line literal (#""" … """#; add a # on both ends if the HTML ever contains """# or \#).
// For example, from the app folder:
//   python3 - <<'PY'
//   html = open("web/control.html", encoding="utf-8").read()
//   head, sep, _ = open("CueTiles/WebPage.swift", encoding="utf-8").read().partition('    static let page = #"""\n')
//   open("CueTiles/WebPage.swift", "w", encoding="utf-8").write(head + sep + html + '\n"""#\n}\n')
//   PY
enum WebPage {
    /// The same document for every playback surface; the page reads the surface's name from GET /info.
    static func html(name: String) -> String { page }

    static let page = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="dark">
<meta name="theme-color" content="#12132b">
<title>CueTiles</title>
<!--
  The CueTiles browser control page, served at GET / by a playback surface.
  Source of truth: app/web/control.html. app/CueTiles/WebPage.swift is generated from it (see the comment there).
  Self-contained: no external requests, no frameworks, no build step. Plain http on a local network, so no
  service worker, Cache API, OPFS or crypto.subtle; sounds are kept in IndexedDB. Protocol: PROTOCOL.md, version 1.
-->
<style>
  :root {
    --bg:#12132b; --text:#f3f3fb; --dim:#aab0d6; --accent:#7c86ff; --ok:#5fd08a; --warn:#f0b03a; --danger:#ef5148;
    --r:22px; --btnr:16px; --bar:rgba(255,255,255,.05); --sheet:#23254c; --surf:rgba(255,255,255,.06); --surf2:rgba(255,255,255,.11);
    --act:rgba(255,255,255,.16); --actText:#fff; --red:#ef5148; --redText:#fff; --main:#7c86ff; --mainText:#14122e;
    --badge:rgba(255,255,255,.24); --badgeR:28%;
    --font: ui-rounded, "SF Pro Rounded", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, system-ui, sans-serif;
    --w:600; --wb:700;
    --back: radial-gradient(700px 700px at 12% 0%, #2c2f7a 0, rgba(44,47,122,0) 100%),
            radial-gradient(700px 700px at 100% 100%, #4a2168 0, rgba(74,33,104,0) 100%),
            radial-gradient(500px 500px at 70% 10%, #123f63 0, rgba(18,63,99,0) 100%), #12132b;
    --gap: clamp(6px, 1.6vmin, 14px);
    --padx: clamp(8px, 2.5vw, 24px);
  }
  body[data-skin=ios] {
    --bg:#2a2b2f; --text:#fff; --dim:#c9cbd2; --accent:#2f6fe0; --ok:#2fa84f; --warn:#d98a0b; --danger:#cf2019;
    --r:14px; --btnr:8px; --sheet:#2c2d31;
    --bar: linear-gradient(180deg, rgba(255,255,255,.34) 0, rgba(255,255,255,.1) 50%, rgba(0,0,0,0) 50%, rgba(0,0,0,.25) 100%), #1d1d1f;
    --act: linear-gradient(180deg, rgba(255,255,255,.42) 0, rgba(255,255,255,.14) 50%, rgba(0,0,0,.04) 50%, rgba(0,0,0,.22) 100%), #4b4d55;
    --red: linear-gradient(180deg, rgba(255,255,255,.42) 0, rgba(255,255,255,.14) 50%, rgba(0,0,0,.04) 50%, rgba(0,0,0,.22) 100%), #cf2019;
    --main: linear-gradient(180deg, rgba(255,255,255,.42) 0, rgba(255,255,255,.14) 50%, rgba(0,0,0,.04) 50%, rgba(0,0,0,.22) 100%), #2f6fe0; --mainText:#fff;
    --badge:rgba(0,0,0,.38); --badgeR:21%;
    --font: -apple-system, BlinkMacSystemFont, "Helvetica Neue", "Segoe UI", Roboto, system-ui, sans-serif; --w:700; --wb:700;
    --back: repeating-linear-gradient(0deg, rgba(255,255,255,.035) 0 1px, rgba(0,0,0,0) 1px 3px),
            repeating-linear-gradient(90deg, rgba(255,255,255,.03) 0 1px, rgba(0,0,0,0) 1px 2px),
            radial-gradient(circle at 50% 40%, #4a4c52 0, #2a2b2f 900px);
  }
  body[data-skin=tron] {
    --bg:#02060c; --text:#e8f6ff; --dim:#7fa9b8; --accent:#00e5ff; --ok:#39ff6a; --warn:#ff9d00; --danger:#ff2d3f;
    --r:8px; --btnr:6px; --bar:#060d17; --sheet:#07111d;
    --act:rgba(0,0,0,.35); --actText:#00e5ff; --red:rgba(255,45,63,.16); --redText:#ff2d3f; --main:#00e5ff; --mainText:#02060c;
    --badge:rgba(0,0,0,.4); --badgeR:12%;
    --font: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, system-ui, sans-serif;
    --back: repeating-linear-gradient(0deg, rgba(0,229,255,.055) 0 1px, rgba(0,0,0,0) 1px 43px),
            repeating-linear-gradient(90deg, rgba(0,229,255,.055) 0 1px, rgba(0,0,0,0) 1px 43px), #02060c;
  }

  * { box-sizing:border-box; -webkit-tap-highlight-color:transparent; }
  [hidden] { display:none !important; }
  html, body { margin:0; height:100%; }
  body { font:16px/1.35 var(--font); color:var(--text); background:var(--bg); overflow:hidden; -webkit-text-size-adjust:100%; text-size-adjust:100%; }
  body::before { content:""; position:fixed; inset:0; z-index:-1; background:var(--back); }
  button, select, input { font:inherit; color:inherit; }
  button { border:0; background:none; cursor:pointer; padding:0; touch-action:manipulation; }
  :focus { outline:none; }
  :focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
  .ok { color:var(--ok); } .warn { color:var(--warn); } .bad { color:var(--danger); }
  .small { font-size:13px; color:var(--dim); }

  /* the page */
  #app { height:100vh; height:100dvh; display:flex; flex-direction:column;
    padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left); }
  .bar { flex:none; display:flex; align-items:center; gap:clamp(12px, 3vw, 24px); min-height:52px; padding:6px var(--padx); background:var(--bar); }
  .name { flex:none; font-weight:var(--wb); font-size:clamp(16px, 2.4vw, 20px); }
  #decks { flex:1 1 auto; min-width:0; display:flex; gap:clamp(12px, 3vw, 24px); overflow-x:auto; scrollbar-width:none; }
  #decks::-webkit-scrollbar { display:none; }
  .deck { flex:none; color:var(--dim); white-space:nowrap; padding:8px 2px; border-radius:6px; }
  .deck[aria-pressed=true] { color:var(--text); font-weight:var(--w); }
  #openSet { flex:none; }

  #stage { flex:1 1 auto; min-height:0; overflow:auto; display:flex; padding:var(--gap) var(--padx); }
  #msg { margin:auto; max-width:36ch; text-align:center; color:var(--dim); padding:24px; }
  #grid { flex:1 1 auto; display:grid; gap:var(--gap);
    grid-template-columns:repeat(var(--cols, 4), minmax(0, 1fr)); grid-template-rows:repeat(var(--rows, 3), minmax(0, 1fr));
    min-height:calc(var(--rows, 3) * 52px); user-select:none; -webkit-user-select:none; -webkit-touch-callout:none; transition:opacity .3s; }
  #grid.lost { opacity:.68; }

  /* a tile */
  .tile { position:relative; container-type:size; min-width:0; min-height:0; overflow:hidden; border-radius:min(var(--r), 16%);
    color:#fff; cursor:pointer; touch-action:none; user-select:none; -webkit-user-select:none; -webkit-touch-callout:none;
    box-shadow:0 4px 6px rgba(0,0,0,.3); transition:transform .16s ease, box-shadow .2s, opacity .2s; }
  .tile.drag { transition:box-shadow .2s, opacity .2s; }
  body[data-skin=ios] .tile { box-shadow:inset 0 0 0 1px rgba(0,0,0,.85), 0 4px 6px rgba(0,0,0,.3); }
  body[data-skin=tron] .tile { box-shadow:inset 0 0 0 1.5px var(--cb); }
  body[data-skin=tron] .tile:not(.hall) .low, body[data-skin=tron] .tile:not(.hall) .badge { color:var(--c); }
  .tile.hall { box-shadow:0 0 0 4px #fff, 0 0 22px var(--cg); }
  body[data-skin=tron] .tile.hall { box-shadow:0 0 0 2px #fff, 0 0 22px var(--cg); }
  .tile.pre::before { content:""; position:absolute; inset:0; border-radius:inherit; box-shadow:inset 0 0 0 4px var(--accent); z-index:3; pointer-events:none; }
  .tile.fading { opacity:.5; }
  .tile.nocopy { opacity:.55; }
  .tile:focus-visible { outline:3px solid var(--accent); outline-offset:3px; }
  .tile.sent { animation:sent .45s ease-out; }
  @keyframes sent { from { filter:brightness(1.55); } to { filter:none; } }

  .prog { position:absolute; inset:0; background:rgba(0,0,0,.3); transform-origin:left center; transform:scaleX(0); pointer-events:none; }
  body[data-skin=tron] .prog { background:rgba(255,255,255,.14); }
  .prog::after { content:""; position:absolute; left:0; right:0; bottom:0; height:6px; height:clamp(3px, 3cqmin, 7px); background:#fff; }
  .in { position:absolute; inset:0; display:flex; flex-direction:column; padding:10px 12px 12px; padding:6.5cqmin 7.5cqmin 8.5cqmin; }
  .top { flex:none; display:flex; align-items:flex-start; min-height:30px; min-height:24cqmin; }
  .badge { display:flex; align-items:center; justify-content:center; min-width:30px; height:30px; padding:0 6px; border-radius:var(--badgeR);
    background:var(--badge); font-weight:var(--wb); font-size:16px; font-variant-numeric:tabular-nums; line-height:1;
    min-width:24cqmin; height:24cqmin; padding:0 5cqmin; font-size:12.5cqmin; }
  body[data-skin=tron] .badge { box-shadow:inset 0 0 0 1.5px var(--cb); }
  body[data-skin=tron] .tile.hall .badge { box-shadow:inset 0 0 0 1.5px #fff; }
  .emoji { font-size:24px; font-size:18cqmin; line-height:1.15; }
  .ttl { flex:1 1 auto; min-height:0; display:flex; align-items:center; overflow:hidden; }
  .ttl span { display:-webkit-box; -webkit-box-orient:vertical; -webkit-line-clamp:3; overflow:hidden; overflow-wrap:anywhere;
    font-weight:var(--w); font-size:14px; font-size:clamp(10px, 10.5cqmin, 26px); line-height:1.18; text-shadow:0 1px 1px rgba(0,0,0,.35); }
  .low { flex:none; display:flex; align-items:flex-end; gap:6px; color:rgba(255,255,255,.92); font-weight:var(--w); }
  .note { flex:1 1 auto; min-width:0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; font-size:12px; font-size:clamp(9px, 7cqmin, 16px); }
  .time { flex:none; font-variant-numeric:tabular-nums; font-size:13px; font-size:clamp(10px, 8.5cqmin, 20px); line-height:1.1; }
  .tile.hall .time { font-weight:var(--wb); font-size:17px; font-size:clamp(11px, 13.5cqmin, 32px); }
  .hint { position:absolute; inset:0; z-index:4; display:flex; align-items:center; justify-content:center; text-align:center; padding:8px;
    background:rgba(8,8,30,.6); font-weight:var(--wb); font-size:15px; font-size:clamp(11px, 9.5cqmin, 20px); color:#fff; opacity:0; pointer-events:none; }
  .tile.hinting .hint { opacity:1; }

  /* facts and actions */
  .foot { flex:none; display:flex; flex-wrap:wrap; align-items:center; gap:10px clamp(14px, 3vw, 34px); padding:8px var(--padx) 12px; }
  .facts { flex:1 1 440px; min-width:0; display:grid; grid-template-columns:repeat(3, minmax(0, 1fr)); gap:4px clamp(10px, 3vw, 34px); }
  .fact { min-width:0; }
  .fact .lab { display:block; font-size:13px; color:var(--dim); white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .fact b { display:block; font-weight:var(--w); white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .acts { flex:0 1 auto; display:flex; gap:10px; margin-left:auto; }
  .act { background:var(--act); color:var(--actText); border-radius:var(--btnr); padding:11px 18px; font-weight:var(--w); white-space:nowrap; min-height:44px; }
  body[data-skin=ios] .act { box-shadow:inset 0 0 0 1px #000, 0 2px 2px rgba(0,0,0,.4); }
  .act.red { background:var(--red); color:var(--redText); }
  .act.main { background:var(--main); color:var(--mainText); }
  .act:active { opacity:.65; }
  .act[disabled] { opacity:.5; cursor:default; }
  @media (max-width:640px) {
    .acts { flex:1 1 100%; margin-left:0; }
    .act { flex:1 1 0; padding:10px 6px; min-width:0; overflow:hidden; text-overflow:ellipsis; font-size:15px; }
    .fact .lab { font-size:12px; }
    .fact b { font-size:14px; }
  }
  @media (max-height:420px) and (orientation:landscape) {
    .bar { min-height:40px; padding-top:2px; padding-bottom:2px; }
    .foot { padding-top:4px; padding-bottom:6px; }
    .act { min-height:38px; padding:7px 14px; }
  }

  /* sheets */
  .veil { position:fixed; inset:0; z-index:10; display:flex; align-items:center; justify-content:center; background:rgba(8,8,26,.62);
    padding:max(12px, env(safe-area-inset-top)) max(12px, env(safe-area-inset-right)) max(12px, env(safe-area-inset-bottom)) max(12px, env(safe-area-inset-left)); }
  .sheet { width:min(520px, 100%); max-height:100%; overflow:auto; background:var(--sheet); border-radius:20px; padding:24px 22px 20px;
    box-shadow:0 30px 80px rgba(0,0,0,.55); overscroll-behavior:contain; }
  .sheet.set { width:min(600px, 100%); padding-top:18px; }
  .sheet h1 { font-size:22px; margin:0 0 4px; font-weight:var(--wb); }
  .sheet p { color:var(--dim); font-size:14px; margin:0 0 14px; }
  .sheet p.warn { color:var(--warn); }
  .ends { display:flex; justify-content:flex-end; gap:12px; margin-top:16px; }
  .digits { display:flex; gap:8px; margin:6px 0 4px; }
  .digits input { flex:1 1 0; min-width:0; max-width:46px; height:58px; border:0; border-radius:11px; background:var(--surf2); color:var(--text);
    text-align:center; font-size:26px; font-variant-numeric:tabular-nums; caret-color:var(--accent); padding:0; }
  .err { min-height:1.4em; color:var(--danger) !important; margin:6px 0 0 !important; }
  .track { height:6px; border-radius:3px; background:rgba(255,255,255,.14); overflow:hidden; margin:14px 0 8px; }
  .track i { display:block; height:100%; width:0; background:var(--accent); transition:width .3s; }
  .head { display:flex; align-items:center; justify-content:space-between; gap:12px; }
  .head h1 { margin:0; }
  .gt { font-size:13px; color:var(--dim); margin:22px 14px 7px; }
  .group { background:var(--surf); border-radius:14px; padding:5px 0; }
  .row { display:flex; align-items:center; gap:14px; min-height:46px; padding:6px 16px; width:100%; text-align:left; }
  button.row:hover { background:rgba(255,255,255,.05); }
  .row .l { flex:1 1 auto; min-width:0; }
  .row .v { color:var(--dim); text-align:right; min-width:0; overflow-wrap:anywhere; }
  .gn { font-size:13px; color:var(--dim) !important; margin:7px 14px 0 !important; }
  .seg { display:flex; flex-wrap:wrap; background:rgba(255,255,255,.08); border-radius:10px; padding:3px; }
  .seg button { padding:6px 12px; border-radius:8px; color:var(--dim); min-height:34px; }
  .seg button[aria-checked=true] { background:rgba(255,255,255,.18); color:var(--text); font-weight:var(--w); }
  select { background:var(--surf2); border:0; border-radius:9px; padding:7px 10px; font-size:16px; max-width:60%; }
  select option { background:var(--sheet); color:var(--text); }

  @media (max-width:420px) {
    .row { flex-wrap:wrap; gap:6px 14px; }
  }
  @media (prefers-reduced-motion:reduce) {
    *, *::before, *::after { transition:none !important; animation:none !important; }
    .tile.sent { filter:brightness(1.3); }
  }
</style>
</head>
<body data-skin="soft">
<div id="app">
  <header class="bar">
    <span class="name">CueTiles</span>
    <nav id="decks" aria-label="Decks"></nav>
    <button class="deck" id="openSet">Settings</button>
  </header>
  <main id="stage">
    <div id="grid" hidden></div>
    <div id="msg">Linking</div>
  </main>
  <footer class="foot">
    <div class="facts">
      <div class="fact"><span class="lab" id="hallLab">In the hall</span><b id="hallVal">Nothing playing</b></div>
      <div class="fact"><span class="lab">Preview, on this device</span><b id="preVal">Nothing</b></div>
      <div class="fact"><span class="lab">Link</span><b id="linkVal">Linking</b></div>
    </div>
    <div class="acts">
      <button class="act" id="stopPre" style="visibility:hidden">Stop preview</button>
      <button class="act" id="fade">Fade out</button>
      <button class="act red" id="stopAll">Stop all</button>
    </div>
  </footer>
</div>

<div class="veil" id="codeVeil" hidden>
  <div class="sheet" role="dialog" aria-modal="true" aria-labelledby="codeTitle">
    <div id="stepCode">
      <h1 id="codeTitle">Enter the code</h1>
      <p id="codeLead"></p>
      <p class="warn" id="codeNote" hidden></p>
      <div class="digits" id="digits">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 1">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 2">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 3">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 4">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 5">
        <input inputmode="numeric" pattern="[0-9]*" autocomplete="off" aria-label="Digit 6">
      </div>
      <p class="err" id="codeErr" role="alert"></p>
      <div class="ends"><button class="act main" id="codeGo">Link</button></div>
    </div>
    <div id="stepDone" hidden>
      <h1 id="doneTitle">Linked</h1>
      <p>You can play tiles in the hall now. Preview needs a copy of each sound in this browser.</p>
      <div class="track" id="doneTrack"><i id="doneBar"></i></div>
      <div class="small" id="doneText"></div>
      <div class="ends"><button class="act main" id="doneGo">Done</button></div>
    </div>
  </div>
</div>

<div class="veil" id="setVeil" hidden>
  <div class="sheet set" role="dialog" aria-modal="true" aria-labelledby="setTitle">
    <div class="head"><h1 id="setTitle">Settings</h1><button class="act main" id="setDone">Done</button></div>

    <div class="gt">Playing tiles</div>
    <div class="group">
      <div class="row"><span class="l">A tap</span>
        <span class="seg" id="tapSeg" role="radiogroup" aria-label="A tap">
          <button role="radio" data-v="0">Does nothing</button><button role="radio" data-v="1">Plays in the hall</button>
        </span></div>
      <div class="row"><span class="l">A flick up</span><span class="v">Plays in the hall</span></div>
      <div class="row"><span class="l">A flick down</span><span class="v">Previews</span></div>
      <div class="row"><span class="l">A click</span><span class="v">Plays in the hall</span></div>
      <div class="row"><span class="l">Shift and a click</span><span class="v">Previews</span></div>
    </div>
    <p class="gn">With "Does nothing", a brush of the hand cannot start a track. This setting is kept in this browser.</p>

    <div class="gt">With a keyboard</div>
    <div class="group">
      <div class="row"><span class="l">A key</span><span class="v">Plays in the hall</span></div>
      <div class="row"><span class="l">Shift and a key</span><span class="v">Previews</span></div>
      <div class="row"><span class="l">Esc</span><span class="v">Stop all</span></div>
      <div class="row"><span class="l">Space</span><span class="v">Fade out</span></div>
    </div>
    <p class="gn">Keys go by where they sit on the keyboard, laid over the grid as on the playback surface, or as set by hand for the deck. A held key does not repeat.</p>

    <div class="gt">Sounds kept for preview</div>
    <div class="group">
      <div class="row"><label class="l" for="copySel">Copy sounds</label>
        <select id="copySel"><option value="soon">As soon as linked</option><option value="never">Never, no preview here</option></select></div>
      <div class="row"><span class="l">On this device</span><span class="v" id="onDev"></span></div>
      <button class="row" id="rmBtn"><span class="l bad">Remove copied sounds</span></button>
      <div class="row" id="rmAsk" hidden><span class="l" id="rmQ">Remove the copied sounds?</span>
        <button class="act" id="rmNo">Keep</button><button class="act red" id="rmYes">Remove</button></div>
    </div>
    <p class="gn" id="rmNote"></p>

    <div class="gt">Linked to</div>
    <div class="group">
      <div class="row"><span class="l" id="lnName"></span><span class="v" id="lnState"></span></div>
      <button class="row" id="fgBtn"><span class="l bad">Forget this playback surface</span></button>
      <div class="row" id="fgAsk" hidden><span class="l" id="fgQ">Forget it?</span>
        <button class="act" id="fgNo">Keep</button><button class="act red" id="fgYes">Forget</button></div>
    </div>
    <p class="gn">Forgetting removes the link and the copied sounds from this browser. Linking again needs the code.</p>

    <div class="gt">This page</div>
    <div class="group">
      <div class="row"><span class="l">Address</span><span class="v" id="addr"></span></div>
    </div>
    <p class="gn">Open the same address on any phone or laptop on this network.</p>
  </div>
</div>

<script>
"use strict";
(function () {
  const $ = id => document.getElementById(id);
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  const DELAYS = [500, 1000, 2000, 3000];
  const SHA = /^[0-9a-f]{64}$/;
  const SKINS = ["soft", "ios", "tron"];

  // ---------- kept in this browser ----------
  const LS = {
    get(k, d) { try { const v = localStorage.getItem("cuetiles." + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } },
    set(k, v) { try { localStorage.setItem("cuetiles." + k, JSON.stringify(v)); } catch (e) {} },
    del(k) { try { localStorage.removeItem("cuetiles." + k); } catch (e) {} }
  };
  function randomHex(n) {
    const b = new Uint8Array(n);
    try { crypto.getRandomValues(b); } catch (e) { for (let i = 0; i < n; i++) b[i] = Math.floor(Math.random() * 256); }
    return Array.prototype.map.call(b, x => (x < 16 ? "0" : "") + x.toString(16)).join("");
  }
  let deviceId = LS.get("device", "");
  if (typeof deviceId !== "string" || !/^[0-9a-f]{32}$/.test(deviceId)) { deviceId = randomHex(16); LS.set("device", deviceId); }
  let link = LS.get("link", null);                    // {token, surface, name}
  if (!link || typeof link !== "object" || typeof link.token !== "string") link = null;
  function saveLink() { if (link) LS.set("link", link); else LS.del("link"); }
  let tapPlays = LS.get("tapPlays", false) === true;  // phones get brushed: a tap does nothing unless asked
  let copyMode = LS.get("copy", "soon") === "never" ? "never" : "soon";
  let labels = LS.get("labels", {}); if (!labels || typeof labels !== "object") labels = {};
  let deckId = String(LS.get("deck", "") || "");

  /** "iPad, in a browser", "Pixel 9, in a browser", "Mac, in a browser" */
  function deviceName() {
    const ua = navigator.userAgent || "";
    let what;
    if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) what = "iPad";
    else if (/iPhone|iPod/.test(ua)) what = "iPhone";
    else if (/Android/.test(ua)) {
      const m = ua.match(/Android[^;)]*;\s*([^;)]+?)(?:\s+Build\/[^;)]*)?\)/);
      const model = m ? m[1].trim() : "";
      if (model.length > 1 && !/^(K|Mobile|Tablet|wv|Linux)$/i.test(model) && !/^[a-z]{2}[-_][a-z]{2}$/i.test(model)) what = model;
      else what = /Mobile/.test(ua) ? "Android phone" : "Android tablet";
    }
    else if (/CrOS/.test(ua)) what = "Chromebook";
    else if (/Windows/.test(ua)) what = "Windows PC";
    else if (/Macintosh|Mac OS X/.test(ua)) what = "Mac";
    else if (/Linux/.test(ua)) what = "Linux computer";
    else return "A browser";
    return (what + ", in a browser").slice(0, 60);
  }

  // ---------- keys by physical position ----------
  const GRID = [
    ["Digit1", "Digit2", "Digit3", "Digit4", "Digit5", "Digit6", "Digit7", "Digit8", "Digit9", "Digit0"],
    ["KeyQ", "KeyW", "KeyE", "KeyR", "KeyT", "KeyY", "KeyU", "KeyI", "KeyO", "KeyP"],
    ["KeyA", "KeyS", "KeyD", "KeyF", "KeyG", "KeyH", "KeyJ", "KeyK", "KeyL", "Semicolon"],
    ["KeyZ", "KeyX", "KeyC", "KeyV", "KeyB", "KeyN", "KeyM", "Comma", "Period", "Slash"]
  ];
  const US = {};
  ["1234567890", "QWERTYUIOP", "ASDFGHJKL;", "ZXCVBNM,./"].forEach((r, y) => r.split("").forEach((c, x) => { US[GRID[y][x]] = c; }));
  /** USB HID keyboard usage (what the snapshot's `key` holds) to KeyboardEvent.code */
  const HID = {};
  "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("").forEach((c, i) => { HID[4 + i] = "Key" + c; US["Key" + c] = c; });
  "1234567890".split("").forEach((c, i) => { HID[30 + i] = "Digit" + c; });
  const NAMED = {
    40: ["Enter", "↩"], 42: ["Backspace", "⌫"], 43: ["Tab", "⇥"], 45: ["Minus", "-"], 46: ["Equal", "="],
    47: ["BracketLeft", "["], 48: ["BracketRight", "]"], 49: ["Backslash", "\\"], 51: ["Semicolon", ";"], 52: ["Quote", "'"],
    53: ["Backquote", "`"], 54: ["Comma", ","], 55: ["Period", "."], 56: ["Slash", "/"],
    73: ["Insert", "Ins"], 74: ["Home", "↖"], 75: ["PageUp", "⇞"], 76: ["Delete", "⌦"], 77: ["End", "↘"], 78: ["PageDown", "⇟"],
    79: ["ArrowRight", "→"], 80: ["ArrowLeft", "←"], 81: ["ArrowDown", "↓"], 82: ["ArrowUp", "↑"],
    84: ["NumpadDivide", "/"], 85: ["NumpadMultiply", "*"], 86: ["NumpadSubtract", "-"], 87: ["NumpadAdd", "+"], 88: ["NumpadEnter", "↩"],
    98: ["Numpad0", "0"], 99: ["NumpadDecimal", "."], 100: ["IntlBackslash", "\\"]
  };
  for (let i = 1; i <= 9; i++) NAMED[88 + i] = ["Numpad" + i, String(i)];
  Object.keys(NAMED).forEach(k => { HID[k] = NAMED[k][0]; if (!US[NAMED[k][0]]) US[NAMED[k][0]] = NAMED[k][1]; });
  const keyLabel = code => labels[code] || US[code] || "?";
  /** Tiles show their keys once this browser has a hardware keyboard: a desktop pointer, or a key pressed outside a field. */
  let kbd = false;
  try { kbd = matchMedia("(hover: hover) and (pointer: fine)").matches; } catch (e) {}

  // ---------- the skins (Theme.swift) ----------
  const PAL = {
    soft: [0xec5f57, 0xf08c3a, 0xd6a520, 0x3fb36b, 0x22aaa2, 0x4a8cf0, 0x7b6cf2, 0xd45cc4, 0x6f7896],
    ios: [0xd8362e, 0xee8418, 0xd4a80f, 0x37a334, 0x16988f, 0x2c70d6, 0x6850c8, 0xc2459d, 0x687080],
    tron: [0xff2d3f, 0xff9d00, 0xffe600, 0x39ff6a, 0x00e5ff, 0x2f8bff, 0x9d6bff, 0xff3df2, 0xe8f6ff]
  };
  const DARK = { soft: 0x1b1d44, ios: 0x1c1c1e, tron: 0x03070d };
  const THEME_BG = { soft: "#12132b", ios: "#2a2b2f", tron: "#02060c" };
  const GLOSS = "linear-gradient(180deg, rgba(255,255,255,.42) 0, rgba(255,255,255,.14) 50%, rgba(0,0,0,.04) 50%, rgba(0,0,0,.22) 100%)";
  const rgbOf = h => [(h >> 16) & 255, (h >> 8) & 255, h & 255];
  const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
  const css = (c, a) => a === undefined ? `rgb(${c[0]},${c[1]},${c[2]})` : `rgba(${c[0]},${c[1]},${c[2]},${a})`;
  function tileLook(skin, i) {
    const pal = PAL[skin], c = rgbOf(pal[((i % pal.length) + pal.length) % pal.length]), d = rgbOf(DARK[skin]), w = [255, 255, 255];
    let idle, play;
    if (skin === "ios") { idle = `${GLOSS}, ${css(mix(c, d, 0.38))}`; play = `${GLOSS}, ${css(c)}`; }
    else if (skin === "tron") {
      idle = `linear-gradient(135deg, ${css(mix(c, d, 0.78))}, #050b14)`;
      play = `linear-gradient(135deg, ${css(mix(c, d, 0.4))}, ${css(mix(c, d, 0.7))})`;
    } else {
      idle = `linear-gradient(135deg, ${css(mix(c, d, 0.2))}, ${css(mix(c, d, 0.42))})`;
      play = `linear-gradient(135deg, ${css(mix(c, w, 0.12))}, ${css(c)})`;
    }
    return { idle, play, c: css(c), cb: css(c, 0.8), cg: css(c, 0.85) };
  }
  const skinName = () => (lib && SKINS.indexOf(lib.skin) >= 0 ? lib.skin : "soft");
  function applySkin() {
    const s = skinName();
    if (document.body.dataset.skin !== s) document.body.dataset.skin = s;
    const m = document.querySelector('meta[name="theme-color"]'); if (m) m.setAttribute("content", THEME_BG[s]);
  }

  // ---------- the library ----------
  let lib = null;                 // {decks, skin}
  const tilesById = new Map();
  function normalize(L) {
    const decks = (Array.isArray(L.decks) ? L.decks : []).map(d => {
      const cols = clamp(Math.round(+d.cols) || 1, 1, 12), rows = clamp(Math.round(+d.rows) || 1, 1, 12);
      const tiles = (Array.isArray(d.tiles) ? d.tiles : []).map(t => {
        const duration = Math.max(0, +t.duration || 0), start = Math.max(0, +t.start || 0), end = Math.max(0, +t.end || 0);
        const f = t.file && typeof t.file.sha256 === "string" ? t.file : null;
        const sha = f ? f.sha256.toLowerCase() : "";
        const vol = +t.volume;
        return {
          id: String(t.id || "").toLowerCase(), raw: String(t.id || ""), title: String(t.title || ""),
          pos: Math.round(+t.pos), color: Math.round(+t.color) || 0, kind: t.kind === "effect" ? "effect" : "track",
          badge: t.badge === "emoji" || t.badge === "none" ? t.badge : "num", emoji: String(t.emoji || ""),
          key: typeof t.key === "number" && isFinite(t.key) ? Math.round(t.key) : null,
          duration, start, end, volume: isFinite(vol) ? clamp(vol, 0, 1.5) : 1, loop: !!t.loop, again: String(t.again || "stop"),
          len: Math.max(0.05, (end > 0 ? Math.min(end, duration) : duration) - start),
          trimmed: start > 0.001 || (end > 0 && end < duration - 0.001),
          file: SHA.test(sha) ? { sha, bytes: Math.round(+f.bytes) || 0, ext: String(f.ext || "").toLowerCase() } : null,
          num: 0
        };
      });
      return { id: String(d.id || "").toLowerCase(), name: String(d.name || ""), cols, rows, enabled: d.enabled !== false, keysByHand: !!d.keysByHand, tiles };
    });
    return { decks, skin: String(L.skin || "soft") };
  }
  function setLibrary(raw) {
    lib = normalize(raw);
    tilesById.clear();
    for (const d of lib.decks) for (const t of d.tiles) tilesById.set(t.id, t);
    applySkin();
    renderBar(); buildGrid();
  }
  const enabledDecks = () => (lib ? lib.decks.filter(d => d.enabled) : []);
  function currentDeck() { const ds = enabledDecks(); return ds.find(d => d.id === deckId) || ds[0] || null; }

  // ---------- the link ----------
  const host = location.hostname.indexOf(":") >= 0 && location.hostname.charAt(0) !== "[" ? "[" + location.hostname + "]" : location.hostname;
  let info = null, ws = null, tryGen = 0, attempt = 0, retryTimer = 0, reachFail = false;
  let linked = false, needCode = false, wasLinked = !!link, version = false;
  let lastHeard = 0, lastSent = 0;
  let hall = [], hallAt = 0;
  const pending = new Map(); let cmdN = 0;
  let flash = null;
  const surfaceName = () => (link && link.name) || (info && info.name) || "the playback surface";

  async function connect() {
    clearTimeout(retryTimer); retryTimer = 0;
    if (ws || version) return;
    const my = ++tryGen;
    let got = null;
    try {
      const ctl = typeof AbortController === "function" ? new AbortController() : null;
      const tm = setTimeout(() => { if (ctl) ctl.abort(); }, 4000);
      const r = await fetch("/info", { cache: "no-store", signal: ctl ? ctl.signal : undefined });
      clearTimeout(tm);
      if (r.ok) got = await r.json();
    } catch (e) {}
    if (my !== tryGen || ws) return;
    if (!got || !(+got.ws > 0)) { reachFail = true; failed(); return; }
    reachFail = false;
    info = { id: String(got.id || ""), name: String(got.name || ""), ws: +got.ws };
    renderNames();
    let s;
    try { s = new WebSocket("ws://" + host + ":" + info.ws + "/"); } catch (e) { failed(); return; }
    ws = s;
    const openTimer = setTimeout(() => { if (ws === s && s.readyState !== 1) drop(); }, 4000);
    s.onopen = () => {
      clearTimeout(openTimer);
      if (ws !== s) return;
      lastHeard = Date.now();
      const h = { t: "hello", v: 1, device: { id: deviceId, name: deviceName(), kind: "browser" } };
      if (link && link.token) h.token = link.token;
      send(h);
    };
    s.onmessage = ev => {
      if (ws !== s) return;
      lastHeard = Date.now();
      let m; try { m = JSON.parse(ev.data); } catch (e) { return; }
      if (m && typeof m.t === "string") onMessage(m);
    };
    s.onclose = s.onerror = () => { clearTimeout(openTimer); if (ws === s) drop(); };
  }
  function closeWs() {
    const s = ws; ws = null;
    if (s) { s.onopen = s.onmessage = s.onclose = s.onerror = null; try { s.close(); } catch (e) {} }
  }
  /** The link is gone: keep the grid and previews, try again by itself, for ever. */
  function drop() { closeWs(); failed(); }
  function failed() {
    linked = false;
    if (version) { renderAll(); return; }
    const wait = DELAYS[Math.min(attempt, DELAYS.length - 1)];
    attempt++;
    clearTimeout(retryTimer);
    retryTimer = setTimeout(connect, wait);
    renderAll();
  }
  function send(o) {
    if (!ws || ws.readyState !== 1) return false;
    try { ws.send(JSON.stringify(o)); } catch (e) { return false; }
    lastSent = Date.now();
    return true;
  }
  // heartbeat: ping after 1 s of saying nothing; 4 s without hearing anything = the link is lost
  setInterval(() => {
    if (!ws || ws.readyState !== 1) return;
    const now = Date.now();
    if (now - lastHeard > 4000) { drop(); return; }
    if (now - lastSent >= 1000) send({ t: "ping" });
    for (const [id, at] of pending) if (now - at > 15000) pending.delete(id);
  }, 250);
  function wake() {
    if (document.visibilityState === "hidden") return;
    if (ws && ws.readyState === 1 && Date.now() - lastHeard > 4000) { drop(); return; }
    if (!ws && !version) { attempt = 0; connect(); }
  }
  document.addEventListener("visibilitychange", wake);
  window.addEventListener("pageshow", wake);
  window.addEventListener("online", wake);

  function onMessage(m) {
    switch (m.t) {
      case "ping": send({ t: "pong" }); break;
      case "needCode": {
        // a stored token that gets needCode: this browser was removed on the playback surface
        const removed = !!(link && link.token);
        if (removed) { link.token = ""; saveLink(); }
        linked = false; needCode = true;
        showCode(removed ? surfaceName() + " removed this browser. Enter the code to link again." : "");
        renderAll();
        break;
      }
      case "denied":
        if (m.why === "code") codeWrong();
        else { version = true; linked = false; closeWs(); hideCode(); renderAll(); }
        break;
      case "linked": {
        const sf = m.surface && typeof m.surface === "object" ? m.surface : {};
        const was = link ? link.surface : "";
        link = { token: String(m.token || ""), surface: String(sf.id || (info && info.id) || ""), name: String(sf.name || (info && info.name) || "").slice(0, 60) };
        saveLink();
        if (was && was !== link.surface) { lib = null; hall = []; }
        linked = true; wasLinked = true; needCode = false; attempt = 0;
        copyDenied = false; copyFull = false; tries.clear(); sentCopy = { have: -1, of: -1 };
        if (codeOpen) showDone();
        renderAll();
        copyPump();
        break;
      }
      case "snapshot":
        if (!m.library || typeof m.library !== "object" || !Array.isArray(m.library.decks)) break;
        setLibrary(m.library);
        saveSnapshot(m.library);
        copyPump();
        break;
      case "state":
        if (!Array.isArray(m.hall)) break;
        hall = m.hall.map(h => ({
          tile: String(h.tile || "").toLowerCase(), elapsed: Math.max(0, +h.elapsed || 0),
          length: Math.max(0.05, +h.length || 0.05), fading: !!h.fading
        }));
        hallAt = performance.now();
        paint();
        break;
      case "ack": {
        if (!pending.has(m.id)) break;
        pending.delete(m.id);
        if (m.ok === false) flashLink(WHY[m.why] || "The playback surface did not do that", "bad");
        break;
      }
      default: break;
    }
  }
  const WHY = {
    tile: "That tile is not on the playback surface any more",
    link: "Not linked yet, the hall did not get that",
    busy: "The playback surface is busy, try again",
    value: "The playback surface refused that value",
    unknown: "The playback surface did not understand that"
  };
  function flashLink(text, tone) {
    flash = { text, tone, until: Date.now() + 3000 };
    renderFacts();
    setTimeout(renderFacts, 3050);
  }
  /** A hall command. Never optimistic: the tile lights only from the next state. */
  function command(t, extra) {
    if (!linked || !ws || ws.readyState !== 1) {
      flashLink(needCode ? "Not linked yet, the hall did not get that" : "Link lost, the hall did not get that", "bad");
      return false;
    }
    const id = "c" + (++cmdN) + "-" + randomHex(3);
    const o = { t, id };
    if (extra) for (const k in extra) o[k] = extra[k];
    pending.set(id, Date.now());
    return send(o);
  }
  function playTile(t) { if (command("play", { tile: t.raw })) pulse(t); }
  function stopAll() { command("stopAll"); stopPreview(); }
  function fadeOut() { command("fadeOut"); }
  function pulse(t) {
    const o = els.get(t.id); if (!o) return;
    o.e.classList.remove("sent"); void o.e.offsetWidth; o.e.classList.add("sent");
    clearTimeout(o.pulseT); o.pulseT = setTimeout(() => o.e.classList.remove("sent"), 450);
  }

  // ---------- the grid ----------
  const els = new Map();          // tile id -> {t, e, bg, prog, note, time, hint}
  const keyTiles = new Map();     // event.code -> tile record on the current deck
  function renderBar() {
    const nav = $("decks"); nav.textContent = "";
    const cur = currentDeck();
    for (const d of enabledDecks()) {
      const b = document.createElement("button");
      b.className = "deck"; b.textContent = d.name || "Deck";
      b.setAttribute("aria-pressed", String(!!cur && d.id === cur.id));
      b.onclick = () => { deckId = d.id; LS.set("deck", deckId); renderBar(); buildGrid(); };
      nav.appendChild(b);
    }
  }
  function boxed(s) { const b = document.createElement("span"); b.className = "badge"; b.textContent = s; return b; }
  function buildGrid() {
    const grid = $("grid");
    grid.textContent = ""; els.clear(); keyTiles.clear();
    const d = currentDeck();
    grid.hidden = !d;
    if (d) {
      grid.style.setProperty("--cols", d.cols); grid.style.setProperty("--rows", d.rows);
      const cells = d.cols * d.rows, at = new Map();
      d.tiles.slice().sort((a, b) => a.pos - b.pos).forEach((t, i) => {
        t.num = i + 1;
        if (t.pos >= 0 && t.pos < cells && !at.has(t.pos)) at.set(t.pos, t);
      });
      const skin = skinName();
      for (let p = 0; p < cells; p++) {
        const t = at.get(p);
        if (!t) { const c = document.createElement("div"); c.className = "cell"; grid.appendChild(c); continue; }
        const code = d.keysByHand ? (t.key !== null && HID[t.key]) || "" : (GRID[Math.floor(p / d.cols)] || [])[p % d.cols] || "";
        const o = makeTile(t, code, skin);
        if (code && !keyTiles.has(code)) keyTiles.set(code, o);
        els.set(t.id, o);
        grid.appendChild(o.e);
      }
    }
    paint();
    prefetch();
  }
  function makeTile(t, code, skin) {
    const e = document.createElement("div");
    e.className = "tile"; e.tabIndex = 0; e.setAttribute("role", "button");
    const bg = tileLook(skin, t.color);
    e.style.setProperty("--c", bg.c); e.style.setProperty("--cb", bg.cb); e.style.setProperty("--cg", bg.cg);
    e.innerHTML = '<div class="prog"></div><div class="in"><div class="top"></div><div class="ttl"><span></span></div>' +
      '<div class="low"><span class="note"></span><span class="time"></span></div></div><div class="hint"><span></span></div>';
    const top = e.querySelector(".top");
    if (kbd) { const l = code ? keyLabel(code) : ""; if (l) top.appendChild(boxed(l)); }
    else if (t.badge === "emoji" && t.emoji) { const s = document.createElement("span"); s.className = "emoji"; s.textContent = t.emoji; top.appendChild(s); }
    else if (t.badge === "num") top.appendChild(boxed(String(t.num)));
    e.querySelector(".ttl span").textContent = t.title;
    const o = { t, e, bg, code, prog: e.querySelector(".prog"), note: e.querySelector(".note"), time: e.querySelector(".time"), hint: e.querySelector(".hint span"), pulseT: 0, hintT: 0 };
    wireTile(o);
    return o;
  }
  const clock = s => { const t = Math.max(0, Math.ceil(s - 1e-6)); return Math.floor(t / 60) + ":" + String(t % 60).padStart(2, "0"); };
  function icons(t) {
    const a = [];
    if (t.kind === "effect") a.push("⚡︎");
    if (t.loop) a.push("∞");
    if (t.again === "restart") a.push("↺");
    if (t.trimmed) a.push("✂︎");
    return a.join(" ");
  }
  function paint() {
    const now = new Map(); for (const h of hall) now.set(h.tile, h);
    for (const o of els.values()) {
      const t = o.t, h = now.get(t.id), pre = !!(pv && pv.tile === t.id), block = previewBlock(t);
      o.e.classList.toggle("hall", !!h);
      o.e.classList.toggle("fading", !!(h && h.fading));
      o.e.classList.toggle("pre", pre);
      o.e.classList.toggle("nocopy", !h && !!block);
      const bg = h ? o.bg.play : o.bg.idle;
      if (o.shown !== bg) { o.e.style.background = bg; o.shown = bg; }
      o.note.textContent = h ? (h.fading ? "▶︎ Fading out" : "▶︎ In the hall") : pre ? "🎧 Preview" : block ? block.note : icons(t);
      if (!h) { o.prog.style.transform = "scaleX(0)"; o.time.textContent = clock(t.len); }
      o.e.setAttribute("aria-label", t.title + ", " + (h ? "in the hall" : clock(t.len)) + (block ? ", " + block.note : ""));
    }
    $("grid").classList.toggle("lost", !!lib && !linked);
    renderFacts();
    if (hall.length || pv) kick();
  }
  let raf = 0;
  function kick() { if (!raf) raf = requestAnimationFrame(tick); }
  /** Counts elapsed on between state messages, for the progress bars and the time left. */
  function tick() {
    raf = 0;
    let more = false;
    const now = performance.now();
    for (const h of hall) {
      more = true;
      const o = els.get(h.tile); if (!o) continue;
      let el = h.elapsed + (now - hallAt) / 1000;
      el = o.t.loop ? el % h.length : Math.min(el, h.length);
      o.prog.style.transform = "scaleX(" + (el / h.length).toFixed(4) + ")";
      const s = "-" + clock(h.length - el);
      if (o.time.textContent !== s) o.time.textContent = s;
    }
    if (pv) { more = true; checkEnd(); }
    if (more) kick();
  }

  // ---------- gestures ----------
  function flickDir(dx, dy) { if (Math.abs(dy) <= Math.abs(dx)) return 0; return dy < -36 ? 1 : dy > 36 ? -1 : 0; }
  function upText() { return linked ? "Play in the hall" : needCode ? "Not linked yet" : "Link lost, not sent"; }
  function downText(t) { const b = previewBlock(t); return b ? b.hint : (pv && pv.tile === t.id ? "Stop the preview" : "Preview here"); }
  function setHint(o, text) { o.hint.textContent = text || ""; o.e.classList.toggle("hinting", !!text); }
  function hintFor(o, text) { setHint(o, text); clearTimeout(o.hintT); o.hintT = setTimeout(() => setHint(o, ""), 1400); }
  function wireTile(o) {
    const e = o.e; let st = null;
    e.addEventListener("pointerdown", ev => {
      if (st || (ev.pointerType === "mouse" && ev.button !== 0)) return;
      st = { id: ev.pointerId, x: ev.clientX, y: ev.clientY, dx: 0, dy: 0, mouse: ev.pointerType === "mouse", shift: ev.shiftKey };
      try { e.setPointerCapture(ev.pointerId); } catch (x) {}
      clearTimeout(o.hintT); setHint(o, "");
      e.classList.add("drag");
      e.style.transform = "scale(.97)";
    });
    e.addEventListener("pointermove", ev => {
      if (!st || ev.pointerId !== st.id) return;
      st.dx = ev.clientX - st.x; st.dy = ev.clientY - st.y;
      const dir = flickDir(st.dx, st.dy);
      e.style.transform = "translateY(" + clamp(st.dy * 0.6, -46, 46).toFixed(1) + "px) scale(.97)";
      setHint(o, dir === 1 ? upText() : dir === -1 ? downText(o.t) : "");
    });
    const end = (ev, cancel) => {
      if (!st || ev.pointerId !== st.id) return;
      const s = st; st = null;
      e.style.transform = ""; e.classList.remove("drag"); setHint(o, "");
      if (cancel) return;
      const dir = flickDir(s.dx, s.dy);
      if (dir === 1) playTile(o.t);
      else if (dir === -1) previewTile(o.t, o);
      else if (Math.hypot(s.dx, s.dy) < 8) {
        if (s.mouse) { if (ev.shiftKey || s.shift) previewTile(o.t, o); else playTile(o.t); }
        else if (tapPlays) playTile(o.t);
      }
    };
    e.addEventListener("pointerup", ev => end(ev, false));
    e.addEventListener("pointercancel", ev => end(ev, true));
    e.addEventListener("lostpointercapture", ev => end(ev, true));
    e.addEventListener("contextmenu", ev => ev.preventDefault());
    e.addEventListener("dragstart", ev => ev.preventDefault());
  }

  // ---------- keyboard ----------
  document.addEventListener("keydown", ev => {
    if (ev.metaKey || ev.ctrlKey || ev.altKey) return;
    if (setOpen) { if (ev.key === "Escape") { ev.preventDefault(); closeSettings(); } return; }
    if (codeOpen || version) return;
    const tg = ev.target;
    if (tg && (tg.isContentEditable || /^(INPUT|SELECT|TEXTAREA)$/.test(tg.tagName))) return;
    if (tg && tg.tagName === "BUTTON" && (ev.code === "Space" || ev.code === "Enter" || ev.code === "NumpadEnter")) return;
    const isTile = !!(tg && tg.classList && tg.classList.contains("tile"));
    const o = keyTiles.get(ev.code);
    if (ev.repeat) { if (o || ev.code === "Space" || ev.code === "Escape") ev.preventDefault(); return; }
    if (!kbd) { kbd = true; buildGrid(); }
    if (!ev.shiftKey && US[ev.code] && typeof ev.key === "string" && ev.key.length === 1 && ev.key.trim()) {
      const up = ev.key.toUpperCase();
      if (labels[ev.code] !== up) { labels[ev.code] = up; LS.set("labels", labels); buildGrid(); }
    }
    if (ev.code === "Escape") { ev.preventDefault(); stopAll(); return; }
    if (ev.code === "Space") { ev.preventDefault(); fadeOut(); return; }
    const k = keyTiles.get(ev.code);
    if (k) { ev.preventDefault(); if (ev.shiftKey) previewTile(k.t, k); else playTile(k.t); return; }
    if (isTile && (ev.code === "Enter" || ev.code === "NumpadEnter")) {
      const r = [...els.values()].find(x => x.e === tg);
      if (r) { ev.preventDefault(); if (ev.shiftKey) previewTile(r.t, r); else playTile(r.t); }
    }
  });

  // ---------- previews from the copies kept here ----------
  const MIME = { aac: "audio/aac", m4a: "audio/mp4", mp4: "audio/mp4", mp3: "audio/mpeg", wav: "audio/wav", aif: "audio/aiff", aiff: "audio/aiff", caf: "audio/x-caf", flac: "audio/flac", ogg: "audio/ogg" };
  const ALT = { aac: ["audio/x-aac", "audio/aacp"], m4a: ["audio/x-m4a"], wav: ["audio/wave", "audio/x-wav"], aif: ["audio/x-aiff"], aiff: ["audio/x-aiff"], mp3: ["audio/mp3"], ogg: ["audio/ogg; codecs=vorbis", "audio/ogg; codecs=opus"] };
  const playable = {};
  const bad = new Set();          // copies that failed to play in this browser
  function canPlay(ext) {
    if (ext in playable) return playable[ext];
    let ok = false;
    try { const a = document.createElement("audio"); ok = [MIME[ext]].concat(ALT[ext] || []).some(t => t && a.canPlayType(t) !== ""); } catch (e) {}
    playable[ext] = ok;
    return ok;
  }
  /** Why a tile cannot be previewed here, as {note on the tile, hint on a flick down}; null when it can. */
  function previewBlock(t) {
    if (!t.file) return { note: "No copy yet, hall only", hint: "No copy on this device yet" };
    if (copyMode === "never") return { note: "Hall only", hint: "Preview is off in Settings" };
    if (!db) return { note: "Hall only", hint: "This browser keeps no sounds" };
    if (!canPlay(t.file.ext) || bad.has(t.file.sha)) return { note: "Cannot preview in this browser", hint: "Cannot preview in this browser" };
    if (haveMeta.get(t.file.sha) !== t.file.bytes) return { note: "No copy yet, hall only", hint: "No copy on this device yet" };
    return null;
  }
  let pa = null, pv = null, pvGen = 0, unlocked = false;
  const urls = new Map();         // sha -> object URL
  let SILENT = "";
  function silentWav() {
    const n = 800, b = new Uint8Array(44 + n), v = new DataView(b.buffer);
    const s = (o, str) => { for (let i = 0; i < str.length; i++) b[o + i] = str.charCodeAt(i); };
    s(0, "RIFF"); v.setUint32(4, 36 + n, true); s(8, "WAVE"); s(12, "fmt "); v.setUint32(16, 16, true);
    v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 8000, true); v.setUint32(28, 8000, true);
    v.setUint16(32, 1, true); v.setUint16(34, 8, true); s(36, "data"); v.setUint32(40, n, true); b.fill(128, 44);
    let bin = ""; for (let i = 0; i < b.length; i++) bin += String.fromCharCode(b[i]);
    return "data:audio/wav;base64," + btoa(bin);
  }
  function audioEl() {
    if (pa) return pa;
    pa = new Audio();
    pa.preload = "auto";
    pa.setAttribute("playsinline", "");
    pa.addEventListener("ended", () => { if (pv) stopPreview(); });
    pa.addEventListener("timeupdate", checkEnd);
    pa.addEventListener("error", () => {
      if (!pv || !pa.currentSrc || pa.currentSrc.indexOf("blob:") !== 0) return;
      bad.add(pv.sha); stopPreview(); flashLink("Cannot preview that sound in this browser", "warn");
    });
    return pa;
  }
  /** Mobile browsers play sound only from a user gesture: play silence on the one audio element at the first touch, key or click. */
  function unlock() {
    if (unlocked || pv) return;
    const a = audioEl();
    if (!SILENT) SILENT = silentWav();
    try {
      a.src = SILENT;
      const p = a.play();
      if (p && p.then) p.then(() => { unlocked = true; }, () => {}); else unlocked = true;
    } catch (e) {}
  }
  ["touchend", "pointerup", "keydown", "click"].forEach(n => document.addEventListener(n, unlock, true));

  function previewTile(t, o) {
    if (pv && pv.tile === t.id) { stopPreview(); return; }
    const block = previewBlock(t);
    if (block) { if (o) hintFor(o, block.hint); return; }
    const a = audioEl(), sha = t.file.sha, my = ++pvGen;
    const end = t.end > 0 ? (t.duration > 0 ? Math.min(t.end, t.duration) : t.end) : 0;
    pv = { tile: t.id, sha, start: t.start, end, title: t.title };
    paint();
    const go = url => {
      if (my !== pvGen) return;
      try { a.pause(); } catch (e) {}
      a.src = url;
      a.volume = clamp(t.volume, 0, 1);
      if (pv.start > 0.01) {
        const seek = () => { if (my === pvGen && pv) { try { a.currentTime = pv.start; } catch (e) {} } };
        if (a.readyState >= 1) seek(); else a.addEventListener("loadedmetadata", seek, { once: true });
      }
      let p;
      try { p = a.play(); } catch (e) { p = null; }
      if (p && p.then) p.then(() => { unlocked = true; }, err => {
        if (my !== pvGen) return;
        const n = err && err.name;
        if (n === "NotSupportedError") { bad.add(sha); flashLink("Cannot preview that sound in this browser", "warn"); }
        else if (n === "NotAllowedError") flashLink("The browser held the sound back, flick again", "warn");
        else if (n === "AbortError") return;
        stopPreview();
      });
    };
    const u = urls.get(sha);
    if (u) go(u);
    else getUrl(sha).then(go, () => {
      if (my !== pvGen) return;
      haveMeta.delete(sha); stopPreview(); flashLink("That copy could not be read, it is copied again", "warn"); copyPump();
    });
  }
  function checkEnd() {
    if (!pv || !pa) return;
    if (pv.end > 0 && pa.currentTime >= pv.end - 0.03) stopPreview();
  }
  function stopPreview() {
    pvGen++;
    if (pa) { try { pa.pause(); } catch (e) {} }
    if (pv) { pv = null; paint(); }
  }
  async function getUrl(sha) {
    if (urls.has(sha)) return urls.get(sha);
    const rec = await idbGet("data", sha);
    if (!rec) throw new Error("gone");
    const blob = rec.blob ? rec.blob : new Blob([rec.buf], { type: rec.mime || "" });
    if (urls.has(sha)) return urls.get(sha);
    const u = URL.createObjectURL(blob);
    urls.set(sha, u);
    if (!blobMode) {     // copies kept as bytes live in memory once read: hold only a few
      for (const [k, v] of urls) {
        if (urls.size <= 6) break;
        if ((pv && pv.sha === k) || k === sha) continue;
        URL.revokeObjectURL(v); urls.delete(k);
      }
    }
    return u;
  }
  /** Read this deck's copies ahead, so a flick plays at once, inside the gesture. */
  function prefetch() {
    if (!db || !blobMode || copyMode === "never") return;
    const d = currentDeck(); if (!d) return;
    for (const t of d.tiles) if (t.file && !previewBlock(t) && !urls.has(t.file.sha)) getUrl(t.file.sha).catch(() => {});
  }

  // ---------- IndexedDB: copies (files + data) and the last snapshot (meta) ----------
  let db = null, blobMode = true;
  const haveMeta = new Map();     // sha -> bytes, for copies kept here
  function openDB() {
    return new Promise(res => {
      let r;
      try { r = indexedDB.open("cuetiles", 1); } catch (e) { res(null); return; }
      r.onupgradeneeded = () => {
        const d = r.result;
        if (!d.objectStoreNames.contains("files")) d.createObjectStore("files", { keyPath: "sha" });
        if (!d.objectStoreNames.contains("data")) d.createObjectStore("data");
        if (!d.objectStoreNames.contains("meta")) d.createObjectStore("meta");
      };
      r.onsuccess = () => res(r.result);
      r.onerror = () => res(null);
      r.onblocked = () => res(null);
    });
  }
  function idbRun(stores, mode, fn) {
    return new Promise((res, rej) => {
      if (!db) { rej(new Error("no db")); return; }
      let t, out;
      try { t = db.transaction(stores, mode); out = fn(t); } catch (e) { rej(e); return; }
      t.oncomplete = () => res(out && typeof out === "object" && "result" in out ? out.result : undefined);
      t.onerror = () => rej(t.error);
      t.onabort = () => rej(t.error || new Error("abort"));
    });
  }
  const idbGet = (store, key) => idbRun(store, "readonly", t => t.objectStore(store).get(key));
  const idbPut = (store, val, key) => idbRun(store, "readwrite", t => { t.objectStore(store).put(val, key); });
  /** Some Safari versions cannot keep a Blob in IndexedDB: try one; else keep bytes and their type. */
  async function testBlob() {
    try {
      await idbPut("meta", { blob: new Blob(["cuetiles"], { type: "text/plain" }) }, "blobtest");
      const r = await idbGet("meta", "blobtest");
      const ok = !!(r && r.blob && typeof r.blob.size === "number" && r.blob.size === 8 && (await new Response(r.blob).text()) === "cuetiles");
      blobMode = ok;
    } catch (e) { blobMode = false; }
    try { await idbRun("meta", "readwrite", t => { t.objectStore("meta").delete("blobtest"); }); } catch (e) {}
  }
  async function loadHave() {
    try {
      const all = await idbRun("files", "readonly", t => t.objectStore("files").getAll());
      haveMeta.clear();
      for (const f of all || []) if (f && SHA.test(f.sha)) haveMeta.set(f.sha, f.bytes);
    } catch (e) {}
  }
  function saveSnapshot(raw) {
    if (!db || !link) return;
    idbPut("meta", { surface: link.surface, library: raw }, "snap").catch(() => {});
  }
  async function loadSnapshot() {
    if (!db || !link || lib) return;
    try {
      const r = await idbGet("meta", "snap");
      if (r && r.library && r.surface === link.surface && !lib) { setLibrary(r.library); renderAll(); }
    } catch (e) {}
  }

  // ---------- copying sounds ----------
  let copyBusy = false, copyAgain = false, copyGen = 0, copyDenied = false, copyFull = false, copyHold = false;
  const tries = new Map();
  let sentCopy = { have: -1, of: -1 };
  function wantedFiles() {
    const m = new Map();
    if (lib) for (const d of lib.decks) for (const t of d.tiles) if (t.file) m.set(t.file.sha, t.file);
    return m;
  }
  function copyCounts() {
    const want = wantedFiles(); let have = 0;
    for (const [sha, f] of want) if (haveMeta.get(sha) === f.bytes) have++;
    return { have, of: want.size };
  }
  const copyAllowed = () => !!db && copyMode === "soon" && linked && !copyDenied && !copyFull && !copyHold && !!link && !!link.token;
  async function copyPump() {
    if (copyBusy) { copyAgain = true; return; }
    copyBusy = true;
    report();
    try { do { copyAgain = false; await copyRound(); } while (copyAgain); }
    catch (e) {}
    finally { copyBusy = false; report(); prefetch(); }
  }
  async function copyRound() {
    if (!copyAllowed()) return;
    const my = copyGen;
    const todo = [...wantedFiles().values()].filter(f => haveMeta.get(f.sha) !== f.bytes && (tries.get(f.sha) || 0) < 3);
    let i = 0;
    const worker = async () => {
      while (i < todo.length && my === copyGen && copyAllowed()) {
        const f = todo[i++];
        if (haveMeta.get(f.sha) === f.bytes) continue;
        const r = await copyOne(f);
        if (r === "ok") report();
        if (r === "stop") return;
      }
    };
    await Promise.all([worker(), worker()]);
  }
  /** One file, two at a time. No SHA-256 here (no crypto.subtle on plain http): the byte length must match the snapshot. */
  async function copyOne(f) {
    tries.set(f.sha, (tries.get(f.sha) || 0) + 1);
    let r;
    try { r = await fetch("/sound/" + f.sha + "?token=" + encodeURIComponent(link.token), { cache: "no-store" }); }
    catch (e) { return "stop"; }
    if (r.status === 401) { copyDenied = true; return "stop"; }
    if (!r.ok) return "skip";
    try {
      const mime = MIME[f.ext] || (r.headers.get("Content-Type") || "").split(";")[0] || "application/octet-stream";
      let payload, size;
      if (blobMode) {
        let b = await r.blob();
        if (b.type !== mime) b = b.slice(0, b.size, mime);
        payload = { blob: b }; size = b.size;
      } else {
        const buf = await r.arrayBuffer();
        payload = { buf, mime }; size = buf.byteLength;
      }
      if (size !== f.bytes) return "skip";
      await idbRun(["data", "files"], "readwrite", t => {
        t.objectStore("data").put(payload, f.sha);
        t.objectStore("files").put({ sha: f.sha, bytes: f.bytes, ext: f.ext, mime, at: Date.now() });
      });
      haveMeta.set(f.sha, f.bytes);
      return "ok";
    } catch (e) {
      if (e && e.name === "QuotaExceededError") { copyFull = true; return "stop"; }
      return "skip";
    }
  }
  /** Tell the playback surface how far copying is, when the numbers change. */
  function report() {
    const c = copyCounts();
    if (lib && linked && copyAllowed() && (c.have !== sentCopy.have || c.of !== sentCopy.of)) {
      if (send({ t: "copy", have: c.have, of: c.of })) sentCopy = c;
    }
    paint();
    renderDone();
    if (setOpen) renderSettings();
  }
  async function clearCopies() {
    stopPreview();
    copyGen++;
    for (const u of urls.values()) URL.revokeObjectURL(u);
    urls.clear();
    haveMeta.clear();
    if (db) { try { await idbRun(["data", "files"], "readwrite", t => { t.objectStore("data").clear(); t.objectStore("files").clear(); }); } catch (e) {} }
  }

  // ---------- facts ----------
  function linkLook() {
    if (version) return ["○", "bad", "This page does not match the playback surface, reload it"];
    if (linked) {
      const c = copyCounts();
      if (copyBusy && copyAllowed() && c.of > 0 && c.have < c.of) return ["◐", "warn", "Copying sounds, " + c.have + " of " + c.of];
      return ["●", "ok", "Linked"];
    }
    if (needCode) return ["○", "warn", "Not linked"];
    if (wasLinked) return ["○", "bad", "Link lost, trying again"];
    if (reachFail) return ["○", "bad", "Cannot reach the playback surface, trying again"];
    return ["◐", "warn", "Linking"];
  }
  function putLook(el, look) {
    el.textContent = "";
    const g = document.createElement("span"); g.className = look[1]; g.textContent = look[0];
    el.appendChild(g); el.appendChild(document.createTextNode(" " + look[2]));
  }
  function renderFacts() {
    const now = new Map();
    for (const h of hall) now.set(h.tile, h);
    let hv = "Nothing playing";
    if (hall.length) {
      const last = hall[hall.length - 1], t = tilesById.get(last.tile);
      const name = t ? (t.title || "A tile") : "A tile";
      hv = hall.length === 1 ? (last.fading ? name + ", fading out" : name) : name + " and " + (hall.length - 1) + " more";
    }
    $("hallVal").textContent = hv;
    $("preVal").textContent = pv ? (pv.title || "A tile") : "Nothing";
    if (flash && flash.until > Date.now()) putLook($("linkVal"), [flash.tone === "bad" ? "○" : "◐", flash.tone, flash.text]);
    else { flash = null; putLook($("linkVal"), linkLook()); }
    $("stopPre").style.visibility = pv ? "visible" : "hidden";
  }
  function renderNames() {
    const n = surfaceName();
    $("hallLab").textContent = "In the hall, on " + n;
    document.title = "CueTiles on " + n;
  }
  function renderMsg() {
    const showGrid = !$("grid").hidden;
    const m = $("msg");
    m.hidden = showGrid;
    if (showGrid) return;
    if (version) m.textContent = "This page does not match the playback surface. Reload the page.";
    else if (lib) m.textContent = "No decks are switched on at " + surfaceName() + ".";
    else if (needCode) m.textContent = "Enter the code to see the tiles.";
    else if (reachFail) m.textContent = "Cannot reach the playback surface. Check that CueTiles is open there. Trying again.";
    else m.textContent = "Linking to " + surfaceName();
  }
  function renderAll() {
    renderNames();
    renderBar();
    if (!lib) buildGrid(); else paint();
    renderMsg();
    renderDone();
    if (setOpen) renderSettings();
  }

  // ---------- the code sheet ----------
  let codeOpen = false, lastFocus = null;
  const boxes = Array.prototype.slice.call(document.querySelectorAll("#digits input"));
  function setInert(on) { const a = $("app"); if (on) a.setAttribute("inert", ""); else a.removeAttribute("inert"); }
  function showCode(note) {
    $("codeLead").textContent = surfaceName() + " shows a six-digit code in Settings, Control surfaces. You will not be asked again in this browser.";
    $("codeNote").textContent = note || ""; $("codeNote").hidden = !note;
    $("stepCode").hidden = false; $("stepDone").hidden = true;
    $("codeGo").disabled = false; $("codeGo").textContent = "Link";
    if (!codeOpen) {
      codeOpen = true;
      if (setOpen) closeSettings();
      boxes.forEach(b => { b.value = ""; });
      $("codeErr").textContent = "";
      $("codeVeil").hidden = false; setInert(true);
      setTimeout(() => boxes[0].focus(), 50);
    }
  }
  function hideCode() { codeOpen = false; $("codeVeil").hidden = true; if (!setOpen) setInert(false); }
  function showDone() {
    $("doneTitle").textContent = "Linked to " + surfaceName();
    $("stepCode").hidden = true; $("stepDone").hidden = false;
    renderDone();
    setTimeout(() => $("doneGo").focus(), 50);
  }
  function renderDone() {
    if (!codeOpen || $("stepDone").hidden) return;
    const c = copyCounts();
    let pct = 0, text;
    if (copyMode === "never") text = "Sounds are not copied to this browser, so there is no preview here. You can change that in Settings.";
    else if (!db) text = "This browser does not let the page keep sounds, so there is no preview here.";
    else if (copyDenied) text = surfaceName() + " does not let this browser copy sounds.";
    else if (!lib) text = "Waiting for the tiles.";
    else if (c.of === 0) { text = "No sounds to copy."; pct = 100; }
    else if (c.have >= c.of) { text = "All " + c.of + " sounds are copied."; pct = 100; }
    else { text = "Copying " + c.have + " of " + c.of + " sounds"; pct = Math.round(c.have / c.of * 100); }
    $("doneTrack").hidden = copyMode === "never" || !db || copyDenied;
    $("doneBar").style.width = pct + "%";
    $("doneText").textContent = text;
  }
  function codeValue() { return boxes.map(b => b.value).join(""); }
  function fillFrom(i, d) {
    for (let k = 0; k < d.length && i + k < 6; k++) boxes[i + k].value = d[k];
    boxes[Math.min(5, i + d.length)].focus();
    $("codeErr").textContent = "";
    if (codeValue().length === 6) submitCode();
  }
  boxes.forEach((b, i) => {
    b.addEventListener("input", () => {
      const d = b.value.replace(/\D/g, "");
      if (d.length > 1) { b.value = ""; fillFrom(i, d); return; }
      b.value = d;
      $("codeErr").textContent = "";
      if (d && i < 5) boxes[i + 1].focus();
      if (codeValue().length === 6) submitCode();
    });
    b.addEventListener("keydown", ev => {
      if (ev.key === "Backspace" && !b.value && i > 0) { ev.preventDefault(); boxes[i - 1].value = ""; boxes[i - 1].focus(); }
      else if (ev.key === "ArrowLeft" && i > 0) { ev.preventDefault(); boxes[i - 1].focus(); }
      else if (ev.key === "ArrowRight" && i < 5) { ev.preventDefault(); boxes[i + 1].focus(); }
      else if (ev.key === "Enter") { ev.preventDefault(); submitCode(); }
    });
    b.addEventListener("paste", ev => {
      const cd = ev.clipboardData || window.clipboardData;
      const d = (cd ? cd.getData("text") : "").replace(/\D/g, "");
      if (d) { ev.preventDefault(); fillFrom(i, d); }
    });
    b.addEventListener("focus", () => { try { b.select(); } catch (e) {} });
  });
  let codeSent = "";
  function submitCode() {
    const c = codeValue();
    if (c.length !== 6) { $("codeErr").textContent = "Enter all six digits"; return; }
    if (!send({ t: "code", code: c })) { $("codeErr").textContent = "Link lost, trying again. Then press Link."; return; }
    codeSent = c;
    $("codeGo").disabled = true; $("codeGo").textContent = "Checking";
  }
  function codeWrong() {
    $("codeErr").textContent = "That code does not match";
    $("codeGo").disabled = false; $("codeGo").textContent = "Link";
    boxes.forEach(b => { b.value = ""; });
    boxes[0].focus();
  }
  $("codeGo").onclick = submitCode;
  $("doneGo").onclick = hideCode;

  // ---------- settings ----------
  let setOpen = false;
  function fmtBytes(n) {
    if (n < 1e6) return Math.max(1, Math.round(n / 1e3)) + " KB";
    if (n < 1e9) return Math.round(n / 1e6) + " MB";
    return (n / 1e9).toFixed(1) + " GB";
  }
  function kept() { let n = 0, bytes = 0; for (const b of haveMeta.values()) { n++; bytes += +b || 0; } return { n, bytes }; }
  function renderSettings() {
    for (const b of $("tapSeg").querySelectorAll("button")) b.setAttribute("aria-checked", String((b.dataset.v === "1") === tapPlays));
    $("copySel").value = copyMode;
    const k = kept();
    $("onDev").textContent = !db ? "Not kept in this browser" : k.n === 0 ? "No sounds yet" : fmtBytes(k.bytes) + ", " + k.n + (k.n === 1 ? " sound" : " sounds");
    $("rmBtn").disabled = !db || k.n === 0;
    let note = k.n ? "Removing them frees " + fmtBytes(k.bytes) + ". " : "";
    note += "The playback surface keeps its files, and they are copied again the next time you link. The browser may also clear them by itself after a week without a visit.";
    if (!db) note = "This browser does not let the page keep sounds, so there is no preview here.";
    else if (copyDenied) note = surfaceName() + " does not let this browser copy sounds. " + note;
    else if (copyFull) note = "This browser has no room for more sounds. " + note;
    $("rmNote").textContent = note;
    $("rmQ").textContent = "Remove " + (k.n ? fmtBytes(k.bytes) : "the copied sounds") + "?";
    $("lnName").textContent = link ? surfaceName() : "Not linked";
    putLook($("lnState"), linkLook());
    $("fgBtn").disabled = !link;
    $("fgQ").textContent = "Forget " + surfaceName() + "?";
    $("addr").textContent = location.host || location.href;
  }
  function openSettings() {
    if (codeOpen) return;
    setOpen = true; lastFocus = document.activeElement;
    $("rmAsk").hidden = true; $("rmBtn").hidden = false; $("fgAsk").hidden = true; $("fgBtn").hidden = false;
    renderSettings();
    $("setVeil").hidden = false; setInert(true);
    setTimeout(() => $("setDone").focus(), 30);
  }
  function closeSettings() {
    setOpen = false; $("setVeil").hidden = true;
    if (!codeOpen) setInert(false);
    if (lastFocus && lastFocus.focus) { try { lastFocus.focus(); } catch (e) {} }
  }
  $("openSet").onclick = openSettings;
  $("setDone").onclick = closeSettings;
  $("setVeil").addEventListener("click", ev => { if (ev.target === $("setVeil")) closeSettings(); });
  for (const b of $("tapSeg").querySelectorAll("button")) b.onclick = () => { tapPlays = b.dataset.v === "1"; LS.set("tapPlays", tapPlays); renderSettings(); };
  $("copySel").onchange = () => {
    copyMode = $("copySel").value === "never" ? "never" : "soon";
    LS.set("copy", copyMode);
    if (copyMode === "never") { stopPreview(); copyGen++; } else { copyHold = false; tries.clear(); copyPump(); }
    paint(); renderSettings();
  };
  $("rmBtn").onclick = () => { $("rmBtn").hidden = true; $("rmAsk").hidden = false; $("rmNo").focus(); };
  $("rmNo").onclick = () => { $("rmAsk").hidden = true; $("rmBtn").hidden = false; $("rmBtn").focus(); };
  $("rmYes").onclick = async () => {
    copyHold = true;      // copied again the next time this page links, not at once
    await clearCopies();
    $("rmAsk").hidden = true; $("rmBtn").hidden = false;
    report();
  };
  $("fgBtn").onclick = () => { $("fgBtn").hidden = true; $("fgAsk").hidden = false; $("fgNo").focus(); };
  $("fgNo").onclick = () => { $("fgAsk").hidden = true; $("fgBtn").hidden = false; $("fgBtn").focus(); };
  $("fgYes").onclick = async () => {
    await clearCopies();
    if (db) { try { await idbRun("meta", "readwrite", t => { t.objectStore("meta").delete("snap"); }); } catch (e) {} }
    link = null; saveLink();
    lib = null; tilesById.clear(); hall = [];
    linked = false; needCode = false; wasLinked = false; copyHold = false;
    applySkin();
    closeSettings();
    closeWs(); attempt = 0;
    renderAll();
    connect();
  };
  $("fade").onclick = fadeOut;
  $("stopAll").onclick = stopAll;
  $("stopPre").onclick = stopPreview;

  // ---------- start ----------
  renderAll();
  connect();
  openDB().then(async d => {
    db = d;
    if (db) {
      db.onversionchange = () => { try { db.close(); } catch (e) {} db = null; };
      await testBlob();
      await loadHave();
      await loadSnapshot();
    }
    renderAll();
    copyPump();
    prefetch();
  });
})();
</script>
</body>
</html>

"""#
}
