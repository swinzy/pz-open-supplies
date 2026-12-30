# Writing a story mod

OpenSupplies does nothing alone. A story mod registers event types; the engine starts them, waits until the place is
loaded, puts everything there exactly once and cleans up later. **The interface is in beta and may still change.**

Put `require=\OpenSupplies` in `mod.info`, and the code in `media/lua/server/`:

```lua
if isClient() then return end
require "OpenSupplies"

OpenSupplies.register("MyMod.Parcel", {
    when = { randomDays = 3 },
    where = { zones = { "TownZone" }, avoid = { safehouses = 50 } },
    what = { supplies = { { container = "militaryCrate", count = 2, items = { "Base.Axe", { "Base.Bandage", 3 } } } } },
})
```

Register at every start, while the files load. The type's name is saved in worlds: never change it.

## Definition

| Key | Meaning |
|---|---|
| `when` | Exactly one of the below. Without `when`, only an admin or `OpenSupplies.start` starts the event. |
| `when.randomDays` | Average days between events. A number or `function(day)`; nil from the function means none at present. |
| `when.everyDays` | Fixed interval, in the same forms. |
| `when.once` | `true`, or the world day. A day that has passed before the mod was added is skipped. |
| `where` | A position `{ x, y, z }`, rules (below), or a function returning either one. A second result is saved as `event.data`. |
| `what` | A table of contents, or `function(event)` returning one, called when the place is loaded. |
| `expireDays` | Untouched supplies disappear this many days after the event. `false`: never. |
| `expireDaysAfterArrival` | The same, counted from when somebody first comes near. Whichever ends first counts. `false`: never. |
| `sounds` | Optional list of sounds, or `function(event)` returning one. See "Sounds". |
| `announce` | Optional text: the kind of notice other mods may give, such as `"crash"`. |

Without the two expiry times, the server owner's sandbox options count: 10 and 5 days by default. Touched supplies,
vehicles and zombies always stay. If nobody comes in time, the vehicles and zombies are still there, but no supplies.

## Contents

```lua
what = {
    supplies = { { container = "militaryCrate", count = 2, items = { "Base.Axe", { "Base.Bandage", 3 } } } },
    vehicles = { { id = "van", script = { { "Base.Van", 3 }, { "Base.StepVan", 1 } }, condition = 90, fuel = 0.5 } },
    zombies = { { outfit = "Survivalist", count = 4, keyFor = "van" } },
}
```

| Vehicle key | Meaning |
|---|---|
| `script` | A vehicle, or a list of `{ name, weight }`. Vehicles that do not exist are left out. |
| `condition` | 0 to 100, for every part, give or take 10. |
| `smashed` | `"Front"`, `"Rear"`, `"Left"` or `"Right"`: the smashed version, if the game has one. |
| `rust`, `fuel` | 0 to 1. |
| `items` | Goes into the trunk, on top of the game's own loot. |
| `id` | A name for `keyFor` and `hits`. |
| `key` | `"ignition"` (the front doors are not locked then), `"gloveBox"`, or `false`: no key anywhere. See "Keys". |

| Zombie key | Meaning |
|---|---|
| `outfit`, `count`, `femaleChance` | `femaleChance` is 0 to 100, 50 by default. Many outfits exist for one sex only, then all of them have that one. Everyday clothes without an `outfit`. |
| `keyFor` | One zombie of this group has the key of the vehicle with this `id`. It is found on the body. See "Keys". |
| `stayWithin` | Idle zombies come back when they are farther than this from the place, 12 squares by default. `false`: they roam. |
| `stayStill` | `true`: they stand still until they see, hear or smell something, and go back to their own square afterwards, unless `stayWithin` is `false`. |
| `ignoresSounds` | `true`: no sound makes them walk, not even a shot; only what they see or smell does. They still turn towards it and may take a step. |
| `id` | A name for `OpenSupplies.changeZombies`. |

Zombies that chase somebody or follow a sound are not held back; they return when they have nothing to do.

| Other kinds | Keys |
|---|---|
| `corpses` | `outfit`, `count`, `femaleChance`, `blood` (5 by default), `items` (on each of them), `keyFor` (on the first) |
| `groundItems` | `items`, for example a bag with things in it: `{ "Base.Suitcase", contains = { "Base.Axe" } }`; `scatter` (with `at`: spread them around that place). They expire only if nobody comes at all, and the sandbox option that removes items from the ground leaves them alone. |
| `scenery` | `sprite`, the name of a tile. For looks only. |
| `fires` | `look`: `"large"` under a tall column of black smoke, `"small"` without smoke, or `"smoke"`, a column without a flame; `hours` until it goes out, 6 by default. It gives light, but only looks like a fire: nobody and nothing is burnt by it. `on`: the `id` of a vehicle with an `at`; the fire's own `at` is then a place on that vehicle, seen by its driver, with `up` for the height above the ground, in lengths of a square. |

A vehicle without a fixed place needs 7 by 3 free squares outdoors, without fences or lamp posts. Where there is no room, it is left out and the log says so.

## Keys

Without `key` or `keyFor`, the game decides as for any other vehicle: often there is no key, or it lies somewhere near.
With either one, the key is where you say. The game may still leave another one in the ignition; `key = false` prevents
that, and can be combined with `keyFor`. Several places are allowed, each has a key of its own.

| Who has it | How | How sure |
|---|---|---|
| The vehicle | `key = "ignition"` or `"gloveBox"` | Always. Without a glove box it is in the ignition. |
| A crate | `keyFor` in `supplies` | Always, but untouched crates expire: set both expiry times to `false`. |
| A corpse | `keyFor` in `corpses` | Until the game removes the corpse, after 9 days by default. That is the server's sandbox setting "Time Before Corpse Removal" and not up to this mod: change it if your story needs longer. |
| One certain zombie | `keyFor` in a group of its own with `count = 1` | See below. |
| Any of a group | `keyFor` in a group of several | One of them, by chance. The last one has it if no other had. |

```lua
zombies = {
    { outfit = "Foreman", count = 1, keyFor = "van" },
    { outfit = "Survivalist", count = 5 },
},
```

While a zombie is loaded, it is known for certain. After its area was unloaded, the game keeps only where it was and how
it looks (500 looks for each outfit and sex), so then the nearest one with that look is taken. A mistake needs another
zombie with the same look even nearer to that spot. An outfit that only your story uses makes that impossible. If the
game removes the holder without a death, a new one that looks the same and has the key appears near the place. If a
player stays there, it comes walking from out of sight instead. A key that a story cannot do without is safest in the vehicle or in a crate that does not expire.

## Fixed scenes

Anything can have an `at`: its place in the scene, in squares from the middle, and where it faces. The scene lies along
the road, one way or the other, so describe it as seen by somebody who drives forward:

| Key | Meaning |
|---|---|
| `at.along` | Forward; negative is behind. May have decimals for vehicles. |
| `at.across` | To the right; negative is left. |
| `at.angle` | Degrees clockwise from forward: 0 forward, 90 right, 180 towards somebody who drives forward. |
| `hits` | Vehicles only: drives forward from its place until it stands right before the vehicle with this `id`, which must be listed before it. So a crash fits whatever the sizes of the vehicles. |
| `flipped` | Vehicles only: `true` puts it on its roof. |

One car hit the side of another:

```lua
vehicles = {
    { id = "victim", script = "Base.CarNormal", smashed = "Right", at = { angle = 90 } },
    { script = "Base.SUV", smashed = "Front", at = { along = -8 }, hits = "victim" },
},
```

Smoke from its engine, and a flame on the ground beside it:

```lua
fires = {
    { look = "smoke", on = "victim", at = { along = 1.6, up = 0.9 } },
    { look = "small", at = { along = 1, across = 3 } },
},
```

Vehicles never overlap, because the game refuses them. The whole scene may move up to 10 squares along the road and 3
across to find room for all its vehicles. If there is none, the event is cancelled. Ask for enough road with `straight`.

`what` is called once for each event, also if the scene has to wait for more of the map to load.

## Places

`where` rules can be mixed; at least one of the first three is needed:

| Key | Meaning |
|---|---|
| `area` | `{ x1, y1, x2, y2 }` |
| `zones` | List of zone types, such as `FarmLand`, `TownZone` or `Nav` (roads). `Vegitation` is mostly forest in Build 42. |
| `nearPlayer` | `{ min, max }`: distance in squares from a random player who is online. |
| `avoid` | `{ buildings, safehouses }`: distance in squares. |
| `straight` | `{ length, width }`: only where the zone runs straight for that many squares, such as a road.  |

Only what a definition asks to avoid is avoided. Without `avoid`, events may happen in towns and safehouses too. A story
mod should let the server owner choose the zones and distances of its events.

No event starts within 60 squares of a player, because it would appear before their eyes. If there is no other place, it does not
start. This does not count with `nearPlayer`, whose `min` says how near it may be, or at an exact position.

If somebody claims a safehouse within the distance to avoid while the event waits, it is cancelled. An exact position stays.

A position may have a `direction` for its scene: 0 is east, 90 south. Without one, it is that of the road there, or random; away
from roads, the scene is turned if it does not fit.

Without a fixed scene, an event may move up to 5 squares from its place to find free ground.

## Sounds

```lua
sounds = {
    { sound = "BurnedObjectExploded", when = "started", distance = "all" },
    { when = "placed", attracts = 80 },
},
```

| Key | Meaning |
|---|---|
| `sound` | The name of a sound of the game, or of one that your mod defines in a script. Without it, only zombies hear something. |
| `when` | The stage: `"started"`, `"placed"`, `"cancelled"` or `"cleaned"`. |
| `distance` | How far players hear it, in squares, or `"all"`. By default the sound's own range. |
| `volume` | How loud, 1 by default. Above 1 it is louder than the game would play it. |
| `attracts` | How far it attracts zombies. Not at all by default, and only where the map is loaded. |
| `hears` | `function(player, event)`, called on the server for each player: only those for whom it returns true hear it. |

Some sounds of the game stay silent here, because they need the animal or character that makes them: listen first.

At `"started"` the place is usually far away, which suits something that falls from the sky. `"placed"` is when somebody
comes near, a few dozen squares away. A sound from more than 30 squares away is played at that distance in the right
direction, only quieter the farther it is. Deaf characters hear nothing.

Zombies are attracted once, to the place itself, wherever players hear the sound from. In the example everybody hears
the explosion when it happens; the zombies follow when a player comes near, as if they had heard it as well.

## Stages

Each stage calls a function of the definition, then a Lua event that any mod can listen to, on the server only:

| Definition | Lua event | When | Second argument |
|---|---|---|---|
| `onStarted(event)` | `OnOpenSuppliesStarted` | Time and place are chosen | |
| `onPlaced(event, objects)` | `OnOpenSuppliesPlaced` | Everything stands in the world | `objects.containers`, `vehicles`, `zombies`, `corpses`, `groundItems`, `scenery`, `fires`: lists |
| `onCancelled(event)` | `OnOpenSuppliesCancelled` | Cancelled before it was placed, no room for its scene, or a new safehouse beside it | |
| `onCleaned(event, result)` | `OnOpenSuppliesCleaned` | The supplies have expired and the place is loaded | `result.removed`, `result.kept` |

`event` has `id`, `type`, `x`, `y`, `z`, `direction`, `worldHours`, `announce` and `data`. `data` is saved with the event: it may
hold numbers, texts, booleans and tables of these, never game objects.

A listener does not need to know any story mod, nor depend on OpenSupplies:

```lua
LuaEventManager.AddEvent("OnOpenSuppliesStarted")
Events.OnOpenSuppliesStarted.Add(function(event)
    if event.announce == "crash" then print("Something fell at " .. event.x .. "," .. event.y) end
end)
```

What the engine places and what `changeZombies` sets is saved. Timers and progress of your story are not: keep them in
`ModData` yourself, or they are gone after a restart.

After a server crash, an event that was already in the saved map is not placed again, and `onPlaced` is not called again.

## Functions

- `OpenSupplies.start(type, position, data)` starts an event now and returns its ID, or nil. The last two are optional.
  Without `data`, a `where` function is called for its second result even if a position is given.
- `OpenSupplies.cancel(id)` cancels an event that has not been placed.
- `OpenSupplies.playSound(name, position, options)` plays a sound at any time, with `distance`, `volume`,
  `attracts` and `hears(player)` as above.
- `OpenSupplies.changeZombies(id, changes, zombieId)` changes `stayStill`, `ignoresSounds` or `stayWithin` of the zombies
  of a placed event at once, also where the map is not loaded. The last one is optional: only the zombies with this `id`.
  Returns how many groups were changed. For example, when an alarm goes off:
  `OpenSupplies.changeZombies(event.id, { ignoresSounds = false }, "guards")`. Without an `id`, zombies that never had
  any of the three, nor a key, are not known any more. All are forgotten after 60 days, except with a key.
- `OpenSupplies.getPending()` lists the events that have not been placed, `OpenSupplies.getTypes()` all types.
- `OpenSuppliesFlames.find(square)` returns the fire of an event on this square, or nil. The square must be loaded, not nil.
  It finds fires of every `look` and of every story mod, but no campfires or other fires of the game. A fire with `on`
  stands up to 4 squares from its place on the vehicle, towards the viewer: look at `x + 1, y + 1` to `x + 4, y + 4` too.
  To put it out early, on the server: `square:transmitRemoveItemFromSquare(fire)`.
