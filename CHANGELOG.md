# Changelog

## v1.1.0

* **Google Maps style panel:** one black panel with a small limit sign on the left and your live speed on the right, in the same units. In mph the sign is a white square with the number and MPH; in km/h it's a European red-ring circle and the panel has round ends.
* **The colours moved to your speed:** the speed number goes white, then yellow as you near the police ticket speed, then red once you're over it. The limit sign stays the same.
* **The whole panel glows** when the limit changes, not just the sign.
* **More realistic km/h sign:** white rim, wider red ring and a larger black number.
* Text sizes are cached instead of being measured every frame.
* The panel opens at a new default size and position. Drag and resize it as before.

## v1.0.0

First public release.

* On-screen speed limit sign for the road you're driving on, using the same limit the police AI check (vanilla traffic and RLS Career Overhaul).
* **Alt+Shift+L** shows or hides the sign. It remembers the setting, and you can drag and resize the sign.
* US-style "SPEED LIMIT" sign in mph, round red-ring sign in km/h. It follows the game's unit setting.
* Limits are rounded to the nearest 5 (31 shows as 30, 37 as 35).
* When the limit changes, the sign gives two soft amber glows. A new limit has to hold for 0.6 s first, so it doesn't flicker at junctions.
* The sign colour follows your speed: white at or under the limit, yellow as you get close to the speed RLS police flag you at, and red once you're over it.
* Optional HTML UI app ("Speed Limit Display") for players who prefer the UI Apps menu.
* If drawing ever fails, the sign closes its window cleanly and turns itself off after 3 errors, so it can't disturb other windows or a save loading.
