angular.module('beamng.apps')
.directive('anchorWinch', [function () {
  return {
    template: `
<div class="aw-root" ng-class="{hidden: s.visible === false}">
  <div ng-if="s.visible !== false">
  <style>
    .aw-root { width:100%; height:100%; box-sizing:border-box; padding:8px; overflow-y:auto;
      background:rgba(8,6,6,0.9); color:#e8e8e8; font-family:Roboto, sans-serif; font-size:13px;
      border-radius:6px; user-select:none; }
    .aw-title { display:flex; justify-content:space-between; align-items:center; font-weight:bold;
      font-size:15px; margin-bottom:6px; }
    .aw-badge { font-size:11px; padding:2px 6px; border-radius:3px; background:#2a2020; }
    .aw-badge.on { background:#d62828; }
    .aw-badge.warn { background:#ff3b3b; }
    .aw-sec { margin:6px 0; }
    .aw-label { color:#b8abab; font-size:11px; text-transform:uppercase; margin-bottom:2px; }
    .aw-list { max-height:120px; overflow-y:auto; border:1px solid #333; border-radius:3px; }
    .aw-item { padding:4px 6px; cursor:pointer; display:flex; justify-content:space-between; }
    .aw-item:hover { background:#2a1a1a; }
    .aw-item.sel { background:#6e1414; }
    .aw-empty { padding:6px; color:#888; font-style:italic; }
    .aw-row { display:flex; gap:4px; }
    .aw-btn { flex:1; padding:7px 4px; text-align:center; background:#1f1a1a; border-radius:3px;
      cursor:pointer; border:1px solid #222; }
    .aw-btn:hover { background:#2c2020; }
    .aw-btn.primary { background:#d62828; }
    .aw-btn.primary:hover { background:#e63a3a; }
    .aw-btn.active { background:#d62828; }
    .aw-btn.disabled { opacity:0.4; pointer-events:none; }
    .aw-bar { height:12px; background:#333; border-radius:2px; overflow:hidden; }
    .aw-bar > div { height:100%; background:#8a1a1a; }
    .aw-bar.tension > div { background:#ff3b3b; }
    .aw-val { display:flex; justify-content:space-between; font-size:12px; margin-top:1px; }
    .aw-slider { width:100%; }
    .aw-small { font-size:11px; color:#999; }
    .aw-root.hidden { background:transparent; pointer-events:none; padding:0; overflow:hidden; }
  </style>

  <div class="aw-title">
    <span>Winch</span>
    <span class="aw-badge" ng-class="{on: s.attached && !s.stalled, warn: s.stalled}">
      {{ !s.hasVehicle ? 'No vehicle' : (s.attached ? (s.stalled ? 'Stalled' : (s.slack ? 'Slack' : 'Attached')) : 'Detached') }}
    </span>
  </div>

  <!-- anchor selection -->
  <div class="aw-sec" ng-if="!s.attached">
    <div class="aw-label">Anchors in range ({{s.range}} m)</div>
    <div class="aw-list">
      <div class="aw-empty" ng-if="!s.candidates.length">Nothing in range. Aim the camera at a rock, pole or building, or move closer to a tree or vehicle.</div>
      <div class="aw-item" ng-repeat="c in s.candidates track by $index"
           ng-class="{sel: ($index + 1) === s.selected}" ng-click="select($index + 1)">
        <span>{{ c.name }}</span><span>{{ c.dist | number:0 }} m</span>
      </div>
    </div>
    <div class="aw-row" style="margin-top:4px">
      <div class="aw-btn" ng-click="cycle(-1)">&#9664; Prev</div>
      <div class="aw-btn" ng-click="cycle(1)">Next &#9654;</div>
    </div>
    <div class="aw-row" style="margin-top:4px">
      <div class="aw-btn primary" ng-class="{disabled: !s.selected}" ng-click="attach()">Attach</div>
    </div>
  </div>

  <!-- attached -->
  <div class="aw-sec" ng-if="s.attached">
    <div class="aw-small">Hooked to: <b>{{ s.targetName }}</b></div>
    <div class="aw-sec">
      <div class="aw-label">Cable length</div>
      <div class="aw-bar"><div ng-style="{width: pct(s.length, s.maxLength) + '%'}"></div></div>
      <div class="aw-val"><span>{{ s.length | number:1 }} m</span><span>gap {{ s.distance | number:1 }} m</span><span>max {{ s.maxLength }} m</span></div>
    </div>
    <div class="aw-sec">
      <div class="aw-label">Tension</div>
      <div class="aw-bar tension"><div ng-style="{width: pct(s.tension, s.maxForce) + '%'}"></div></div>
      <div class="aw-val"><span>{{ s.tension | number:1 }} kN</span><span>limit {{ s.maxForce | number:0 }} kN</span></div>
    </div>
    <div class="aw-row">
      <div class="aw-btn" ng-class="{active: s.reel > 0}"
           ng-mousedown="reel(1)" ng-mouseup="reel(0)" ng-mouseleave="reel(0)">Reel in (hold)</div>
      <div class="aw-btn" ng-class="{active: s.reel < 0}"
           ng-mousedown="reel(-1)" ng-mouseup="reel(0)" ng-mouseleave="reel(0)">Reel out (hold)</div>
    </div>
    <div class="aw-row" style="margin-top:4px">
      <div class="aw-btn" ng-class="{active: latched}" ng-click="toggleLatch()">{{ latched ? 'Stop reeling' : 'Reel in (latched)' }}</div>
      <div class="aw-btn primary" ng-click="detach()">Detach</div>
    </div>
  </div>

  <!-- settings -->
  <div class="aw-sec">
    <div class="aw-label">Pull force: {{ ui.force }} kN</div>
    <input class="aw-slider" type="range" min="5" max="150" step="5" ng-model="ui.force" ng-change="setForce()">
    <div class="aw-label">Line speed: {{ ui.speed | number:2 }} m/s</div>
    <input class="aw-slider" type="range" min="0.1" max="1.5" step="0.05" ng-model="ui.speed" ng-change="setSpeed()">
    <div class="aw-row" style="margin-top:4px">
      <div class="aw-btn" ng-class="{active: !s.rear, disabled: s.attached}" ng-click="setRear(false)">Front winch</div>
      <div class="aw-btn" ng-class="{active: s.rear, disabled: s.attached}" ng-click="setRear(true)">Rear winch</div>
    </div>
    <div class="aw-row" style="margin-top:4px">
      <div class="aw-btn" ng-class="{active: s.towAssist}" ng-click="setTowAssist(!s.towAssist)"
           title="Vehicles you winch to are put in neutral with brakes released, and steer toward your winch">
        Towed vehicle assist: {{ s.towAssist ? 'ON' : 'OFF' }}</div>
    </div>
  </div>
  <div class="aw-small">Keys (default): Alt+Shift+W winch window, Alt+Shift+Up/Down reel (hold).</div>
  </div>
</div>`,
    replace: true,
    restrict: 'EA',
    scope: true,
    link: function (scope, element, attrs) {
      var lua = function (cmd) {
        bngApi.engineLua('if extensions.anchorWinch then extensions.anchorWinch.' + cmd + ' end')
      }

      scope.s = { hasVehicle: false, attached: false, candidates: [], selected: 0, maxForce: 40, reelSpeed: 0.5, maxLength: 40, range: 30 }
      scope.ui = { force: 40, speed: 0.5 }
      scope.latched = false
      var settingsSynced = false

      // make sure the game-engine side is running (e.g. mod enabled mid-session)
      bngApi.engineLua('if not extensions.isExtensionLoaded("anchorWinch") then setExtensionUnloadMode("anchorWinch", "manual") extensions.load("anchorWinch") end')

      scope.$on('AnchorWinchState', function (event, data) {
        scope.$evalAsync(function () {
          scope.s = data
          if (!data.candidates || !Array.isArray(data.candidates)) scope.s.candidates = []
          if (!settingsSynced) {
            scope.ui.force = data.maxForce
            scope.ui.speed = data.reelSpeed
            settingsSynced = true
          }
          if (!data.attached || data.visible === false) { if (scope.latched) lua('uiReel(0)'); scope.latched = false }
        })
      })

      // tells the GE side the panel is open (shows the anchor markers in the world)
      var hb = setInterval(function () { lua('heartbeat()') }, 500)
      scope.$on('$destroy', function () {
        clearInterval(hb)
        lua('uiReel(0)')
      })

      scope.pct = function (v, m) { return m > 0 ? Math.max(0, Math.min(100, 100 * v / m)) : 0 }
      scope.select = function (i) { lua('selectCandidate(' + i + ')') }
      scope.cycle = function (d) { lua('cycle(' + d + ')') }
      scope.attach = function () { lua('attach()') }
      scope.detach = function () { scope.latched = false; lua('uiReel(0)'); lua('detach()') }
      scope.reel = function (d) {
        if (d === 0 && scope.latched) return
        scope.latched = false
        lua('uiReel(' + d + ')')
      }
      scope.toggleLatch = function () {
        scope.latched = !scope.latched
        lua('uiReel(' + (scope.latched ? 1 : 0) + ')')
      }
      scope.setForce = function () { lua('setMaxForce(' + Number(scope.ui.force) + ')') }
      scope.setSpeed = function () { lua('setReelSpeed(' + Number(scope.ui.speed) + ')') }
      scope.setTowAssist = function (on) { lua('setTowAssist(' + (on ? 'true' : 'false') + ')') }
      scope.setRear = function (r) { lua('setRear(' + (r ? 'true' : 'false') + ')') }

      lua('requestState()')
    }
  }
}])
