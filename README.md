# Forever Smart Graphics

Smart graphics that adjust themselves: maximum fidelity at your target FPS, zone by zone.

**Stop tweaking graphics settings.** Tell Forever Smart Graphics the FPS you want, and it automatically tunes your game for the best picture your machine can hold. It gets sharper when there's room and lighter when things get heavy, and it never changes anything on its own mid-fight.

Prefer full control? Build your own profiles and have them switch by themselves in cities, dungeons, raids and battlegrounds.

[CurseForge](https://www.curseforge.com/wow/addons/forever-smart-graphics) · [Releases](https://github.com/racha/forever-smart-graphics/releases) · [Issues](https://github.com/racha/forever-smart-graphics/issues)

![Forever Smart Graphics](site/img/store/00-overview.jpg)

## What it does

- **Smart mode**: pick a target FPS and leave it on. It lowers the settings you notice least first, in small steps, and raises quality again when there is room. Settings that gain almost no FPS are kept where they are and lowered only as a last resort.
  - **Goal**: Performance, Balanced, Fidelity or Battery Saver (caps FPS at your target and never raises quality above your profile).
  - **Cap FPS at my target**: the game never draws more frames than your target. Steadier, cooler and easier on the battery, with any goal.
  - **Change settings only when I enter a new area**: a checkbox that keeps Smart mode still while you play; it adjusts only as you arrive somewhere.
  - It judges several seconds of play, never a single frame. Loading screens, time spent tabbed out and short stutters don't count.
  - It remembers every zone and applies its settings in one go when you enter. It changes nothing in combat.
  - On a ready check or a pull countdown it applies the settings it remembers for fights there, before the pull.
  - If another addon keeps changing graphics settings, it pauses instead of fighting it.
  - **Locks**: a padlock on each profile setting keeps Smart mode from changing it. A lock in Default covers every profile.
  - It tells you when graphics aren't what holds your FPS back, such as a busy city limited by your processor, and names the busiest addons.
  - In raids and battlegrounds, one button lets Smart mode handle the game's separate Raid and Battleground graphics settings. They come back when Smart mode is off.
- **Measure this machine**: on the Smart mode page, a 6-minute run, standing still outdoors, that finds what each setting costs on your own computer, so Smart mode lowers the right ones first. Everything is put back at the end.
- **Profiles**: 40 graphics settings in three groups:
  - **Quality**: the game's own menu settings, such as shadows, lighting, view distance, ambient occlusion, particles and spell density.
  - **Render**: render scale up to 200% where your display allows it, resample quality, anti-aliasing and texture filtering.
  - **Detail**: hidden engine settings the Options menu doesn't show, such as grass density, terrain and building detail distance, horizon distance, soft shadows, sun shafts and reflections.
  - Start from a preset (Low, Fair, Good, High, Ultra, Beyond Ultra, Max FPS), from your current settings, or empty.
- **Switch by location**: a profile for each kind of place (city, open world, dungeon, raid, battleground, arena) and for specific places such as Stormwind.
- **Macros**: hold any profile from a button and go back to automatic with the next press.
- **Find my best settings**: a one-time guided run that saves one profile and then leaves your settings alone.
- **Beyond Ultra**: every setting in the game's menu at its top, plus hidden engine settings the menu can't reach, set high: grass density and distance, terrain, building and horizon distance, object detail, shadow map size and cascades, reflections, soft shadows, sun shafts and sharpening. Render scale stays at 100%. The heaviest preset.
- **FPS on the minimap**: a small readout left of the addon count that glows when the addon changes something.
- **Quiet by default**: every notification is off until you turn it on.
- **Restore my original settings**: puts back the settings you had before the addon, any time.

It only changes graphics settings, the game's Target FPS switch, and your frame cap while Cap FPS at my target is on. It never touches nameplates, the camera, sound, interface settings or other addons' settings.

Each setting shows what it does and how much FPS it costs. The window works with mouse, keyboard and gamepad, on Windows and Mac: it asks the game what your graphics card and display support.

## How Smart mode works

![How Smart mode works](site/img/store/10-how-smart-mode-works.jpg)

![Two settings: Goal and Pace](site/img/store/11-goal-and-pace.jpg)

![The right settings for every place](site/img/store/12-profiles-by-location.jpg)

![Find my best settings](site/img/store/13-find-my-best-settings.jpg)

![Calm by design](site/img/store/14-calm-by-design.jpg)

## Install

Get it from CurseForge, or download the zip from Releases and unzip it into `World of Warcraft/_forever_/Interface/AddOns`. Restart the game.

## Opening it

- `/fsg`
- the minimap button
- the addon compartment (the button under the minimap)

## Slash commands

| Command | What it does |
|---|---|
| `/fsg` | open or close the window |
| `/fsg status` | where you are, the active profile, Smart state, FPS |
| `/fsg smart on\|off`, `/fsg target <fps>`, `/fsg floor <percent>`, `/fsg maxscale <percent>` | Smart mode, with its lowest and highest render scale |
| `/fsg goal <performance\|balanced\|fidelity\|battery>`, `/fsg pace <aggressive\|balanced\|smooth>`, `/fsg cap on\|off` | Smart mode's goal, pace and FPS cap |
| `/fsg findbest <fps>`, `/fsg finish`, `/fsg stop` | Find my best settings |
| `/fsg use <profile name>` | use that profile everywhere |
| `/fsg profile <name>`, `/fsg profile auto`, `/fsg profile toggle <name>` | hold a profile everywhere until you go back to automatic (for macros) |
| `/fsg restore` | your original settings back |
| `/fsg whatsnew` | what changed in this version |
| `/fsg log on\|off` | log setting changes in chat |
| `/fsg debug on\|off`, `/fsg selftest` | for bug reports |

## Macros

A macro can switch profiles for you. Holding a profile uses it everywhere and leaves your location setup alone; `auto` goes back to switching by location.

```
/fsg profile toggle Raid
```

Put that on a button: one press holds the profile named Raid, the next press goes back to automatic. Smart mode keeps adjusting on top of a held profile.

## FAQ

**How is Smart mode different from the game's own Target FPS option?** Smart mode picks which setting to lower: the ones you notice least go first, in small steps, and the ones that gain almost no FPS stay until last. After Measure this machine, it goes by what each setting costs on your own computer. It brings quality back when there is room, and it remembers each zone. While Smart mode is on it turns the game's own Target FPS off, and turns it back on as you had it when Smart mode goes off.

**Does it change things in combat?** No. Smart mode and profile switches wait until the fight ends. Only what you do yourself, such as a macro, applies at once.

**What if I change a setting in the game's own Graphics menu, or another addon does?** If no profile sets that setting and Smart mode is off, the new value is kept and becomes your new original. A setting a profile sets belongs to the profile: its value comes back the next time the addon applies it, such as in a new place. While Smart mode is on, Smart mode decides.

**How do I turn it off?** Turn off Manage my graphics: the addon stops changing anything and the values in place stay. Restore my original settings (or `/fsg restore`) puts back your settings from before the addon, plus any change you made yourself in the game's menu since. Your profiles stay.

**What happens if I remove the addon?** The game saves its graphics settings itself, so it keeps the last values the addon set. To go back to your own settings, use Restore my original settings first, then remove the addon.

**My FPS never reaches my target.** If your display tops out below the target, Smart mode detects that and aims just under it.

**How do I report a bug?** Type `/fsg report`. It opens a text to copy into your report: the addon and game version, your graphics settings and what Smart mode is doing. It has no character, realm or account name in it.

## About

This addon was designed by HouseLegend and written with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding assistant.

MIT licensed, see `LICENSE`.
