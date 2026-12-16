# CueTiles link protocol, version 1

How a **control surface** (an iPad, a browser page, another engine) plays tiles on a **playback surface** (the install that makes the sound). Audio never crosses the network. Sound files do, once, so a control surface can preview on its own speakers.

Rules every implementation keeps:

- The playback surface is the only source of truth. A control surface shows a tile as playing only because the latest `state` says so.
- If the link drops, the playback surface keeps playing and the control surface keeps previewing. The control surface reconnects by itself and asks nothing of the user.
- The playback surface stays fully usable by hand while linked.

All text is UTF-8. All JSON numbers are plain JSON numbers. Ids are strings; tile and deck ids are UUIDs in the 8-4-4-4-12 form (compare them case-insensitively).

## 1. Listeners and discovery

A playback surface runs two TCP listeners on adjacent ports: **HTTP on P**, **WebSocket on P+1**. P is 7400; if either port is taken it tries 7402/7403, then 7404/7405 … up to 7410, and advertises the ports it really got. When the user switches "Let control surfaces link" off, both listeners stop and nothing is advertised.

Bonjour (DNS-SD): service type `_cuetiles._tcp`, registered on the HTTP port, also over peer-to-peer links (USB cable network, direct Wi-Fi). TXT keys:

| key     | value |
|---------|-------|
| `v`     | `1` |
| `id`    | the playback surface's stable install id |
| `name`  | its device name |
| `ws`    | the WebSocket port (decimal) |
| `decks` | how many decks are switched on |

A typed address must work too: `host` (HTTP port 7400 assumed) or `host:port`; the client reads `GET /info` there to learn the rest.

## 2. HTTP (port P)

HTTP/1.1, one request per connection, **GET only**, every answer has `Connection: close`, `Content-Length`, `Content-Type` and `Access-Control-Allow-Origin: *`. A request head over 16 KB, a non-GET method or a malformed request line gets `400`. Unknown paths get `404`. A request head not complete within 15 s is dropped. At most 16 HTTP connections at once; more are closed at once.

| request | answer |
|---|---|
| `GET /` (also `/index.html`) | `text/html; charset=utf-8`, `Cache-Control: no-store`: the browser control page (see "Browser clients" below). |
| `GET /info` | `application/json`, `Cache-Control: no-store`: `{"v":1,"id":"<install id>","name":"<device name>","ws":7401}`. No token needed. |
| `GET /sound/<sha256>?token=<token>` | The file's bytes. `<sha256>` is 64 hex digits (lowercase; uppercase is accepted). `404` if the name is not 64 hex digits (checked before the token); `401` without a valid token (or for a device whose copying was switched off on the playback surface); `404` if no tile of the current library uses a file with that hash. |

`/sound/` details:
- Content-Type by extension: aac `audio/aac`, m4a/mp4 `audio/mp4`, mp3 `audio/mpeg`, wav `audio/wav`, aif/aiff `audio/aiff`, caf `audio/x-caf`, flac `audio/flac`, ogg `audio/ogg`, else `application/octet-stream`.
- The body is streamed in 256 KB pieces.
- `Accept-Ranges: bytes`. One range is honoured: `Range: bytes=a-b`, `bytes=a-`, `bytes=-n` → `206` with `Content-Range: bytes a-b/size`. A range that cannot be satisfied, or several ranges, → `416` with `Content-Range: bytes */size`.
- `Cache-Control: private, max-age=31536000, immutable` (the name is the content's hash).
- Only names that are a hash of a file in the current library map to a file; nothing in the path is ever used as a file path.

`/peaks/` is not offered in version 1.

## 3. WebSocket (port P+1)

Plain `ws://host:P+1/` (any path). Text frames only, **one JSON object per frame**, key `t` holds the message type. Messages from a client may be at most **64 KB**; a larger one closes the connection. Messages from the playback surface (a snapshot) can be larger; allow at least 16 MB. At most 16 WebSocket connections at once.

Unknown keys must be ignored. The playback surface treats every message type it does not know as a command: it answers `ack` `ok:false` with `why:"unknown"` (or `why:"link"` before linking), echoing `id`, or `""` when there was none. Clients ignore message types they do not know.

### 3.1 Hello and pairing

```
client → {"t":"hello","v":1,"device":{"id":"<client install id>","name":"Stage iPad","kind":"ipad"},"token":"<token>"}
```
`kind` is one of `mac`, `ipad`, `iphone`, `browser` (others are shown as "A device"). `token` is left out the first time. `device.id` is required, 1 to 64 characters; `name` is cut to 60.

Answers:
- known token → `{"t":"linked","token":"<token>","surface":{"id":"<install id>","name":"MacBook Pro"}}`, then a `snapshot`, then a `state`.
- no token or an unknown one → `{"t":"needCode"}`. The playback surface shows a six-digit code in its settings (random, kept until the user asks for a new one).
- `v` other than 1 → `{"t":"denied","why":"version"}` and close. No `device.id` → `{"t":"denied","why":"device"}` and close.

```
client → {"t":"code","code":"471902"}
```
- right → `linked` with a new token (32 random bytes, 64 hex digits), then `snapshot`, then `state`. Linking again replaces an older record of the same `device.id`.
- wrong → `{"t":"denied","why":"code"}`. After **5 wrong codes on one connection** the playback surface closes it.
- A `code` before `hello`, or on a connection that is already linked, is ignored without an answer.

The client stores the token and the surface (id, name, host, ports) and sends the token in every later `hello`. When a hello with a stored token gets `needCode`, the device has been **removed** on the playback surface: stop reconnecting and tell the user; linking again needs the code. Removing a device on the playback surface revokes its token and closes its connections.

Where it is kept: the playback surface keeps linked devices (id, name, kind, token, linked, lastSeen, mayCopy) in `Application Support/Link/linked.json` (not in Documents, so it is not shown in the Files app). The Apple control surface keeps its link in UserDefaults.

### 3.2 Snapshot (playback → client)

Sent after linking and again, as a whole, whenever the library changes (at most about every 300 ms). No deltas: replace everything you had. `rev` goes up by one each time.

```json
{"t":"snapshot","rev":12,"library":{
  "decks":[{"id":"…","name":"Main music","cols":4,"rows":3,"enabled":true,"playThrough":false,"keysByHand":false,
    "tiles":[{"id":"…","title":"Walk-in","pos":0,"color":3,"kind":"track","badge":"num","emoji":"🎵","key":null,
      "duration":182.4,"start":0,"end":0,"volume":1,"loop":false,"fadeIn":0,"fadeOut":2,"again":"stop",
      "file":{"sha256":"9f2c…","bytes":4381022,"ext":"m4a"}}]}],
  "skin":"soft","master":0.85,"crossfade":{"on":true,"seconds":3}}}
```

- `decks` are in top-bar order. `enabled:false` decks are hidden from the top bar but still sent.
- `pos`: the cell, row-major, `0 … cols*rows-1`. Cells without a tile are empty.
- `kind`: `track` (one at a time; starting one replaces the playing track) or `effect` (plays on top).
- `badge`: `num` (the tile's 1-based number in reading order), `emoji` (show `emoji`), `none`.
- `key`: a key set by hand, as a USB HID keyboard usage (e.g. 30 = the "1" key position), or null. With `keysByHand:false` the keyboard follows the grid: number row = grid row 1, Q–P row 2, A–; row 3, Z–/ row 4.
- Times in seconds. `start`/`end`: the trim (`end` 0 = the end of the file). What plays lasts `max(0.05, (end>0 ? min(end,duration) : duration) - start)`.
- `volume` 0 … 1.5. `again` (a second play while it plays): `stop` (with the tile's `fadeOut` if > 0), `fade` (2 s fade), `restart`.
- `file`: the sound's identity, or null while the playback surface is still hashing it (a later snapshot fills it in). The same `sha256` may appear on several tiles.
- `color`: palette index 0 … 8 of the skin. `skin`: `soft`, `ios` ("Old Pad"), `tron`.

### 3.3 State (playback → client)

```json
{"t":"state","seq":381,"at":1765197214123,
 "hall":[{"tile":"…","deck":"…","elapsed":12.4,"length":182.4,"fading":false,"kind":"track"}],
 "master":0.85,"mic":{"on":false,"level":0},
 "outputs":[{"id":"…","name":"Hall","state":"ok","device":"USB Audio CODEC"}]}
```
- Sent at once on any change (a start, stop, fade, master, mic, an output's device), and about 5 times a second while anything plays. Nothing is sent while all is quiet; the heartbeat keeps the link alive.
- `at`: the playback surface's clock in ms since 1970. `seq` goes up by one each message.
- `hall`: what plays in the hall now, oldest first. `elapsed` is seconds into the trimmed region (for a loop, into the current pass); `length` is the trimmed length. Count `elapsed` on locally between messages. A tile not in `hall` is not playing.
- `fading`: fading out, will stop by itself.
- `outputs[].state`: `ok`, `warn` (playing on a fallback or nowhere), `stopped` (its device is gone).
- `mic.level`: 0 … 1 peak.

### 3.4 Commands (client → playback)

Every command carries an `id` the client chooses (a string up to 64 characters) and is answered with `{"t":"ack","id":"…","ok":true}` or `{"t":"ack","id":"…","ok":false,"why":"…"}`.

| command | what it does | `why` on failure |
|---|---|---|
| `{"t":"play","tile":"<id>"}` | Plays in the hall exactly as a click on the playback surface would: a second play follows the tile's `again`, a track replaces the playing track (crossfading if on), a play-through deck goes on to the next track. Accepted in Edit mode too, like a click. | `tile` (unknown id) |
| `{"t":"stopTile","tile":"<id>"}` | Stops that tile at once. | `tile` |
| `{"t":"stopAll"}` | Stops everything in the hall (not previews). | |
| `{"t":"fadeOut"}` | Fades everything in the hall out over 3 s. | |
| `{"t":"master","value":0.7}` | Sets the master level, 0 … 1 (clamped). | `value` |
| `{"t":"mic","on":true}` | Switches the mic into the hall on or off. | `value` |

Before linking, every command gets `ok:false why:"link"`. Results show up in the next `state`, not in the ack.

### 3.5 Copy progress (client → playback, optional)

```
{"t":"copy","have":7,"of":34}
```
How many of the snapshot's distinct files the client has copied. Shown on the playback surface ("copying 7 of 34"). Send it when the numbers change. Ignored before linking, and forgotten when the connection closes, so send it again after each `linked`.

### 3.6 Heartbeat and reconnecting

- Each side sends `{"t":"ping"}` when it has sent nothing for 1 s; the other answers `{"t":"pong"}`. (WebSocket ping frames are also answered, but the JSON ping is what counts.)
- 4 s without hearing anything = the link is lost: close it. The playback surface checks this once a second, for every connection, linked or not (a client waiting at the code must keep pinging too).
- The client then reconnects by itself, forever, waiting 0.5 s, 1 s, 2 s, then 3 s between tries, sending `hello` with its token each time. After a few failed tries it looks for the surface's `id` with Bonjour in case its address changed.
- The playback surface drops a client whose unsent messages pile up (more than 32), rather than wait for it.

## 4. Sound copies on a control surface

- Identity is the SHA-256 of the file's bytes (lowercase hex). The playback surface hashes off the main thread and remembers hashes by file name, size and modification date.
- Fetch with `GET /sound/<sha256>?token=…`, one or two at a time. Check the SHA-256 of what arrived; if it does not match, throw it away and try again (the Apple app gives up on a file after 3 tries per link session). A browser checks the byte length instead (section 5).
- Previews play only from the local copy, never over the network. A tile whose file is not copied yet is shown as "No copy yet, hall only".
- The Apple app keeps copies in `Application Support/Remote/<surface id>/<sha256>.<ext>`, excluded from backups, and honours the user's "Copy sounds" choice: as soon as linked, only by cable (not over Wi-Fi or cellular), or never.

## 5. Browser clients

The playback surface serves the browser control page at `GET /` (source: `app/web/control.html`; `WebPage.swift` is generated from it). It is one self-contained document, no external requests. It runs over plain `http://` on the local network, which is not a secure context, so it uses no service worker, Cache API, OPFS, `navigator.storage.persist` or `crypto.subtle`.

- **Address.** The page opens the WebSocket at `ws://<the page's own host>:<ws from /info>/`. It cannot use Bonjour: on every reconnect try it reads `GET /info` again at the same host, which also picks up a changed WebSocket port.
- **Hello.** `device.id` is 32 random hex digits made once and kept in `localStorage`; `kind` is `browser`; `name` is built from the user agent in plain words ("iPad, in a browser", "Pixel 9, in a browser", "Android phone, in a browser", "Mac, in a browser"). The token and the surface (id, name) are kept in `localStorage`. A `needCode` answer to a hello with a token clears the token and shows the code sheet on the same connection.
- **Copies.** Kept in IndexedDB (database `cuetiles`: `files` holds sha256, bytes, ext, type; `data` holds the sound as a Blob, or as an ArrayBuffer plus its type where the browser cannot keep a Blob there), with the last snapshot under `meta`, so the grid and previews work after a reload while the link is down. Fetched two at a time with `cache: "no-store"`.
- **No hash check.** `crypto.subtle` does not exist outside a secure context, so a browser cannot compute SHA-256 cheaply. It compares the byte length of what arrived with the snapshot's `file.bytes` instead, throws away a copy that differs, and gives up on a file after 3 tries per link session. A `401` stops copying until the next `linked`.
- **Copy sounds** is "As soon as linked" or "Never, no preview here" (a browser cannot tell a cable from Wi-Fi). The browser may clear the copies by itself, for example after a week without a visit.
- **Preview** plays the local copy through one `<audio>` element on an object URL, honouring the tile's start, end and volume (volume capped at 1; iOS ignores it). A file type the browser says it cannot play (`canPlayType`), such as raw AAC on some Firefox builds, is shown as "Cannot preview in this browser".

