<p align="center">
  <img src="Assets/Readme/icon.png" width="112" alt="The AirPointer icon: the closed case, upright, on a dark tile">
</p>

<h1 align="center">AirPointer</h1>

<p align="center">
  <strong>Turn your AirPods case into a pointer for your Mac.</strong><br>
  Move the closed case to move the cursor. Tap its front to click. Twist it to scroll.
</p>

<p align="center">
  <img src="Assets/Readme/connect.gif" width="100%" alt="The connect steps: open the lid, close the lid, turn the case upright, and point">
</p>

## What this fork adds

[AirPointer](https://github.com/musubipapi/airpointer) is by Andy Gao, who wrote the app
and the code that reads motion from a closed AirPods case. This fork adds:

- **Desk mode:** lay the closed case on your desk and slide it like a mouse. Tap its top
  to click, lift the front or back to scroll, and tip it to a side to switch spaces. See
  [On a desk, like a mouse](#on-a-desk-like-a-mouse).
- **Twist to scroll:** while you aim, turn the case like a dial to scroll the page under
  the pointer.
- **Double flicks:** flick the case twice left or right to switch spaces, down for
  Mission Control, or up to start and stop dictation in Wispr Flow.
- **Menu bar app:** AirPointer stays out of the Dock and the app switcher.

<p align="center">
  <img src="Assets/Readme/desk.webp" width="100%" alt="Desk mode: a closed AirPods case next to a laptop slides like a mouse, is tapped to click, is lifted at an edge to scroll, and is tipped onto its side to switch spaces">
</p>

This is an animation. The case is simulated, and desk mode's own code works out the
pointer, the scrolling and the space switches from its motion. Only the tap is staged.

Desk mode is the newest part and has had the least testing. See
[Known limitations](#known-limitations).

## Before you use it

| Effect | What happens |
|---|---|
| **Case data** | Ending a session uses up the diagnostic data stored on the case. |
| **AirPods settings** | Some AirPods connection settings stay as the session set them. We do not know yet if this change, or the case data change, lasts after the Bluetooth link resets. |
| **Audio** | Each connection drops the AirPods' Bluetooth link for a moment, and their audio stops. Do not connect during a call. |
| **Microphone** | During a session, the app keeps Mac sound and the microphone off all AirPods. It restores them when the session ends. After a force quit, it restores them when you next open the app, if the AirPods are still connected. |
| **Silent audio** | During a session, the app plays silence to the AirPods to keep their audio link active. You do not hear it. |
| **Cursor size** | A cursor smaller than 2× grows to 2× while you point. It returns to its size when you pause or disconnect. After a force quit, it returns when you next open the app. This uses a private macOS call. |

## Requirements

| Item | Status |
|---|---|
| AirPods Pro 3, macOS 26, Apple Silicon | Tested on one Mac with one pair |
| AirPods Pro 2 | Recognized, not tested |
| AirPods paired with your Mac | Required |
| Xcode | Required to build |

Normal connect and disconnect have run many times on that Mac and pair. These
cases have not been tested on purpose:

- Force quit during a session
- Sleep and wake during a session
- Bluetooth lost during a session
- Calls and audio during and after a session

## Build and run

```sh
zsh ./build.sh
open AirPointer.app
```

The build also runs `--self-test` and the tap, scroll, flick and desk checks. The other offline checks are
under [For developers](#for-developers). Do not build during a pointer session.

If AirPointer does not appear in the Accessibility list after a rebuild, run:

```sh
tccutil reset Accessibility local.airpointer
```

## Set it up

The first time you open the app, setup has four steps.

<p align="center">
  <img src="Assets/Readme/setup.png" width="100%" alt="The four setup steps: Allow, Connect, Calibrate and Tap">
</p>

1. **Allow:** Drag AirPointer into the Accessibility list. This lets it move the
   cursor and click.
2. **Connect:** Open the lid, close the lid, set the case down for a moment, and
   turn it upright.
3. **Calibrate:** Point at three dots to show the app where your screen is.
4. **Tap:** Tap the front of the case three times.

## Use it

Press **fn ⌃** in any app to connect. Press it again to pause or resume. To use a
different shortcut, go to Settings.

To scroll, aim at what you want to scroll and turn the case like a dial: clockwise
scrolls down and counterclockwise scrolls up. Turn it further to scroll faster, and
turn it back to stop. Going back to how you usually hold the case stops it too. The
pointer stays still while the page moves, and a tap stops it as well. To turn this
off or change its direction, go to Settings > Scroll.

To switch spaces, flick the case twice to the left or right: out and back each
time, quickly and about the same size, then let your hand rest. The space changes
when the case settles. Flick twice down for Mission Control, and twice up to start
dictating in Wispr Flow and twice up again to stop (it opens Wispr Flow's hands-free
links, so Wispr Flow must be installed). To turn this off, go to Settings > Flicks.

### On a desk, like a mouse

Turn on Settings > On a desk > Use it like a mouse. The desk setup opens; connect as
usual if you haven't, and it walks you through three steps, showing as you go what the
case feels and why a slide didn't count:

1. **Lay it flat** on your desk and let go, so it measures the desk.
2. **Slide it away from you** and back, three times: quick slides about a hand's width,
   flat on the desk, stopping between them. A slide too gentle, curved or knocked is
   asked for again.
3. **Slide it to the right** and back, twice.

Then pointing starts. To run the setup again, use Settings > On a desk > Set Up Desk…
or Recalibrate…. Without it, AirPointer learns forward from your first long, straight
slide away from you. While pointing is paused, sliding the case does nothing.

- **Move:** slide the case. A quick slide goes further than a slow one.
- **Click:** tap the top of the case. It has to lie still on the desk just before. Tap
  twice for a double click.
- **Pick it up:** lift the case off the desk to move it somewhere else, and set it
  down. The pointer stays where it is. Let the case lie still for a moment before you
  slide it again. It needn't come down the way it lay: resting at another angle or
  turned, it slides again once it lies still, and away from you still moves the pointer
  up, as the gyroscope follows the case while you carry it.
- **Scroll:** lift the front of the case to scroll up, and the back to scroll down.
  Lift it further to scroll faster, and lay it flat to stop. To swap the directions,
  go to Settings > On a desk > Lifting the front.
- **Switch spaces:** tip the case onto its left or right side to go to the space on
  that side. Lay it flat again before the next one. To turn this off, go to Settings >
  On a desk > Tip to switch spaces.

If you lay the case down a different way round, choose Recalibrate… to run the desk
setup again. On a desk, aiming, twist to scroll and flicks are off, and Teach Tap
leaves your hand-held tap as it was. Turning desk mode on or off while connected
starts pointing again by itself once the case is ready, and the HUD says what to do with
it. Back in the air, turn the case up from the desk first, as when you connect. Start,
fn ⌃ and the menu-bar switch never end the connection while it gets ready.

<p align="center">
  <img src="Assets/Readme/screens.png" width="100%" alt="The AirPointer window, the menu bar panel, and the notch while pointing">
</p>

On the tested AirPods, a session ends about 30 minutes after the lid closes. To
continue, open and close the lid. See [Known limitations](#known-limitations).

<details>
<summary><strong>The connect steps as a chart</strong></summary>

```mermaid
flowchart TD
    Start(["Press Connect or fn ⌃"]) --> Open["Open the lid"]
    Open --> Close["Close the lid"]
    Close --> Saved{"Sensor offset<br/>saved?"}
    Saved -->|"No"| Hold["Set the case down"]
    Saved -->|"Yes"| Turn["Turn the case upright"]
    Hold --> Turn
    Turn --> Edges{"Screen edges<br/>saved?"}
    Edges -->|"No"| Dots["Point at three dots"]
    Edges -->|"Yes"| Pointing(["Pointing"])
    Dots --> Pointing
    Pointing -->|"fn ⌃"| Paused(["Paused"])
    Paused -->|"fn ⌃"| Pointing
```

</details>

## Known limitations

**On a desk, the slide is worked out from motion.** The case has no sensor that sees
the desk, so AirPointer follows a slide by its acceleration. Each slide counts from
the moment the case was still, and a very slow, gentle slide moves the pointer less
than it should, or not at all. The settings were tuned on simulated slides, then
corrected from recorded sessions on one real desk with one pair of AirPods Pro 3, so
yours may behave differently.

**Sessions end about 30 minutes after the lid closes.** The app does not set this
limit. At that point motion stops, and the AirPods stay unreachable until you open
the lid. To continue, open and close the lid. In one test, reconnecting with the lid
closed did not reset the limit.

The likely cause is timer `0x63` in the earbud firmware. We found it by reading
`rkof.bin` (H2, version 9A348), the firmware image for the tested AirPods Pro 3:

| Address | What it does |
|---|---|
| `0x17d2a4` | Builds a status mask. It starts the timer if the mask is nonzero, the state check passes and the timer is not already running. It cancels the timer if the mask is zero. |
| `0x17d326` | Loads the timer's length: 1,800,000 ms, or 30 minutes. |
| `0x17d294` | The state check: the firmware's dock state equals 6. This probably means docked with the lid closed. |
| `0x17cddc` | Runs when the timer ends. It checks the state again, then calls a fatal assert that does not return. |

Measured sessions ended at the same time, about 1,805 seconds after the lid closed.
This comes from reading the firmware and from those timings. No live capture has
confirmed it yet.

## Troubleshooting

| Problem | What to do |
|---|---|
| The app does not connect | Turn off Bluetooth on your iPhone. Your iPhone can hold the AirPods. |
| "Connecting" does not end | Open the lid and keep it open until the app tells you to close it. |
| The pointer lags or motion stops | Make sure no other app, such as OBS or a browser call, uses the AirPods as a microphone. |
| The pointer stutters just after you connect | This is normal for about 20 seconds. |
| "Set it down" takes a long time | Use a firm, flat surface and do not touch the case. |
| Taps do not click | Go to Settings > Teach Tap. Do this again if you change how you hold the case. With twist to scroll or flicks on, keep the case still for a moment after you tap: a tap followed at once by a twist or a swing does not click. |
| Twisting does not scroll | Keep aiming at one spot, hold the case still for a moment, then turn it about 20–30° a little more quickly, like a key in a lock, without moving where it points. Slow or small turns never scroll, and neither does turning back to how you held the case a few seconds before. |
| The page scrolls when you do not mean to | Hold the case as you usually do while you aim. You can also turn off Settings > Scroll > Twist to scroll. |
| The page keeps scrolling | Turn the case back the way you twisted it, or tap it. |
| It scrolls the wrong way | Go to Settings > Scroll > Turning clockwise. |
| Flicking does nothing | Flick twice quickly and about the same size, out and back each time, within about a second, then let your hand rest: the shortcut runs when the case settles back where the flicks started. Flick straight left, right, up or down, a little further than a small aiming move, and keep the twist small. There is no space beyond the first or the last one. The `flick` lines in the session's `native.log` say why a double flick that came close did not count, and where the space went. To switch spaces, the shortcuts in System Settings > Keyboard > Keyboard Shortcuts > Mission Control must be on. For Wispr Flow, it must be installed. |
| Spaces switch when you do not mean to | Turn off Settings > Flicks > Flick to switch spaces. On a desk, turn off Settings > On a desk > Tip to switch spaces. |
| The pointer does not move on the desk | Lay the case flat and leave it still for a moment. If AirPointer asks, slide it once away from you, about a hand's width, in a straight line. |
| On the desk, the pointer goes the wrong way | Choose Recalibrate… and go through the desk setup again. |
| A tap on the desk does not click | Let the case lie still for a moment, then tap its top. Just after you lift it or tilt it, wait a moment first. |

## How it works

```mermaid
flowchart LR
    subgraph AirPods["AirPods Pro in the closed case"]
        Sensors["Motion sensors"]
    end

    subgraph Helpers["Helper programs"]
        Restore["ClosedCaseRestore<br/>brings the Bluetooth link up"]
        Motion["ClosedCaseMotion<br/>starts the sensors and<br/>keeps the case awake"]
    end

    subgraph App["AirPointer app"]
        Session["ClosedCaseSession<br/>runs the session"]
        Math["Orientation.js<br/>motion to screen position"]
        Tap["ClosedCaseTap<br/>finds taps"]
        Scroll["ClosedCaseScroll<br/>finds twists"]
        Flick["ClosedCaseFlick<br/>finds double flicks"]
        Desk["ClosedCaseDesk<br/>follows slides and tilts<br/>on a desk"]
        Guard["AudioOutputGuard<br/>keeps sound off the AirPods"]
        UI["Window, menu bar,<br/>notch and setup"]
    end

    Mac["macOS<br/>moves the cursor, clicks, scrolls<br/>and presses shortcuts"]

    Restore -->|"checks the link"| Sensors
    Sensors -->|"Bluetooth"| Motion
    Motion -->|"motion data, through a pipe"| Session
    Session -->|"heartbeat, every second"| Motion
    Session --> Math
    Session --> Tap
    Math -->|"cursor position"| Mac
    Tap -->|"click"| Mac
    Session --> Scroll
    Scroll -->|"scroll"| Mac
    Session --> Flick
    Flick -->|"shortcut"| Mac
    Session --> Desk
    Desk -->|"cursor moves, scroll<br/>and shortcut"| Mac
    Session --> Guard
    UI <-->|"state and commands"| Session
```

1. **Connect:** `ClosedCaseRestore` makes sure the AirPods' ordinary Bluetooth link
   is up. `ClosedCaseMotion` then reconnects them once, because the motion channel
   only answers just after a connection.
2. **Stream:** `ClosedCaseMotion` starts the sensors and sends paced requests to
   keep the closed case awake. It sends the motion data to the app.
3. **Keep alive:** The app sends a heartbeat every second. If the app stops, the
   helper stops the sensors and releases what it holds.
4. **Point:** `Orientation.js` calculates the case's orientation and converts it to
   a screen position.
5. **Click:** `ClosedCaseTap` looks for a sudden movement in the direction of a tap.
   If it finds one, the app clicks and plays a short sound on the Mac. While twist
   to scroll or flicks are on, the click waits about 90 ms and is dropped if the
   case keeps turning or, with flicks on, the aim moves on, so a sharp twist or the
   start of a flick, which jolts the case like a tap, does not click.
6. **Scroll:** `Orientation.js` splits each turn into the twist about the way the
   case points and the aim. `ClosedCaseScroll` scrolls the page under the pointer
   when the case is twisted quickly while it aims at the screen, faster the further
   it turns.
7. **Flick:** `ClosedCaseFlick` follows where the aim turns around, left and right
   and up and down. Two quick flicks the same way, out and back each time and about
   the same size, count once the hand settles back where they started, so a quick
   aim the other way just before them does not change which way runs. It then
   presses the Mac's shortcut to move a space, opens Mission Control, or opens Wispr
   Flow's link to start or stop hands-free dictation.
8. **Desk:** In desk mode, `ClosedCaseDesk` takes gravity off the accelerometer's
   reading and adds up what's left, twice, to follow each slide. A slide starts and
   ends with the case lying still. Gravity turns with the gyroscope while the case
   moves, so rocking it doesn't move the pointer. Lifting the front or back scrolls,
   and tipping it to a side presses the Mac's shortcut to move a space.

If motion stops for less than two seconds, the pointer stops and then continues.
If motion stops for longer, the pointer pauses and continues when motion returns.

## Project layout

```text
Sources/
  AirPointer/          The app
    App/               Startup, the link to the windows, and the shortcut
    Session/           The session, motion math, taps, scrolling, flicks, desk mode, audio guard, cursor size
    Interface/         The window, menu bar, notch, setup and Tap Test
    Checks/            Window and pose checks; other checks sit beside their code
  ClosedCaseMotion/    The helper that talks to the AirPods
  ClosedCaseRestore/   The helper that brings the Bluetooth link up
Tests/                 Recorded taps and handling for the tap and scroll checks
Assets/                Images, sounds and the 3D case model
Scripts/               Make the case and README images
Docs/                  The design system
build.sh               Builds AirPointer.app and runs the checks
```

`Sources/ClosedCaseMotion/CaseSustainedRenewal.m` lists the helper's exit codes at
the top. [Docs/DESIGN-SYSTEM.md](Docs/DESIGN-SYSTEM.md) has the rules for the
interface. [Assets/README.md](Assets/README.md) explains the images and sounds.

## For developers

<details>
<summary><strong>Data on your Mac</strong></summary>

The app keeps its data in `~/Library/Application Support/AirPointer/`. It does not
send any of this anywhere.

| File | Contents |
|---|---|
| `closed-case-target.txt` | The AirPods to use |
| `closed-case-grip.json` | Saved screen edges |
| `closed-case-desk.json` | Desk mode's forward direction, and how the case lies |
| `closed-case-sensor-calibration.json` | Saved sensor offset, kept for one week |
| `PointerSessions/` | Logs from the newest ten sessions |
| `TapTests.jsonl` | Tap Test scores |

During a session, the app's preferences also save which audio devices it moved.
The saved names include the AirPods' Bluetooth address.

In a session's `native.log`:

- `STEP` lines show the time of each connection step.
- `HOLD` lines show the motion count so far and its delay, about once a second.
- `tap` lines explain each tap.
- `scroll` lines explain each scroll, and twists that did not scroll.
- `flick` lines show each double flick, what it did and where the space went, and why a
  double flick that came close did not count.
- `desk` lines show each slide on a desk (how far, how fast, why it ended, and the speed
  left over when it stopped), scrolls, and each space switch with whether the space moved.
- The `EXIT` line shows why the session ended.

</details>

<details>
<summary><strong>Tap Test</strong></summary>

Taps are tuned on one person so far, so your score may differ.

Connect, then Option-click AirPointer in the menu bar and choose **Developer > Tap
Test**. The test takes about 75 seconds and tells you when to tap.

To also save a session's raw motion, run this before you connect. The recording has
no size limit. Expect roughly 20 MB for a 30-minute session.

```sh
defaults write local.airpointer recordMotion -bool true
```

</details>

<details>
<summary><strong>Offline checks</strong></summary>

These checks do not use Bluetooth. `--check-home` opens real windows, so run it on
a logged-in Mac.

```sh
AirPointer.app/Contents/MacOS/AirPointer --self-test
AirPointer.app/Contents/MacOS/AirPointer --check-home
AirPointer.app/Contents/MacOS/AirPointer --check-pointer-settings
AirPointer.app/Contents/MacOS/AirPointer --check-closed-case-native
AirPointer.app/Contents/MacOS/AirPointer --check-audio-output-policy
AirPointer.app/Contents/MacOS/AirPointer --check-closed-case-tap Tests/TapFixtures.csv
AirPointer.app/Contents/MacOS/AirPointer --check-closed-case-scroll Tests/TapFixtures.csv
AirPointer.app/Contents/MacOS/AirPointer --check-closed-case-flick Tests/TapFixtures.csv
AirPointer.app/Contents/MacOS/AirPointer --check-closed-case-desk Tests/TapFixtures.csv
AirPointer.app/Contents/Resources/ClosedCaseMotion.bin --self-test
```

</details>

## Uninstall

Quit AirPointer, delete this folder, then run:

```sh
rm -rf ~/Library/Application\ Support/AirPointer
defaults delete local.airpointer
tccutil reset Accessibility local.airpointer
tccutil reset BluetoothAlways local.airpointer
```

## License

The code uses the [MIT License](LICENSE). The license does not cover `Assets/`.
Apple owns the AirPods model that the case images are made from, and the sounds
have their own license. See [Assets/LICENSE.md](Assets/LICENSE.md).
