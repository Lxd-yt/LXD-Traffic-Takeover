angular.module('beamng.apps').directive('lxdChaosHud', function() {
  return {
    templateUrl: '/ui/modules/apps/LXDChaosHud/app.html',
    replace: true,
    restrict: 'EA',
    link: function(scope) {
      scope.nearestText = 'No nearby vehicle';
      scope.forceFieldEnabled = false;
      scope.forceFieldMode = 'repel';
      scope.forceFieldStrength = 1;
      scope.dropperEnabled = false;
      scope.dropAmount = 3;
      scope.dropInterval = 2;
      scope.dropModel = 'trashbin';

      function callLua(expression) {
        bngApi.engineLua("extensions.load('lxdTrafficTakeover'); extensions.lxdTrafficTakeover." + expression);
      }

      scope.setForceField = function(enabled) {
        scope.forceFieldEnabled = enabled;
        callLua("setForceField('" + scope.forceFieldMode + "'," + enabled + ',' + Number(scope.forceFieldStrength) + ')');
      };

      scope.updateForceField = function() {
        callLua("setForceField('" + scope.forceFieldMode + "'," + scope.forceFieldEnabled + ',' + Number(scope.forceFieldStrength) + ')');
      };

      scope.updateDropper = function() {
        callLua("setDropper(" + scope.dropperEnabled + ',' + Number(scope.dropAmount) + ',' + Number(scope.dropInterval) + ",'" + scope.dropModel + "')");
      };

      scope.runAction = function(action) {
        callLua(action + '()');
      };

      scope.$on('LXDTakeoverState', function(_, data) {
        if (!data) return;
        scope.$evalAsync(function() {
          if (data.nearestId == null) {
            scope.nearestText = 'No nearby vehicle';
          } else {
            scope.nearestText = 'Vehicle #' + data.nearestId + ' · ' + data.nearestDist + 'm';
          }
          scope.forceFieldEnabled = data.forceFieldEnabled === true;
          scope.forceFieldMode = data.forceFieldMode || 'repel';
          scope.forceFieldStrength = data.forceFieldStrength || 1;
          scope.dropperEnabled = data.dropperEnabled === true;
          scope.dropAmount = data.dropAmount || 3;
          scope.dropInterval = data.dropInterval || 2;
          scope.dropModel = data.dropModel || 'trashbin';
        });
      });

      scope.$on('$destroy', function() {
        if (scope.dropperEnabled) {
          callLua('setDropper(false)');
        }
      });

      callLua('getState()');
    }
  };
});
