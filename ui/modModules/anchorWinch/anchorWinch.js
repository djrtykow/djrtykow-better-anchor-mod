// djrtykow's better anchor mod: overlay panel (loaded by the game's /ui/modModules/ bootstrap)
'use strict'

const AW_ICONS = {
  hook: '<svg width="26" height="26" viewBox="0 0 26 26"><circle cx="13" cy="4.5" r="2.6" fill="none" stroke="#d62828" stroke-width="2"/><path d="M13 7 V14 a5 5 0 1 1 -8 -4" fill="none" stroke="#d62828" stroke-width="2.4" stroke-linecap="round"/></svg>',
  tree: '<svg width="16" height="16" viewBox="0 0 16 16"><path d="M8 1 L13 9 H3 Z" fill="#ff4d4d"/><path d="M8 4 L14 12 H2 Z" fill="#d62828"/><rect x="7" y="12" width="2" height="3" fill="#7a6a6a"/></svg>',
  vehicle: '<svg width="16" height="16" viewBox="0 0 16 16"><path d="M1 10 V7 L3 4 H9 L11 7 H14 a1 1 0 0 1 1 1 V10 Z" fill="#e8e0e0"/><circle cx="4" cy="11" r="2" fill="#0a0a0a" stroke="#e8e0e0"/><circle cx="12" cy="11" r="2" fill="#0a0a0a" stroke="#e8e0e0"/></svg>',
  object: '<svg width="16" height="16" viewBox="0 0 16 16"><path d="M2 13 L5 6 L9 4 L14 8 L13 13 Z" fill="#b8abab"/></svg>',
}

function awApi() {
  if (typeof bngApi !== 'undefined' && bngApi && bngApi.engineLua) return bngApi
  if (window.bngApi && window.bngApi.engineLua) return window.bngApi
  return null
}
function awLua(cmd) {
  const api = awApi()
  if (api) api.engineLua('if extensions.anchorWinch then extensions.anchorWinch.' + cmd + ' end')
}
function awEsc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
}

const AW_HTML = `
<div class="aw-card" id="aw-card">
  <div class="aw-head" id="aw-head">
    ${AW_ICONS.hook}
    <div class="aw-head-text"><div class="aw-eyebrow">DJRTYKOW'S BETTER ANCHOR MOD</div><div class="aw-title" id="aw-title">Winch</div></div>
    <span class="aw-chip" id="aw-chip">READY</span>
    <button class="aw-x" id="aw-close" title="Close">&times;</button>
  </div>
  <div class="aw-sec" id="aw-fromSec"><div class="aw-label">Winch from</div><div class="aw-seg" id="aw-from"></div></div>
  <div class="aw-sec" id="aw-pickSec">
    <div class="aw-label" id="aw-pickLabel">Anchors in range</div>
    <div class="aw-list" id="aw-list"></div>
    <button class="aw-btn aw-primary" id="aw-attach">ATTACH</button>
  </div>
  <div class="aw-sec" id="aw-liveSec">
    <div class="aw-target" id="aw-target"></div>
    <div class="aw-gauges">
      <svg width="78" height="78" viewBox="0 0 78 78">
        <defs><pattern id="awWire" width="4" height="4" patternUnits="userSpaceOnUse" patternTransform="rotate(35)">
          <rect width="4" height="4" fill="#9aa1a8"/><rect width="2" height="4" fill="#d5dade"/></pattern></defs>
        <circle cx="39" cy="39" r="36" fill="#141010" stroke="#3a2a2a" stroke-width="2"/>
        <circle id="aw-drumWire" cx="39" cy="39" r="22" fill="url(#awWire)"/>
        <circle cx="39" cy="39" r="13" fill="#1e1a1a" stroke="#d62828" stroke-width="2"/>
        <circle cx="39" cy="39" r="3" fill="#d62828"/>
      </svg>
      <div class="aw-tiles">
        <div class="aw-tile"><small>CABLE OUT</small><strong id="aw-len">0.0<span>m</span></strong></div>
        <div class="aw-tile"><small>GAP</small><strong id="aw-gap">0.0<span>m</span></strong></div>
        <div class="aw-tile wide"><small>LOAD</small><strong id="aw-loadTxt">0.0<span>kN</span></strong>
          <div class="aw-load"><div id="aw-loadFill"></div></div></div>
      </div>
    </div>
    <div class="aw-row" style="margin-top:4px">
      <button class="aw-btn aw-hold" id="aw-in">REEL IN</button>
      <button class="aw-btn aw-hold" id="aw-out">REEL OUT</button>
    </div>
    <div class="aw-row">
      <button class="aw-btn aw-latch" id="aw-latch">KEEP REELING</button>
      <button class="aw-btn aw-danger" id="aw-detach">DETACH</button>
    </div>
  </div>
  <details class="aw-details" id="aw-settings"><summary>SETTINGS</summary>
    <div class="aw-set"><label>Pull force</label><input type="range" id="aw-force" min="5" max="150" step="5"><span class="aw-val" id="aw-forceVal"></span></div>
    <div class="aw-set"><label>Line speed</label><input type="range" id="aw-speed" min="0.1" max="1.5" step="0.05"><span class="aw-val" id="aw-speedVal"></span></div>
    <div class="aw-set"><label>Tow speed limit</label><input type="range" id="aw-limit" min="0" max="70" step="5"><span class="aw-val" id="aw-limitVal"></span></div>
    <div class="aw-set"><label class="aw-toggle"><input type="checkbox" id="aw-assist">Towed vehicle assist (neutral, steer, brake)</label></div>
  </details>
  <div class="aw-foot"><kbd>Alt+Shift+W</kbd> panel &nbsp; <kbd>Alt+Shift+&uarr;</kbd>/<kbd>&darr;</kbd> reel</div>
</div>`

function awMount($rootScope) {
  if (document.getElementById('aw-root')) return
  if (!document.getElementById('aw-css')) {
    const link = document.createElement('link')
    link.id = 'aw-css'; link.rel = 'stylesheet'; link.type = 'text/css'
    link.href = '/ui/modModules/anchorWinch/anchorWinch.css?v=4'
    document.head.appendChild(link)
  }
  const root = document.createElement('div')
  root.id = 'aw-root'
  root.className = 'aw-hidden'
  root.innerHTML = AW_HTML
  document.body.appendChild(root)
  const $ = id => document.getElementById(id)
  const card = $('aw-card')

  // keep clicks on the panel from reaching the 3D view / camera
  card.addEventListener('mousedown', e => e.stopPropagation())
  card.addEventListener('wheel', e => e.stopPropagation())

  // restore + drag position
  try {
    const pos = JSON.parse(localStorage.getItem('anchorWinch.pos') || 'null')
    if (pos) { card.style.left = pos.left + 'px'; card.style.top = pos.top + 'px'; card.style.right = 'auto' }
  } catch (e) {}
  let drag = null
  $('aw-head').addEventListener('mousedown', e => {
    if (e.target.id === 'aw-close') return
    const r = card.getBoundingClientRect()
    drag = { dx: e.clientX - r.left, dy: e.clientY - r.top }
  })
  document.addEventListener('mousemove', e => {
    if (!drag) return
    const left = Math.min(Math.max(e.clientX - drag.dx, 6), window.innerWidth - card.offsetWidth - 6)
    const top = Math.min(Math.max(e.clientY - drag.dy, 6), window.innerHeight - 60)
    card.style.left = left + 'px'; card.style.top = top + 'px'; card.style.right = 'auto'
  })

  // reel hold buttons
  let holding = 0
  function hold(dir) { holding = dir; awLua('uiReel(' + dir + ')') }
  function release() { if (holding !== 0) { holding = 0; awLua('uiReel(0)') } }
  document.addEventListener('mouseup', () => {
    if (drag) {
      const r = card.getBoundingClientRect()
      try { localStorage.setItem('anchorWinch.pos', JSON.stringify({ left: r.left, top: r.top })) } catch (e) {}
      drag = null
    }
    release()
  })
  window.addEventListener('blur', release)
  $('aw-in').addEventListener('mousedown', () => hold(1))
  $('aw-out').addEventListener('mousedown', () => hold(-1))

  let state = {}
  $('aw-close').addEventListener('click', () => awLua('togglePanel()'))
  $('aw-attach').addEventListener('click', () => awLua('attach()'))
  $('aw-detach').addEventListener('click', () => { release(); awLua('setLatch(false)'); awLua('detach()') })
  $('aw-latch').addEventListener('click', () => awLua('setLatch(' + (state.latched ? 'false' : 'true') + ')'))
  $('aw-force').addEventListener('input', e => { $('aw-forceVal').textContent = e.target.value + ' kN'; awLua('setMaxForce(' + Number(e.target.value) + ')') })
  $('aw-speed').addEventListener('input', e => { $('aw-speedVal').textContent = Number(e.target.value).toFixed(2) + ' m/s'; awLua('setReelSpeed(' + Number(e.target.value) + ')') })
  const limitText = v => (Number(v) < 5 ? 'off' : Math.round(v) + ' mph')
  $('aw-limit').addEventListener('input', e => { $('aw-limitVal').textContent = limitText(e.target.value); awLua('setTowSpeedLimit(' + Number(e.target.value) + ')') })
  $('aw-assist').addEventListener('change', e => awLua('setTowAssist(' + (e.target.checked ? 'true' : 'false') + ')'))
  $('aw-list').addEventListener('click', e => {
    const row = e.target.closest('.aw-item')
    if (row) awLua('selectCandidate(' + Number(row.dataset.i) + ')')
  })
  $('aw-from').addEventListener('click', e => {
    const b = e.target.closest('button')
    if (b) awLua('setWinchPoint(' + JSON.stringify(b.dataset.id) + ')')
  })

  let lastListSig = '', lastFromSig = ''
  function render(s) {
    state = s || {}
    root.className = state.open ? '' : 'aw-hidden'
    if (!state.open) { release(); return }
    const attached = !!state.attached
    $('aw-fromSec').style.display = attached ? 'none' : ''
    $('aw-pickSec').style.display = attached ? 'none' : ''
    $('aw-liveSec').style.display = attached ? '' : 'none'

    // header + status chip
    let chip = 'ready', chipTxt = 'READY'
    if (!state.hasVehicle) { chipTxt = 'NO VEHICLE' }
    else if (!attached) { chip = 'choosing'; chipTxt = 'CHOOSE' }
    else if (state.stalled) { chip = 'stalled'; chipTxt = 'STALLED' }
    else if (state.reel) { chip = 'reeling'; chipTxt = state.reel > 0 ? 'REELING IN' : 'PAYING OUT' }
    else if (state.slack) { chip = 'slack'; chipTxt = 'SLACK' }
    else if ((state.loadRatio || 0) > 0.8) { chip = 'heavy'; chipTxt = 'HEAVY' }
    else { chip = 'taut'; chipTxt = 'TAUT' }
    $('aw-chip').className = 'aw-chip ' + chip
    $('aw-chip').textContent = chipTxt
    $('aw-title').textContent = attached ? 'Hooked up' : 'Pick an anchor'

    if (!attached) {
      const from = Array.isArray(state.winchFrom) ? state.winchFrom : []
      const fromSig = JSON.stringify(from)
      if (fromSig !== lastFromSig) {
        lastFromSig = fromSig
        $('aw-from').innerHTML = from.length ? from.map(p => `<button data-id="${awEsc(p.id)}" class="${p.active ? 'on' : ''}">${awEsc(p.label)}</button>`).join('')
          : '<span class="aw-empty">waiting for vehicle&hellip;</span>'
      }
      const list = Array.isArray(state.candidates) ? state.candidates : []
      $('aw-pickLabel').textContent = 'Anchors in range (' + (state.range || 0) + ' m)'
      const listSig = JSON.stringify(list.map(c => [c.name, Math.round(c.dist), c.selected]))
      if (listSig !== lastListSig) {
        lastListSig = listSig
        $('aw-list').innerHTML = list.length ? list.map((c, i) => {
          const icon = c.kind === 'vehicle' ? AW_ICONS.vehicle : (c.sub === 'tree' ? AW_ICONS.tree : AW_ICONS.object)
          return `<div class="aw-item ${c.selected ? 'sel' : ''}" data-i="${i + 1}"><span class="aw-num">${i + 1}</span>${icon}<span class="aw-name">${awEsc(c.name)}</span><span class="aw-dist">${Math.round(c.dist)} m</span></div>`
        }).join('') : '<div class="aw-empty">Nothing in range. Aim the camera at a pole, rock or wall, or move closer to a tree or vehicle.</div>'
      }
      $('aw-attach').disabled = !list.some(c => c.selected)
    } else {
      lastListSig = ''; lastFromSig = ''
      $('aw-target').innerHTML = 'Hooked to <b>' + awEsc(state.targetName) + '</b>'
      $('aw-len').innerHTML = (state.length || 0).toFixed(1) + '<span>m</span>'
      $('aw-gap').innerHTML = (state.distance || 0).toFixed(1) + '<span>m</span>'
      $('aw-loadTxt').innerHTML = (state.tension || 0).toFixed(1) + '<span>/ ' + Math.round(state.maxForce || 0) + ' kN</span>'
      const ratio = Math.max(0, Math.min(1, state.loadRatio || 0))
      $('aw-loadFill').style.width = (ratio * 100).toFixed(1) + '%'
      // drum: more wire on the drum when less cable is out
      const onDrum = Math.max(0, Math.min(1, 1 - (state.length || 0) / (state.maxLength || 1)))
      $('aw-drumWire').setAttribute('r', (14 + onDrum * 21).toFixed(1))
      $('aw-in').classList.toggle('active', state.reel > 0 && !state.latched)
      $('aw-out').classList.toggle('active', state.reel < 0)
      $('aw-latch').classList.toggle('on', !!state.latched)
      $('aw-latch').textContent = state.latched ? 'STOP REELING' : 'KEEP REELING'
    }

    // settings (do not fight the user while they drag a slider)
    const f = $('aw-force'), sp = $('aw-speed')
    if (document.activeElement !== f) { f.value = state.maxForce; $('aw-forceVal').textContent = Math.round(state.maxForce || 0) + ' kN' }
    if (document.activeElement !== sp) { sp.value = state.reelSpeed; $('aw-speedVal').textContent = Number(state.reelSpeed || 0).toFixed(2) + ' m/s' }
    const lm = $('aw-limit')
    if (document.activeElement !== lm) { lm.value = state.towSpeedLimit || 0; $('aw-limitVal').textContent = (state.towSpeedLimit || 0) < 5 ? 'off' : Math.round(state.towSpeedLimit) + ' mph' }
    $('aw-assist').checked = !!state.towAssist
  }

  const scope = window.globalAngularRootScope || $rootScope
  scope.$on('AnchorWinchState', (_e, data) => render(data))
  // tell the game the overlay is alive (it then hides its fallback window)
  setInterval(() => awLua('overlayAlive()'), 1000)
  awLua('overlayAlive()')
  awLua('requestState()')
}

const anchorWinchModule = angular.module('anchorWinch', [])
  .run(['$rootScope', function ($rootScope) {
    let tries = 0
    function init() {
      try {
        if (!document.body) throw new Error('no body yet')
        awMount($rootScope)
      } catch (e) {
        if (++tries < 100) setTimeout(init, 200)
        else console.error('[anchorWinch] overlay failed to mount', e)
      }
    }
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init, { once: true })
    else setTimeout(init, 300)
  }])

export default anchorWinchModule
