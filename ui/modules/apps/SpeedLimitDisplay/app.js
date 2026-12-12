angular.module('beamng.apps')
.directive('speedLimitDisplay', [function () {
  return {
    template: `
<div class="sld-root">
  <style>
    .sld-root { width:100%; height:100%; display:flex; align-items:center; justify-content:center;
      user-select:none; pointer-events:none; font-family:'Roboto Condensed', Roboto, Arial, sans-serif; }
    .sld-us { width:100%; height:100%; box-sizing:border-box; background:#fff; color:#000;
      border:0.45em solid #fff; outline:3px solid #000; outline-offset:-0.55em; border-radius:0.6em;
      display:flex; flex-direction:column; align-items:center; justify-content:center; line-height:1;
      box-shadow:0 2px 6px rgba(0,0,0,0.5); }
    .sld-us .sld-word { font-weight:700; letter-spacing:0.02em; }
    .sld-us .sld-num { font-weight:700; margin-top:0.05em; }
    .sld-eu { height:100%; aspect-ratio:1/1; max-width:100%; box-sizing:border-box; border-radius:50%;
      background:#fff; color:#000; border-style:solid; border-color:#d00; display:flex; align-items:center;
      justify-content:center; font-weight:700; box-shadow:0 2px 6px rgba(0,0,0,0.5); }
    .sld-none { opacity:0.45; }
  </style>
  <div ng-if="s.imperial" class="sld-us" ng-class="{'sld-none': !s.hasLimit}">
    <div class="sld-word" ng-style="st.word">SPEED</div>
    <div class="sld-word" ng-style="st.word">LIMIT</div>
    <div class="sld-num" ng-style="st.num">{{ s.hasLimit ? s.limit : '--' }}</div>
  </div>
  <div ng-if="!s.imperial" class="sld-eu" ng-class="{'sld-none': !s.hasLimit}" ng-style="st.ring">
    {{ s.hasLimit ? s.limit : '--' }}
  </div>
</div>`,
    replace: true,
    restrict: 'EA',
    scope: true,
    link: function (scope, element) {
      scope.s = { imperial: true, hasLimit: false, unit: 'mph' }
      scope.st = {}

      var resize = function () {
        var w = element[0].clientWidth || 90
        var h = element[0].clientHeight || 110
        if (scope.s.imperial) {
          scope.st = {
            word: { 'font-size': Math.max(6, Math.min(w * 0.2, h * 0.15)) + 'px' },
            num: { 'font-size': Math.max(10, Math.min(w * 0.5, h * 0.42)) + 'px' }
          }
        } else {
          var d = Math.min(w, h)
          scope.st = {
            ring: { 'font-size': Math.max(10, d * 0.4) + 'px', 'border-width': Math.max(3, d * 0.11) + 'px' }
          }
        }
      }

      scope.$on('SpeedLimitDisplayUpdate', function (event, data) {
        scope.$evalAsync(function () {
          if (!data) return
          var unitChanged = data.imperial !== scope.s.imperial
          scope.s = data
          if (unitChanged) resize()
        })
      })

      scope.$on('app:resized', function () { scope.$evalAsync(resize) })
      resize()

      bngApi.engineLua('if not extensions.isExtensionLoaded("speedLimitDisplay") then setExtensionUnloadMode("speedLimitDisplay", "manual") extensions.load("speedLimitDisplay") end')
      bngApi.engineLua('if extensions.speedLimitDisplay then extensions.speedLimitDisplay.requestState() end')
    }
  }
}])
