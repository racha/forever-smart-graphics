# Changelog

## 1.1.1 — 2026-12-10

- New: lock a setting so Smart mode leaves it alone. Every setting on a profile's page has a padlock: click it, or press the lock button on a gamepad. A locked setting stays at the profile's value while Smart mode is on, in every place, fight and pull. A lock in Default covers every profile. The Smart mode page says how many settings are locked, and `/fsg report` lists them.
- Under What it learned on the Smart mode page, pointing at a row now names the zones it covers.
- Fixed: right after a login or `/reload`, Smart mode could lower settings because of the game's short FPS dip while it loads, and show Eased for FPS. It now waits 30 seconds before it measures.
- Thanks to Stiopka for suggesting locks.

## 1.1.0 — 2026-12-02

- New: settings ready for the pull. On a ready check or a pull countdown, Smart mode applies the settings it remembers for fights in that place before the fight starts. Nothing changes during the fight itself.
- New: on a strong computer with no frame cap, Smart mode raises quality above your profile while FPS stays well above your target. Battery Saver still never does.
- New: if another addon keeps changing graphics settings, Smart mode pauses instead of fighting it. It says so once in chat and on the Overview page, and goes on 10 minutes after the changes stop.
- New: `/fsg report` has a Health section: changes made by other addons, any Smart mode error, and how capital cities are recognised.
- With a target above what your display can show, such as 120 on a 60 Hz screen, Smart mode learns your display's limit once for every zone instead of trying again in each new one.
- One slow fight no longer keeps Smart mode from raising quality in that zone for good. It is forgotten after a while, and changing your target or goal clears it.
- After you hearth to an inn you have rested at, its settings are applied while the loading screen is still up, as for the capital cities.
- Settings change behind more loading screens instead of in front of you.
- `/fsg smart` says "frame cap" when the limit is your own frame cap.
- A notification you have moved stays centred on its spot as it grows wider.
- Fixed: leaving a city during a fight, or moving on before a big setting finished changing, could leave city settings such as soft shadows or shadow size in place for good.
- Fixed: a graphics change made by another addon during a fight or a loading screen could be saved as your original setting.
- Fixed: one error could quietly stop Smart mode. It now shows Paused after an error, and `/fsg report` shows the error.

## 1.1.0-beta.3 — 2026-12-02

- Fixed: resting at an inn out in the world no longer switches on your City profile. Only the capital cities count as City.
- The minimap FPS now sits left of the addon count.

## 1.1.0-beta.2 — 2026-12-01

- New: the Battery Saver goal. It caps your FPS at your target and never raises quality above your profile, so your device stays cooler and the battery lasts longer. It lowers settings only when FPS really falls short, and lighting never goes below Low. `/fsg goal battery`.
- If you used Eco before 1.1.0-beta.1, you're on Battery Saver. If 1.1.0-beta.1 moved you to Performance with Cap FPS at my target, pick Battery Saver again on the Smart mode page.
- While Battery Saver is your goal, Cap FPS at my target shows ticked: Battery Saver always caps.
- The minimap FPS sits left of the tracking magnifier, keeps one width as the number changes, and only glows when a setting changes.

## 1.1.0-beta.1 — 2026-12-01

- New: Measure this machine. On the Smart mode page (or `/fsg measure`), a 6-minute run, standing still outdoors, finds what each setting costs on your own computer. Smart mode then lowers the settings that help most on your machine first. Everything is put back at the end.
- New: Smart mode remembers fights. Where fights run below your target, it lowers settings between pulls and while the loading screen is up, so the next fight starts ready. It still changes nothing during a fight.
- New: `/fsg report` opens a text to copy into a bug report: your graphics settings, what Smart mode is doing, and your graphics card. It has no character, realm or account name in it.
- New: the Smart mode page shows your 1% low FPS and stutters per minute.
- New: Cap FPS at my target, a checkbox under Target FPS (or `/fsg cap on|off`). The game never draws more frames than your target: steadier, cooler and easier on the battery. It works with every goal, so Fidelity with the cap gives a steady target with the best picture that holds it.
- The Eco goal is replaced by that checkbox. If you used Eco, you now have the Performance goal with Cap FPS at my target on.
- The FPS goal is now called Performance.
- New: Smart mode tells you when graphics aren't what holds your FPS back, such as a busy city limited by your processor, and names the busiest addons. It shows on the Smart mode page, on Overview and in `/fsg report`.
- New: a sharper picture at lower render scale. As Smart mode lowers render scale it sharpens the picture a little more, and puts sharpening back when render scale returns. Sharpness is also a new setting in a profile's Detail group.
- Pace is now one checkbox: Change settings only when I enter a new area. `/fsg pace` still offers all three paces.
- Smart mode's status is shown in plain words, such as Steady, Lowering detail for FPS or Paused for the fight.
- Measure this machine is offered once, the first time you turn Smart mode on. After that it sits under Advanced on the Smart mode page.
- A goal per kind of place is now behind the Different goal per kind of place checkbox on the Locations page.
- The Low FPS in this fight notice is gone. Smart mode never changes anything during a fight; fight memory takes care of the next one.
- Smoother Smart mode:
  - View distance, shadow quality and similar settings no longer drop and come straight back when a place gets heavy.
  - Nothing is changed when a fight starts.
  - Render scale comes back in bigger steps, so there are fewer stutters on the way up.
  - Settings for a new place are applied while the loading screen is still up.
  - Quality comes back while you stand still, not while you ride or turn.
  - The first time you turn Smart mode on, your own frame cap becomes the target.
  - Walking back and forth between places no longer swaps settings every time.
  - Normal FPS wobble no longer makes Smart mode undo a good change and try it again.
  - Fight memory checks that a lower setting made fights faster, and gives it back if it didn't. Boss fights are remembered on their own: after a wipe, settings are ready for the next pull, and trash fights aren't affected.
  - After a hearth into a city Smart mode knows, its settings are applied while the loading screen is still up. A texture change that arrives after the screen lifts gets the usual countdown instead of a stutter in view.
- When the game's separate Raid and Battleground graphics settings are in use, Smart mode adjusts only render scale there and says so on its page. A new button, Let Smart mode handle raids, turns them off so Smart mode can adjust everything. They come back when Smart mode is off.
- Settings your graphics card doesn't offer are skipped instead of tried.
- `/fsg selftest` shows how much time the addon itself takes.
- Fixed: after a measurement or a goal change, a place could get the wrong settings on your next visit.
- Fixed: in a place that can't reach your target, quality never came back between pulls.
- Fixed: with the FPS cap on, changing your frame cap in the game's menu could cause an error.
- Fixed: if the game closes during Find my best settings or a measurement, your settings are put back at the next login.

## 1.0.0 — 2026-11-21

- Smart mode is steadier on every kind of machine:
  - Tabbing out of the game or minimising it no longer lowers your settings.
  - Where lowering settings gains no FPS, such as a crowded city limited by the processor, Smart mode hands them back instead of keeping them low.
  - Without a frame cap it no longer takes a calm scene for your display's limit, and it brings quality back when the load is gone.
  - It no longer raises quality between pulls in a place where your fights run short of the target.
  - Quality comes back faster after a heavy moment, and a new target, goal, minimum or maximum takes effect at once.
  - Turning Smart mode off puts your profile back at once.
- Fixed: the Eco goal was lost after a reload or relog.
- Fixed: a change made in the game's own Graphics menu was undone at the next zone change. It is now kept wherever no profile sets that setting.
- Fixed: Find my best settings saved lower settings than needed when your display or frame cap sits at the target.
- Fixed: a setting could stay greyed out as not supported after the game refused one value.
- Your own edit of a texture setting applies at once. A change from switching profiles still waits, and the Overview page shows it with Apply now.
- "Switch by location" is now "Manage my graphics", the addon's on and off switch. Smart mode turns it on, and turning it off turns Smart mode off.
- The presets Low to Ultra now match the game's quality slider at 2, 4, 6, 8 and 10.
- The window: drag it by its title bar. Space and Enter no longer press whatever is under the pointer, the mouse wheel scrolls the page instead of changing sliders, ready checks and queue popups show above it, and Escape closes it with one press.
- Clearer wording in the window and in chat, and `/fsg help` lists every command.

## 1.0.0-beta.4 — 2026-11-20

- New: render scale above 100%. A profile's Render scale slider now goes up to the game's own maximum, as high as 200%, for a sharper picture. Where the game stops at 100% on your display, the tooltip says so.
- New: an Anti-aliasing setting in a profile's Render group: None, FXAA Low, FXAA High, and CMAA where your graphics card supports it.
- New: Smart mode has a Render scale maximum next to its minimum (`/fsg maxscale <percent>`). It stays at 100% until you raise it, and Smart mode goes above 100% last, when everything else is already at its best.
- New: an Eco goal for Smart mode. It caps your FPS at your target to save battery and never spends spare FPS on looks. Your own FPS cap comes back when you leave Eco.
- Fixed: the hover highlight in the New profile window.
- Fixed: the What's new window showed the version with a stray "v".
- Thanks to pwn4321 on Reddit for suggesting render scale above 100% and the FXAA option.

## 1.0.0-beta.3 — 2026-11-19

- New: hold a profile from a macro. `/fsg profile <name>` uses that profile everywhere, `/fsg profile auto` goes back to switching by location, and `/fsg profile toggle <name>` does both from one button. Your location setup is left alone, and Smart mode keeps adjusting on top of the held profile.
- New: a What's new window opens once after each update and lists what changed. Tick "Never show again" to turn it off; `/fsg whatsnew` brings it back.
- The window shows when a profile is held, and the Overview page has a "Back to automatic" button.

## 1.0.0-beta.2 — 2026-11-19

- Fixed: "What it learned" on the Smart page always showed nothing. It now lists what Smart mode remembers, grouped by kind of place, with Save as profile and Reset.
- Fixed: labels cut off on the Options, Locations and Profiles pages at the default window size.
- The Smart page shows the FPS it is holding when your display tops out below your target.
- The status strip at the top of the window fits its text.

## 1.0.0-beta.1 — 2026-11-17

First public beta.

- Smart mode: holds a target FPS with the best picture your machine can keep. Goal (FPS, Balanced, Fidelity) and Pace (Aggressive, Balanced, Smooth). Ignores short stutters, remembers every zone, changes nothing in combat.
- Profiles covering 38 graphics settings, including hidden engine settings. Presets: Low, Fair, Good, High, Ultra, Beyond Ultra and Max FPS.
- A profile per kind of place (city, open world, dungeon, raid, battleground, arena) and for specific places.
- Find my best settings: a one-time guided run that saves one profile.
- A description and an FPS impact for every setting.
- FPS readout on the minimap that pulses on changes. Every notification is off by default.
- Mouse, keyboard and gamepad.
- Restore your original settings at any time.
