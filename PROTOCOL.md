# RemoteIT protocol, version 2

UDP on the local network. The receiver listens on port 47800; the app uses any port.
The code is in [`src/Shared/lib/src`](src/Shared/lib/src): `noise.dart` (cryptography),
`wire.dart` (format), `host.dart` (receiver) and `client.dart` (app).

Version 2 does not talk to version 1, which sent everything in plain text.

## Packets

Every packet starts with `R I 02 <type>`. Integers are big-endian.

| Type | Direction | Body |
|---|---|---|
| `discover` | app → broadcast | 8-byte nonce, padded to 120 bytes |
| `announce` | receiver → app | nonce, public key, OS, name |
| `hello` | app → receiver | first Noise message |
| `reply` | receiver → app | second Noise message |
| `data` | both | session id, counter, sealed message |

`announce` is not authenticated. It only says where to try: the handshake proves who is there.

## Handshake

`Noise_IK_25519_ChaChaPoly_SHA256` with the prologue `RemoteIT/2`, checked against the public
cacophony test vectors. Each side has a permanent X25519 key, created on first run.
The app repeats the same `hello` every 400 ms; the receiver answers repeats from a cache.

The `hello` carries an intent:

- **Connect**: accepted only if the app's key is paired.
- **Pair with token**: the QR Code carries the receiver's public key and a random 128-bit token.
  The token works once and expires after 5 minutes.
- **Pair with code**: for phones without a camera. The receiver commits to a nonce, the app sends
  its own, the receiver reveals. Both screens derive 6 digits from the two nonces and the
  handshake hash. Because of the commitment, somebody in the middle gets one blind guess in a
  million per attempt, and each attempt shows a prompt. Both people must confirm.

## Session

- `data` packets are sealed with the session keys, one per direction. The counter is the cipher
  nonce, and a 63-packet window rejects replays.
- A new session takes over only after a valid `data` packet, so a replayed `hello` disconnects nobody.
- The app pings every second. The app gives up after 4 s of silence and reconnects; the receiver
  ends the session after 6 s and releases every key and button the phone was holding.

## Input

An input packet carries **totals since the session began** (pointer in 1/256 px, wheel in 1/120
notch) and every event not yet acknowledged, numbered and stamped with the pointer position.
Losing or reordering packets therefore loses nothing: the next one has the full state. The app
repeats the latest state until it is acknowledged.

## Requests

Besides input, the app sends JSON requests over the same session, `{"do": ..., "id": n, ...}`,
split into 1000-byte parts that are each acknowledged, up to 255 kB per message. The answer carries
the same `id`, and an `error` string when it failed.

| `do` | Arguments | Answer |
|---|---|---|
| `clipboard.read` | | `text` |
| `clipboard.write` | `text` | |
| `open` | `address`, http or https only | |
| `power` | `action`: lock, sleep, restart, shutdown | |
| `media` | | `title`, `artist`, `album`, `player`, `playing`, `length` and `position` in ms, `volume` |
| `volume` | `percent` | |
| `seek` | `by`, ms, negative goes back | |
| `info` | | `battery` (`percent`, `charging`), `macs`, `awake`, `timer` |
| `awake` | `on` | `awake` |
| `timer` | `minutes` (0 cancels), `action`: sleep or shutdown | `timer`: `action`, `seconds` left |
| `file` | `name`, `offset`, `data` (base64, up to 144 KiB), `last` | `saved`: the name it got, after `last` |

Files are saved in the Downloads folder of the computer. The name loses any folder part, and a
file already there is never overwritten: the new one becomes `name (1).ext`. Pieces must arrive in
order, and a file stops at 2 GiB.

## What it does not protect against

- Malware on the phone or the computer.
- Somebody who photographs the QR Code while it is on screen and is on the same network.
- Jamming: anyone on the network can flood UDP and cause lag, but not control the computer.
