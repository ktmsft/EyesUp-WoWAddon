# Changelog

## 1.6.2 — 2026-12-13

- Updated for patch 12.1.7.

## 1.6.1 — 2026-09-23

- The tile behind the button bar's icon follows the bar's opacity.
- Fixed: the corner map was blank in some zones, Ardenweald among them.

## 1.6.0 — 2026-09-20

- **Colour the button bar.** Under *Minimap buttons*, set the panel's colour and
  opacity, turn its border off, and pick its icon — the eye, a map pin, a minimap
  or three dots — in whatever colours you like.
- The bar picks up every addon button on your minimap, with the HUD on or off. If
  some of yours stayed put before, they'll come across now.
- `/eu bar why` says what the bar can see and what it did with each button.

## 1.5.0 — 2026-09-19

- **One bar for your minimap buttons.** Turn it on under *Minimap buttons* and every
  addon button around your minimap moves onto a small bar. Click the eye to fold it
  away, drag it where you want it, and set the size, how many fit per row, and which
  way it runs. Off until you turn it on, and switching it off puts every button back
  where it was.

## 1.4.1 — 2026-09-18

- The corner map wears a gold ring when you have no minimap addon.

## 1.4.0 — 2026-09-17

- **Track by expansion.** Under *What to track → By expansion*, switch a gathering
  type off in one expansion's zones, like ore in Midnight but not in Battle for
  Azeroth. The HUD and the cue both follow it.
- The cue's arrow wears the node's colour, like its border. Untick *Color border and
  arrow by type* for the plain gold one.
- A shorter intro on the cue's settings page.
- Lighter on your frame rate: the corner map sits idle while you stand still, and busy
  cities and raids cost less.

## 1.3.2 — 2026-09-14

- **The cue's arrow turns smoothly** with the camera, and wears the brighter minimap
  arrow with an outline so it reads against snow and sky.
- Your own minimap rotation, tracking and soft-target settings always come back when
  Eyes Up lets go of them, even after a crash or a reload mid-fight. If an older
  version ever left them changed, set them back once and they'll stay.
- Node names show on Korean and Chinese clients.
- Quieter at login, and lighter on your frame rate around treasures and map pins.
- Fixed: the top notch of the HUD zoom slider did nothing.

## 1.3.1 — 2026-08-14

- **Plays nicely with minimap addons.** Tested against SexyMap: the HUD can take the
  map without a fight, and the corner wears that addon's own border so your UI still
  looks like your UI.
- Fixed: HandyNotes pins were being pulled into the corner instead of staying on the
  map, where they mean something.
- Fixed: the "you are here" arrow on the corner map was invisible.
- Fixed: a couple of errors when turning the HUD on or off with SexyMap installed.

## 1.3.0 — 2026-08-14

- **Ready for 12.1.**
- **The HUD moves.** Unlock it, drag it anywhere, lock it again. A button puts it
  back in the middle. Your corner minimap is never touched.
- **Blip size slider.** Bigger dots, same circle, same hundred yards.
- **Step aside while I'm fighting** — the HUD drops when a fight starts and comes
  back when it ends. Off by default. The corner map stays.
- **The corner map is framed** like your minimap, with sliders for the frame and for
  how much of the corner the map fills. If you run a minimap addon that skins the
  map — SexyMap and the like — the corner wears **its** border instead of the plain
  one, so your UI still looks like your UI with the HUD up.
- Fixed: HandyNotes pins were being dragged into the corner instead of staying on the
  map, where they mean something.
- **Corner map opacity**, so it can sit quietly behind the rest of your UI.
- **`/eu` is eight commands now**, all of them the HUD: `on`, `off`, `size`, `move`,
  `lock`, `centre`, `blips`, `status`. Everything else lives under `/eu more`. The old
  spellings still work.
- The options page is much shorter.
- Fixed: the corner map was see-through.
- Fixed: your position arrow was hidden behind the corner map.
- Fixed: changing the shared-settings tickbox during a fight could lose settings you
  changed afterwards.

## 1.2.6 — 2026-08-09

- Eyes Up has its own icon in the AddOns list now, instead of a borrowed herb.
- Quieter at login: the note about the 12.1 map change is gone. It only ever had one
  thing to say and it has said it.

## 1.2.5 — 2026-08-08

- **Ready for 12.1.** The HUD hides the map a different way now — the old way stops
  working on the new client and would have left you looking at an empty screen.
  Nothing to do: it looks the same, and your settings come across on first login.
- **The corner map is round.** It sits in a round hole, so it may as well match it.
  Untick *Round off the corner map* in the options, or `/eu hud shape square`, if you
  preferred the square one.
- The corner map is brighter — there was a dark disc behind it, left over from when
  there was nothing in that corner to look at.
- Options: *Blip opacity* is now *Map opacity*, which is what it has always actually
  done. *Soft edge* is gone — it can't work on the new client.
