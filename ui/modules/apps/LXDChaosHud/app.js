angular.module('beamng.apps').directive('lxdChaosHud', function() {
  return {
    templateUrl: '/ui/modules/apps/LXDChaosHud/app.html',
    replace: true,
    restrict: 'EA',
    link: function(scope) {
      const pressed = new Set();
      const keyAxes = {
        w: 'forward',
        s: 'backward',
        a: 'left',
        d: 'right',
        ' ': 'up',
        shift: 'down'
      };

      scope.flightEnabled = false;
      scope.nearestText = 'No nearby vehicle';

      function callLua(expression) {
        bngApi.engineLua("extensions.load('lxdTrafficTakeover'); extensions.lxdTrafficTakeover." + expression);
      }

      function publishFlightInput() {
        const forward = Number(pressed.has('w')) - Number(pressed.has('s'));
        const right = Number(pressed.has('d')) - Number(pressed.has('a'));
        const vertical = Number(pressed.has(' ')) - Number(pressed.has('shift'));
        callLua('setFlightInput(' + forward + ',' + right + ',' + vertical + ')');
      }

      function onKeyDown(event) {
        const key = event.key.toLowerCase();
        if (!scope.flightEnabled || !keyAxes[key]) return;
        event.preventDefault();
        if (pressed.has(key)) return;
        pressed.add(key);
        publishFlightInput();
      }

      function clearFlightKeys() {
        if (!pressed.size) return;
        pressed.clear();
        publishFlightInput();
      }

      function onKeyUp(event) {
        const key = event.key.toLowerCase();
        if (!scope.flightEnabled || !keyAxes[key]) return;
        event.preventDefault();
        pressed.delete(key);
        publishFlightInput();
      }

      scope.toggleFlight = function() {
        scope.flightEnabled = !scope.flightEnabled;
        if (!scope.flightEnabled) clearFlightKeys();
        callLua('setFlightEnabled(' + (scope.flightEnabled ? 'true' : 'false') + ')');
      };

      scope.runAction = function(action) {
        callLua(action + '()');
      };

      scope.dropVehicle = function(model) {
        callLua("dropVehicle('" + model + "')");
      };

      scope.$on('LXDTakeoverState', function(_, data) {
        if (!data || data.nearestId == null) {
          scope.nearestText = 'No nearby vehicle';
          return;
        }
        scope.nearestText = 'Vehicle #' + data.nearestId + ' · ' + data.nearestDist + 'm';
      });

      window.addEventListener('keydown', onKeyDown);
      window.addEventListener('keyup', onKeyUp);
      window.addEventListener('blur', clearFlightKeys);
      scope.$on('$destroy', function() {
        clearFlightKeys();
        callLua('setFlightEnabled(false)');
        window.removeEventListener('keydown', onKeyDown);
        window.removeEventListener('keyup', onKeyUp);
        window.removeEventListener('blur', clearFlightKeys);
      });

      callLua('getState()');
    }
  };
});
