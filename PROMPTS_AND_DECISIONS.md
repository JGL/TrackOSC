# Poseiosc – Prompts and Decisions

A running record of the prompts that drove this project and the technical
decisions made along the way, as requested in the original brief.

## Original prompt (2026-07-28)

> This is a project inspired by: https://github.com/LingDong-/VisionOSC which
> was inspired by: https://github.com/LingDong-/PoseOSC which was inspired by
> https://github.com/kylemcdonald/ofxFaceTracker/releases. I'd like you to make
> a new iOS app that uses SwiftUI for the interface, the Vision framework
> (https://developer.apple.com/documentation/vision) for computer vision and
> https://github.com/orchetect/swift-osc as the OSC library. As well as an iOS
> "sender" app, I'd also like you to build a macOS "receiver" app, so that
> users can download and build the app for their iPhone but then show that is
> working on a macOS device on the same wifi network. I'd like you to make sure
> to record all prompts and decisions in a Markdown file, as well as updating
> README.md to make it easy for users to set up on their own iPhone/macOS
> systems. The plan isn't to release on the iOS and macOS app stores as yet,
> just to begin with users that have their own developer.apple.com licenses,
> building on their own machines. I'd like you to copy the formating of OSC
> messages from the https://github.com/LingDong-/VisionOSC project, as well as
> its functionality - tracking body poses, face poses, hand poses, animal poses
> and text. I think the best idea is to start with a plan.

Follow-up instruction: all external libraries must be consumed as Swift
Packages via Swift Package Manager (as listed on Swift Package Index), never
vendored or manually downloaded.

## Decisions made with the user (planning phase)

1. **Vision API generation: the new Swift-only API (iOS 18+ / macOS 15+).**
   The modern async/await Vision API (`DetectHumanBodyPoseRequest` etc.) was
   chosen over the legacy `VNRequest` API that VisionOSC itself uses. Cleaner
   Swift 6 code; iOS 18 adoption is high. Trade-off: older iPhones can't run it.

2. **Discovery: Bonjour + manual fallback.** The macOS receiver advertises
   `_osc._udp` via Bonjour; the iOS app lists discovered receivers and also
   accepts a manually typed host/port (which lets it target TouchDesigner,
   Max/MSP, Processing, etc. directly).

3. **Receiver UI: visualizer + message log.** The macOS app draws received
   skeletons/landmarks/boxes on a canvas scaled from the transmitted frame
   dimensions, plus per-address message rates and a sampled log.

## Wire format decisions (VisionOSC byte-compatibility)

The OSC format was reverse-engineered from the VisionOSC source
(`src/ofApp.cpp`, `src/constants.h`, `src/*.mm`), not its README (which omits
the leading slash on addresses; the code is authoritative).

- Addresses: `/poses/arr`, `/hands/arr`, `/faces/arr`, `/texts/arr`,
  `/animals/arr`. Messages are unbundled, sent per enabled detector per
  processed frame – including when zero detections (header-only message).
- Every message starts `int32 width, int32 height, int32 count`, followed per
  detection by the payloads documented in README.md.
- **Coordinates are pixels, origin top-left** (`y = (1 − visionY) × height`),
  unmirrored. Vision's normalized bottom-left coordinates are converted in
  `PoseioscShared/Sources/PoseioscShared/CoordinateMapper.swift`.
- **Body joint order is PoseNet order** (nose, eyes, ears, shoulders, elbows,
  wrists, hips, knees, ankles – left before right), NOT the order Vision
  returns. Hand order is wrist, then thumb→pinky, 4 joints per finger
  (Apple's "little" finger = VisionOSC's "pinky").
- **Face**: 76 landmark points in Vision's own constellation order. Vision
  provides them normalized to the face bounding box, so they are double-mapped
  into image pixels exactly as VisionOSC does. The per-point third value is
  the precision estimate (not confidence), falling back to the observation
  confidence if Vision omits estimates.
- **Missing joints** are sent as `(0, frameHeight, 0)` – the exact values
  VisionOSC emits (vision-space origin run through the y-flip). Consumers
  filter on `confidence == 0`.
- **Animals** uses `RecognizeAnimalsRequest` (bounding box + "Cat"/"Dog"
  label), matching VisionOSC's animal *detection* – not animal body pose.
- **OSC types are strictly int32/float32/string**, pinned by a golden-bytes
  unit test that asserts the raw packet encoding (type tags, big-endian
  layout) so drift from VisionOSC compatibility fails CI-style.
- VisionOSC bugs deliberately **not** replicated: its detection counter wraps
  to 0 at exactly 32 bodies/hands (`n_det = (n_det+1) % MAX_DET`), and its
  face/text/animal arrays are unbounded. Poseiosc caps all detection lists at
  32 cleanly.

## Architecture decisions

- **One Xcode project, two app targets, one shared local Swift package.**
  `PoseioscShared` holds the wire format (models, codec, skeleton edge lists,
  coordinate mapping) so the sender's encoder and receiver's decoder cannot
  drift apart, plus two CLI tools (`poseiosc-testsend`, `poseiosc-testlisten`)
  that allow full end-to-end testing without an iPhone.
- **XcodeGen generates the project.** `project.yml` is the source of truth;
  the generated `Poseiosc.xcodeproj` is committed so end users only need
  Xcode. Contributors adding files run `xcodegen generate`.
- **Dependencies via SPM only**: [swift-osc](https://swiftpackageindex.com/orchetect/swift-osc)
  `from: 3.1.0` (which pulls swift-osc-core and the SwiftNIO-based
  swift-osc-io-nio). No vendored code.
- **Signing**: `CODE_SIGN_STYLE = Automatic` with an intentionally empty
  `DEVELOPMENT_TEAM` – each user selects their own team in Xcode.

### iOS sender pipeline

- `AVCaptureVideoDataOutput` at 720p, `alwaysDiscardsLateVideoFrames`, buffers
  delivered sensor-native (no pixel rotation). Vision is told the buffer
  orientation instead: `.right` for **both** cameras in the portrait-locked
  UI. (Initially the front camera was assumed to need `.left`; on-device
  testing 2026-07-28 showed all front-camera detections rotated 180°, so both
  sensors are mounted identically and `.right` is correct everywhere.)
  Transmitted frame dimensions are the *oriented* dims (e.g. 720×1280).
- The sender defaults to the **front (selfie) camera** on first launch –
  pointing the phone at yourself is the natural first test.
- **Selfie-mirror option** (user request after on-device testing, default ON):
  in front-camera mode the preview is flipped with a display transform and the
  overlay flips its own x-coordinates (keeping label text readable), so the
  screen feels like a mirror. Strictly display-only – OSC output remains
  unmirrored regardless of the toggle (Settings → Preview).
- **Frame policy: latest-frame-wins.** One Vision batch in flight; newer
  frames overwrite a single pending slot (`FrameConveyor`). Latency stays
  bounded when all five detectors run.
- **Detectors run concurrently per frame** (async let inside
  `VisionProcessor`); each request's OSC message is sent as soon as that
  request completes, matching VisionOSC's per-request cadence.
- **Front camera preview and data are unmirrored** (preview mirroring
  disabled) so preview, overlay, and OSC coordinates all agree with
  VisionOSC's unmirrored convention. The selfie preview therefore looks
  "un-selfie-like" – deliberate. Implementation note (found on device
  2026-07-28): the preview layer's connection doesn't exist until the session
  has inputs and is recreated – with mirroring re-enabled by default – on
  every camera switch, so disabling mirroring from the SwiftUI view was
  ineffective. `CameraManager` owns the preview layer and re-disables
  mirroring inside every session reconfiguration instead.
- **Text recognition uses `.fast`** level, prioritizing frame rate, matching
  VisionOSC's philosophy (its text detector ran ~10 fps).
- The new Vision API has **no constellation setting** for face landmarks
  (revision 3 always yields 76 points) – discovered at build time; the
  request is used as-is and the mapper asserts the 76-point count.
- Default detector toggles: body/hand/face ON, text/animal OFF (running all
  five at once costs frame rate, as VisionOSC's README also notes).

### macOS receiver

- SwiftOSC's `OSCUDPServer` owns the UDP socket (default port 9527 –
  VisionOSC's default). Bonjour advertising therefore uses the **`dnssd` C API
  (`DNSServiceRegister`)**, which registers the mDNS record without needing to
  own the socket. `NetService` would work but is deprecated; an `NWListener`
  can't bind the same port.
- Receiver is sandboxed with `network.server` + `network.client` entitlements.
- The OSC handler can fire hundreds of times per second, so decoded frames are
  accumulated behind a lock and the SwiftUI model pulls snapshots at 30 Hz;
  the log samples at most one entry per address per 250 ms.
- Frames older than 0.5 s are dropped from the canvas (sender stopped or
  detector toggled off).

## Networking fixes from on-device testing (2026-07-28)

- Bonjour tap-to-select reported "could not resolve" even though the
  advertisement was correct (`dns-sd -L` showed `MB-C4654-2.local.:9527`).
  Two bugs in the sender's resolver: (1) after a successful resolve it
  cancelled the throwaway connection, and the resulting `.cancelled` state
  fired the completion a second time with `nil`, surfacing the error UI;
  (2) no result pinning to IPv4 – the receiver's OSC server binds IPv4-only
  (SwiftOSC default), so an IPv6/link-local resolution would silently fail.
  Rewritten as a one-shot async resolve with a 4-second timeout and forced
  IPv4.

## App icons (2026-07-28)

- Both icons show a waving pose-skeleton (green joints/limbs, echoing the
  overlay colors) emitting cyan signal arcs from the raised hand – pose
  tracking + OSC broadcast in one image. iOS gets the full-bleed square;
  macOS gets the same art inside the traditional margin + squircle + shadow.
- Icons are rendered programmatically with CoreGraphics –
  `Design/render_icons.swift` regenerates both 1024px masters
  (`swift Design/render_icons.swift <outputDir>`), and `sips` downscales the
  macOS size set. No binary-only design sources.

## v1.1 – Beta feedback round from Golan Levin (2026-07-29)

Golan's TestFlight feedback (paraphrased): (1) wants a software option to
declare the expected camera orientation – trackers do much better without a
90° rotation to compensate – and the OSC should communicate orientation and
dimensions; (2) uses LingDong-'s Processing receiver because he has no Xcode
toolchain, suggested forking it; (3) general coordinate friction (orientation,
the mirror option, unknown dimensions – he reported a puzzling "2436×1126").

Decisions (with Joel):

- **Orientation**: auto-rotating UI via `AVCaptureDevice.RotationCoordinator`
  plus a manual lock (Portrait/Landscape Left/Landscape Right) in Settings.
  The lock exists because gravity-based auto-detection fails when the phone
  is mounted flat – precisely the installation rig case. Locked mode also
  drives the preview rotation, so a mounted phone previews upright.
  Angle → Vision mapping extends the verified portrait case (90° = .right;
  0 = .up, 180 = .down, 270 = .left) – to be confirmed on device.
- **`/camerainfo` message** (additive; VisionOSC receivers ignore unknown
  addresses): `int32 width, height, orientationDegrees (0/90/180/270),
  facing (0 back / 1 front)`, sent every processed frame. Pinned by its own
  golden-bytes test. The five VisionOSC messages are untouched.
- **Distribution**: rather than forking the Processing receiver, the macOS
  receiver is distributed as a **signed + notarized** zip on GitHub Releases
  (`Scripts/release-receiver.sh`: archive → Developer ID export → notarytool
  → staple → `gh release create`). Notarization chosen over unsigned-zip +
  quarantine-removal instructions: zero Gatekeeper friction for students.
  Local script now; a GitHub Actions workflow (needs cert + ASC API key as
  repo secrets) can come later.
- **Coordinate friction**: README gains a coordinate-system section with
  diagram and Processing snippet; the receiver canvas draws origin/axes/dims/
  orientation; the sender status capsule shows the transmitted dims. A
  normalized-coordinates mode was considered and **rejected** (diverges from
  VisionOSC's format).
- Golan's "2436×1126" doesn't match any capture format we request (720p);
  with dims now visible on sender, receiver, and wire, he can re-check –
  if a device really reports it, investigate session-preset fallback then.
- Versions bumped to 1.1.0 (build 2), now shared project-wide settings.

### v1.1 on-device fix round (2026-07-29)

Joel's first device test: portrait-locked selfie showed the overlay (and the
receiver's skeleton) rotated 90°, with the status capsule reading 1280×720 –
i.e. the lock never reached the capture pipeline; Vision analyzed frames as
landscape while the preview correctly displayed portrait. The lock value had
flowed through cached state + KVO callbacks, where a race could leave the
default landscape angle in place. Fixes:

- The orientation lock is now read **directly in the frame callback** – with
  a lock set, no callback ordering can produce a wrong angle.
- Auto mode caches `videoRotationAngleForHorizonLevelCapture` (not the
  *preview* angle, which can differ for the front camera) via KVO; the
  rotation coordinator is created on the main thread (it observes a CALayer).
- When the camera orientation is locked, the **interface orientation is
  locked to match** (UIApplicationDelegate mask + `requestGeometryUpdate`),
  so the UI can't rotate out from under a locked capture configuration.
- Settings → Statistics now shows the live transmitted frame description
  ("720×1280 · 90° portrait") for at-a-glance diagnosis.

### v1.1 second fix round (2026-07-29)

Joel's retest (screenshots): still 1280×720 landscape in upright portrait
with the system rotation lock on; the in-app orientation picker reportedly
wouldn't change; Mac receiver confirmed landscape data. Simulator
reproduction showed the picker working in the current build, pointing at the
rotation coordinator as the remaining fault: its gravity-fed angles can sit
at 0° (notably with the system rotation lock suppressing orientation
events).

**Decision: drop `AVCaptureDevice.RotationCoordinator` entirely.** Auto mode
now derives the angle from the **interface orientation** (read from the
window scene on every root-view size change): portrait 90°, landscapeRight
0°, landscapeLeft 180°, upside-down 270°. The same value drives the preview
connection rotation and the per-frame Vision interpretation, so what is on
screen and what is sent cannot disagree by construction. With the system
rotation lock on, the UI stays portrait and so does the data – the correct
outcome. Flat-mounted rigs use the manual lock as designed. Settings →
Statistics gained an "App version" row (e.g. "1.1.0 (3)") to make
which-binary-is-this unambiguous during test rounds; build bumped to 3.

### v1.1 third fix round (2026-07-29)

Joel's retest with build 3: data pipeline fully correct (720×1280 portrait
everywhere, receiver perfect, overlay registered) but the sender's *video*
displayed rotated 90° – the explicit `videoRotationAngle` write on the
preview connection did not take effect on device, despite carrying the
correct value.

**Decision: never touch the preview connection's rotation.** Its default
renders upright portrait – verified across every build since v1.0. For
non-portrait orientations the preview is counter-rotated in SwiftUI view
space instead (`rotationEffect` + swapped framing so aspect-fill still covers
the screen); in portrait this applies no transform at all, i.e. exactly the
historically-verified path. Build bumped to 4.

### v1.1 fourth fix round (2026-07-29)

Build 4 on device: portrait fully correct (video, overlay, receiver, mirror
toggle behavior all verified by Joel). Both landscape directions showed video
and overlay consistent with each other but 180° from reality – the tell that
the pipeline was self-consistent and only the interface→angle mapping had
the two landscape cases swapped (Apple's device vs interface landscape
naming crosses over: a device rotated anticlockwise reports interface
.landscapeRight). Fixed: .landscapeRight → 180°, .landscapeLeft → 0°.
Build 5.

## v1.2 – macOS sender app (2026-07-30)

Joel's request after v1.1.0 shipped: a macOS version of the sender, notarized
like the receiver and downloadable from GitHub Releases. Decisions:

- **Shared `SenderCore/`**: the entire detection pipeline (FrameConveyor,
  VisionProcessor, ObservationMapping, OSCSenderService, BonjourBrowser,
  OverlayView, DetectorChip, VisionAngle helpers) was already
  platform-neutral and moved verbatim out of `Sender/`; both sender targets
  compile it directly. The iOS app is unchanged by construction.
- **Mac camera model**: no auto-orientation (Mac interfaces don't rotate) –
  instead a **rig rotation** setting (0/90/180/270°, default 0°) for cameras
  mounted sideways, plus a **camera picker** covering built-in, external
  webcams, and iPhone Continuity Camera, persisted by device uniqueID.
  `/camerainfo` reports facing=front (webcams face the user).
- Preview uses the same view-space counter-rotation pattern as iOS (base
  angle 0 instead of 90); wire data remains unmirrored with a display-only
  mirror toggle.
- Sandboxed with camera + network-client entitlements; hardened runtime.
- Icon: same skeleton artwork on a plum background (receiver stays blue) so
  the two Dock icons are distinguishable; `Design/render_icons.swift` renders
  all three variants.
- **Release**: `Scripts/release.sh` replaces `release-receiver.sh` – builds,
  notarizes, staples, and publishes BOTH mac apps as one GitHub release
  (v1.2.0, builds bumped to 6).

### v1.2 fix round + rename to TrackOSC (2026-07-30)

From Joel's mac-to-mac testing:

- **Mac sender sent nothing** (receiver total 0): the sandbox blocks
  *binding* the UDP socket the OSC client sends from unless the app has the
  `network.server` entitlement – `network.client` alone silently kills
  sending. Added to the mac sender's entitlements.
- **Face landmarks were systematically distorted on every platform.** Two
  wrong attempts before the right answer: (1) the original code hand-rolled
  the legacy bbox double-mapping – slightly off; (2) an "image-normalized"
  theory (argued from `Landmarks2D.Region` storing no *public* bounding box)
  scattered the constellation across the whole frame – swiftinterface files
  hide internal storage, so the argument was unsound. Final fix: make no
  assumption at all and use Vision's own
  `Region.pointsInImageCoordinates(imageSize:origin:)` with `.upperLeft`,
  which lands directly in wire space. Lesson recorded: when a framework
  provides its own coordinate converter, use it.
- **Receiver icon redesigned**: waves now arrive from beyond the corner with
  an inbound arrow – the mirror of the senders' outgoing broadcast – so
  send/receive Dock icons read differently at a glance.
- **Project renamed Poseiosc → TrackOSC** (Joel's pick; honors the FaceOSC →
  PoseOSC → VisionOSC lineage; no GitHub collision). Renamed: repo,
  README/branding, product names (TrackOSC / TrackOSC Sender / TrackOSC
  Receiver), scheme names, TrackOSC.xcodeproj, Bonjour advertisement.
  Deliberately NOT renamed: bundle IDs (welded to the App Store Connect
  record and to users' TCC permission grants), target names (they generate
  the bundle IDs), the PoseioscShared package, the poseiosc-* CLI tools, and
  the `poseiosc-notary` keychain profile.

## v1.3 – Second feedback round from Golan Levin (2026-08-10)

Golan's feedback on the v1.2 TestFlight/notarized builds, plus one feature of
Joel's own.

- **Hide video preview** (Joel): both senders gain a display-only toggle
  (Settings switch + on-screen eye button) that removes the camera video and
  shows just the tracking overlay on black. The capture session and OSC
  output keep running; the preview view simply isn't instantiated. Safe
  because preview and overlay were already transformed independently – the
  overlay's coordinates are oriented-frame pixels and its mirroring is
  arithmetic, not a canvas transform.
- **Face boundary** (Golan: "you're not displaying (or tracking?) the
  boundary of the face – only the eyes/nose/mouth features within it").
  Investigation confirmed this was a **format-fidelity decision, not a
  Vision limitation**: `DetectFaceLandmarksRequest` already returns
  `boundingBox`, `roll`/`yaw`/`pitch`, and the `faceContour` region, but
  VisionOSC's `/faces/arr` (conf + 76×(x,y,precision)) has no slot for them
  – VisionOSC itself computed the box and angles internally and never sent
  them. Resolution: **two additive messages** on the `/camerainfo`
  precedent, five VisionOSC messages untouched.
  - `/faces/box`: fixed stride, per face conf + box(l,t,w,h) +
    roll/yaw/pitch in **degrees** (0 when unavailable). Two addresses rather
    than one variable-length message so that box-only consumers (the common
    case, e.g. face extraction) can parse with plain argument arithmetic.
  - `/faces/contour`: per face conf + int32 m + m×(x,y). Count-prefixed
    because the jawline point count varies by OS revision (typically 17);
    m=0 when unavailable. Documented as an OPEN polyline.
  - Both messages are built ungated from the same observation list so their
    indices always correlate with each other; `/faces/arr` keeps its
    defensive 76-point gate and may (theoretically) contain fewer faces –
    documented rather than "fixed", since gating the new messages would
    drop boxes for faces the legacy message can't carry anyway.
  - Both pinned by their own golden-bytes tests; angle sign convention to
    be confirmed on device and documented.
- **Processing receiver example** (Golan: "a widely-used FLOSS pathway …
  so that students can immediately start making software without knowing
  the Apple stack"): `Examples/Processing/TrackOSCReceiver/` – a single-file
  oscP5 sketch parsing all eight messages and replicating the native
  receiver's drawing, including the coordinate-dimension guides. This
  partially revisits the v1.1 "don't fork the Processing receiver" decision
  above: the notarized receiver remains the distribution channel; the
  sketch is a reference *consumer* for tinkering, not a replacement.
- Versions to 1.3.0 (build 8).

## v1.4 – 3D tracking, more detectors, receiver examples (2026-09-18)

Joel's brief: 3D body tracking (`VNDetectHumanBodyPose3DRequest`) on both
senders with 3D visualisation in the receiver and Processing; "are there
other things you could track? barcodes and QR codes?"; receiver demos for
openFrameworks, TouchDesigner, Max/MSP and Pure Data – "let's plan
together". Planned in plan mode, then built phase by phase on
`feature/v1.4`.

- **Wire format – four additive messages**, on the v1.3 precedent; the five
  VisionOSC addresses and the v1.1/v1.3 additions are byte-for-byte
  unchanged (their golden tests untouched).
  - `/poses3d/arr` carries **metres and pixels per joint** (conf,
    bodyHeight, 17 × (x, y, z, px, py)). Chosen over metres-only or two
    messages so that 2D-only consumers can draw it without projection
    maths, and 3D consumers get depth – one self-contained message. The 3D
    joint set is Vision's (root-first, no eyes/ears), so it has its own
    joint order and edge list rather than reusing PoseNet's.
  - `/barcodes/arr`: box + the four corners in the code's own orientation
    (TL, TR, BR, BL) + symbology + payload. Corners because a rotated QR's
    axis-aligned box is not enough for anything spatial.
  - `/animalposes/arr` (25 joints, a curated order grouped head → neck →
    legs → tail rather than the SDK's declaration order) and `/humans/arr`
    (box only) – Joel chose all three of the offered extra detectors.
  - Decoders now reject negative counts instead of trapping, and clamp
    up-front allocations to the 32-detection cap (retrofitted to the
    existing decoders too; encodings unchanged).
- **Senders – a `Detector` enum** (`SenderCore/Detector.swift`) replaced
  the five flat toggle fields duplicated across ~14 sites; chips, overlay
  colours, defaults and UserDefaults keys all derive from it. The legacy
  five keys keep their names so an upgrade preserves settings. Nine chips
  ("2D Body", "3D Body", "Hand", "Face", "Text", "Animal", "Animal Pose",
  "Human", "Barcode") in a horizontally scrolling row.
- **3D runs in its own lane.** `DetectHumanBodyPose3DRequest` is a stateful
  class and ~50–100 ms per frame; in the per-frame `async let` batch it
  would have dragged every other detector down to its rate. It now gets the
  latest frame parked for it and sends `/poses3d/arr` whenever it finishes
  – the same latest-frame-wins idea as the FrameConveyor. Consequence,
  documented: the 3D message has its own, lower rate, shown in Settings.
- **Camera intrinsics (iOS only).** `FrameBox` now carries the
  `CMSampleBuffer`; the iOS capture connection enables intrinsic-matrix
  delivery (stabilisation off) and the 3D lane performs on the sample
  buffer, so Vision measures heights instead of estimating them. The API
  is unavailable on macOS, so Mac heights are reference estimates.
- **Receiver 3D view – RealityKit, not SceneKit.** The plan started with
  SceneKit; switched to RealityKit (`RealityView` + `PerspectiveCamera`,
  macOS 15+) because Apple announced SceneKit's deprecation at WWDC 2025.
  Finding: `.realityViewCameraControls(.orbit)` moves an explicit camera
  entity to the origin (everything clipped to black), so the view drives
  its own orbit from drag/pinch gestures and "Reset view" is a state reset.
  Floor grid and bones are thin boxes/cylinders (RealityKit has no line
  primitives); entities are pooled per pose index, nothing allocated per
  tick; the floor eases to the lowest ankle.
- **Receiver surfaces unknown/undecodable messages** (counter + one log
  line per address every 5 s with the reason) instead of dropping them
  silently – the single most useful affordance for anyone bringing up a
  new receiver or sender.
- **Receiver examples** for seven more platforms, all sharing the
  running-argument-cursor parsing idiom from the Processing sketch and one
  reference block (`Examples/SKELETONS.md`, marker `TRACKOSC SKELETON
  REFERENCE v1.4`) so stale copies are greppable. Decisions per platform:
  Max uses a `[js]` parser rather than `[zl]`/`[route]` chains (76-point
  faces and count-prefixed contours) and `[jit.lcd]` for drawing; Pd stays
  vanilla (`[netreceive -u -b]` → `[oscparse]`); TouchDesigner ships text
  only (OSC In DAT callbacks + recipe) because `.toe` is binary; p5.js
  needs a Node bridge because browsers can't receive UDP; the Python
  example includes `trackosc_testsend.py` so receivers can be tested with
  no Xcode. Honesty rule: each README states whether the author ran it
  (Processing, Python, p5.js: yes; TouchDesigner: parser only; Max, Pd,
  openFrameworks, SuperCollider: written from documentation, validated
  mechanically) and asks for version reports.
- **Axis convention** of Vision's camera-relative z is deliberately left as
  a single flip constant in the receiver (`Pose3DScene.axisSign`), the
  Processing 3D sketch (`Z_SIGN`) and the synthetic senders, to be set once
  after the on-device check (stand 2 m away: read z; step sideways: x;
  crouch: y) and then written into the README.
- Versions to 1.4.0 (build 9); camera purpose strings mention barcodes.
- **No em dashes (2026-09-22).** Joel asked for every em dash (U+2014) in the
  repository and the App Store copy to become an en dash (U+2013); 294
  occurrences in 59 files were converted and `Scripts/release.sh` now refuses
  to release while any tracked file contains one. The check is repeated
  before every App Store upload.

### Verification record (2026-09-18)

- `swift test` in `PoseioscShared`: 49 tests in 5 suites green (26 existing
  + 23 new: round-trips, golden bytes with exact type tags, malformed and
  negative-count input, skeleton index checks).
- `xcodebuild` clean for `TrackOSCSender` (generic iOS, signing off),
  `TrackOSCSenderMac` and `TrackOSCReceiver`.
- Loopback: `poseiosc-testsend` → `poseiosc-testlisten` decodes all twelve
  addresses; → receiver 2D (all four new kinds drawn) and 3D (mint figure
  walking on the grid, hides within 0.5 s of the sender stopping);
  120 bogus/truncated datagrams → counter 240, two throttled log lines.
- Processing 2D and 3D sketches compiled and run with the Processing 4.5.6
  CLI against `poseiosc-testsend`; Python (11 unit tests, both senders →
  printer, pygame window) and p5.js (13 node tests, page in a browser)
  likewise; TouchDesigner callbacks pass 4 mock tests; Max patch JSON and
  Pd patches machine-validated.
- Pending on Joel's hardware: the 3D axis check on iPhone and Mac, barcode
  corner order under rotation, animal skeleton on a real cat, fps/thermal
  with 3D on, settings persistence across the upgrade; then merge, notarised
  Mac release and App Store 1.4.0.

## v1.5 – Recorder, Speaker, Router on a shared ReceiverCore (2026-09-23)

Joel's brief: a family of new native macOS apps, free, signed and
notarised like the existing ones, each able to go full screen with its GUI
hidden for installations – a **Speaker** that reads incoming messages
with AVSpeechSynthesis exposing every API option; **Colours**, **Synth**
(vintage 303/606/808 character) and **Costumes** (SVG) to follow; plus
extras chosen together: Recorder/Player, Particles, Router, Kinetic Text,
and a **3D Costumes** app driving rigged USDZ on Apple's motion-capture
skeleton. Two decisions Joel added at plan review: **every app defaults
to port 9527** (the port the senders already target) and falls forward to
the next free port when it is taken; and the 3D costume format should be
Apple's documented rig. Planned in plan mode as four releases (v1.5
foundation + Recorder + Speaker + Router; v1.6 Colours, Particles, Text;
v1.7 Synth, Costumes; v1.8 3D Costumes). Built on `feature/v1.5`.

- **ReceiverCore** is compiled into every receiver-type app (no framework
  target: one folder in `sources`, via an XcodeGen `targetTemplates`
  entry). The Receiver's service, model, Bonjour advertiser, frame kinds
  and 2D visualiser moved there with `git mv`; the Receiver keeps only its
  3D scene and the 2D/3D switch.
- **Own UDP socket.** SwiftOSC's server never exposes raw bytes and drops
  undecodable datagrams, but forwarding and recording need the bytes and
  a bring-up needs the counts. `UDPDatagramServer` is a BSD socket read by
  a DispatchSource; SwiftOSC still decodes (`OSCPacket(from:)`, bundles
  unpacked). Deliberately no `SO_REUSEPORT`, so a second listener fails
  and can fall forward instead of silently splitting the stream.
- **Port fall-forward** tries 9527 then 9528…9536, shows a banner, and
  advertises on the port it got; a user-typed port is never overridden.
  Migration gotcha found in testing: v1.4 stored `listenPort = 9527`
  whenever Restart was pressed, which read as an explicit choice with no
  fall-forward – a stored value equal to the default is now treated as "no
  custom port".
- **Forwarding** is a datagram tap re-sending each packet unchanged, so
  apps chain on one Mac (sender → 9527 → 9528 → …). The loop guard (own
  port on a local address) must run *after* the port is bound; running it
  before produced a self-amplifying loop at 500 Hz in the first test.
- **Presentation mode** lives in one `PresentationController` (native full
  screen + hidden controls/toolbar + cursor hidden after a delay, Esc to
  leave, ⌘⇧F/⌘⇧H, always-on-top only when windowed, start-in-presentation)
  and a generic `ReceiverWindow` shell (stage + hideable controls +
  shared connection toolbar + forwarding popover).
- **`.trackosc` format**: raw datagrams with microsecond arrival times
  after a 32-byte header; append-only and crash-tolerant (a truncated tail
  is ignored); byte-exact on replay so the golden compatibility holds and
  unknown future messages survive. Specified in
  `Examples/RECORDING_FORMAT.md`, pinned by tests in Swift and Python.
  Playback re-sends the last `/camerainfo` after a seek.
- **Speaker**: a pure `NarrationEngine` over a debounced
  `PresenceTracker` (0.4 s to appear, 0.8 s to leave, quiet kinds
  released after the stale interval); events coalesce within 250 ms;
  text and codes are read only after their kind is confirmed present so
  "a person appeared" comes first; the first summary comes a full
  interval after appearance; "Nobody here" waits for the coalesced
  "left" sentence. `SpeechController` keeps its own queue in front of
  `AVSpeechSynthesizer` (latest-wins or capped queue; summaries never
  interrupt events) and, after `stopSpeaking(at:)`, waits for the cancel
  callback before speaking again. Two macOS traps found by sampling a
  hung process: calling `AVSpeechSynthesisVoice.speechVoices()` on the
  main thread from inside `availableVoicesDidChangeNotification`
  deadlocks against the speech service (the voice list is now fetched off
  the main thread), and speaking straight after a stop can stall.
  `FaceLandmarks` (the 76-point layout, mouth openness) and
  `FrameMetrics` (normalised joints, raised hands, face turn/tilt, 3D
  distance) are shared with the Router.
- **Router**: rules are Codable data (trigger × source × action), edited
  through flat drafts so switching a trigger type keeps what was typed.
  MIDI goes out as UMP MIDI 1.0 from a virtual source with a persisted
  unique ID (DAWs remember it), capped at 200 messages/s; continuous rules
  send when the mapped value changes or once a second; Shortcuts run via
  Shortcuts Events with the URL scheme as fallback; key presses need
  Accessibility and degrade with a prompt and a settings link; plain-http
  local requests are allowed by an ATS exception in that app only.
- **Release plumbing**: `release.sh` gained `--only`, `--skip-notarize`,
  batched notarisation (submit all, then wait) and per-app release notes;
  icons come from one `IconSpec` table with CG-drawn badges and
  `Scripts/make_appiconsets.sh`.
- Versions to 1.5.0 (build 10); camera purpose strings now say "analysed".

### Verification record (2026-09-23)

- `swift test`: 57 tests in 7 suites (recording layout, face landmarks
  added); Python: 6 recording tests.
- Builds: TrackOSCSender (iOS), TrackOSCSenderMac, TrackOSCReceiver,
  TrackOSCRecorder, TrackOSCSpeaker, TrackOSCRouter.
- Ports: three Receiver copies bound 9527, 9528, 9529; with forwarding
  9527 → 9528 both decoded all eleven addresses at the sender's 24 Hz;
  the self-forward loop guard reported itself.
- Recorder: an 8 s synthetic recording (2208 datagrams) replayed into the
  Receiver from the app and from `trackosc_play.py`; the app's playback
  re-recorded by `trackosc_record.py` was byte-identical with ≤ 2 ms
  timing drift.
- Speaker (transcript file): "A person appeared. A hand appeared. A face
  appeared. Some text appeared. I can read: HELLO. An animal appeared. A
  cat is here. A code appeared. QR code: github.com, JGL, TrackOSC.",
  summaries at 15 s and 30 s, the text re-read after its 30 s cooldown,
  then "The animal left. … The text left." and "Nobody here." after the
  sender stopped; the app quits cleanly (it hung before the voice fix).
- Router: a scratch CoreMIDI listener on the virtual source received note
  60 on appearance, note 48 on departure and a 10 Hz CC 1 stream from the
  nose; HTTP GET and POST rules reached a local server; the HELLO text
  match fired on its cooldown; dry run logged only.
- Not exercised here (needs a person at the keyboard): presentation mode
  (⌘⇧F, Esc), Shortcuts and key-press actions (permission prompts), the
  Local Network prompt for the debug-signed builds.

## v1.6 – Full screen, more Vision detectors, sender selection (2026-09-24)

Joel's feedback after trying v1.5: (1) full screen still showed the dark
grey title bar – call it *full screen* rather than *presentation*
everywhere, make it a flat colour with only the content, and let the
colour be chosen; (2) make sure both senders track full facial features;
(3) add the other Vision requests worth having – contours, horizon,
rectangles – at the end of the chip row; (4) the Recorder's playback was
interfered with by the live iPhone, so live messages should be ignorable
during playback; (5) Swift 6 actor errors in the Router's RuleStore.

- **Full screen**: `PresentationController` became `FullScreenController`
  (menu *Full Screen*, `startInFullScreen`, the old defaults key still
  read). The grey band was the window's title-bar area surviving native
  full screen; with the controls hidden the window now gets
  `.fullSizeContentView`, a transparent hidden title bar and a hidden
  toolbar, and its `backgroundColor` follows the stage colour, so the
  screen is one flat colour with the content on top. Verified by sampling
  the corners and top band of a full-screen capture: all (0,0,0). A
  `--fullscreen` launch argument was added because the sandboxed
  preferences file cannot be written from a shell while testing.
- **Stage background** is a `Color` in `ReceiverSettings` (stored as sRGB
  components), set from a colour well in the toolbar; every stage
  (visualiser, Speaker, Router) fills with it.
- **Face landmarks** were already the full 76-point constellation from
  `DetectFaceLandmarksRequest`; what was missing was visibility. Both
  overlays now join each `FaceLandmarks` region (eyes, brows, lips, nose,
  jaw) into lines. If a region draws wrongly on a real face, the index
  table in `FaceLandmarks.swift` is the one place to fix.
- **Three detectors and messages** (`/contours/arr`, `/horizon`,
  `/rectangles/arr`), additive like v1.3/v1.4: contours reuse the
  count-prefixed layout of `/faces/contour` but are closed; the sender walks
  Vision's contour tree depth-first, simplifies with
  `polygonApproximation(epsilon: 0.004)` and caps 64 contours / 4,000 points
  per message (a `header()` helper that clamps to 32 detections had to be
  bypassed); the horizon is an angle plus a centre line with a single sign
  constant; rectangles mirror barcodes without strings. Modern-API detail:
  `ContoursObservation` exposes `topLevelContours` and each
  `ContoursObservation.Contour` its `childContours`; there is no
  `contour(at:)`. 60 package tests, 20 Python tests, 14 p5.js tests.
- **Sender selection** (`SourcePolicy`, `SourceSelector` in ReceiverCore,
  applied before taps so forwarding and recording follow it): *latest
  sender wins* by default – a host that starts sending after a second of
  silence takes the stream, and the previous host gets it back a second
  after the new one stops – plus *all* (the old behaviour) and *only one
  host*. Verified with two `poseiosc-testsend` instances, one via
  127.0.0.1 and one via the Mac's LAN address: the second took over, the
  first resumed when it stopped, and the ignored count climbed meanwhile.
- The Router's `RuleStore` panel helpers are `@MainActor`. The Recorder's
  "Invalid view geometry" message could not be reproduced from a shell
  launch; the "DetachedSignatures" line is macOS noise for ad-hoc-signed
  debug builds.
- **Face Landmarks chip** (Joel, after testing on both devices: no
  landmarks appeared at all). The mapper had two fragilities: it relied
  on `allPoints` having exactly 76 entries in Vision's order, and it used
  each point's *precision estimate* as its confidence, so zero estimates
  would hide every landmark while the box and jawline still worked. It now
  assembles the 76 points from the named regions in the documented order
  (`FaceLandmarks.assemblyOrder`), resampling any region with an
  unexpected count, and gives every point the face's confidence; the
  request pins revision 3. Per Joel's suggestion the row gains a **Face
  Landmarks** chip next to **Face**: Face = box, angles and jawline; Face
  Landmarks = `/faces/arr`; one Vision request serves both; both on by
  default.
- Versions to 1.6.0 (build 11); the iOS sender changes, so this release
  needs an App Store upload (em-dash check first).

## v1.7 – Colours, Particles and Text on a shared VisualCore (2026-09-24)

Joel said "go" for the visual apps, then gave feedback on Colours as it
went: full-screen title bar (done in v1.6), the "M" of the nose–eye–ear
bones, recording for socials, hands and faces in body-only looks, cats and
dogs everywhere. All three apps share `VisualCore/` and the
`ReceiverCore/Scene/` tracking scene.

- **Tracking scene**: people get stable ids by greedy nearest-centroid
  matching with a half-second grace, one-pole smoothed joints with
  velocities, hands attached to the nearest wrist (with an openness
  estimate and a handedness guess), faces to the nearest nose (mouth
  openness from the landmarks), a second tracker for cats and dogs, the
  `/contours/arr` outlines, recognised text and codes, smoothed presence
  and activity, a ten-second history, and an attract figure after an idle
  delay (labelled on the stage while the controls are visible, because it
  read as "recorded data").
- **Colours** renders full-screen fragment modes from one uniform block
  into a ping-pong rgba16Float pair (feedback for Memory Wash and Heat
  Map) with a vignette/grain/gamma present pass. Fourteen modes, three
  parameters each. Decisions: fit (letterbox) is the default because a
  portrait phone on a landscape screen otherwise shows only the middle
  third – the modes paint the whole screen regardless; the head is drawn
  from face landmarks when they arrive, otherwise a circle, never the
  skeleton's head bones; hands, faces and animals join every mode.
- **Recording**: the post pass is drawn a second time into a Metal texture
  backed by a CVPixelBuffer from the writer's pool, so frames never cross
  the CPU; H.264 .mp4 at the window's size and 60 fps to Downloads. The
  "Permission denied: CoreMedia / CM-EXPORT" console line is macOS's own
  statistics donation being refused by the sandbox and is harmless.
- **Sprite layer** (for Particles and Text): instanced quads – soft dots,
  rings or glyphs from a Core Text atlas – and line strips drawn over the
  mode background with additive or normal blending; a `vc_fade`
  background keeps the previous frame by the Trails parameter. The atlas
  is drawn top-down with a flipped CTM so rows, uv and texture agree (a
  first version flipped twice and mapped every letter to the wrong cell).
  A `SceneViewport` tells simulations where the screen's edges are in
  scene uv, so ambient particles and falling letters cover the whole
  screen rather than the sender's frame.
- **Particles**: a structure-of-arrays CPU simulation (100,000 cap,
  defaults 400–30,000) with twelve behaviours over the scene's joints,
  bones, centroids, hands and history; dense modes are drawn dimmer so
  additive blending does not white out.
- **Text**: a `TextPool` (recognised text and codes with a 30 s
  time-to-live, plus the user's words), a `LetterSystem` with ten
  behaviours, and advances computed in pixels from the atlas so runs are
  spaced correctly at any window size; a Words box and typeface picker
  above the shared inspector.
- Every shader crash-free path is checked by `--snapshot-dir`, which
  renders every mode offscreen with a synthetic person, hand, face
  (with landmarks), cat and two texts; the contact sheets are in the
  README. Colours also has five unit tests (tracker, palettes,
  parameters, catalogue). The apps are sandboxed, so `--snapshot-dir`
  must point inside Downloads.
- Fixed along the way: assigning to an @Observable property in its own
  didSet recursed until the stack overflowed (mode changes crashed);
  `HSplitView` logged "Invalid view geometry" four times per launch and
  was replaced by a fixed-width controls column; `half` is a reserved
  word in Metal.
- Versions to 1.7.0 (build 12); no sender change, so no App Store upload.

## v1.8 – Synth and Costumes (2026-09-24)

Joel: "Once that's complete, please continue with Synth and Costumes
parts, as well as 3D Costumes – I'll be back later to check." Built on
`feature/v1.8` while the v1.7.0 notarisation waited for the keychain.

- **SynthCore** is a local Swift package with no app dependencies, so
  `swift test` renders the instrument offline: PolyBLEP saw and pulse, a
  Zavalishin zero-delay ladder with soft-clipped feedback (stable at full
  resonance across a 100 Hz–8 kHz sweep by test), a Simper state-variable
  filter, a 303-style bass (envelope-modulated cutoff, accent, 60 ms
  slide, overdrive) and eight 808-style drums (swept-sine kick, two-tone
  snare with filtered noise, six-square hats at the 808 ratios, toms, a
  clap of four noise bursts, a two-square cowbell), a delay and a small
  Schroeder reverb. Decisions: every knob is a `Float` bit pattern in an
  `Atomic<UInt32>` (`ParameterBank`), events cross to the audio thread
  through a single-producer single-consumer ring (`EventQueue`) and
  triggers come back the same way, so the render path never locks or
  allocates; the `AVAudioSourceNode` is made in a `nonisolated static`
  factory so its render closure is not main-actor isolated (the Swift 6
  trap); the sequencer counts samples, with swing lengthening even
  sixteenths and shortening odd ones, and a conductor mode where steps
  advance only on a gesture.
- **Mappings** are pure logic in the package (`ContinuousMapping` with
  input range, output range, curve, invert and smoothing; `EventMapping`;
  an `EdgeDetector` with hysteresis and a refractory period, so a wrist
  hovering at the threshold fires once), and the app reads the sources
  out of the tracking scene once per tick (`SynthSources`). A hand is
  "raised" when the wrist is above its shoulder, measured in shoulder
  widths; a "hit" is wrist speed; "hands together" is wrist distance
  under 0.6 shoulder widths; codes, arrivals and departures are events by
  nature and bypass the detectors.
- **TrackOSC Synth** app: rotary knobs (drag up and down, double-click
  to reset, accent ring when a mapping drives them), bass and mix,
  drums with audition buttons, a 16-step grid (bass row with note drag,
  ⌥ accent, ⇧ slide; drum rows cycling off/on/accent), eight patterns,
  the mapping table with live bars and readouts, presets (three built
  in, user presets in Application Support, JSON import and export; the
  whole state is autosaved as a preset), an output-device picker that
  rebuilds the graph, and a virtual MIDI source "TrackOSC Synth" that
  mirrors everything played (bass ch 1, drums ch 10 on General MIDI
  notes, optional clock). The stage is a ring of sixteen step lights
  round a level glow with drum flashes and the figure behind. `--panel`
  opens on a tab (for screenshots).
- Verified: 11 package tests (offline render clean and non-silent,
  drums decay to silence, ladder stability, PolyBLEP ≥ 20 dB below the
  naive saw off-harmonic, sequencer sample timing and swing, conductor
  mode, hysteresis and refractory, mapping curves, UMP words, queue
  bounds, preset JSON round trip); live with `poseiosc-testsend`: the
  "Acid theremin" preset starts on person entered, the mapped knobs
  follow the figure, and a CoreMIDI listener sees bass note-ons on
  channel 1, GM drum notes on channel 10 and all-notes-off on gate off.
- Renamed the package's `Pattern` to `StepPattern` because the app also
  sees SwiftUI's type of that name.
- **CostumeCore** is the second local package: an `XMLParser`-based SVG
  reader for the subset costumes need (svg, g, path with the full grammar
  including arcs, rect, circle, ellipse, line, polyline, polygon,
  transforms baked into document space, `<style>` class/element/id rules,
  `style=""` and presentation attributes cascading in that order,
  `display:none`; `use`, gradients, clip paths, masks, filters, text and
  images skipped with a warning each), the layer-name grammar
  `prefix:part[:side][.flag]` resolved from inkscape:label → data-name →
  serif:id → id with Illustrator's `_x3A_`/`_x2E_` escapes and `_N_`
  copies undone, and the rig. Decisions: the rig works in stage pixels
  and maps an art segment onto a target segment with one formula
  (translate, rotate the axis to +x, scale along and across, rotate to
  the target, translate), so uniform, `.stretch` (across = the figure's
  overall scale, live torso over art torso) and `.fixed` differ only in
  the two scale factors and mirroring is a negative across-scale; the
  head spans the ears (eyes or the nose otherwise); face parts map their
  horizontal midline onto a landmark cluster's extent along the pupil
  line and fall back to riding on the head layer's transform; hand parts
  use the 21-joint chains and fall back to the body's wrist; facing away
  is the shoulders crossing with hysteresis of 12 % of the torso; lost
  parts fade over 0.3 s and hold their last transform; scenery (unnamed
  art) is fitted to the stage once per costume however many people wear
  it. A `<style>` inside `<defs>` was being skipped with the defs, which
  drew the skeleton and robot black on black; defs now hide their shapes
  but keep their styles.
- **TrackOSC Costumes** app: a `Canvas` stage at the display rate drawing
  a `StageFrame` the store solves at 60 Hz (so the recorder can draw the
  same frame into a pixel buffer on its own queue, at the backing scale),
  a library of the bundled costumes plus a user folder kept as a
  security-scoped bookmark and watched with a `DispatchSource` for hot
  reload, a layer inspector with live dots and the parser's warnings,
  display settings (mirror, fit/fill, background, skeleton overlay,
  smoothing, fade, attract delay), same/cycle assignment for several
  people, hands-only and face-only wearers when nobody's body is
  tracked, and `--panel`/`-costume`/`-showSkeleton` launch arguments for
  screenshots. Bundled: an annotated `Template.svg`, `skeleton.svg` and
  `robot.svg` (stretching limbs, a `.noflip` visor, hand parts), with a
  README of export recipes for Illustrator, Inkscape, Figma and Affinity.
- Verified: 15 package tests (four exporter-shaped fixtures, path
  grammar, transforms and colours, the layer grammar, bones landing on
  joints, stretch keeping width, mirroring with hysteresis, fades, face
  parts on landmarks and their fallback, fingers and the wrist fallback,
  the renderer painting); live with `poseiosc-testsend`, all three
  bundled costumes follow the synthetic figure and the skeleton overlay
  confirms the joints. The test sender's synthetic face is a ring of 76
  points beside the body, so face parts land on that ring rather than
  the head; real Face Landmarks put them on the face.
- Versions to 1.8.0 (build 13); no sender change, so no App Store upload.

## v1.9 – 3D Costumes (2026-09-24)

The last part of Joel's "Synth and Costumes parts, as well as 3D
Costumes". Built on `feature/v1.8` after v1.8.0.

- **Format decision (from the plan)**: a rigged USDZ on Apple's
  motion-capture skeleton is the primary format, because it is the one
  documented rig ("Validating a Model for Motion Capture": 91 joints,
  T-pose, +Y up, facing +Z, left hand along +X, each joint's +X down its
  bone, at most four influences, one bind pose) and Apple ships the Biped
  Robot for it. Two no-rigging paths beside it: a folder of parts named
  per bone (the SVG costumes' vocabulary) and a built-in mannequin.
- **Costume3DCore** is pure simd, so `swift test` runs headless: the
  91-joint table with parents (paths like `root/hips_joint/…`, which is
  what RealityKit's `jointNames` report), validation listing missing
  driven and optional joints, a synthetic T-pose (`RestPose.tPose()`)
  built from world positions with +X-down-the-bone frames, `Retarget17`
  (hips, spine and neck aim root → centre-shoulder → head with the hip
  and shoulder lines as side vectors; limbs aim shoulder → elbow → wrist
  and hip → knee → ankle; feet flat and forward), and the `FKSolver`
  (parent-first: each driven joint's local rotation = parent-world⁻¹ ×
  delta × rest-world, delta being either a full-frame change when a side
  vector is given or the minimal rotation from the rest bone axis to the
  live direction; slerp smoothing; hold when the body is missing; scale
  = body height over rest height; only the hips translate). A first
  version put the side vector on the character's left, but in Apple's
  rest frames (+X up the spine, +Z forward) +Y is the character's right;
  the T-pose test caught the 180° twist.
- **Blocky.usda**: rather than download Apple's sample, the package
  writes a rigged USD by hand (`USDAWriter`: SkelRoot, Skeleton with
  joints, bindTransforms and restTransforms, a Mesh of boxes each
  skinned rigidly to its joint with SkelBindingAPI). RealityKit loads
  it, reports 91 joints, and the FK solver drives it, which is the same
  path a real rigged model takes; it also doubles as a readable example
  of the rig.
- **Shared 3D stage**: the Receiver's floor grid, axis gnomon, camera
  marker and orbit camera moved into `ReceiverCore/Scene3D/Stage3D`
  (with `OrbitState` and an `OrbitGestures` modifier); `Pose3DScene` now
  composes it, so the Receiver and 3D Costumes look the same.
- **TrackOSC 3D Costumes** app: a `RealityView` stage over the shared
  Stage3D; one costume entity per 3D pose (rigged: `Entity(contentsOf:)`,
  the skinned `ModelEntity` found by non-empty `jointNames`, rest pose
  read from `jointTransforms`, driven by setting each joint's rotation,
  entity scaled and positioned so the hips land on the live root; parts:
  a holder per file placed by `PartsMath`; primitives: cylinders or boxes
  per edge plus a head), same/cycle assignment, opacity fades on leaving,
  a library with a bookmarked folder (model files are rigged costumes,
  sub-folders with model files are parts sets) and hot reload, a Rig tab
  with validation warnings and the driven-joint list, display settings
  (mirror by flipping the root's x scale, gnomon, background, smoothing,
  fade), keys, and a link to Apple's rig page rather than a download
  button (the sandbox and the licence make opening the page the honest
  option). No recording: RealityKit output cannot be drawn into a
  CoreGraphics context; screen recording covers it.
- Verified: 10 package tests (rig completeness and order, validation,
  T-pose frames, the T-pose reproducing the rest, a 90° elbow landing
  the hand joint on the live wrist, hip yaw carrying the whole body,
  holding and smoothing, part-name matching, parts placement, the USDA
  skeleton and skinning); live with `poseiosc-testsend`'s walking 3D
  figure, the mannequin, blocks and Blocky all follow it; every Mac
  scheme builds.
- Versions to 1.9.0 (build 14); no sender change, so no App Store upload.

## v1.10 – Bending and Pose Animator characters (2026-12-03)

Joel: "I'm interested in being able to use existing 2D body tracking
costume or avatar formats" and "I'm really keen to add bending to the
artwork – for the existing homemade 2D format", plus physics. Planned
together in four stages (this is stage 1; physics, Meta's Animated
Drawings and a VTube Studio output in Router follow).

- **Formats surveyed.** Pose Animator SVG (Apache-2.0; same file type,
  same twelve body joints: chosen), Meta Animated Drawings (MIT; chosen
  for stage 3), a VTube Studio bridge (chosen for stage 4, in Router).
  Rejected: loading Live2D models (the Cubism SDK treats apps that load
  arbitrary models as "expandable applications" needing approval and a
  revenue share, and its Core may not sit in an open repository), Spine
  (every user needs an editor licence), DragonBones, Inochi2D and Rive
  (arbitrary rigs or a large renderer for little fit).
- **One skinning core** (`CostumeCore/Skinning/`). A point is bound to a
  few bones and stores, per bone, where along the bone it sits, how far
  past the end and how far to the side; each frame it is rebuilt from the
  live bones (`SkinBinding.evaluate`). That is Pose Animator's scheme, so
  the same code serves its characters, whole limbs and (later) dangling
  chains and raster meshes. `FlatPath` opens a CGPath into verbs and
  points and puts it back.
- **Whole-limb layers.** `bone:arm:left` / `bone:leg:right` are a new
  role. Decisions: weights are *chain* weights (home bone, blending into
  a neighbour only near a joint), because Pose Animator's 1/d² gives a
  mid-upper-arm point about 10 % forearm and shears the whole limb; the
  joint is rounded with four helper bones on a quadratic curve, blend
  radius 1.5 half-widths (0.9 pinched the inside of a right angle to 82 %
  width; 1.5 holds 90 % or better); paths are subdivided only where they
  cross a blend zone (a rectangle limb gains a few dozen points); the
  chain's outer ends are clamped so hands and shoes drawn past the tip do
  not stretch. `arm` and `leg` were undocumented aliases of `upperArm`
  and `thigh`; they now mean the whole limb.
- **Pose Animator import.** Detected by a `skeleton*` group naming the
  twelve body joints plus an `illustration*` group. Bone table and
  binding follow their `skeleton.js` and `illustration.js` (anchors and
  both handles bound separately, handles sharing the anchor's weights
  when in line, candidates = the nearest bone group, secondary bones for
  keyed sub-groups). Departures, all documented in the source: sub-groups
  without keypoints are drawn (theirs drops them), weights under 0.2 %
  are pruned, strokes scale with the figure. Their face points come from
  MediaPipe's 468-point mesh; ours are derived from Vision's 76 by
  geometric rules in a pupil-and-lips frame (`VisionFaceMap`), so point
  order inside a region does not matter, and which Vision eye is the
  subject's left is settled each frame against the body's ears or
  shoulders. The five forehead points have no Vision source and are
  extrapolated from the rest pose. A chirality sign flips the normal
  offsets when the live skeleton is the mirror image of the drawn one
  (Mirror on, or the wearer's back), which Pose Animator handled by
  flipping its video; without it the torso turns inside out.
- **Puppet wrapper.** `Puppet` (layered costume or character),
  `PuppetRig` and `DrawItem` sit over the existing `Rig`, whose
  `solve` is unchanged, so the old tests hold by construction and a test
  checks the two draw paths paint identical bitmaps. `CostumesStore.draw`
  is still a nonisolated function over Sendable items, so the recorder is
  untouched.
- **Test sender.** The figure now faces the camera (its left shoulder
  used to be on the picture's left, which every rig read as "facing
  away"), carries a face in the real 76-point layout on its head
  (`FaceLandmarks.canonical`, previously a ring of points beside the
  body) and a hand on its wrist, and gains `--lively`, `--back` and
  `--people N`. The wire format is unchanged.
- **Bundled.** `noodle.svg` (bending limbs with stripes) and `blob.svg`,
  an original character in Pose Animator's format written by `swift run
  costume-examples`, since their sample art carries no licence statement
  of its own.
- Verified: 39 CostumeCore tests (24 new: path round trip and
  subdivision, chain and proximity weights, limbs reproducing the rest
  pose, carrying similarities and reflections exactly, holding width
  through a right angle, fading and holding; the Pose Animator tables,
  the Vision mapping's order-independence and mirror symmetry, a fixture
  character reproducing its drawing when stood as drawn, mirrored, moved
  and scaled, only the arm fading when the arm is unseen; every bundled
  costume loading without warnings), 61 shared-package tests; live with
  `poseiosc-testsend --lively` and `--people 4`: the three old costumes
  look as before, Noodle bends, Blob follows body and face. Four figures
  cost the same CPU as the rigid robot did (drawing dominates).
- To check on a device: Vision's point order and sides (K shows the
  derived points), the facing rule, and one of Pose Animator's own
  samples.
- Versions to 1.10.0 (build 15); no sender change, so no App Store upload.

## v1.11 – Physics in Costumes (2026-12-03)

Stage 2 of the Costumes plan. Joel tried v1.10 ("All worked great!") and
merged it; he had asked for "physics simulation in general … so that
hair, other body parts and costume elements can react more
realistically", and chose all three kinds: dangling chains, springy
follow-through and collisions with the body.

- **Authoring is in the layer name**, like everything else. `.dangle`,
  `.spring` and `.attach` on a role make the layer ride on the *plain*
  layer of that role (the art is drawn in place on the head or torso), so
  a dangle's own `pivot` can be its chain rather than an axis. Tuning is a
  word and a whole number (`.stiff40`, `.damp150`, `.gravity50`,
  `.bounce90`, `.nodes8`, `.count16`) because flags are split on dots, so
  decimals cannot be written; the numbers are percentages of the sliders
  rather than absolute values, so the sliders still move everything.
  `prop:<name>` is a new role for loose objects; `.rain`, `.behind` and
  `.nocollide` modify it.
- **One fixed step.** Everything advances in steps of 1/120 s
  (`StepClock`, at most eight a frame), with the rigid target moved
  linearly across a frame's steps, so 120 frames at 1/60 and 60 at 1/30
  give the same motion to six decimal places and recordings match the
  stage. No clocks; the only randomness (where rain starts) is a seeded
  SplitMix64.
- **Dangling chains** (`DangleChain`): 3 to 12 points resampled along the
  pivot, Verlet integration with velocity damping, a pull towards the
  drawn shape that is strong at the root and falls off as (1 − i/n)²
  (stiffness 0 is a rope), four rounds of distance constraints with the
  pin fixed, points pushed out of the body's colliders taking the
  surface's velocity. The art is bent along the chain by stage 1's
  `ChainBinder`, so hair curves. A pin that jumps more than a quarter of a
  metre in one frame (a resize, a Mirror toggle), a facing flip or an
  invisible carrier re-seats the chain.
- **Springs** (`SpringFollower`): a damped spring on one point, natural
  frequency 1 to 8 Hz with stiffness and damping ratio 0.1 to 1 with
  damping (defaults about 3 Hz and 0.37: one visible overshoot). With a
  two-point pivot the part swings about its fixed end at constant length;
  without one it shifts, clamped to 30 % of its size.
- **Colliders** (`BodyColliders`): capsules for upper arms, forearms,
  thighs and shins, a fat capsule for the torso, circles for the head and
  hands, sized from the live torso (taken as half a metre, which also
  sets pixels per metre for gravity), each carrying its ends' velocities
  so a swinging arm launches a ball. A dangle ignores the collider it
  hangs on.
- **Props** (`PropWorld`): circles with spin, one world per costume in
  use shared by all its wearers and owned by the store; restitution from
  the Bounce slider with slow contacts made inelastic so things come to
  rest; a per-step displacement cap against tunnelling; props swap
  momentum with each other; the world is re-based when the stage is
  resized so props keep their place in the picture.
- **Not done, on purpose**: cloth. A cape on one chain swings and is
  pushed by arms but does not drape; that needs a 2D cloth mesh.
- **Found and fixed on the way**: with **Mirror off**, side-to-side
  layers (head, shoulders, hips, face parts) were placed upside down, a
  bug since v1.8. Their targets run from the wearer's left to their
  right, which reads left to right on screen only when the stage is
  mirrored; on an unmirrored stage the ends are now swapped. Mirror on
  (the default) is unchanged. The hair test caught it: the plait fell
  upwards.
- App: a Physics section in the Display tab (on/off, gravity, stiffness,
  damping, bounce, collide with bodies, stage edges, Drop Props Again),
  **P** drops props, **K** also draws colliders and chain points, and the
  frame carries props behind and in front of the wearers so recordings
  include them. Bundled `bobble.svg` (plaits, scarf, hat and bobble, ball,
  snow).
- Verified: 57 CostumeCore tests (18 new: grammar, colliders and their
  velocities, a floppy chain hanging straight within 1 % and keeping its
  length, a stiff one keeping its shape, the tip trailing a moving pin,
  frame-rate independence, draping over a collider, re-seating; a spring
  overshooting 5 to 60 % and settling within 2 % in two seconds; a ball
  rebounding to e² of its drop, resting on a limb, being launched by a
  rising one, never leaving the stage; rain coming round; attachments
  riding on the main layer, lagging and settling, going rigid with
  physics off and fading with their carrier), live with
  `poseiosc-testsend --lively` in both mirror settings.
- Versions to 1.11.0 (build 16); no sender change, so no App Store upload.

## v1.12 – Characters from drawings in Costumes (2026-12-03)

Stage 3 of the Costumes plan. Joel merged v1.11 and said "please start
stage 3". He had chosen Meta's Animated Drawings format (MIT) with both
halves: "Open folders and make them in-app".

- **The format is theirs, untouched**: a folder of `texture.png`,
  `mask.png` and `char_cfg.yaml` (sixteen joints with parents and pixel
  positions). `MiniYAML` reads the subset such files use (block and flow
  lists and maps, PyYAML's zero-indent sequences, comments, CRLF) and
  refuses anchors, tags, tabs and block scalars with a line number,
  rather than taking on a YAML dependency. `yamlString()` writes what
  PyYAML writes (block style, sorted keys), checked against a golden
  file, so Meta's tools read folders made here.
- **Mesh, not their ARAP.** The mask becomes a regular grid of cells
  (about 800 points for the example), the silhouette coming from the
  texture's alpha rather than the mesh's edge. Each point is bound to at
  most four of the fourteen bones with weights 1/(D + ε)², D being the
  distance *inside the mask* (a Dijkstra pass per bone on a coarse grid),
  smoothed twice over the mesh. Straight-line weights let one leg drag
  the other across the gap (a control in the tests shows over 20 % bleed
  where the in-mask weights give under 2 %). Their as-rigid-as-possible
  solve was rejected: a sparse solve per frame, and rubbery sag. The
  weights go into stage 1's `SkinBinding`, so bending is the same code
  as limbs and Pose Animator characters.
- **The rig** maps our seventeen joints onto their sixteen (root and hip
  the hip midpoint, torso the shoulder midpoint, neck the ears, then eyes,
  then nose; hand the wrist, foot the ankle). By default **the drawing
  keeps its own proportions**: each bone keeps its drawn length times one
  figure scale and takes only its direction from the wearer, because a
  child's drawing with a huge head and short legs should stay that
  drawing; "The wearer's" in the Display tab stretches it instead. **It
  is never mirrored**: a drawing has one face. Which of the wearer's
  sides drives the drawing's left is decided by the handedness of the
  shoulders and spine on screen against the drawing's, with the same 0.12
  threshold the layered rig uses for hysteresis, so it holds through
  Mirror on or off and a turned back. It fades as a whole (no holes where
  a limb is lost: an unseen limb hangs as drawn), and a limb pointing at
  the camera keeps its last direction. Triangles are drawn legs, torso,
  head, arms.
- **Drawn by the GPU into a picture.** `MeshRasteriser` draws each
  wearer's mesh in a small offscreen Metal pass (premultiplied blending,
  mipmapped texture, targets rounded to 64 pixels and reused) and hands
  back a `CGImage` the stage blits, once per tick. The stage and the
  recorder therefore stay plain Core Graphics and SVG and drawn wearers
  keep their order. The shader is compiled from a source string at first
  use, so the package needs no Metal build step and `swift test` runs it.
  Core Graphics alone (one clipped draw per triangle) is kept as the
  reference the tests compare against and the fallback without a Metal
  device. Two to three milliseconds a character in a Debug build.
- **The cut-out** is the texture times the mask, with the mask drawn in
  by a pixel and softened inwards only: a mask always catches a rim of
  paper, which showed as a pale halo on a dark stage.
- **The maker** is its own window so the stage keeps running beside it.
  Mask, in order of trying: the picture's own transparency; Vision's
  subject lifting (`VNGenerateForegroundInstanceMaskRequest`), accepted
  only when it covers 3 to 70 % of the picture and is not the whole
  sheet; lines on paper. That last began as Meta's recipe (differ from
  the local mean), which on a coloured drawing marked the paper round the
  figure as ink; it now estimates the paper's colour per neighbourhood
  from its brightest sixth and marks what differs, then closes, fills
  from the border and keeps the largest piece (over 95 % agreement with
  the true mask on the example). Joints come from Vision's body pose when
  it finds all of them, which on drawings it mostly does not, and
  otherwise from the mask's shape: hands at its furthest reach each
  side, feet at the bottom, hips just above where the legs part, the head
  above the narrowest row (within 40 pixels of the truth on the example).
  Brush with undo, Guess Again, Swap Left and Right, warnings, Try It On
  (an unsaved character everyone wears), Save to "Made here" (the app's
  Application Support folder) or to the user's folder.
- **Library**: three sources (bundled, made here, the chosen folder),
  entries that are files or folders, loading off the main actor with the
  old costume kept on until the new one is ready. Each character folder
  and its three files are watched. A trap found on the way: reading a PNG
  touches its attributes, so watching `.attrib` made every load ask for
  another, an endless reload that pinned every core; attribute events are
  no longer watched and a rescan only counts as a change when a file's
  size or date differs.
- **Not done**: a moving face on a drawing (the head turns as one piece);
  drawing the nearer leg last; the plan's warning for a limb gap narrower
  than a mesh cell; pooled IOSurfaces (a plain copy out of the render
  target was fast enough).
- Bundled **Doodle**, drawn in code (`ExampleCharacter`, also the test
  fixture; `swift run costume-examples --character <folder>`). Meta's own
  examples are linked, not bundled. `project.yml` adds
  `Costumes/Resources/Characters` as a folder reference (resources are
  otherwise flattened, and every character has a `texture.png`).
- Verified: 79 CostumeCore tests (22 new: block and flow YAML agreeing,
  the golden file, refusals with line numbers; folder write then read;
  mesh covering the mask and not the gap; in-mask weights against the
  straight-line control; mask tools; paper to mask; joint guessing; the
  drawing reproduced within half a pixel when the wearer stands as drawn,
  at twice the size, and with sides swapped; an arm raised leaving the
  legs alone; whole-character fade; wearer's proportions; the rasteriser
  and the slow path against the cut-out), and live with
  `poseiosc-testsend --lively`: one and three wearers, six wearers
  cycling through SVG costumes and Doodle together, Mirror on and off,
  the maker opened on Doodle's drawing and saved to "Made here"
  (`--maker <picture>` and `--maker-save` launch arguments exist for
  that check). Not checked here: the brush and the handles by hand,
  reloading on a save from a painting app, a recording with a character
  in it, a real drawing on paper, one of Meta's example folders.
- **Mac app icons, full size** (asked for in a side conversation the same
  day): Joel wanted every macOS icon full size rather than sitting small
  in a grey box, which is how Costumes, 3D Costumes and Speaker (the
  amber ones) were being shown. Each of the eleven Mac apps now has an
  Icon Composer document, `<app folder>/AppIcon.icon`: the background
  gradient as a fill in `icon.json` under one full-bleed layer holding
  the figure, the arcs and the badge, so macOS draws the icon's shape
  itself instead of being handed a ready-made squircle picture to
  recognise. The Mac `AppIcon.appiconset` folders are gone (the asset
  catalogues stay); the iOS icon is untouched. `Design/render_icons.swift`
  also writes the transparent layer and prints each gradient;
  `Scripts/make_appicons.sh` replaces `make_appiconsets.sh` and renders
  the README's `Images/icon-mac-*.png` from the documents with Icon
  Composer's `ictool`. XcodeGen picks the document up as a resource with
  no change to `project.yml`, and Xcode still makes a fallback
  `AppIcon.icns` for macOS 15. All eleven Mac apps build with it.
- Versions to 1.12.0 (build 17); no sender change, so no App Store upload.

## v1.13 – VTube Studio output in Router (2026-12-03)

Stage 4 of the Costumes plan, and the last of the four. Joel merged v1.12
and said "please start stage 4". He had chosen "VTube Studio bridge",
living "In TrackOSC Router", and confirmed VTube Studio is installed on
his Mac for the real check.

- **A bridge, not an importer.** Loading Live2D models ourselves was ruled
  out at the planning stage by the Cubism SDK's licence (the Core library
  cannot be redistributed in an open-source app). VTube Studio already
  loads them and has a public plugin API, so the Router feeds it tracking
  values and VTube Studio does the rest.
- **`VTubeCore`**, a local package with no dependencies, so it is tested
  headless like SynthCore. `VTSMessages` (the envelope and the payloads
  this app uses, checked against the API's documentation and its
  `ErrorID.cs`), `VTSClient` (an actor over `URLSessionWebSocketTask`;
  each request waits for the reply with its ID, so replies in any order
  reach the right caller; a closed socket fails whatever is waiting),
  `VTSSession` (connect, authenticate, subscribe to model changes, list
  parameters, create the missing custom ones, stream; reconnect after 1,
  2, 4, 8 and then 15 seconds) and `VTSSender`.
- **Permission is asked for only on a click.** The session is told when
  it may ask: switching Connect on, or the Authorise button. A refusal, a
  token revoked while connected (error 8 on the next message) or refused
  at the door leaves it "denied" and disconnected, without asking again,
  so VTube Studio never fills with pop-ups. Coming back up with a saved
  token never asks; changing the host or port reconnects without asking.
  The token is kept in the app's settings.
- **One message about every thirtieth of a second, carrying everything.**
  VTube Studio lets go of a parameter that has not been re-sent for a
  second, so every live value goes in every message. A value whose source
  goes quiet is dropped after half a second and the avatar returns to
  rest; a rule's one-off value is held for a second and a half. Names
  VTube Studio does not have are left out, because one unknown name has
  the whole message refused; a refusal for a missing parameter makes the
  session list them again and recreate its own, at most every five
  seconds.
- **Custom parameters by default.** The standard twenty-one rows write
  `TrackOSC…` parameters that the Router creates, and the user maps them
  to Live2D parameters inside VTube Studio. That keeps TrackOSC's values
  separate from VTube Studio's own tracking and makes no assumption about
  VTube Studio's parameter names: a row that writes one of VTube Studio's
  own parameters picks it from the list VTube Studio reports at run time,
  and nothing in the code names them. A parameter of the same name made
  by VTube Studio or another plugin is used rather than fought over.
- **New sources**, also usable in rules: body lean and shoulder tilt in
  degrees (both read across the picture, so they do not flip when the
  person turns round) and hand openness (fingertips against knuckles from
  the wrist, so it does not depend on the hand's size in the picture).
- **A rule action**, "VTube Studio parameter", and an eleventh preset.
- **Found and fixed on the way** (noted in the plan): `RuleStore.load()`
  decoded the whole file or nothing, so one rule written by a newer
  version (this one adds an action and three sources) made an older
  version show its starter rules and then overwrite the file on the next
  save. Rules are now read one by one (`LossyArray`), an unreadable one
  is left out and reported in the feed, and the file as it was is copied
  to `rules.json.bak` first. The mapping table's file is read the same
  way.
- **A mock VTube Studio** (`VTubeMock`, and `swift run vts-mock`): a
  WebSocket listener that answers what the Router asks, with the real
  limits (name rules, value limits, a hundred parameters a plugin,
  another plugin's parameter refused, one plugin setting a parameter at a
  time) and the one-second fall back to default. The tests run the real
  client against it on a local socket.
- Verified: 21 VTubeCore tests (the envelope; replies and errors as in
  the documentation; names; the lossy array; the scheduler's rate, expiry
  and clamping; token, authentication, list, create, inject and the
  refusals; a hundred parameters and no more; replies out of order; a
  closed connection; first connection waits for approval and the second
  never asks; no asking without leave; a refusal not repeated; revoked
  while connected and while away; streaming rate, a held value never
  falling back and a stopped one falling back within 1.2 seconds;
  reconnecting after a drop and following the model; nothing listening;
  a parameter that cannot be made; VTube Studio restarted having
  forgotten the plugin, with values being submitted throughout), three
  tests of the new measurements in the Colours test target, and the
  Router itself against `vts-mock` with `poseiosc-testsend --lively`:
  connected, twenty-one parameters created, 28 to 29 messages a second
  with live values, reconnected on relaunch without asking, and shown as
  needing authorising after the mock was restarted without its tokens.
  (`-vtubeEnabled YES -vtubePort 8011 -vtubeAskAtLaunch YES --panel
  vtube` are the launch arguments used for that.) One thing seen once and
  not reproduced in three replays: after such a restart the Router asked
  the mock for a new token without the Authorise button having been
  pressed by the test. Since then a host or port change no longer counts
  as leave to ask, and the test for that sequence was added.
- Not checked here: real VTube Studio (the Allow pop-up, the parameters
  appearing in its lists, an avatar following, revoking there), and the
  rules-file change inside the app (the reading is tested in the
  package; the app's own container is closed to the test shell).
- Joel tried it with VTube Studio itself the same day: "VTuber works
  great!"
- **README**, asked for with that verdict: "please ensure that the
  individual descriptions of the reciever macOS apps have screenshots next
  to their descriptions … fine to reuse the ones used further up". Each
  Mac receiver app's section under "Using it" (Recorder, Speaker, Router,
  Colours, Particles, Text, Synth, Costumes, 3D Costumes) now opens with
  its screenshot, and the Router's VTube Studio tab, the Colours contact
  sheet and the Costumes pictures of bending, physics, characters and the
  maker sit beside the paragraphs that describe them. They are the same
  files as in the gallery at the top, which stays.
- Versions to 1.13.0 (build 18); no sender change, so no App Store upload.

## 3D Costumes plan (2026-12-03) and v1.14 – any humanoid rig (2026-12-04)

With the four 2D and Router stages merged, Joel said "let's plan the 3D
Costumes work". Asked what the app should open, what should move and what
the stage should gain, he chose everything on offer: **formats** VRM, any
rigged glTF/GLB, Mixamo's `.dae` directly and any USD rig; **movement**
hair and clothes physics, the face, fingers and feet on the floor;
**stage** recording, lighting and shadow, a backdrop and camera views;
staged, "formats first". The plan is five stages, one pull request each:
1.14 any rig, 1.15 glTF/VRM/Collada, 1.16 head, face and fingers, 1.17
spring bones and feet, 1.18 the stage. "Any rig" comes first because
every later format relies on it. FBX stays out: no Apple framework reads
it. Ready Player Me, which would once have been on the list, shut its
service in January 2026; its files are ordinary GLB.

**Experiments first (stage 0, throwaway code).** RealityKit only loads
USD, has no documentation in its interface file and cannot be tested
headless, so six questions were settled in a debug scene before anything
was built on them:

- A skinned mesh built in code works: `MeshResource.Contents` → `Model` →
  `Part` with `skeletonID` and `jointInfluences` (a flat buffer, vertex by
  vertex). `jointNames` come back as the plain names given, and
  `jointTransforms` start at the rest pose.
- Blend shapes work on the same part as skinning
  (`setBlendShapeOffsets`); `BlendShapeWeightsComponent.weightSet` has one
  entry per part, and its weight names are not in the order they were
  added, so weights must be looked up by name.
- 300 joints are fine and eight influences per vertex are accepted; a
  mesh of 50,002 vertices with 200 joints and 50 targets is built off the
  main actor in 66 ms.
- Textures: RealityKit's v runs the other way from glTF's (use 1 − v);
  the default sampler repeats and filters; `.transparent` blending uses
  the texture's alpha; `opacityThreshold` gives a dithered cut-out;
  `faceCulling = .back` works.
- `RealityRenderer` draws skinned, unlit and `OpacityComponent`-faded
  entities into a Metal texture in a few milliseconds, so recording that
  way is viable. Colours come out tone-mapped and lit materials were not
  confirmed: stage 5 details.
- So glTF and VRM can be loaded natively in stage 2. The fallback had been
  to convert them to USD text on the fly.

Two things found on the way: **Mirror turned the 3D stage black** (an
existing bug: the camera was a child of the entity that was scaled by
−1), and a launch gotcha: a bare `--flag` followed by `-key value` leaves
a stray argument that AppKit takes for a file to open, and the app then
opens no window, so checking flags always carry a value.

**v1.14, stage 1.**

- **Finding the bones** (`HumanBone`, `JointNameParser`, `HumanoidMap`).
  Names are read as a person would read them: path and namespace dropped,
  the tool's prefix dropped (`mixamorig:`, `DEF-`, `J_Bip_`, `_joint`),
  split into words, the side found (written out, or a single L or R at
  either end), helper joints set aside (twist, IK, ends, hair). Limbs,
  hands, head, eyes and fingers go by those words. The trunk goes by
  shape instead: hips = the joint above both legs, spine = up to the
  joint both arms hang from, neck = from there to the head. One rule then
  covers Mixamo's three spine joints, Apple's seven and Rigify, which
  calls the whole column "spine". "Arm" and "leg" on their own are upper
  in some rigs and lower in others, so they fill whichever place is
  empty. A file's own map (VRM, next stage) beats the names, and a
  person's choice beats both. The canonical bone names are VRM 1.0's, so
  that map can cross between packages as strings.
- **Posing without assumptions** (`HumanoidRig`, `FKSolver`). The old
  solver aimed each joint's +X down the bone, which only Apple's rig
  guarantees. Now each bone's rest direction is measured towards its
  mapped child, and the body's rest frame from the hips to the top of the
  spine and across the legs and the arms; so axes, A-pose or T-pose,
  units and up axis stop mattering. The trunk takes a whole frame at each
  end, blended along the spine. A limb bone is first carried by its
  solved parent and then swung the short way onto the live direction
  (before, limbs were aimed from the rest pose in world space, so a body
  turned right round flipped its arms); when the elbow or knee is bent
  enough to define a plane, that plane also sets the upper bone's twist
  and the lower bone is a hinge. `FKSolver`'s public surface, `AppleRig`,
  `Blocky.usda` and the four existing solver tests are unchanged.
- **App.** Every skinned mesh in a file is driven (only the first was);
  the skeleton's place inside the file (centimetres, Z up, a turned
  parent) is carried into the rest pose; wearers keep their identity by
  where their hips were rather than by their place in the sender's list;
  the stage has a mirrored group that the camera is not in, which fixes
  Mirror; the Rig tab is a table of bone, joint and how it was found,
  with a menu per bone, Swap left and right and Forget My Choices, the
  choices kept in `<model file>.trackosc.json` beside the model (or in
  Application Support for a model the app cannot write beside).
- **Fixtures instead of other people's models.** `ExampleRig` writes
  Blocky as Mixamo, Unreal, Rigify or VRoid would have rigged it (in the
  form those names take in a USD file, which cannot hold ":" or "."), in
  a T-pose or an A-pose, with bone axes along X, along Y or arbitrary, in
  metres or centimetres, Y up or Z up; `costume3d-blocky` has options for
  each. The test sender gains `--turn`.
- Verified: 23 Costume3DCore tests (13 new: 45 names across the tools;
  all five schemes mapped completely, helpers left out, the scheme
  recognised; odd and plain names; a stated map and a person's choices
  taking precedence, the file round trip; swapped sides noticed and
  swapped back; every one of 720 rig variants landing its joints within
  2 cm of Apple's rig in three poses; live directions reached; a full
  turn in 2° steps with the arm never turning on the chest; a bent elbow
  setting the upper arm's twist; 0, 1, 3 and 7 spine joints; no hips, no
  pose), and live with `poseiosc-testsend --turn`: Blocky and the Mixamo
  (A-pose, centimetres, +Y bones), Unreal (arbitrary axes), Rigify (Z up)
  and VRoid (centimetres, Z up) variants upright, the right size, on the
  floor and following the turn; Mirror on; two bones chosen by hand and
  forgotten again (scripted for the check, not left in).
- Not checked here: a real Mixamo, Unreal or Blender export (the app's
  menus by hand, and names the tables have not met); several people.
- Versions to 1.14.0 (build 19); no sender change, so no App Store upload.

## v1.15 – glTF, VRM and Collada in 3D Costumes (2026-12-04)

Joel tried v1.14 with three Mixamo characters converted to USDZ ("it
worked great"), the Rig menus, Swap left and right and Mirror, merged it,
and said "please start stage 2". Stage 2 of the 3D plan is the formats
avatars actually come in.

- **A reader of our own** (`AvatarCore`, a new package, Foundation and
  simd only). RealityKit loads only USD and there are to be no
  dependencies, so glTF is read here: the GLB container, the document
  (Codable, extensions kept as loose JSON), buffers in the file, as
  `data:` URIs or as files beside a `.gltf` (never outside its folder),
  and accessors of every component type with normalised integers,
  interleaved views and sparse accessors, every read checked against the
  bytes that are there. Draco and meshopt compression are refused in
  words; KTX2 pictures are reported and skipped.
- **Baking, in place of special cases** (`SourceScene.bake`). The plan
  had a list of things to handle one by one: scaled or turned parent
  nodes (centimetres, Z up), a bind pose that is not the rest pose, two
  skins binding one node differently (it proposed proxy joints), meshes
  with no skin, VRM 0.x facing backwards (it proposed a turned root). One
  step removes them all: every point is moved to where it stands at rest
  (through its skin's joints and inverse binds, or its node), and every
  joint is given a rigid rest transform, its node's turn with the scale
  taken out. After that one array of joint rotations poses everything by
  ordinary skinning; unskinned meshes are bound wholly to their node's
  joint; and since stage 1's solver measures a rig's own up, left and
  forward from its bones, which way the file faces needs no handling at
  all. Normals go by the inverse transpose, mirrored nodes have their
  winding reversed, missing normals are worked out, more than four
  influences are reduced to the strongest four.
- **VRM** (`VRMModel`, `VRM0Parser`, `VRM1Parser`). Both versions are read
  into 1.0's terms: bones (0.x's thumb names moved one in), expressions
  (presets renamed, `a` to `aa`, `joy` to `happy` and so on, weights out
  of a hundred to 0–1, binds by mesh), spring bones (0.x's groups unrolled
  into chains, collider offsets taken out of Unity's axes) and who made
  the model and on what terms. The bone list goes to stage 1's
  `HumanoidMap` as "stated", above names and below a person's choices.
  Expressions and springs are read and tested now and driven in stages 3
  and 4; morph targets are in the baked scene but not yet in the mesh.
- **Collada through SceneKit, kept in one file** (`ColladaLoader`). The
  `.dae` is read as bytes (reading by URL goes through a helper process
  that the sandbox refuses; by bytes it works), nodes, skins, geometry and
  materials are copied out as numbers into the same `SourceScene`, and
  the SceneKit scene is dropped. SceneKit hands over texture coordinates
  the same way up as glTF. Pictures are looked for only in the file's own
  folder (as named, by bare name, in `textures`). Collada's transparency
  settings differ from tool to tool, so a part is cut out only where its
  picture is actually see-through, and every part is shown two-sided
  (hair and lashes are often flat cards).
- **Materials** (`AvatarMaterials`). An ordinary material becomes
  `PhysicallyBasedMaterial` (the metallic-roughness picture split into
  the two grey pictures RealityKit wants); `KHR_materials_unlit` becomes
  `UnlitMaterial`; MToon cannot be reproduced, so it is drawn flat by
  default, which is how VRM models are meant to look, with a Display
  switch to light it. Colour factors are linear; pictures over 2048
  pixels are reduced as they are decoded.
- **Mirror and culling.** Mirroring the stage reverses every triangle's
  winding, and RealityKit then hides the wrong side of single-sided
  parts (seen as a cape drawn in front of its wearer). While mirrored,
  materials that hide their backs hide their fronts.
- **App.** One prepared model (mesh, pictures, materials) is shared by
  everyone wearing it and kept while its file is unchanged. A sub-folder
  holding a model and its pictures (a Mixamo download unzipped) is one
  entry. The library no longer reloads when the app's own
  `.trackosc.json` appears beside a model. The Rig tab gains **About this
  model**: name, authors and the file's terms of use and licence link,
  shown and not enforced.
- **Fixtures.** No third-party avatars, as before: `ExampleAvatar` writes
  Springy (blocks on VRoid-named bones, a ponytail on four joints as a
  spring bone, a face on a 64-pixel picture with a cut-out fringe, mouth
  and eyelid morph targets, a see-through cape, a hat on a scaled node
  with no skin, a band on the left wrist) as VRM 1.0, VRM 0.x (facing
  −Z), a plain GLB with Mixamo's names, under a centimetre Z-up armature,
  with meaningless joint names, and as Collada in Mixamo's layout. The
  PNG is written without any framework (stored, not compressed).
  `Springy.vrm` is bundled, and a test holds it to what the writer writes.
  The test sender's `--people N` now sends N 3D bodies too.
- Verified: 41 `AvatarCore` tests (container, accessors, paths, baking
  against glTF's own skinning rule at rest and posed, two skins on one
  joint, rigid meshes, mirrored nodes, tidied weights, morph targets,
  loops in the node tree, both VRM versions from hand-written JSON, every
  example variant read back, strips and fans, eight influences, refused
  compression); 2 new `Costume3DCore` tests that pose all six example
  variants with stage 1's solver and skin a hand to where the live wrist
  is; and live with the test sender: the VRM 1.0, VRM 0.x, plain GLB,
  armature, nameless-joint and Collada files each upright, the right
  size, facing the body's way and following a turn; the face the right
  way up with its mark on the figure's own left; the fringe cut out and
  the cape see-through; 1,232 joints; a model with no skeleton stood at
  the wearer's height; four broken files each answered in a sentence;
  Mirror on lit and flat models; toon models lit; three people in one
  model.
- Not checked here: any real file. A VRoid Studio export (its many
  see-through layers on the face are the likeliest thing to look wrong),
  a GLB from Blender, a Mixamo `.dae` download (SceneKit has read those
  for years, but only our own Collada writer's output was tried), and
  very large models.
- Versions to 1.15.0 (build 20); no sender change, so no App Store upload.

## Verification record (2026-07-28)

- `swift test` in `PoseioscShared`: 18 tests green, including round-trips for
  all five message types, malformed-input handling, and the golden-bytes
  encoding test.
- `xcodebuild` clean for both schemes (`PoseioscSender` generic/iOS with
  signing disabled; `PoseioscReceiver` macOS).
- End-to-end on loopback: `poseiosc-testsend` → receiver GUI (animated
  skeleton/hand/face/text/animal rendering confirmed) and → 
  `poseiosc-testlisten` (decoded output verified textually).
- Bonjour: `dns-sd -B _osc._udp local.` shows
  `Poseiosc Receiver (<hostname>)` while the receiver runs.
- On-device iPhone test: pending user hardware (see README checklist).
