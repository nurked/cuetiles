# CueTiles: the state machines

Three machines. Each has one place in the code where its state changes, and tests in `app/Tests/main.swift` that walk every transition.

## 1. A sound (a "voice")

One per tile that is sounding. Code: `Voice` and `Player.end` in `app/CueTiles/Player.swift`.

| State | Meaning | What the tile shows |
|---|---|---|
| starting | being set up; not yet sounding | nothing yet |
| playing | sounding | lit, counting down |
| fading | sounding, on its way to silence | lit, dimmed |
| ended (with a reason) | over; final | not playing |

Reasons a voice ends: finished, stopped, faded, replaced, output lost, interrupted, failed.

| From | Event | To |
|---|---|---|
| starting | the engine accepted it | playing |
| starting | the file is missing, the output is not running or not connected | ended, failed (a line on screen says why) |
| playing | it reached its end (the engine says so) | ended, finished |
| playing | it must be over by the clock and the engine never said so | ended, finished |
| playing | Stop all, its chip, a second tap when the tile is set to stop, a stop from a control surface | ended, stopped |
| playing | a second tap when the tile is set to restart | ended, replaced; a new voice starts |
| playing | another track starts, crossfade off | ended, replaced |
| playing | another track starts, crossfade on; Fade out; a second tap when set to fade | fading |
| playing or fading | every output it was on went away or was removed | ended, output lost |
| playing or fading | a call, another app, the output changed, the sound services restarted | ended, interrupted (a line on screen says so) |
| fading | the fade reached silence | ended, faded |
| fading | its tile is tapped again | ended, replaced; a new voice starts |
| ended | anything | ended (nothing brings a voice back; a late signal is ignored) |

A looping voice never ends as finished. A loop held in memory repeats inside the engine. A loop read from its file is scheduled again at each end, by the engine's signal or, failing that, by the clock.

The fault you saw (a tile stuck at -0:00): on the Mac the engine never sent the "played back" signal the app waited for, and nothing else could end the voice. Now the app asks for a signal the Mac does send, and the clock ends the voice if no signal comes: half a second after its length for sound held in memory, two and a half seconds for sound read from a file (a file can be slightly longer than its header says).

## 2. The app as a whole

Code: `AppMode` in `app/CueTiles/AppState.swift`.

| State | Meaning |
|---|---|
| on its own | its own decks and sound; no one is linked and no one can link |
| playback surface | its own decks and sound; control surfaces may link (the Mac's normal state) |
| linking | a link is being brought up; hall actions are refused and the screen says so |
| controlling | shows the playback surface's decks; hall actions go there; previews play here |
| link down | as controlling, but the surface cannot be reached; hall actions are refused and the screen says so, with "Play on this iPad instead" |

| From | Event | To |
|---|---|---|
| on its own | Let control surfaces link, on | playback surface |
| playback surface | Let control surfaces link, off | on its own |
| on its own, playback surface | link to a surface, code accepted | controlling (its own sound stops first) |
| on launch, with a saved link | | linking, then controlling |
| controlling | the link drops (Wi-Fi, the Mac sleeps or quits) | link down |
| link down | the surface answers again | controlling, with no code |
| controlling, link down | Play here instead, Forget, removed by the surface | on its own, or playback surface |

Combinations that must never hold (checked after every step of the link test):
- serving while it is a control surface itself
- showing another surface's decks without a link
- its own hall sound playing while it shows another surface's decks
- editing decks that belong to another surface
- offering hall actions without a link
- remembering a remote hall while on its own
- the mic on where there is no mic to send

## 3. Copies of the app on one Mac

Code: `Instance` in `app/CueTiles/AppState.swift`.

Only one copy runs. A copy that starts tells the copy already running to save and quit, waits for it to go, and only then opens its sound outputs and network ports. The newest copy always wins, wherever it was started from, and it says once on screen that it closed the other. Checked on the Mac itself: copy A open, copy B opened from another folder, A quit by itself, B alone held the ports and was the only "Bustopher" on the network.

Copies built before 9 December do not know this rule and will not close themselves; quit those by hand once.

On an iPad the system already allows only one copy.
