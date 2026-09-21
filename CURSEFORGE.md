# Eyes Up — the CurseForge page

The live store description. Keep this in step with each release; it is not shipped
to players (the build excludes it).

***

Tired of staring at the minimap while you farm? 👁️ Eyes Up takes your minimap's own tracking blips — herbs, ore, fishing pools, lumber, and treasure — and puts them in the middle of your screen, so you can watch the world instead of a tiny corner of it.

**These aren't our markers, they're the game's:** live, exact, and at the full range of your tracking. Eyes Up isn't guessing where the nodes are — it's showing the tracking WoW already draws, just not in the corner.

✨ Features
🧭 Immersive HUD mode: floating node markers that rotate with your character, so there's no mental compass math — just look and go.
🖐️ Move it anywhere: unlock the HUD, drag it wherever suits you, lock it again. One button snaps it back to the middle.
🔍 Blip size slider: make the markers as big as you need — the circle and its hundred yards stay exactly the same, only the dots change.
🗺️ A real map in the corner: the HUD borrows your minimap, so a live map — roads, your position, quests, party — fills the spot it left, framed to match the rest of your UI.
🎨 Wears your skin: running SexyMap or another minimap addon? The corner map wears its border, not a generic one, so your UI still looks like your UI.
🔘 One bar for your minimap buttons: gather the addon buttons cluttering your minimap ring onto a single bar that folds away with one click, drags anywhere, and resizes. Paint the panel any colour and opacity you like, border or no border, and pick the icon it wears — an eye, a map pin, a minimap, or three dots — in whatever colours you want. Off until you want it, and switching it off puts every button back where it was.
🎯 Lightweight Cue system: prefer minimal? A small icon with a directional arrow near screen center points you to nearby nodes without a full HUD.
🌿⛏️🎣 Tracks every gathering type: herbs, ore, fishing, lumber, and treasure — filter by profession, expansion, or specific item types.
🌍 Per-expansion tracking: ore in Midnight but not in Battle for Azeroth? Switch any gathering type off in one expansion's zones, for the HUD and the cue alike.
🏙️ Smart auto-hide: automatically turns off in cities, dungeons, raids, and PvP — and, if you want, the moment a fight starts. Stays active in Delves so it's there only when you're gathering.
👥 Warband or per-character settings: share your setup across your whole warband or tune it per character, with keybind toggles for the HUD.
⌨️ Eight simple commands: `/eu on`, `/eu move`, `/eu size`, `/eu blips` — everything else lives on the options page.

A note on the blips: they belong to the game, and patch 12.0.7 removed the only API that could restyle them — so no addon can change their colour or artwork any more. Eyes Up can make them bigger and decide which types show, and would rather say that plainly than ship a setting that quietly does nothing.

Compatibility
World of Warcraft Retail (patches 12.0.7 and 12.1)
No dependencies required — works standalone.
Optional integration with GatherMate2_Data for richer node spawn locations.
Plays alongside minimap addons like SexyMap — if one is already running your minimap, Eyes Up asks before taking it.

Also known as "Eyes Up." A gathering node HUD, herb and ore tracker, mining and herbalism finder, and node-farming overlay for World of Warcraft.

***

📄 License
Eyes Up is All Rights Reserved. Please don't reupload, redistribute, or reuse its code or assets without permission. Want to build on it or collaborate? Reach out — happy to talk.

***

🙏 Credits & attribution

Reference addons — API behaviour only, no code or assets copied.

Eyes Up was written with other shipped addons open as reference for how Blizzard's own APIs behave — the same way you'd read documentation, and often more reliably, because a shipped addon's behaviour is verified against the live client. The APIs belong to Blizzard, not to any addon. **No code was copied and no art or other assets were taken.** Every implementation here is written from scratch.

| Addon | What was learned (behaviour of a Blizzard API) |
|---|---|
| **FarmHud** | that a minimap's geometry can be answered from a stand-in frame, and that world-position pins have to be carved out of anything like it. FarmHud is GPL-3.0 and **none of its code is used here** — Eyes Up solves the same problem a different way. It's also the original addon in this space and worth your time. |
| **SexyMap** | that `hooksecurefunc` installs its wrapper on the object, so the widget metatable still reaches the real setter underneath — the same technique SexyMap uses to avoid re-triggering its own hooks |
| **HandyNotes** | that its minimap pins are Buttons parented to the Minimap, and are registered with HereBeDragons |
| **HereBeDragons** | that `minimapPins` is keyed by the pin frame itself, which is how a world pin can be identified without naming the addon that made it |

Optional data: **GatherMate2_Data** is read if you have it installed. Nothing is bundled and nothing is required.
