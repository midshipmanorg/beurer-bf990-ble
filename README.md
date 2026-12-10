# Beurer BF 990 – Bluetooth LE protocol

How to read the **Beurer BF 990** body composition scale over Bluetooth LE **without the Beurer app**
(HealthManager Pro): user slots, stored and live measurements, body composition and the segment values
(arms, legs, trunk) that only the hand electrodes deliver.

This repository contains the protocol description below and a small Swift package, `BF990Protocol`, that
encodes and decodes every packet involved. It has no Bluetooth code: plug it into CoreBluetooth (or anything
else) yourself. Everything here was worked out on a real scale and checked against the values shown on the
scale's display and in Beurer's app.

Tested with: firmware V02.13, hardware V02.01, software V05.01.

> Not affiliated with or endorsed by Beurer GmbH. "Beurer" and "BF 990" are trademarks of their owners.
> Use at your own risk – writing to the wrong characteristic can confuse the scale until it is reset.

## Swift package

```swift
.package(url: "https://github.com/midshipmanorg/beurer-bf990-ble.git", branch: "main")
```

```swift
import BF990Protocol

let tz = TimeZone.current  // the zone the scale's clock was set in
let w = try parseWeight(bytesFrom2A9D, timeZone: tz)          // kg, time, user slot, BMI, height
let b = try parseBody(bytesFrom2A9C, timeZone: tz)            // fat %, water, muscle %, impedance …
let extra = try parseExtra(bytesFromFFF5)                     // visceral fat, bone, protein, metabolic age …
let segments = try parseSegments(bytesFromFFF7)               // fat/muscle % per arm, leg, trunk
let consent = UCP.consent(index: 1, code: 1234)               // write to 0x2A9F
```

Run the tests with `swift test` (Swift 6, macOS 13+ / iOS 16+).

## Services and characteristics

As CoreBluetooth reports them. The scale advertises the name `BF990` and the Body Composition service.

| Service | Characteristic | Properties | Use |
|---|---|---|---|
| 181D Weight Scale | 2A9D Weight Measurement | indicate | weight records |
| | 2A9E Weight Scale Feature | read | `9f 00 00 00` |
| 181B Body Composition | 2A9C Body Composition Measurement | indicate | body records |
| | 2A9B Body Composition Feature | read | `cf 10 00 00` |
| 181C User Data | 2A9F User Control Point | write without response, indicate | register / consent / delete |
| | 2A85 Date of Birth, 2A8C Gender, 2A8E Height | read, write without response | user profile |
| | 2A99 Database Change Increment | read, write without response, notify | bump after profile changes |
| | 2A9A User Index | read | |
| 1805 Current Time | 2A2B Current Time | read, write, notify | scale clock |
| 180A Device Information, 180F Battery | | read | |
| FFFF (Beurer) | FFF2 | read, write without response | activity level 1–5 (`ff` = unset) |
| | FFF5, FFF7, FFF8 | indicate | vendor packets, see below |
| | FFF0, FFF1, FFF3, FFF4, FFF6, FFF9, FFFA | various | unmapped |
| FFEF, FFCF | | write + notify/indicate | probably firmware update/debug – leave alone |

There is no First Name characteristic (2A8A) on the BF 990.

**Write type matters:** the User Control Point and the user data fields are *write without response only*.
A write *with* response fails locally with ATT error 0x03, so pick the write type from the characteristic's
properties.

## Reading measurements

The scale only sends measurements after a successful **consent** for a user slot on the current connection.
Stored measurements (taken while no phone was connected) follow the consent immediately, so:

1. Scan for a peripheral whose name starts with `BF990` and connect.
2. Discover services and **subscribe first**: 2A9D, 2A9C, FFF5, FFF7, FFF8 and the User Control Point 2A9F.
3. Write `UCP.consent(index:code:)` = `02 <slot> <code lo> <code hi>` to 2A9F and wait for the indication
   `20 02 01` (success). `20 02 04` means wrong code or unknown slot.
4. Optionally set the clock: write `Encode.currentTime(_:timeZone:)` to 2A2B. Timestamps in the records are
   local time of that zone.
5. Collect indications. Stored records arrive back to back; for a live weighing the user steps on the scale
   now. Stop after a few seconds of silence (the reference app waits up to 45 s for the first weight, then
   3 s after an FFF8 packet, 8 s after a weight without one).

One weighing with hand electrodes arrives as five packets within about two seconds:

```
2A9D  weight, time, user slot, BMI, height
2A9C  body composition (no time, no user – take them from the 2A9D before it)
FFF5  vendor: visceral fat, metabolic rates, bone, fat-free mass, protein, muscle incl. organs, age
FFF7  vendor: fat % and muscle % per segment
FFF8  vendor: impedances – the last packet of a weighing
```

Without the hand electrodes the scale sends only 2A9D and a 2A9C with fat = 0, meaning "no analysis" (treat
0 as absent, not as 0 %). Records of other user slots can show up too: check the user slot in 2A9D
(`0xFF` = unknown user).

### Example (made-up values, real layout)

```
2A9D  0e 40 3d ea 07 03 0e 08 0c 05 01 fd 00 e0 06
      flags 0x0e (SI, time, user, BMI+height) · 78.40 kg · 2026-03-14 08:12:05 · slot 1 · BMI 25.3 · 1.760 m
2A9C  98 03 e0 00 d0 1b 85 01 3c 2d 74 22 03 14
      flags 0x0398 · fat 22.4 % · basal 7120 kJ · muscle 38.9 % · soft lean 57.9 kg · water 44.1 kg · 512.3 Ω
FFF5  0e ff ff 5a 00 29 d0 1b b8 29 44 02 80 2f 78 0a 68 1f 05 01
FFF7  da 00 dd 00 c4 00 c7 00 ed 00 60 01 5e 01 c0 01 bd 01 71 01
FFF8  00 02 d7 01 00 00
```

The standard records 2A9D/2A9C follow the Bluetooth SIG Weight Scale and Body Composition specifications
(masses in 0.005 kg, little endian); a 2A9C with flag bit 12 set continues in the next packet
(`joinBody`). The display of the scale shows fat, water and muscle %, which match 2A9C.

## Beurer vendor packets

Mapped by comparing captures with what HealthManager Pro shows for the same weighing (all values within
0.2). All little endian.

**FFF5** (20 bytes)

| Bytes | Meaning |
|---|---|
| 0 | `0e` in every capture – unknown |
| 1–2 | `ff ff` – unknown |
| 3–4 | visceral fat × 10 (the app shows 120 as "12") |
| 5 | metabolic age (years) |
| 6–7 | basal metabolic rate, kJ (same as in 2A9C) |
| 8–9 | active metabolic rate, kJ (= basal × activity factor, 1.5 at activity level 3) |
| 10–11 | bone mass × 0.005 kg (soft lean mass + bone = fat-free mass) |
| 12–13 | fat-free mass × 0.005 kg |
| 14–15 | protein × 0.005 kg |
| 16–17 | muscle mass including organ muscle × 0.005 kg |
| 18 | unknown (seen 4 and 5) |
| 19 | user slot |

**FFF7** (20 bytes): ten u16 values / 10 – fat % of left leg, right leg, left arm, right arm, trunk, then
muscle % in the same order. The region order is certain; left before right fits the legs, for the arms the
two values were too close to tell.

**FFF8**: u16 impedances in Ω. The first equals the impedance of 2A9C; the second is another path or
frequency, meaning unknown. Trailing zeros.

**FFF2**: activity level 1–5, written as one byte, read back as written. Beurer's app uses it for the
active metabolic rate.

## User slots

The scale has several user slots, each protected by a four-digit code (0–9999).

- **Register:** write `UCP.register(code:)` = `01 <code lo> <code hi>` to 2A9F. Response
  `20 01 01 <slot>` gives the new slot; then consent for it and write the profile.
- **Profile:** after consent write Date of Birth (2A85, `Encode.dateOfBirth`), Gender (2A8C, 0 male,
  1 female), Height (2A8E, cm as u16) and the activity level (FFF2). Then read the Database Change
  Increment (2A99) and write it back + 1 so the scale takes the new data.
- **Use an existing slot** (e.g. one created on another phone): consent with its slot index and the same
  code. The slot keeps working on the other device as well.
- **Delete:** after consent write `03` to 2A9F; response `20 03 01`.

Whichever device fetches stored records first gets them – the scale hands each stored record out once.

## License

MIT, see [LICENSE](LICENSE).
