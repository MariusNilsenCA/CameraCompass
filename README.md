# CameraCompass

A compass for WoW Forever that follows your **camera**, not your character. Made for playing with a controller.

- **Compass bar:** N, NE, E, SE, S, SW, W and NW move past as you turn the camera. The degrees show in the middle and turn red within 5° of north.
- **Minimap cone:** a cone from your arrow shows where the camera looks. It works on round and square minimaps, and with "Rotate Minimap".
- **Settings window:** open it with `/compass`, the compass button on the minimap, or Options › AddOns › CameraCompass. It works with the controller: the D-pad picks and changes a setting, A presses, B closes.
  - Bar: on/off, length, thickness, move, lock
  - Cone: on/off, border lines, border thickness, fill, width, length, colour, minimap shape
  - Minimap button: on/off (drag it along the minimap edge)

## How it knows the camera direction

The game does not tell addons where the camera looks. CameraCompass works it out:

- While you walk with the left stick, your character walks in the stick's direction as seen from the camera, so the camera direction is exact.
- Standing still, it adds up how far the right stick turns the camera. This can drift a little, and the next walk corrects it.
- With mouse and keyboard, the compass follows your character (exact while you hold the right mouse button).

## Commands

- `/compass`: settings
- `/compass reset`: put the bar back at the bottom of the screen
- `/compass hide`, `/compass show`: the bar
- `/compass info`, `/compass cpu`: details and a CPU measurement

It reads only and changes no Blizzard frame or setting, so it causes no taint.
