# OpenSupplies

<p align="center">
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.uk.md">Українська</a>
</p>

<p align="center">
  <img src="preview.png" alt="OpenSupplies" width="240">
</p>

<p align="center">
  <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3864604039"><img src="https://img.shields.io/badge/Steam_Workshop-Subscribe-2a475e?style=for-the-badge" alt="Steam Workshop: Subscribe"></a>
</p>

## An event engine for story mods. Alone it does nothing.

A story mod says **when**, **where** and **what**. OpenSupplies chooses the time and the place, waits until somebody comes near, puts everything there exactly once, and cleans up later.

**Players:** you only need it if another mod asks for it, such as [Supplies4Us](https://steamcommunity.com/sharedfiles/filedetails/?id=3864607331).

## What it can do

- **When:** at random with an average, at a fixed interval, once, or whenever a script or an admin says so.
- **Where:** roads, fields, towns, near a player, or one exact place. Away from buildings and safehouses if you want.
- **What:** crates, vehicles, zombies, bodies, loose items and filled bags, scenery, fire and smoke.
- **Fixed scenes:** head-on crashes, pile-ups, a car on its roof, a wreck in several parts. Everything has its place and angle, on any road.
- **Keys:** in the ignition, in a crate, on a body, or on one certain zombie. It does not get lost.
- **Zombies** that stay at their place, stand still until they see somebody, ignore sounds, or roam.
- **Sounds** that everybody hears from the right direction, or only some players, or only zombies.
- **Signals** for other mods at each stage, for example for a radio station that reports a crash.
- **Exactly once:** a restart or a crash of the server neither loses nor repeats an event.

## The first event

Put `require=\OpenSupplies` in `mod.info` and this in `media/lua/server/`:

```lua
if isClient() then return end
require "OpenSupplies"

OpenSupplies.register("MyMod.Parcel", {
    when = { randomDays = 3 },
    where = { zones = { "TownZone" }, avoid = { safehouses = 50 } },
    what = { supplies = { { container = "militaryCrate", count = 2, items = { "Base.Axe", { "Base.Bandage", 3 } } } } },
})
```

Everything else is in [Writing a story mod](docs/story-mods.md). **The interface is in beta and may still change.**

## For server owners

- Two sandbox options say when supplies that nobody touched disappear: 10 days after the event, or 5 days after somebody first came near. How often events happen is up to the story mods.
- Admins can start, find and cancel events: right-click on the world, then **OpenSupplies**. In single player this needs debug mode.

## Facts

- For Build 42 (42.23.0 or newer). Single player and multiplayer. Lua only.
- Multiplayer: the server and every player need the mod. The server decides everything.
- Can be added to an existing save. In the game: English and Simplified Chinese.
- [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3864604039)
- Workshop ID: `3864604039`
- Mod ID: `OpenSupplies`

## Development

- `luajit tests/run.lua` checks the logic without the game.
- `tests/server/run.sh` tries everything on a real dedicated server.
- `tests/client/corpses.lua` lets two real clients drag corpses out of the fires of events.
- `tests/OpenSuppliesTest` is a mod with one example of each feature.

## Licence

The code: [MIT](LICENSE). The logo, poster and icon are not: see [LICENSE-ARTWORK.md](LICENSE-ARTWORK.md).
