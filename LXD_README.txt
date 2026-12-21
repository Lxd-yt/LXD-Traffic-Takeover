LXD Traffic Takeover v0.16

What's new:
- Added a dropper button and 1-65 car count slider to drop currently spawned vehicles above the player; with 50 parked cars spawned, up to 65 are available, and it drops fewer if fewer cars are loaded.
- Improved the respawn button: dropped vehicles are now returned to safe road positions with spacing, re-added to traffic management, and set driving in traffic mode.
- Car Tornado now affects every spawned vehicle, including parked cars outside the AI traffic manager.
- Added a 5–100 meter target-radius slider for Yeet and Explode; both actions now affect every vehicle inside the selected radius.
- Fixed player vehicles fighting traffic AI for control: entered vehicles are removed from the AI-managed traffic pool, and the repeating control watchdog was removed.
- Reset and pursuit handling disable AI without repeatedly changing the vehicle controller or resetting the AI system.
- Car Tornado now applies continuous orbital and lifting acceleration to all AI-managed traffic around the current player vehicle.
- Shockwave now pushes every nearby vehicle within 100 meters outward.
- Pursuit start/mode hooks reassert disabled AI when police pursuit begins.
- Traffic spawn focus now uses BeamNG's public setFocus API; removed an invalid direct call to the traffic switch hook.
- Retained the tabbed HUD, traffic controls, Chaos Roulette, Vehicle Yeet, Random Takeover, Emergency Stop, Chaos Meter, launch, boost, adjustable force field, and nearby-vehicle explosions.
- Timed prop dropping remains removed.
- Police can keep tracking the vehicle you take over.
- Added Mayhem, Traffic, Takeover, and Player tabs to the LXD Chaos HUD app.
- Vehicles you leave on AI are removed from BeamNG's managed traffic pool, so the traffic manager does not despawn them when you drive away.

Install: place LXD_Traffic_Takeover.zip in your BeamNG user folder's mods directory. Do not extract it. Remove older copies of this mod first, then restart BeamNG.

In Freeroam, spawn traffic, approach a vehicle, and use the LXD: Take nearest traffic car binding. The previous vehicle continues driving using the selected traffic mood. Add LXD Chaos HUD from the UI Apps menu to access the tabbed controls.

Parked or simplified traffic vehicles may not support normal player driving functions. For full vehicles, turn off Options > Gameplay > Traffic > Use simplified vehicles, then clear and respawn traffic.

The mod contains no executables or third-party assets. Vehicle impulses and AI behavior should be checked in-game for your BeamNG version.
