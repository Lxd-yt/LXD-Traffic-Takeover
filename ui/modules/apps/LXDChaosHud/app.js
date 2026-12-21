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
      scope.effectRadius = 30;
      scope.vehicleDropCount = 15;
      scope.droppedVehicleCount = 0;
      scope.trafficFrozen = false;
      scope.carTornado = false;
      scope.chaosRoulette = false;
      scope.chaosMeter = 0;
      scope.activeEffects = [];
      scope.activeTab = 'mayhem';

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

      scope.updateEffectRadius = function() {
        callLua('setEffectRadius(' + Number(scope.effectRadius) + ')');
      };

      scope.dropVehiclesOnPlayer = function() {
        callLua('dropVehiclesOnPlayer(' + Number(scope.vehicleDropCount) + ')');
      };

      scope.respawnDroppedVehicles = function() {
        callLua('respawnDroppedVehicles()');
      };

      scope.runAction = function(action) {
        callLua(action + '()');
      };

      scope.selectTab = function(tab) {
        scope.activeTab = tab;
      };

      scope.toggleTrafficFreeze = function() {
        scope.trafficFrozen = !scope.trafficFrozen;
        callLua('setTrafficFrozen(' + scope.trafficFrozen + ')');
      };

      scope.toggleTornado = function() {
        scope.carTornado = !scope.carTornado;
        callLua('toggleCarTornado(' + scope.carTornado + ')');
      };

      scope.toggleRoulette = function() {
        scope.chaosRoulette = !scope.chaosRoulette;
        callLua('setChaosRoulette(' + scope.chaosRoulette + ')');
      };

      scope.emergencyStop = function() {
        scope.trafficFrozen = false;
        scope.carTornado = false;
        scope.chaosRoulette = false;
        scope.forceFieldEnabled = false;
        callLua('emergencyStop()');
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
          scope.effectRadius = data.effectRadius || 30;
          scope.droppedVehicleCount = data.droppedVehicleCount || 0;
          scope.trafficFrozen = data.trafficFrozen === true;
          scope.carTornado = data.carTornado === true;
          scope.chaosRoulette = data.chaosRoulette === true;
          scope.chaosMeter = data.chaosMeter || 0;
          scope.activeEffects = data.activeEffects || [];
        });
      });

      callLua('getState()');
    }
  };
});
