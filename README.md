# TrackOSC

<p align="center">
  <img src="Images/icon-ios-sender.png" width="128" alt="TrackOSC iOS sender app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-sender.png" width="128" alt="TrackOSC Sender macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-receiver.png" width="128" alt="TrackOSC Receiver macOS app icon">
</p>
<p align="center"><em>TrackOSC for iOS&ensp;·&ensp;TrackOSC Sender for macOS&ensp;·&ensp;TrackOSC Receiver for macOS</em></p>
<p align="center">
  <img src="Images/icon-mac-recorder.png" width="128" alt="TrackOSC Recorder macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-speaker.png" width="128" alt="TrackOSC Speaker macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-router.png" width="128" alt="TrackOSC Router macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-colours.png" width="128" alt="TrackOSC Colours macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-particles.png" width="128" alt="TrackOSC Particles macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-text.png" width="128" alt="TrackOSC Text macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-synth.png" width="128" alt="TrackOSC Synth macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-costumes.png" width="128" alt="TrackOSC Costumes macOS app icon">&nbsp;&nbsp;
  <img src="Images/icon-mac-costumes3d.png" width="128" alt="TrackOSC 3D Costumes macOS app icon">
</p>
<p align="center"><em>TrackOSC Recorder&ensp;·&ensp;TrackOSC Speaker&ensp;·&ensp;TrackOSC Router&ensp;·&ensp;TrackOSC Colours&ensp;·&ensp;TrackOSC Particles&ensp;·&ensp;TrackOSC Text&ensp;·&ensp;TrackOSC Synth&ensp;·&ensp;TrackOSC Costumes&ensp;·&ensp;TrackOSC 3D Costumes – nine more macOS apps that do things with the stream</em></p>

Live camera → Apple Vision tracking → OSC. TrackOSC streams (almost) all of
[Apple's Vision framework](https://developer.apple.com/documentation/vision)
detection results – body poses in 2D and 3D, hand poses, face landmarks,
text, animals (boxes and skeletons), people, and barcodes – over the network
as [OSC (OpenSoundControl)](https://opensoundcontrol.stanford.edu) messages,
from an iPhone or a Mac, and visualises them in a companion receiver app.

TrackOSC (formerly Poseiosc) is a native-Swift successor to
[VisionOSC](https://github.com/LingDong-/VisionOSC) by LingDong-
(itself a successor to [PoseOSC](https://github.com/LingDong-/PoseOSC)) and
speaks **exactly the same OSC wire format**, so existing VisionOSC/PoseOSC
receivers (Processing, TouchDesigner, Max/MSP, openFrameworks…) work unchanged.

Nine apps plus open receiver examples for eight creative-coding environments:

- **TrackOSC** for iOS (iOS 18+, SwiftUI): live camera → Vision → OSC over UDP,
  with on-screen tracking overlays, per-detector toggles, front/back camera
  switch, portrait/landscape support with an orientation lock for mounted
  rigs, and Bonjour discovery of receivers.
- **TrackOSC Sender** (macOS 15+, SwiftUI): the same tracking pipeline running
  on a Mac camera – built-in, external webcam, or an iPhone via Continuity
  Camera – with a camera picker and a rig-rotation setting for cameras
  mounted sideways.
- **TrackOSC Receiver** (macOS 15+, SwiftUI): listens on UDP (default port
  9527), draws skeletons/landmarks/boxes with coordinate guides, switches to
  an orbitable 3D view for the 3D body poses, shows per-address message
  rates and a log, and advertises itself on the local network so senders
  can find it.
- **TrackOSC Recorder** (macOS 15+): records the stream to a
  [`.trackosc` file](Examples/RECORDING_FORMAT.md) – every datagram exactly
  as it arrived – and plays recordings back to any receiver at any speed,
  looping and scrubbing. Develop and demo everything else without a camera.
- **TrackOSC Speaker** (macOS 15+): reads the stream aloud with Apple's
  speech synthesis – "A person appeared. A hand appeared.", recognised text
  and codes, and a periodic summary of where everyone is – with every voice
  and every utterance option exposed.
- **TrackOSC Router** (macOS 15+): turns tracking events and values into
  **MIDI** notes and control changes, **Shortcuts**, **key presses** and
  **HTTP** requests, by rules you edit in the app – so a raised hand can
  start a song, a QR code can run an automation, and a nose can turn a knob.
- **TrackOSC Colours** (macOS 15+, Metal): gradients, colour fields and
  patterns driven by the stream – fourteen modes from glowing skeletons and
  Voronoi cells to heat maps and auroras, twelve palettes, nine presets,
  keyboard control, and a full-screen stage for walls and stages.
- **TrackOSC Particles** (macOS 15+, Metal): up to a hundred thousand
  physics particles driven by the stream – attraction, repulsion, orbits,
  sparks from fast joints, fire along the bones, ghosts of where people
  were, long exposures, flow fields, constellations, rain and snow that
  break on the body, a body made of dust, and fountains from the hands.
- **TrackOSC Text** (macOS 15+, Metal): kinetic typography from the text
  the sender reads, the codes it scans and your own words – letters that
  fall and get knocked about, words along skeletons and outlines, word
  clouds, orbits, scatter, a typewriter, a marquee, box labels and letter
  rain – in a choice of typefaces.
- **TrackOSC Synth** (macOS 15+, AVAudioEngine): a 303-and-808-flavoured
  synth and drum machine played by the stream – an acid bass with a ladder
  filter, eight analogue-model drums, a sixteen-step sequencer with eight
  patterns, swing and a conductor mode, and mappings from noses, wrists,
  hands, faces and presence to every knob and trigger, with MIDI out.
- **TrackOSC Costumes** (macOS 15+): dresses tracked bodies, faces and
  hands in SVG costumes – one file per costume with named layers
  (`bone:upperArm:left`, `head`, `face:mouth`, `hand:index`…) drawn in
  Illustrator, Inkscape, Figma or Affinity; three bundled, a folder of your
  own that reloads as you save, several people at once, mirroring when
  someone turns their back, and recording to .mp4. Whole limbs can be
  drawn as one piece that bends at the elbow or knee, characters made
  for Google's Pose Animator open unchanged, and hair, scarves, bobbles
  and loose props swing, spring and bounce.
- **TrackOSC 3D Costumes** (macOS 15+, RealityKit): dresses the 3D body
  pose in a rigged model on any humanoid skeleton (a VRM avatar, a glTF
  or GLB file, a Mixamo download as Collada, or USDZ), a folder of parts
  named per bone, or the built-in mannequin and blocks, with an orbit
  camera, a settling floor and several people at once.
- **[Receiver examples](Examples/README.md)** for Processing, Python, p5.js,
  TouchDesigner, Max/MSP, Pure Data, openFrameworks and SuperCollider: each
  is a complete, hackable receiver of every TrackOSC message – the same
  drawing (or a sonification) as the native receiver – so you can start
  making software on the platform you already use, without touching the
  Apple stack.

> **A note on the receiver examples.** Only the **Processing**, **Python**
> and **p5.js** examples have been run end-to-end by the maintainer; the
> TouchDesigner parser is unit-tested but its network recipe hasn't been
> built in TouchDesigner, and the **Max/MSP**, **Pure Data**,
> **openFrameworks** and **SuperCollider** examples were written from those
> platforms' documentation and checked mechanically (valid patch files,
> consistent wiring) but never opened in the tool itself, because none of
> them is installed on the development machine. Treat those as careful
> first drafts: they follow the same parsing pattern as the verified ones,
> but expect to fix small things. If you try one, please
> [open an issue or pull request](https://github.com/JGL/TrackOSC/issues)
> saying which version you used and what changed – that is the most useful
> contribution this repository can get right now. The per-platform status
> is tabulated in [`Examples/README.md`](Examples/README.md).

The Mac apps are downloadable, notarised builds; the iOS app is
[free on the App Store](https://apps.apple.com/app/trackosc/id6795593815)
(or built from source with your own developer account); the Processing
sketch just needs the free [Processing](https://processing.org) editor.

<p align="center">
  <img src="Images/screenshot-mac-sender.jpg" width="90%" alt="TrackOSC Sender on macOS tracking a person at 30 fps: body-pose skeleton in green, hand skeleton in orange, face bounding box, jawline contour and landmark points in blue, and the word on their cap read and boxed in yellow, with detector toggle chips and the destination address overlaid on the live camera view">
</p>
<p align="center"><em>The macOS sender tracking body, hand, face and text at 30 fps, streaming OSC to <code>10.65.64.62:9527</code>.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-receiver.png" width="90%" alt="TrackOSC Receiver on macOS drawing the received skeleton, hand, and face landmarks on a black canvas with coordinate guides, next to a panel of per-address message rates at 30 Hz, camera info, and a live message log">
</p>
<p align="center"><em>The macOS receiver drawing the same scene from the OSC stream alone – with per-address
message rates, camera info, and a live log.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-speaker.png" width="90%" alt="TrackOSC Speaker on macOS: the sentence being spoken, in large type with the current words highlighted, next to a panel of narration settings – which messages to narrate, the summary interval and detail level">
</p>
<p align="center"><em>TrackOSC Speaker reading the stream aloud: what is being said, large enough to read across a room, with the spoken words highlighted.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-router.png" width="90%" alt="TrackOSC Router on macOS: a grid of rule LEDs above an activity feed showing MIDI notes, control changes and HTTP requests firing, next to the rule list and the editor for one rule">
</p>
<p align="center"><em>TrackOSC Router turning appearances into MIDI notes, the nose position into a control change, recognised text into a log line and hand counts into HTTP requests.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-router-vtube.png" width="70%" alt="TrackOSC Router's VTube Studio tab: connected, with a table of TrackOSC parameters such as TrackOSCPresence and TrackOSCNoseX, each with a green dot and the value being sent, and an editor for the selected row with its source, ranges, smoothing and weight">
</p>
<p align="center"><em>TrackOSC Router's VTube Studio tab, streaming tracking values as custom parameters (here to the bundled stand-in, <code>vts-mock</code>).</em></p>

<p align="center">
  <img src="Images/screenshot-mac-recorder.png" width="90%" alt="TrackOSC Recorder on macOS playing a recording: a transport strip with play, stop, scrubber and time over the stage, next to the Record tab with its start button, record-on-launch option and folder choice">
</p>
<p align="center"><em>TrackOSC Recorder playing a .trackosc file back to the receiver on port 9527 while itself listening on 9528.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-colours.png" width="90%" alt="TrackOSC Colours on macOS: a glowing skeleton in the Body Hue mode fills the stage, next to the Look panel with the mode picker, three parameter sliders and a grid of twelve palettes">
</p>
<p align="center"><em>TrackOSC Colours in its Body Hue mode, with the mode, parameters and palette controls beside the stage.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-colours-modes.png" width="90%" alt="A contact sheet of the fourteen TrackOSC Colours modes rendered from the same synthetic figure: aurora, body hue, checkers, face mood, hand glow, heat map, joint stops, kaleido, memory wash, metaballs, palette sweep, rings, stripes and voronoi">
</p>
<p align="center"><em>All fourteen Colours modes from one synthetic figure (the app's own build check renders this).</em></p>

<p align="center">
  <img src="Images/screenshot-mac-particles-modes.png" width="90%" alt="A contact sheet of the twelve TrackOSC Particles modes rendered from the same synthetic figure: attract, constellation, flow field, ghost parade, hand fountains, long exposure, orbit, particle body, rain and snow, repel, skeleton fire and sparks">
</p>
<p align="center"><em>The twelve Particles modes (Sparks is empty here because the synthetic figure never moves fast).</em></p>

<p align="center">
  <img src="Images/screenshot-mac-text-modes.png" width="90%" alt="A contact sheet of the ten TrackOSC Text modes rendered from the same synthetic figure and two synthetic texts: along contour, along skeleton, box labels, letter rain, marquee, orbit, physics letters, scatter, typewriter and word cloud">
</p>
<p align="center"><em>The ten Text modes.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-synth.png" width="90%" alt="Four views of the TrackOSC Synth window with the synthetic figure on its black stage: the bass and mix knobs, the drum knobs, the sixteen-step sequencer grid, and the mapping table with live source readouts">
</p>
<p align="center"><em>TrackOSC Synth: bass and mix, drums, steps and mappings, with the step ring, level glow and drum flashes on the stage.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes.png" width="90%" alt="Three views of the TrackOSC Costumes window with the synthetic figure wearing the bundled robot, skeleton and Template costumes, with the library, the layer inspector and the display settings beside the stage">
</p>
<p align="center"><em>TrackOSC Costumes: the bundled robot, skeleton and Template on the same tracked figure.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes-bending.png" width="90%" alt="Three views of the TrackOSC Costumes window: the striped Noodle costume whose arms and legs bend as single pieces, the Pose Animator-format character Blob with its arms raised and its mouth open, and Blob again with the tracked skeleton and the derived face points drawn over it">
</p>
<p align="center"><em>Bending: Noodle's whole limbs, and Blob, a character in Pose Animator's format (right: with the skeleton and derived face points shown).</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes-physics.png" width="90%" alt="Three views of the TrackOSC Costumes window with the Bobble costume: plaits and a scarf swinging as the figure moves, a hat bobble, snow falling behind and a ball on the floor; the third view shows the body's collision shapes and the chains' points drawn over it">
</p>
<p align="center"><em>Physics: Bobble's plaits and scarf dangle, the hat's bobble springs, snow falls and a ball bounces (right: collision shapes and chain points shown with K).</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes-characters.png" width="90%" alt="The TrackOSC Costumes window with three tracked figures each wearing Doodle, a character made from a drawing: one with both arms straight up, one with arms by its sides, one with arms raised and legs apart; the inspector lists the parts of its mesh and the milliseconds spent bending and drawing it">
</p>
<p align="center"><em>Characters from drawings: three people wearing Doodle, an Animated Drawings character bent as one mesh.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes-maker.png" width="70%" alt="The New Character from Drawing window: the drawing with the figure lit up through its mask and sixteen labelled joint handles joined by bones, beside the four steps: the drawing, the mask, the joints and wearing it">
</p>
<p align="center"><em>New Character from Drawing: the mask lit up, the sixteen joints as handles, and the four steps.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes3d.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window with the test sender's walking 3D figure wearing the mannequin, the blocks and the rigged Blocky model on a floor grid, with the library, the display settings and the rig inspector beside the stage">
</p>
<p align="center"><em>TrackOSC 3D Costumes: the mannequin, the blocks and the rigged Blocky model on the same 3D pose.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes3d-rigs.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window with a block figure mid-turn: one rigged with Mixamo's joint names in an A-pose and centimetres, one with Blender Rigify's names and Z up, each with the Rig tab listing which joint was found for every bone and whether by name or by shape, and one mirrored with the Display tab open">
</p>
<p align="center"><em>Any humanoid rig: the same figure with Mixamo's names and with Rigify's, the Rig tab showing how each bone was found, and the stage mirrored.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes3d-avatars.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window: a small block figure with a hat, a ponytail and a drawn face loaded from a VRM file, with the Rig tab showing who made the model, its terms of use and its bones as the file lists them; the same figure loaded from a Collada file with Mixamo's joint names found by name and by shape; and three people each wearing it, with the Display tab open">
</p>
<p align="center"><em>Avatar formats: the example figure from a VRM file with its maker and terms of use, from a Collada file as Mixamo writes them, and worn by three people at once.</em></p>

<p align="center">
  <img src="Images/screenshot-ios-sender.jpg" width="28%" alt="TrackOSC on iPhone tracking a person's face and a peace-sign hand gesture, with face box, jawline contour and landmarks in blue, hand skeleton in orange, body pose in green, and the detector chips along the bottom">
  &nbsp;&nbsp;
  <img src="Images/screenshot-processing-receiver.png" width="44%" alt="The TrackOSC Processing receiver sketch drawing the received face landmarks, jawline contour, hand skeleton, body pose, and a recognised-text box on a black canvas with coordinate guides">
</p>
<p align="center"><em>Left: the iOS sender. Right: the open Processing (oscP5) receiver sketch drawing the
same wire format – no Apple stack required.</em></p>

## Quick start without building anything

All downloads are signed and notarised – no Gatekeeper hoops.

- **Mac receiver**: download `TrackOSCReceiver-<version>-macOS.zip` from the
  [Releases page](https://github.com/JGL/TrackOSC/releases), unzip, and open.
  Allow the **Local Network** prompt on first launch.
- **Mac sender**: download `TrackOSCSender-<version>-macOS.zip` from the same
  Releases page – the full tracking pipeline running on a Mac camera
  (built-in, external webcam, or your iPhone via Continuity Camera). Allow
  the **Camera** and **Local Network** prompts. Pick the camera, a rig
  rotation (for cameras mounted sideways), and the destination in its
  settings – receivers on the network appear automatically. To try
  everything on one Mac, run sender and receiver together and send to
  `127.0.0.1`.
- **Mac Recorder, Speaker, Router, Colours, Particles and Text**:
  `TrackOSC<Name>-<version>-macOS.zip` for each, from the same Releases page. Each listens on **9527** like the receiver, so
  a sender that already works with the receiver works with them unchanged;
  when 9527 is taken (say the receiver is running), the newcomer takes the
  next free port and tells you – see [Running several apps at once](#running-several-apps-at-once).
- **iPhone sender**: get [TrackOSC on the App Store](https://apps.apple.com/app/trackosc/id6795593815)
  (free, iOS 18+).
- **Receiver examples**: no Apple anything required – open the
  [Processing sketch](Examples/Processing/TrackOSCReceiver/TrackOSCReceiver.pde)
  in [Processing](https://processing.org) with the **oscP5** library, run
  the [Python](Examples/Python/) or [p5.js](Examples/p5js/) receiver, or
  pick TouchDesigner, Max/MSP, Pure Data, openFrameworks or SuperCollider
  from [`Examples/`](Examples/README.md). See
  [Receiver examples](#receiver-examples) for details.

Everything below is only needed if you want to build from source.

## Requirements (building from source)

- Xcode 16 or newer (with the iOS 18 and macOS 15 SDKs)
- A Mac running macOS 15 (Sequoia) or newer
- For the iOS sender: an iPhone running iOS 18 or newer
- An [Apple developer account](https://developer.apple.com) (the free tier works)
- Sender and receiver devices on the same Wi-Fi network (guest/hotel networks
  often block device-to-device traffic – see Troubleshooting)

All dependencies are Swift Packages resolved automatically by Xcode
([swift-osc](https://swiftpackageindex.com/orchetect/swift-osc) and the local
`PoseioscShared` package). Nothing else to install.

## Building the macOS receiver (and the Recorder, Speaker and Router)

1. Open `TrackOSC.xcodeproj` in Xcode.
2. Select the **TrackOSCReceiver** scheme, destination **My Mac** (the
   **TrackOSCRecorder**, **TrackOSCSpeaker** and **TrackOSCRouter** schemes
   build the other three the same way).
3. Signing: Xcode may ask you to pick a team – go to the target's
   **Signing & Capabilities** tab and select your team (personal is fine).
4. Run (⌘R).
5. First launch: macOS asks for **Local Network** permission – allow it, or
   the receiver can't be discovered (and on some setups can't receive at all).
   If the macOS firewall prompts about incoming connections, allow those too.

The toolbar shows the listening port (default **9527**) and the Bonjour name
it's advertising. You can change the port and press **Restart**.

## Building the macOS sender

Same as the receiver, with the **TrackOSCSenderMac** scheme. First launch
asks for **Camera** and **Local Network** permission – both are needed. In
its settings (gear icon): pick a camera (external webcams and iPhones via
Continuity Camera appear automatically), set **Rig rotation** if the camera
is mounted sideways, and choose a destination – discovered receivers are one
click. Send to `127.0.0.1` to feed a receiver on the same Mac.

## Building the iOS sender

1. In the same project, select the **TrackOSCSender** scheme and your iPhone
   as the destination (connect it by cable the first time).
2. In the **PoseioscSender** target's **Signing & Capabilities** tab, select
   your team. (Target and bundle-ID names keep the historical "Poseiosc" –
   bundle IDs are welded to App Store Connect and to users' granted
   permissions, so they deliberately never changed with the rename.) If
   you're building from source rather than installing from the App Store, also
   change the bundle identifier prefix `com.joelgethinlewis` to something of
   your own (e.g. `com.yourname.trackosc`) – either in Signing &
   Capabilities, or by editing `bundleIdPrefix` in `project.yml` and running
   `xcodegen generate`.
3. Run (⌘R). With a free developer account the app must be re-signed every
   7 days; paid accounts get a year.
4. On the iPhone, if the app won't launch: **Settings → General →
   VPN & Device Management** → trust your developer certificate.
5. First launch prompts: allow **Camera**, and allow **Local Network**
   (needed both for Bonjour discovery and for sending UDP to your Mac).
   If you decline Local Network by accident: Settings → Privacy & Security →
   Local Network → enable TrackOSC.

## Using it

1. Start the receiver on a Mac.
2. Start a sender (iPhone or Mac). In its settings (gear icon), the receiver
   should appear under **Discovered receivers** within a second or two – tap
   it. (Or type an IP and port manually – senders can also target
   TouchDesigner, Max/MSP, Processing, etc. on any port.)
3. Point the camera at a person: a skeleton appears on the sender's overlay
   and, live, on the receiver's canvas.
4. Toggle detectors with the chips along the bottom (2D Body / 3D Body /
   Hand / Face / Face Landmarks / Text / Animal / Animal Pose / Human /
   Barcode / Contours / Horizon / Rectangle – the row scrolls sideways on
   the iPhone). **Face** sends the box with head angles and the jawline;
   **Face Landmarks** sends the full 76-point constellation (eyes, pupils,
   brows, nose, lips, jaw) as `/faces/arr`, drawn feature by feature on
   both overlays. One Vision request serves both chips. More detectors = lower frame rate;
   2D Body + Hand + Face is the comfortable default. **3D Body** runs in its
   own lane at its own, lower rate so it never slows the other detectors;
   its rate is shown in Settings → Statistics. The status capsule shows
   destination, transmitted frame size, and processed fps.
5. Selfie-style previews are mirrored by default (like the Camera app) so
   they feel natural – but the OSC coordinates sent to receivers are
   **always unmirrored**, matching VisionOSC. Turn the mirror off in the
   sender's settings if you want the screen to match the receiver exactly.

### Camera orientation

Tracking quality is best when the declared orientation matches how the
camera is actually held, because Vision then analyses unrotated frames.

- **iPhone – Auto (default)**: follows the device as you rotate it between
  portrait and landscape; the transmitted frame dimensions swap accordingly
  (e.g. 720×1280 ↔ 1280×720).
- **iPhone – Portrait / Landscape Left / Landscape Right** (Settings →
  Camera): locks the assumed orientation. Use this when the phone is
  **mounted** – on a tripod, clamped sideways, or lying flat – because
  automatic detection fails when the phone is flat. If a locked landscape
  preview appears upside down, pick the other landscape option.
- **Mac – Rig rotation** (0°/90°/180°/270°): Mac cameras don't rotate on
  their own, so declare how the camera is physically mounted instead.

The current orientation and dimensions are always broadcast in the
`/camerainfo` OSC message and shown in the sender's status capsule and the
receiver's canvas.

### Testing without a camera

The shared package includes two CLI tools (run from `PoseioscShared/`):

```bash
swift run poseiosc-testsend 127.0.0.1 9527
```

sends synthetic animated frames of all fifteen message types – point it at
the receiver and you should see a stick figure facing the camera with a
face in the real 76-point layout on its head (blinking, brows moving,
mouth opening), a waving hand on its left wrist, a "HELLO" text box, a
"Cat" box, a 3D figure two metres from the camera (switch the receiver to
**3D**), a QR code, a quadruped skeleton, a human box, two drifting
outlines, a rocking horizon and a rectangle in perspective. Options:
`--landscape` sends landscape frames instead of portrait; `--lively` adds
head shakes, hops, arms going up and down and a slow turn on the spot
that crosses the shoulders (good for bending and physics); `--back`
stands the figure with its back to the camera; `--people N` sends N
figures side by side, each with its own face, in 2D and in 3D; `--turn`
turns the 3D
figure right round on the spot every eight seconds. Without Xcode,
`python3 Examples/Python/trackosc_testsend.py` sends a simpler version of
the scene (one figure, a ring for a face).

```bash
swift run poseiosc-testlisten 9527
```

is a headless decoder that prints one line per received message (quit the
receiver app first – only one process can bind the port).

With a real scene recorded once by **TrackOSC Recorder** (or
`Examples/Python/trackosc_record.py`), play it back to anything instead:

```bash
python3 Examples/Python/trackosc_play.py session.trackosc --loop
```

### Receiver examples

[`Examples/`](Examples/README.md) holds a complete receiver for every
TrackOSC message in eight environments – FLOSS starting points for modding
and tinkering with no Apple toolchain required. Each parses the twelve
messages up to v1.4 (the native, Processing, Python and p5.js receivers
also draw the three v1.6 ones), draws (or sonifies) them, and shows the same coordinate guides as
the native receiver; joint orders and edge lists are shared via
[`Examples/SKELETONS.md`](Examples/SKELETONS.md).

- **[Processing](Examples/Processing/)** (oscP5): the 2D reference sketch,
  plus a P3D sketch drawing the 3D body poses in real 3D.
- **[Python](Examples/Python/)** (python-osc + pygame): a parser package, a
  window, a headless printer, and a synthetic sender.
- **[p5.js](Examples/p5js/)**: a Node bridge (browsers can't receive UDP)
  and a sketch; the client works in any web page.
- **[TouchDesigner](Examples/TouchDesigner/)**: OSC In DAT callbacks that
  fill Table DATs, a Script SOP, and a network recipe.
- **[Max/MSP](Examples/Max/)**: a `[js]` parser, a drawing patch, and a
  sonification.
- **[Pure Data](Examples/PureData/)** (vanilla): parse and joint-picking
  abstractions plus a sonification demo.
- **[openFrameworks](Examples/openFrameworks/)** (ofxOsc): a reusable C++
  parser with 2D and 3D views.
- **[SuperCollider](Examples/SuperCollider/)**: OSCdefs, sonification, and a
  drawing window.

The Processing, Python and p5.js examples were run by the maintainer; the
others were written from their platforms' documentation and are waiting for
someone with that tool installed to confirm them – pull requests welcome.

### Running several apps at once

Every macOS app in this repository that receives OSC – Receiver, Recorder,
Speaker, Router – listens on **UDP 9527** by default, the port both senders
target, so any one of them works out of the box. Only one process can own a
port, so when 9527 is already taken the app that launches next **falls
forward** to 9528, 9529… and shows a banner naming the port it got (and
advertises itself on that port, so it still appears in the senders'
Discovered receivers list). A port you type in explicitly is never changed
behind your back.

To feed one stream to several apps on one Mac, **chain** them: in the app
that has 9527, open the Forward popover (the ↳ toolbar button) and forward
to `127.0.0.1:9528`; that app can forward on to 9529, and so on. Forwarding
re-sends every datagram unchanged, so nothing is lost or re-encoded. A
sender can equally be pointed straight at any of the ports.

### Full screen

The receiver-type apps are built to run in installations and on stage.
**Full Screen → Enter Full Screen** (⌘⇧F) fills the screen with the stage
alone – the visualiser, the spoken sentence, the rule LEDs – on a flat
background with no title bar, toolbar, controls or cursor. Esc brings
everything back; ⌘⇧H hides or shows the controls without leaving full
screen; the menu also offers *Always on Top* when windowed and *Start in
Full Screen* so a Mac that boots into the app shows nothing else, and a
`--fullscreen` launch argument does the same for one launch:

```bash
open -a "TrackOSC Receiver" --args --fullscreen
```

The **background colour** is the colour well in the toolbar: black by
default, but any colour, and it fills the whole window in full screen.

### Several senders at once

When more than one sender targets the same port – an iPhone and the
Recorder playing a file back, say – the **Senders** toolbar popover decides
who is heard. *Latest sender wins* (the default) gives the stream to
whichever host most recently **started** sending, so pressing Play in the
Recorder takes over from the phone, and the phone gets the stream back a
second after playback stops. *All senders* mixes everything as it arrives
(the pre-1.6 behaviour) and *Only one host* pins a single address; the
popover lists the hosts heard in the last minute and the status panel
counts what was ignored. Ignored datagrams are invisible to forwarding
and recording too.

### TrackOSC Recorder

<p align="center">
  <img src="Images/screenshot-mac-recorder.png" width="90%" alt="TrackOSC Recorder on macOS playing a recording: a transport strip with play, stop, scrubber and time over the stage, next to the Record tab with its start button, record-on-launch option and folder choice">
</p>
<p align="center"><em>TrackOSC Recorder playing a .trackosc file back to the receiver on port 9527 while itself listening on 9528.</em></p>

Records the incoming stream to a `.trackosc` file and plays one back to any
host and port. Recording is a tap on the raw datagrams, so the file holds
every message exactly as sent – including anything this version doesn't
decode – and playback reproduces the stream byte for byte at 0.25× to 4×,
looping, with a scrubber; after a seek the last `/camerainfo` is re-sent so
the receiver knows the frame size. Files go to `~/Downloads/TrackOSC
Recordings` or a folder you choose; **Record on launch** logs whole
sessions; a file double-clicked in the Finder opens and plays. The same
files are read and written by
[`trackosc_record.py` and `trackosc_play.py`](Examples/Python/) (standard
library only), and the format is documented in
[`Examples/RECORDING_FORMAT.md`](Examples/RECORDING_FORMAT.md). Record a
minute of a real scene once and every other app – and every receiver
example – can be developed on the train.

### TrackOSC Speaker

<p align="center">
  <img src="Images/screenshot-mac-speaker.png" width="90%" alt="TrackOSC Speaker on macOS: the sentence being spoken, in large type with the current words highlighted, next to a panel of narration settings – which messages to narrate, the summary interval and detail level">
</p>
<p align="center"><em>TrackOSC Speaker reading the stream aloud: what is being said, large enough to read across a room, with the spoken words highlighted.</em></p>

Narrates the stream with `AVSpeechSynthesizer`. Events are debounced so a
flickering detector doesn't produce a flickering commentary: a count has
to hold for 0.4 s to be believed and 0.8 s to be dropped. What gets said:
appearances, departures and count changes per message kind (tick the kinds
you want; body, human and 3D body all mean "a person", so tick one),
recognised text ("I can read: HELLO"), codes ("QR code: github.com, JGL,
TrackOSC" – URLs are read as words, not letters), animal names, and a
summary every *n* seconds at three levels of detail (counts; nose position
and raised hands; face direction, mouth open, distance and height from the
3D body). **Speech** exposes every utterance option – voice, rate within
the API's bounds, pitch 0.5–2×, volume, pauses before and after, the
assistive-technology preference, SSML – and how new sentences meet old
ones (latest wins, or a capped queue; interrupt immediately or at a word
boundary). **Voices** lists every voice installed on the Mac with
language, quality, gender and novelty/personal filters and a preview
button; more voices, including Enhanced and Premium ones, come from System
Settings → Accessibility → Spoken Content. **Transcript** shows what was
said and can append it to a text file.

### TrackOSC Router

<p align="center">
  <img src="Images/screenshot-mac-router.png" width="90%" alt="TrackOSC Router on macOS: a grid of rule LEDs above an activity feed showing MIDI notes, control changes and HTTP requests firing, next to the rule list and the editor for one rule">
</p>
<p align="center"><em>TrackOSC Router turning appearances into MIDI notes, the nose position into a control change, recognised text into a log line and hand counts into HTTP requests.</em></p>

Rules turn the stream into actions. A rule is a **trigger** – a message
kind appearing, leaving or changing count; a value rising above or falling
below a threshold (with hysteresis); a value entering or leaving a range; a
value mapped continuously from an input range to an output range at a
chosen rate; or text matching a pattern (equals, contains, regular
expression, with a cooldown) – over a **source** – counts, the nose or any
body or hand joint as a 0–1 fraction of the frame, raised hands, face
centre, width and angles, mouth openness, distance and height from the 3D
body, how the body leans, the slope of the shoulders, how open a hand is,
recognised text, code payloads, animal labels – and an **action**:

- **MIDI** note (with velocity and length) or control change, sent from a
  virtual MIDI source called *TrackOSC Router* that any DAW, synth or
  lighting desk can pick as an input, and optionally to a hardware
  destination too. A continuous rule drives the CC value or note velocity.
- **Shortcut**: runs a Shortcut by name, with `{value}`, `{text}` or
  `{rule}` as its input. macOS asks once for permission to control
  Shortcuts Events; if that is refused, the `shortcuts://` URL scheme is
  used instead.
- **Key press**: any key with modifiers, sent to the frontmost app – for
  remote clickers, games, video players. Needs Accessibility access
  (the Outputs tab requests it).
- **HTTP** GET or POST with templated URL and body – lights, OBS,
  Home Assistant, your own server.
- **VTube Studio parameter**: sets one of VTube Studio's tracking
  parameters (see below) for a second and a half when the rule fires, or
  to the mapped value while a continuous rule runs.
- **Log only**, for checking a trigger before wiring it up.

The stage shows an LED per rule and the activity feed; **Dry run** logs
what would happen without sending; **Sources** shows every value live;
rules save as JSON in Application Support and can be imported, exported
and started from eleven presets. The rules file is read rule by rule: one
that this version cannot read (written by a newer version, say) is left
out and the file as it was is kept beside it as `rules.json.bak`.

**VTube Studio.** The Router can drive a Live2D avatar in
[VTube Studio](https://denchisoft.com) through its plugin API, so a
TrackOSC sender (an iPhone across the room, say) becomes a tracker for
it. TrackOSC does not load Live2D models itself (Live2D's licence does not
allow that here); VTube Studio does, and the Router feeds it. In VTube
Studio switch on **Start API** in the general settings (port 8001); in the
Router's **VTube Studio** tab switch on **Connect to VTube Studio** and
allow “TrackOSC Router” when VTube Studio asks. The tab is a table of
mappings, each reading one source and writing one tracking parameter
about thirty times a second, with the value going out shown beside it.
The standard twenty-one rows write custom parameters the Router creates:
`TrackOSCPresence`, `TrackOSCNoseX` and `Y`, `TrackOSCFaceX`, `Y` and
`Size`, `TrackOSCFaceYaw`, `Pitch` and `Roll`, `TrackOSCMouthOpen`,
`TrackOSCLeftWristX`/`Y` and `TrackOSCRightWristX`/`Y`,
`TrackOSCLeftHandUp` and `RightHandUp`, `TrackOSCHand1Open` and
`Hand2Open`, `TrackOSCBodyLean`, `TrackOSCShoulderTilt` and
`TrackOSCDistance`. In VTube Studio, open a model's settings and choose
any of them as the **input** of a Live2D parameter: `TrackOSCFaceYaw` for
the head turning, `TrackOSCMouthOpen` for the mouth, and so on. Each row
has a source, an input range, an output range, smoothing, a weight (less
than 1 mixes with VTube Studio's own face tracking) and whether it swaps
with **Mirror**; a row can instead write one of VTube Studio's own
parameters, chosen from the list VTube Studio reports, which takes that
parameter over while values arrive. When the tracking stops, the Router
stops sending and the avatar returns to rest within a second. Permission
is asked for only when you switch Connect on or press **Authorise**: a
refusal, or revoking the plugin in VTube Studio, leaves it waiting rather
than asking again, and it reconnects by itself when VTube Studio is
restarted. To try it without VTube Studio, `cd VTubeCore && swift run
vts-mock --port 8011` is a stand-in that prints what it receives (set the
tab's port to match).

<p align="center">
  <img src="Images/screenshot-mac-router-vtube.png" width="70%" alt="TrackOSC Router's VTube Studio tab: connected, with a table of TrackOSC parameters such as TrackOSCPresence and TrackOSCNoseX, each with a green dot and the value being sent, and an editor for the selected row with its source, ranges, smoothing and weight">
</p>
<p align="center"><em>TrackOSC Router's VTube Studio tab, streaming tracking values as custom parameters (here to the bundled stand-in, <code>vts-mock</code>).</em></p>

### TrackOSC Colours

<p align="center">
  <img src="Images/screenshot-mac-colours.png" width="90%" alt="TrackOSC Colours on macOS: a glowing skeleton in the Body Hue mode fills the stage, next to the Look panel with the mode picker, three parameter sliders and a grid of twelve palettes">
</p>
<p align="center"><em>TrackOSC Colours in its Body Hue mode, with the mode, parameters and palette controls beside the stage.</em></p>

Colour driven by people. Every frame the receiver's latest messages become
a *tracking scene* – people with stable identities and smoothed joints in
0–1 coordinates (mirrored, like a selfie, by default), their hands and
faces, recognised text, and two moods, presence and activity – and a Metal
shader paints the whole screen from it. Fourteen modes: **Body Hue**
(glowing skeletons, a colour per person), **Hand Glow**, **Joint Stops**
(every joint a colour stop of one smooth field), **Voronoi People**,
**Metaballs**, **Rings**, **Stripes** (turning with the shoulders),
**Checkers** (warped by whoever stands in it), **Memory Wash** and **Heat
Map** (which remember where people were), **Kaleido Body**, **Aurora**,
**Face Mood** (colour follows the gaze and the mouth) and **Palette
Sweep**. Each has three parameters; twelve palettes are built in and any
can be edited; nine preset slots save mode, parameters and palette
together. When nobody has been tracked for a while a synthetic figure
wanders through so the wall never goes dead (Display → Attract after).

<p align="center">
  <img src="Images/screenshot-mac-colours-modes.png" width="90%" alt="A contact sheet of the fourteen TrackOSC Colours modes rendered from the same synthetic figure: aurora, body hue, checkers, face mood, hand glow, heat map, joint stops, kaleido, memory wash, metaballs, palette sweep, rings, stripes and voronoi">
</p>
<p align="center"><em>All fourteen Colours modes from one synthetic figure (the app's own build check renders this).</em></p>

Every mode uses whatever is arriving: cats and dogs from **Animal Pose**
are tracked and drawn exactly like people (their own colours); with Hand
and Face Landmarks on, hand skeletons and a face ring join the body in
the drawing modes, hand
joints and face centres become extra stops, seeds, warps and heat sources
in the field modes, and mouth openness and hand openness push the aurora,
stripes and metaballs about. A person's head is drawn from their face
landmarks when those arrive, otherwise as a circle.

**Recording**: the Record button (or the V key) writes the rendered
output – not a screen grab – to an H.264 `.mp4` in Downloads at the
window's resolution and 60 fps, ready to post; a portrait window gives a
portrait video. Keys on the stage: ←/→ mode, Space randomise, R reset,
1–9 load a preset (⇧1–9 saves), S screenshot, V record, H hide the
controls, F full screen. Frames are fitted (letterboxed) into the window by default; the
modes still fill the screen, only the people's positions are mapped into
the frame area. Adding a mode is one fragment function in
`Colours/Shaders/ColoursModes.metal` and one catalogue entry in
`Colours/ColoursModes.swift`; the app's `--snapshot-dir <folder>`
argument renders every mode to a PNG without a window, which is how the
contact sheet above was made:

```bash
open -a "TrackOSC Colours" --args --snapshot-dir ~/Downloads/colours-check
```

### TrackOSC Particles

<p align="center">
  <img src="Images/screenshot-mac-particles-modes.png" width="90%" alt="A contact sheet of the twelve TrackOSC Particles modes rendered from the same synthetic figure: attract, constellation, flow field, ghost parade, hand fountains, long exposure, orbit, particle body, rain and snow, repel, skeleton fire and sparks">
</p>
<p align="center"><em>The twelve Particles modes (Sparks is empty here because the synthetic figure never moves fast).</em></p>

The same tracking scene, drawn as particles simulated on the CPU and
rendered as additive sprites over a fading background (the *Trails*
parameter is how much of the last frame survives). Twelve modes: **Attract**
(every particle races for the nearest joint), **Repel** (a field parts
around the body), **Orbit** (moons around each person), **Sparks** (fast
joints throw sparks that fall), **Skeleton Fire** (bones burn), **Ghost
Parade** (where each person was, half a second ago and before), **Long
Exposure** (joints leave light that lingers), **Flow Field** (a current that
moving joints stir), **Constellation** (stars, and the lines that make a
figure of them), **Rain / Snow** (drops that break on the body), **Particle
Body** (the body made of dust) and **Hand Fountains**. Each mode has a
particle count (up to 100,000), size, speed, trails and one parameter of
its own; palettes, presets, keys, recording and the `--snapshot-dir` check
are the same as Colours. Cats, dogs, hands and faces take part everywhere.

### TrackOSC Text

<p align="center">
  <img src="Images/screenshot-mac-text-modes.png" width="90%" alt="A contact sheet of the ten TrackOSC Text modes rendered from the same synthetic figure and two synthetic texts: along contour, along skeleton, box labels, letter rain, marquee, orbit, physics letters, scatter, typewriter and word cloud">
</p>
<p align="center"><em>The ten Text modes.</em></p>

Kinetic typography. The words come from three places: text the sender
reads (`/texts/arr`), codes it scans (`/barcodes/arr`), both kept for half a
minute after they were last seen, and your own words typed into the Words
box (one or more per line). Letters are sprites from a glyph atlas built
from the chosen typeface, so they move at the display rate and record like
everything else. Ten modes: **Physics Letters** (fall, pile up, get knocked
about by the body), **Along Skeleton** (words run along arms, spine and
legs), **Along Contour** (words trace `/contours/arr` outlines, or a jaw,
or the body's outline), **Word Cloud**, **Orbit** (letters circle every
joint), **Scatter** (a resting sentence that fast movements scatter),
**Typewriter** (recognised text typed out where it was read), **Marquee**
(words scroll past at the height of each head), **Box Labels** (text and
codes where they were seen) and **Letter Rain**. However many words there
are, they repeat to fill whatever they run along; heads are the face
landmarks when they arrive and a circle otherwise, and cats and dogs get
words along their spines, legs, ears and tails, marquee rows and outlines
just like people.

### TrackOSC Synth

<p align="center">
  <img src="Images/screenshot-mac-synth.png" width="90%" alt="Four views of the TrackOSC Synth window with the synthetic figure on its black stage: the bass and mix knobs, the drum knobs, the sixteen-step sequencer grid, and the mapping table with live source readouts">
</p>
<p align="center"><em>TrackOSC Synth: bass and mix, drums, steps and mappings, with the step ring, level glow and drum flashes on the stage.</em></p>

A synth and drum machine in the spirit of the Roland 303, 606 and 808,
played by whoever the sender is tracking. The **bass** is a saw or pulse
through a four-pole ladder filter with envelope modulation, accent, slide
and overdrive; the **drums** are analogue models (a swept sine kick, a
two-tone snare with filtered noise, hats from six square waves at the 808's
ratios, two toms, a clap of noise bursts and a cowbell), each with tune,
decay, tone and level. The **Steps** tab is a sixteen-step sequencer: a bass
row (click to gate a step, drag for the note, ⌥-click for accent, ⇧-click
for slide) and a row per drum (click cycles off, on, accent), eight
patterns, tempo, swing, randomise and clear. **Conductor** mode stops the
clock and lets a gesture advance the steps instead. The **Mapping** tab
connects tracking to the instrument: continuous sources (nose across and
down, wrist heights, movement speed, hand openness and spread, hands apart,
3D body height and distance, face yaw, roll and pitch, mouth openness,
number of people, presence, activity) drive any knob, the tempo, the mix or
a MIDI CC through an input range, an output range, a curve, smoothing and
invert, and event sources (a hand raised, a hit, hands together, mouth
opened, a code changing, a person entering or leaving, every beat) fire
drums, bass notes, MIDI notes, pattern changes, step toggles, the conductor
step or play/stop. Three presets to start from: **Acid theremin** (nose
sweeps the filter, wrists set resonance and decay), **Drum conductor**
(hits advance the steps, hands play clap and cowbell) and **Two-hand
filter** (hands apart opens the filter, hand openness sets resonance).
Presets hold the whole instrument, patterns and mappings, and can be
saved, imported and exported as JSON. Everything the synth plays also goes
out of a virtual MIDI source called "TrackOSC Synth" (bass on channel 1,
drums on channel 10 as General MIDI notes, optional clock and start/stop)
and, if you choose one, to a MIDI destination. The stage is black with the
sixteen steps as a ring of lights, the level as a glow, drum hits as
flashes and the tracked figure faintly behind; the audio keeps running with
the controls hidden and in full screen. The DSP lives in the `SynthCore`
package (`cd SynthCore && swift test` renders it offline: no NaNs, filter
stability at full resonance, PolyBLEP aliasing, sequencer timing).

### TrackOSC Costumes

<p align="center">
  <img src="Images/screenshot-mac-costumes.png" width="90%" alt="Three views of the TrackOSC Costumes window with the synthetic figure wearing the bundled robot, skeleton and Template costumes, with the library, the layer inspector and the display settings beside the stage">
</p>
<p align="center"><em>TrackOSC Costumes: the bundled robot, skeleton and Template on the same tracked figure.</em></p>

Cut-out puppetry: a costume is one SVG file whose layers are named after
the parts they dress, and the app places each layer on the tracked person
at the display rate. Bones (`bone:torso`, `bone:upperArm:left`,
`bone:shin:right`, …) map the layer's art axis (a `pivot` line you draw,
or the shape's midline) onto the live joint pair, scaling uniformly, only
along the bone (`.stretch`) or not at all (`.fixed`); `head` spans the
ears; `face:` parts sit on the Face Landmarks clusters (the mouth opens
with the lips) and ride on the head when landmarks are not arriving;
`hand:` parts follow the Hands detector's fingers, per finger or per
phalanx, and sit at the body's wrist without it. When someone turns their
back the shoulders cross and every layer without `.noflip` is mirrored;
`.front` and `.back` layers show only one way round. Parts whose joints
vanish fade out and hold their last place. Layer names are read from
Inkscape labels, Figma and Illustrator ids (with Illustrator's `_x3A_`
escapes undone) and Affinity's `serif:id`; the parser handles paths with
arcs, transforms, `<style>` classes, `style=""` and presentation
attributes, and lists what it skipped (gradients, clones, clip paths,
text, images) in the **Layers** tab. Three costumes are bundled
(**robot**, **skeleton** and an annotated **Template** to copy from), and
**Choose Folder…** points the app at a folder of your own that reloads
whenever a file is saved, so a drawing app can stay open beside the
stage. With several people tracked, everyone wears the same costume or
each new arrival gets the next one in the library. **V** records the
stage to an .mp4 in Downloads, **M** mirrors, **K** shows the tracked
skeleton, **[** and **]** change costume. The parser and rig are the
`CostumeCore` package (`cd CostumeCore && swift test` runs fixtures in
the shapes each drawing app exports); the recipe for each app is in
`Costumes/Resources/Costumes/README.md`.

**Bending.** A whole limb can be one layer: `bone:arm:left` runs shoulder
→ elbow → wrist and `bone:leg:right` runs hip → knee → ankle, and the art
bends at the joint instead of being two rigid pieces. A three-point
`pivot` line (root, joint, tip) says where the joint is in the drawing;
without one it is the middle of the layer. Everything in the layer bends
with it (stripes curve round an elbow), art drawn past the tip (a hand, a
shoe) rides on the end without stretching, and the joint is rounded so
the width holds through a right angle. `.stretch`, `.fixed`, `.noflip`,
`.front` and `.back` work as on rigid layers. The bundled **noodle** shows
it. (`bone:arm` and `bone:leg` were undocumented aliases of the upper arm
and thigh before v1.10.)

<p align="center">
  <img src="Images/screenshot-mac-costumes-bending.png" width="90%" alt="Three views of the TrackOSC Costumes window: the striped Noodle costume whose arms and legs bend as single pieces, the Pose Animator-format character Blob with its arms raised and its mouth open, and Blob again with the tracked skeleton and the derived face points drawn over it">
</p>
<p align="center"><em>Bending: Noodle's whole limbs, and Blob, a character in Pose Animator's format (right: with the skeleton and derived face points shown).</em></p>

**Physics.** Add `.dangle` to a layer's name and it hangs from the first
point of its `pivot` line and swings: `head.dangle` for hair, a plait or
an earring, `bone:torso.dangle` for a scarf or a tail. It rides on the
plain layer of the same name (so it is drawn in place on the head or
torso art), keeps its shape near the root and flops towards the tip, and
is pushed aside by the wearer's arms and legs. `.spring` is for things
that stay attached but lag, overshoot and settle, such as a hat's bobble
or a belly; with a two-point pivot (where it is fixed, then its middle)
it swings about the fixed end. `.attach` just rides, with no movement of
its own. `prop:<name>` is a loose object that falls where it was drawn,
bounces off everyone's limbs and the stage edges and rolls; `.rain` makes
it fall from the top again and again (`.count16` flakes), `.behind` draws
it behind people. Whole numbers in a name tune one part as a percentage
of the sliders: `.stiff40`, `.damp150`, `.gravity50`, `.bounce90`, and
`.nodes8` sets a chain's points. The **Display** tab has the sliders
(gravity, stiffness, damping, bounce), switches for collisions and the
stage edges, and **Drop Props Again** (**P**); **K** also shows the
body's collision shapes and each chain's points. It runs at a fixed 120
steps a second whatever the frame rate, so it behaves the same on any
Mac and in recordings. One limit: a cape on a chain swings and is pushed
by arms, but does not drape like cloth. The bundled **bobble** shows all
of it.

<p align="center">
  <img src="Images/screenshot-mac-costumes-physics.png" width="90%" alt="Three views of the TrackOSC Costumes window with the Bobble costume: plaits and a scarf swinging as the figure moves, a hat bobble, snow falling behind and a ball on the floor; the third view shows the body's collision shapes and the chains' points drawn over it">
</p>
<p align="center"><em>Physics: Bobble's plaits and scarf dangle, the hat's bobble springs, snow falls and a ball bounces (right: collision shapes and chain points shown with K).</em></p>

**Pose Animator characters.** SVGs made for Google's
[Pose Animator](https://github.com/yemount/pose-animator) open unchanged:
a `skeleton` group of named joint circles and an `illustration` group of
paths. Every point of every path (curve handles too) follows the bones of
the nearest bone group with inverse-square weights, as in their code, so
the whole drawing bends; sub-groups with their own keypoints ride on
secondary bones. The body's twelve joints are the ones TrackOSC already
sends; the face's named points are derived from Apple Vision's 76
landmarks (Pose Animator used MediaPipe's 468), and without Face Landmarks
the face rides on the ear line. Paths whose bones are unseen fade out,
so a webcam that sees only the upper body shows only that. With Mirror on
the character is drawn as its mirror image, following you like a mirror.
Press **K** to see the tracked skeleton and the derived face points (the
wearer's left red, right blue, the first point of each feature ringed).
The bundled **blob** is an original character in this format, written by
`cd CostumeCore && swift run costume-examples <folder>`; their repository
has the skeleton template and their own samples.

**Characters from drawings.** A character can also be a drawing: a
photograph of a figure on paper, cut out and bent as one piece. The app
opens folders in the layout of Meta's
[Animated Drawings](https://github.com/facebookresearch/AnimatedDrawings)
(`texture.png`, the drawing; `mask.png`, white where the character is;
`char_cfg.yaml`, sixteen joints), so a character made with their tools or
their web demo works here, and one made here works there. Choose a folder
that holds such folders (their `examples/characters`, say) and each
appears in the library beside your SVGs. **New Character from Drawing…**
(**⌘N**) makes one: open, paste or drop a picture; the app finds the
figure (the picture's own transparency, the subject lifting that Photos
uses, or the lines on the paper, with a sensitivity slider), you touch
the mask up with a brush if it needs it, drag the sixteen joints to
where they belong (they are guessed first, from Vision's body pose when
it sees one and from the mask's shape otherwise), press **Try It On** to
wear it on the stage unsaved, and **Save**. It is kept under **Made
here** (right-click to edit, reveal, export a copy or move to the Trash)
or written into your own folder. A drawing keeps its own proportions and
takes only the directions of your limbs (**Display → Limb lengths** can
stretch it to yours instead); it is never mirrored, since a drawing has
one face: whichever of your arms is on its left side of the screen moves
its left arm, so it works facing the camera, facing away and with Mirror
on or off. The drawing is a mesh of about a thousand points, each
following the nearest bones by distance measured inside the drawing, so
one leg does not drag the other; the GPU draws it. The bundled **Doodle**
is an original example, written by `cd CostumeCore && swift run
costume-examples --character <folder>`. What it does not do: the face
does not move (the head turns as a whole), and there are no dangling
parts on a drawing.

<p align="center">
  <img src="Images/screenshot-mac-costumes-characters.png" width="90%" alt="The TrackOSC Costumes window with three tracked figures each wearing Doodle, a character made from a drawing: one with both arms straight up, one with arms by its sides, one with arms raised and legs apart; the inspector lists the parts of its mesh and the milliseconds spent bending and drawing it">
</p>
<p align="center"><em>Characters from drawings: three people wearing Doodle, an Animated Drawings character bent as one mesh.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes-maker.png" width="70%" alt="The New Character from Drawing window: the drawing with the figure lit up through its mask and sixteen labelled joint handles joined by bones, beside the four steps: the drawing, the mask, the joints and wearing it">
</p>
<p align="center"><em>New Character from Drawing: the mask lit up, the sixteen joints as handles, and the four steps.</em></p>

### TrackOSC 3D Costumes

<p align="center">
  <img src="Images/screenshot-mac-costumes3d.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window with the test sender's walking 3D figure wearing the mannequin, the blocks and the rigged Blocky model on a floor grid, with the library, the display settings and the rig inspector beside the stage">
</p>
<p align="center"><em>TrackOSC 3D Costumes: the mannequin, the blocks and the rigged Blocky model on the same 3D pose.</em></p>

The 3D sibling of Costumes, for `/poses3d/arr` (turn on **3D Body** on
the sender). Three ways to dress the pose. A **rigged model** on **any
humanoid skeleton**, in the formats avatars come in: **VRM** (`.vrm`, 0.x
and 1.0, as VRoid Studio writes them), **glTF** (`.glb`, or `.gltf` with
its files beside it, from Blender and most web tools, and what Ready
Player Me avatars were),
**Collada** (`.dae`: a Mixamo download unzipped into a folder works as it
comes, textures and all) and **USD** (`.usdz`, `.usd`, `.usda`, `.usdc`,
`.reality`). FBX is the one that cannot be read; from Mixamo choose
Collada, or convert with Reality Converter or Blender. A VRM lists its
own bones; for the rest the app works out which joint is which bone from
the joints' names and the skeleton's shape, so a Mixamo character, an
Unreal mannequin, a Blender Rigify rig, a VRoid avatar or Apple's own
motion-capture rig works with no renaming. Limbs, hands and the head are found by name (`LeftForeArm`,
`lowerarm_l`, `forearm.L`, `J_Bip_L_LowerArm`, `left_forearm_joint`,
`Left Elbow` …); the trunk by shape: the hips are the joint above both
legs, the spine runs up to the joint both arms hang from, however many
joints that is, and the neck from there to the head. The **Rig** tab shows
which joint was taken for each bone and how it was found, with a menu per
bone to choose another, **Swap left and right** for a model built the
other way round, and what is missing; choices are kept in a small file
beside the model (`<model file>.trackosc.json`). The rest pose can be a
T-pose or an A-pose, the bones' own axes can lie any way, and the file
can be in metres or centimetres, Y up or Z up. TrackOSC then poses the
hips, spine, neck, head, arms, legs and feet by forward kinematics: the
trunk takes a whole frame at each end (the spine with the hip line below,
with the shoulder line above) blended along the spine, so yaw and twist
follow; each limb bone is carried by its parent and swung onto the live
direction, and a bent elbow or knee sets the upper bone's twist; the model
keeps its own bone lengths, is scaled to the person's height, and only
the hips translate. Every mesh in the file is driven (hair, clothes and
eyes are often separate meshes, and a hat with no skin rides on its
node). glTF, VRM and Collada files are read by TrackOSC itself (the
`AvatarCore` package; Collada through SceneKit) and built into one
skinned RealityKit mesh: scaled or turned parent nodes, centimetres, Z up
and a model that faces backwards (VRM 0.x) all come out upright and the
right size. Ordinary materials are lit by the stage; a VRM's toon
material (MToon) is drawn as flat colour, as most VRM models are meant to
look, or lit like the others with **Display › Light toon models (VRM)
like the others**; cut-outs, see-through and two-sided parts are kept. A
VRM also says who made it and on what terms, and the Rig tab shows that
under **About this model** (shown, not enforced). Not read: Draco and
meshopt compressed meshes and KTX2 pictures; the Rig tab says what was
left out. Fingers, the face and hair do not move yet. A **folder of
parts** needs
no rigging: one model per bone named `torso`, `head`, `forearm-left`,
`shin-right` and so on, each laid along its bone by its longest axis and
scaled to the bone's length. And the built-in **Mannequin** (capsules)
and **Blocks** show something the moment 3D poses arrive. Two examples
are bundled, both made by code so that nobody's artwork is borrowed:
`Springy.vrm`, a small VRM figure with a ponytail, a drawn face, a cape
and a hat (`cd AvatarCore && swift run avatar-example --format
vrm1|vrm0|glb|dae out` writes it in each format, `--armature` under a
centimetre, Z-up node as files converted from FBX often are), and
`Blocky.usda`, a hand-written USD model readable in a text editor;
`cd Costume3DCore && swift run costume3d-blocky --scheme mixamo --pose a
--axes y --units cm out.usda` writes the same figure as other tools would
have rigged it (schemes `apple`, `mixamo`, `unreal`, `rigify`, `vroid`;
`--pose t|a`; `--axes x|y|random`; `--units m|cm`; `--up y|z`), for
trying a convention without anyone's artwork. The stage is the Receiver's
3D stage: metres, a floor that settles under the lowest ankle, an axis
gnomon and camera marker at the origin, drag to orbit and pinch to zoom;
several people each get a costume, the same or cycling through the
library, keep it when the sender lists them in another order, and fade
when they leave. The rig maths is the `Costume3DCore` package and the
file reading the `AvatarCore` package (`swift test` in each). The models
README is in
`Costumes3D/Resources/README.md`.

<p align="center">
  <img src="Images/screenshot-mac-costumes3d-rigs.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window with a block figure mid-turn: one rigged with Mixamo's joint names in an A-pose and centimetres, one with Blender Rigify's names and Z up, each with the Rig tab listing which joint was found for every bone and whether by name or by shape, and one mirrored with the Display tab open">
</p>
<p align="center"><em>Any humanoid rig: the same figure with Mixamo's names and with Rigify's, the Rig tab showing how each bone was found, and the stage mirrored.</em></p>

<p align="center">
  <img src="Images/screenshot-mac-costumes3d-avatars.png" width="90%" alt="Three views of the TrackOSC 3D Costumes window: a small block figure with a hat, a ponytail and a drawn face loaded from a VRM file, with the Rig tab showing who made the model, its terms of use and its bones as the file lists them; the same figure loaded from a Collada file with Mixamo's joint names found by name and by shape; and three people each wearing it, with the Display tab open">
</p>
<p align="center"><em>Avatar formats: the example figure from a VRM file with its maker and terms of use, from a Collada file as Mixamo writes them, and worn by three people at once.</em></p>

### Hiding the video

Both senders have a **Hide video preview** option (the eye button on the
main screen, or the toggle in Settings): the camera and OSC output keep
running, but the screen shows only the tracking overlay on black – useful
on stage or in installations where the raw camera feed shouldn't be visible.

## Distributing the iOS sender via TestFlight

If you have a **paid** Apple Developer Program membership, you can put the
sender on TestFlight so testers (e.g. students) install it from a link –
no Xcode needed on their side.

One-time setup:

1. Sign in at [App Store Connect](https://appstoreconnect.apple.com) →
   **Apps → ＋ → New App**: platform iOS, a name (e.g. "TrackOSC"), your
   bundle ID (register it under **Certificates, IDs & Profiles** or let
   Xcode's signing pane register it first), any SKU string.
2. In Xcode, select the **TrackOSCSender** scheme with your team set.

Per release:

1. Bump `CURRENT_PROJECT_VERSION` in `project.yml` (every upload needs a
   higher build number) and run `xcodegen generate` – or edit the build
   number in Xcode's target General tab.
2. Select destination **Any iOS Device (arm64)** → **Product → Archive**.
3. In the Organizer window: **Distribute App → TestFlight & App Store →
   Upload** (accept the defaults).
4. In App Store Connect → your app → **TestFlight** tab: wait a few minutes
   for processing, then either
   - add **Internal Testers** (up to 100 App Store Connect users – instant), or
   - create an **External** group and enable a **public link** (up to 10,000
     testers – ideal for a class; the first build needs a one-off Beta App
     Review, usually a day or two).
5. Testers install the **TestFlight** app from the App Store and open your
   public link on the iPhone. Builds expire after 90 days – upload a new one
   before term ends!

The project already sets `ITSAppUsesNonExemptEncryption` to false (the app
contains no custom cryptography), so uploads skip the export-compliance
question.

## Releasing the macOS apps (maintainers)

`Scripts/release.sh` archives **every** macOS app (receiver, sender,
recorder, speaker, router), signs them with your Developer ID, submits them
all for notarisation in one batch, staples them, and publishes the zips as
one GitHub Release – so end users can download and double-click with no
Gatekeeper friction.

One-time setup:

1. A **Developer ID Application** certificate: Xcode → Settings → Accounts →
   your team → Manage Certificates → ＋.
2. Notary credentials in your keychain (use an
   [app-specific password](https://appleid.apple.com)):

```bash
xcrun notarytool store-credentials poseiosc-notary --apple-id you@example.com --team-id YOURTEAMID --password your-app-specific-password
```

3. The [GitHub CLI](https://cli.github.com) authenticated (`gh auth login`).

Then, per release – bump `MARKETING_VERSION` in `project.yml`, run
`xcodegen generate`, commit, and:

```bash
POSEIOSC_TEAM_ID=YOURTEAMID Scripts/release.sh
```

Add `--dry-run` to build/notarise without publishing, `--only A,B` to
release only some schemes, and `--skip-notarize` for a local signing test.
App icons are rendered from `Design/render_icons.swift` by
`Scripts/make_appicons.sh`, which writes each Mac app's Icon Composer
document (`<app folder>/AppIcon.icon`: a gradient fill under one
full-bleed layer). macOS draws the icon's shape itself, so every icon is
full size; Xcode makes the fallback icon for macOS 15 from the same
document.

## Coordinate system

Everything on the wire uses one convention – the same one VisionOSC uses:

```
(0,0) ──────────► x                width
  │  ┌───────────────────────────────┐
  │  │                               │
  ▼  │        pixels, y down         │ height
  y  │                               │
     └───────────────────────────(w,h)
```

- **Pixels**, not normalised: divide by the frame width/height from the
  message header (or `/camerainfo`) to normalise.
- **Origin top-left, y grows downward** (screen convention, not math
  convention).
- **Never mirrored.** The selfie-mirror option only flips the phone's
  *display*; wire coordinates are always the unmirrored scene.
- **Dimensions follow orientation**: portrait sends 720×1280, landscape
  1280×720. Listen to `/camerainfo` and your mapping code needs no
  special-casing:

```java
// Processing: map a TrackOSC point into your sketch window
float sx = x / frameW * width;   // frameW/frameH from the message header
float sy = y / frameH * height;
```

(For a full working example – parsing, skeletons, coordinate guides – see
[`Examples/Processing/TrackOSCReceiver`](Examples/Processing/TrackOSCReceiver/TrackOSCReceiver.pde).)

- A keypoint that wasn't detected arrives as `x=0, y=frameHeight,
  confidence=0` – always filter on `confidence == 0`.

## OSC wire format

Byte-compatible with VisionOSC. All messages are sent unbundled over UDP, one
per enabled detector per processed frame, **including when nothing is
detected** (header-only). Coordinates are as described above.

**`/camerainfo`** (TrackOSC addition; VisionOSC receivers ignore it) –
sent with every processed frame:

| # | Type | Value |
|---|------|-------|
| 0 | int32 | frame width in pixels |
| 1 | int32 | frame height in pixels |
| 2 | int32 | orientation: 0 = landscape, 90 = portrait, 180 = landscape flipped, 270 = portrait upside-down |
| 3 | int32 | camera facing: 0 = back, 1 = front |

Every message begins with the same header:

| # | Type | Value |
|---|------|-------|
| 0 | int32 | frame width (oriented pixels, e.g. 720) |
| 1 | int32 | frame height (e.g. 1280) |
| 2 | int32 | number of detections `n` (capped at 32) |

Then, per detection:

**`/poses/arr`** – `float` confidence, then 17 joints × (`float` x, `float` y,
`float` confidence). Joint order (PoseNet order): nose, leftEye, rightEye,
leftEar, rightEar, leftShoulder, rightShoulder, leftElbow, rightElbow,
leftWrist, rightWrist, leftHip, rightHip, leftKnee, rightKnee, leftAnkle,
rightAnkle.

**`/hands/arr`** – `float` confidence, then 21 joints × (x, y, confidence).
Order: wrist; thumb CMC, MP, IP, tip; index MCP, PIP, DIP, tip; middle …;
ring …; pinky … .

**`/faces/arr`** – `float` confidence, then 76 landmark points ×
(x, y, precisionEstimate), in Vision's constellation order.

**`/texts/arr`** – `float` confidence, `float` left, `float` top,
`float` width, `float` height, `string` recognised text.

**`/animals/arr`** – `float` confidence, `float` left, `float` top,
`float` width, `float` height, `string` label (`"Cat"` or `"Dog"`).

A joint/point that wasn't detected is sent as `x=0, y=frameHeight,
confidence=0` (VisionOSC's convention) – filter on `confidence == 0`.

### Face boundary messages (TrackOSC addition, v1.3)

VisionOSC's `/faces/arr` carries only the 76 landmark points – no face
boundary. TrackOSC adds two messages (VisionOSC receivers ignore them; the
five messages above are untouched). Both start with the standard
width/height/n header, and both list the **same faces in the same order**,
so index i in one matches index i in the other. (`/faces/arr` applies a
stricter landmark check and can, in rare cases, contain fewer faces – don't
assume its indices line up with these.)

**`/faces/box`** – per face, 8 floats (fixed stride: face *i* starts at
argument `3 + i×8`):

| Type | Value |
|------|-------|
| float | confidence |
| float × 4 | bounding box: left, top, width, height (pixels, origin top-left) |
| float × 3 | head rotation: roll, yaw, pitch in **degrees** (0 when unavailable) |

**`/faces/contour`** – per face: `float` confidence, `int32 m` (contour
point count), then m × (`float` x, `float` y). The contour is the jawline –
an **open** polyline from ear to chin to ear; don't close it. `m` varies by
OS version (typically 17) and is 0 when Vision reports no contour for that
face – always loop on `m`, never hardcode it.

### 3D body, barcode, animal-pose and human messages (TrackOSC addition, v1.4)

Four more additive messages, each behind its own detector chip. VisionOSC
receivers ignore them; the messages above are untouched. All start with the
standard width/height/n header, and every coordinate that is a pixel uses
the same convention as everything else (oriented frame, origin top-left,
never mirrored).

**`/poses3d/arr`** – per pose (fixed stride: pose *i* starts at argument
`3 + i×87`; joint *j* of pose *i* at `3 + i×87 + 2 + j×5`):

| Type | Value |
|------|-------|
| float | confidence |
| float | estimated body height in **metres** |
| 17 × (float x, float y, float z, float px, float py) | per joint: position in **metres** in Vision's camera-relative space, then the same joint projected into the frame in **pixels** |

Joint order (Vision's 3D skeleton, root first – *not* the PoseNet order of
`/poses/arr`): root, spine, centerShoulder, centerHead, topHead,
leftShoulder, leftElbow, leftWrist, rightShoulder, rightElbow, rightWrist,
leftHip, leftKnee, leftAnkle, rightHip, rightKnee, rightAnkle. All 17 joints
are always present – there is no missing-joint sentinel. The metric space is
right-handed with the camera at the origin, x to the right and y up; z runs
along the camera's axis (the receiver's 3D view and the Processing 3D
sketch each have a single sign constant should your device report it the
other way). The pixel projections let 2D-only receivers draw the 3D
skeleton without any projection maths. On iPhone the heights are measured
using the camera's intrinsics; on a Mac they are estimated from a reference
height. `/poses3d/arr` is sent at the 3D detector's own rate, typically
lower than the other messages.

**`/barcodes/arr`** – per code: `float` confidence, `float` left, top,
width, height (axis-aligned box), then 4 × (`float` x, `float` y) – the
corners of the code in **its own orientation**, top-left, top-right,
bottom-right, bottom-left (draw them as a closed quadrilateral) – then
`string` symbology (`QR`, `EAN13`, `Code128`, `DataMatrix`, `Aztec`,
`PDF417`, `MicroQR`, …) and `string` payload (empty when none).

**`/animalposes/arr`** – per animal: `float` confidence, then 25 joints ×
(`float` x, `float` y, `float` confidence), same conventions as
`/poses/arr` including the missing-joint sentinel. Joint order: nose,
leftEye, rightEye, leftEarTop, leftEarMiddle, leftEarBottom, rightEarTop,
rightEarMiddle, rightEarBottom, neck, leftFrontElbow, leftFrontKnee,
leftFrontPaw, rightFrontElbow, rightFrontKnee, rightFrontPaw,
leftBackElbow, leftBackKnee, leftBackPaw, rightBackElbow, rightBackKnee,
rightBackPaw, tailTop, tailMiddle, tailBottom.

**`/humans/arr`** – per person: `float` confidence, `float` left, top,
width, height. A whole-body box with no skeleton – cheap, and it counts
people at distances where pose estimation gives up.

Edge lists for drawing all four skeletons, and the colours the apps use,
are in [`Examples/SKELETONS.md`](Examples/SKELETONS.md).

### Contour, horizon and rectangle messages (TrackOSC addition, v1.6)

Three more additive messages behind three chips at the end of the row,
from Vision's `DetectContoursRequest`, `DetectHorizonRequest` and
`DetectRectanglesRequest`. Same header, same pixel conventions.

**`/contours/arr`** – per contour: `float` confidence, `int32` m, then m ×
(`float` x, `float` y): a **closed** outline (draw it with the last point
joined back to the first – unlike `/faces/contour`, which is open). Vision
returns every edge it finds, nested holes included, walked outline-first;
the sender simplifies each outline and caps a message at 64 contours and
4,000 points so it fits one datagram. Detection runs on a 512-pixel copy of
the frame, dark shapes on a light background.

**`/horizon`** – n is 0 or 1; when 1: `float` confidence, `float` angle in
degrees, then `float` x1, y1, x2, y2 – the horizon as a line through the
frame's centre from the left edge to the right edge. A positive angle
raises the right-hand end (one constant in the sender,
`horizonPositiveRaisesRight`, should a device say otherwise). Point the
camera at a real horizon or a tabletop edge to see it.

**`/rectangles/arr`** – per rectangle: `float` confidence, `float` left,
top, width, height, then 4 × (`float` x, `float` y) corners in the
rectangle's own orientation (top-left, top-right, bottom-right,
bottom-left), exactly like a barcode without the strings. Up to 16 per
frame, at least a tenth of the frame in size, confidence 0.5 or better –
screens, sheets of paper, picture frames, doors.

## Project layout

```
project.yml            XcodeGen spec (source of truth for the Xcode project)
TrackOSC.xcodeproj     Generated project (committed; users just open it)
PoseioscShared/        Swift package: wire format codec, models, skeleton
                       edge lists, coordinate mapping, CLI test tools, tests
SenderCore/            Platform-neutral sender pipeline shared by both
                       senders (Vision processing, OSC, Bonjour, overlay)
Sender/                iOS sender app shell (camera, rotation, UI)
SenderMac/             macOS sender app shell (camera picker, rig rotation)
ReceiverCore/          Shared by every receiver-type macOS app: UDP listener,
                       decoding, forwarding, port fall-forward, Bonjour, settings,
                       full screen, window shell, presence/metrics analysis,
                       tracking scene (person tracker, history, attract figure),
                       the RealityKit 3D stage (floor, gnomon, orbit camera)
Receiver/              macOS receiver (2D + 3D visualisers, log)
Recorder/              macOS recorder/player (.trackosc files)
Speaker/               macOS speaker (narration engine, AVSpeech, voice catalogue)
Router/                macOS router (rules, MIDI/Shortcuts/keys/HTTP actions, VTube Studio
                       output: mapping table, connection, tab)
VTubeCore/             Swift package: VTube Studio plugin API messages, WebSocket client,
                       session (permission, reconnecting, custom parameters), send
                       scheduler, a mock VTube Studio (`vts-mock`) and tests against it
VisualCore/            Shared by the visual apps: Metal canvas and renderer (shader
                       modes plus a sprite/line layer and glyph atlas), recorder,
                       palettes, parameters, presets, inspector UI
Colours/               macOS colours app (fourteen shader modes)
Particles/             macOS particles app (CPU simulation, twelve behaviours)
Text/                  macOS kinetic text app (word pool, letter system, ten behaviours)
SynthCore/             Swift package: DSP (PolyBLEP oscillators, ladder and state-variable
                       filters, envelopes), 303 bass and 808 drum voices, lock-free
                       parameter bank and event queues, audio graph and AVAudioEngine
                       host, step sequencer, mapping logic, MIDI words, presets, tests
Synth/                 macOS synth app (knobs, drums, sequencer grid, mapping table, MIDI out)
CostumeCore/           Swift package: SVG-subset parser (XMLParser, path grammar, transforms,
                       CSS classes), layer-name grammar, 2D rig (bones, head, face, hands,
                       mirroring, fades), bone skinning (whole limbs that bend), Pose
                       Animator characters, physics (dangling chains, springs, body
                       colliders, loose props), Animated Drawings characters (YAML
                       reader, folders, mesh, in-mask skin weights, Metal rasteriser,
                       mask and joint guessing), CoreGraphics renderer, fixture tests
Costumes/              macOS costumes app (library with folder bookmarks and hot reload,
                       Canvas stage, mp4 recorder, character maker window, bundled
                       costumes, a bundled character and recipe README)
Costume3DCore/         Swift package: reading joint names and finding a humanoid's bones in
                       any skeleton, rest-pose analysis, the solver that poses it from 17
                       joints, Apple's 91-joint rig table, parts maths, USDA writer,
                       example rigs in other tools' conventions, tests
AvatarCore/            Swift package: GLB container, glTF document and accessors, VRM 0.x
                       and 1.0 (bones, expressions, spring bones, terms of use), baking
                       a file's nodes, skins and meshes into one rigid skeleton, a GLB
                       and Collada writer for the example figure, tests
Costumes3D/            macOS 3D costumes app (RealityKit stage shared with the Receiver,
                       rigged/avatar/parts/primitive costume entities, avatar meshes and
                       materials, Collada loader, library, Blocky.usda, Springy.vrm)
Examples/              Receiver examples: Processing, Python, p5.js, TouchDesigner,
                       Max/MSP, Pure Data, openFrameworks, SuperCollider – see
                       Examples/README.md; Examples/SKELETONS.md is the shared
                       joint-order/edge-list reference; Examples/RECORDING_FORMAT.md
                       specifies .trackosc files
Design/                App icon renderer
Scripts/               Notarised-release tooling
PROMPTS_AND_DECISIONS.md   Running record of prompts and design decisions
```

Contributing: source files added/removed? Run `brew install xcodegen` once,
then `xcodegen generate` and commit both `project.yml` and the regenerated
project. Wire-format changes must keep the golden-bytes test in
`PoseioscShared/Tests` green – that test *is* the VisionOSC compatibility
contract. Run tests with `cd PoseioscShared && swift test`. House style: en dashes (U+2013), never em dashes (U+2014), in code, comments and prose alike; `Scripts/release.sh` refuses to release while any tracked file contains one.

## Troubleshooting

- **Receiver never appears in a sender's list** – both devices on the same Wi-Fi?
  Many guest/campus/hotel networks enable *client isolation*, which blocks
  device-to-device traffic entirely; use a private network or a personal
  hotspot. Check Local Network permission on **both** devices, and that the
  Mac's firewall allowed TrackOSC Receiver. Verify the Mac is advertising:
  `dns-sd -B _osc._udp local.`
- **Discovered receiver won't resolve** – enter the Mac's IP manually
  (System Settings → Wi-Fi → Details → IP address).
- **Data sends but nothing draws** – confirm the port matches the receiver
  toolbar; check the receiver's total-message counter is climbing.
- **Overlay/receiver skeleton is rotated or flipped** – the sender assumes a
  portrait phone; keep the phone upright. (If it's still wrong on your device,
  please open an issue naming the iPhone model.)
- **Low frame rate** – disable Text/Animal (they're the slow ones), good
  lighting helps every detector.
- **Port 9527 already in use** – Protokol, OSC DataMonitor, or another
  receiver may be bound to it; only one process can listen per port.

## Related projects

Two other free tools turn cameras into OSC-speaking people sensors for
creative coding; each covers ground TrackOSC doesn't, and vice versa.

- **[openTSPS](https://github.com/labatrockwell/openTSPS)** – the "Toolkit
  for Sensing People in Spaces" from the LAB at Rockwell Group. A desktop
  openFrameworks/OpenCV app that runs blob and person tracking on webcams,
  **Kinect and other depth sensors**, or video files, and broadcasts the
  results as OSC, TUIO, TCP, or JSON over WebSockets. The classic choice
  for overhead or depth-camera installations that need presence, position
  and size of people rather than skeletons; it is in maintenance mode
  (built on openFrameworks 0.8), but still works and is well documented.
- **[tramontanaCV](https://tramontana.xyz)** – by Pierluigi Dalla Rosa,
  part of the Tramontana platform for prototyping interactive spaces with
  phones. An iOS app that uses the phone as a sensor, running **blob
  detection or face tracking** on its camera and sending the results over
  Wi-Fi to Processing (and, through Tramontana's libraries, to p5.js,
  JavaScript and openFrameworks). The closest precedent for TrackOSC's
  phone-as-tracker idea, with a lighter, blob-oriented output.

TrackOSC's niche next to them: Apple Vision's richer detectors – full body
skeletons in 2D and 3D, hand and face landmarks, animal skeletons, text
and barcodes – from any iPhone or Mac camera, speaking the VisionOSC wire
format so existing receivers keep working. If you need depth-camera
tracking of a whole room, reach for openTSPS; if you need the simplest
possible blob-from-a-phone, tramontanaCV; if you need skeletons and
landmarks, TrackOSC.

## Lineage & licence

Inspired by [VisionOSC](https://github.com/LingDong-/VisionOSC) and
[PoseOSC](https://github.com/LingDong-/PoseOSC) by LingDong-, which grew out
of [ofxFaceTracker](https://github.com/kylemcdonald/ofxFaceTracker) by Kyle
McDonald. OSC via [swift-osc](https://github.com/orchetect/swift-osc) by
Steffan Andrews.

MIT – see [LICENSE](LICENSE).

## Thanks

TrackOSC exists because [Golan Levin](https://flong.com) suggested building
it in the first place – a native, freely available successor to VisionOSC
that students could point at any receiver – and then test-drove every
release, sending the feedback that shaped the face boundary messages, the
Processing example, the screenshots, and the receiver examples for other
platforms. Thank you, Golan.
