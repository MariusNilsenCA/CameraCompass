# CameraCompass

A compass for WoW Forever that follows your **camera**, not your character. Made for playing with a controller.

- **Compass bar:** N, NE, E, SE, S, SW, W and NW move past as you turn the camera. The degrees show in the middle and turn red within 5° of north. The bar is dark in the middle and fades out to nothing at both ends.
- **Quest icons:** the nearest quests of your zone show on the bar at their direction, so you can find the quest area. The icons are the game's own: a sword for kills, a bag for loot, a gear for use or click, a ! for other objectives and a ? when you can hand it in. Further away is smaller and fainter. No quest icons inside instances (the game gives no position there).
- **Hidden in instances and on flights:** the bar and cone hide in dungeons, raids and battlegrounds and during flight paths, and come back after.
- **Party members:** your party or raid members in your zone show on the bar with the minimap's dot in their class colour, smaller and fainter further away. In the middle: their first and last name and how far. Open world only (the game gives no position in instances).
- **Corpse and map pin:** while you are dead, the minimap's tombstone shows where your corpse is. The pin you put on the world map shows too. In the middle: "Corpse" or "Map pin" and how far.
- **Minimap cone:** a cone from your arrow shows where the camera looks. It works on round and square minimaps, and with "Rotate Minimap".
- **Settings window:** open it with `/compass`, the compass button on the minimap, or Options › AddOns › CameraCompass. It works with the controller: the D-pad picks and changes a setting, A presses, B closes.
  - Bar: on/off, degrees on/off and above, in or below the bar, length, thickness, move, lock
  - Cone: on/off, border lines, border thickness, fill, width, length, colour, minimap shape
  - Quest icons and party: quest icons on/off, how many (1 to 10, nearest first), quest icon size, party members on/off, party dot size, your corpse on/off, map pin on/off, the name or objective of the quest in the middle and how far (on/off, above or below the bar)
  - Minimap button: on/off (drag it along the minimap edge)
  - Profile: all characters use the "Default" profile. A character can copy its settings to a new profile (named after it) and use that, pick another profile, or delete one (its characters go back to Default).

## How it knows the camera direction

The game does not tell addons where the camera looks. CameraCompass works it out:

- While you run forward with the left stick, your character runs in the stick's direction as seen from the camera, so the compass corrects itself (gently, once the stick is held still).
- Otherwise it adds up how far the right stick turns the camera. Walking, backing up and turning on the spot do not move it.
- In auto-walk the camera swings in behind your character at the game's camera speed (cameraYawSmoothSpeed); with tank controls it turns with your character at once.
- With mouse and keyboard, mouse look turns it with your character.

## Commands

- `/compass`: settings
- `/compass reset`: put the bar back at the bottom of the screen
- `/compass hide`, `/compass show`: the bar
- `/compass info`, `/compass cpu`: details and a CPU measurement
- `/compass log`: record what the compass does, to report a drift (saved by `/reload`)

It reads only and changes no Blizzard frame or setting, so it causes no taint.
