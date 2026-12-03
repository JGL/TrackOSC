# TrackOSC Costumes – making a costume

A costume is one SVG file with named layers. TrackOSC Costumes places each
named layer on the tracked body, face or hands; everything else is drawn
where it sits in the drawing, fitted to the stage (scenery).

## The layer names

| Name | Follows | Notes |
|---|---|---|
| `bone:torso` | shoulder midpoint → hip midpoint | top of the art = shoulders |
| `bone:shoulders`, `bone:hips` | left → right joint | horizontal art |
| `bone:neck` | head centre → shoulder midpoint | |
| `bone:upperArm:left` / `:right` | shoulder → elbow | |
| `bone:forearm:left` / `:right` | elbow → wrist | |
| `bone:hand:left` / `:right` | wrist → a little beyond | |
| `bone:thigh:left` / `:right` | hip → knee | |
| `bone:shin:left` / `:right` | knee → ankle | |
| `bone:foot:left` / `:right` | ankle → a little beyond | usually `.fixed` |
| `bone:arm:left` / `:right` | shoulder → elbow → wrist, **bending** | one piece for the whole arm; see "Limbs that bend" |
| `bone:leg:left` / `:right` | hip → knee → ankle, **bending** | one piece for the whole leg |
| `head` | left ear → right ear | horizontal art; eyes or the nose when ears are hidden |
| `face:leftEye`, `face:rightEye`, `face:leftBrow`, `face:rightBrow`, `face:nose`, `face:mouth`, `face:jaw`, `face:face` | the Face Landmarks cluster | without landmarks they ride on the head; the mouth opens with the lips |
| `hand:palm`, `hand:thumb`, `hand:index`, `hand:middle`, `hand:ring`, `hand:pinky` | the Hands detector's joints | add `:1`, `:2` or `:3` for one phalanx and `:left`/`:right` for a side; without hand data they sit at the body's wrist |
| `guide:torso`, `guide:shoulders` | measured, never drawn | a two-point line: how big the figure is in your drawing |
| `prop:<name>` | nothing: it is loose | falls, bounces off bodies and the stage edges; see "Things that move by themselves" |
| `pivot` | inside any layer | a two-point line: the layer's own axis (start → end); three points in a bending limb (root, joint, tip) |

Flags after a dot: `.stretch` (lengthen along the bone, keep the width),
`.fixed` (never scale with the bone, only with the figure), `.noflip`
(do not mirror when the person faces away), `.front` / `.back` (only
when facing the camera / away). Names are case-insensitive; spaces,
hyphens and underscores are ignored, so `Bone: Upper Arm: Left` works.

The person's **left** is on the picture's **right**: draw the figure as
if it were facing you. When the tracked person turns their back, every
layer without `.noflip` is mirrored.

## Limbs that bend

Draw a whole arm or leg as one layer and name it `bone:arm:left`,
`bone:arm:right`, `bone:leg:left` or `bone:leg:right`. The art bends at
the elbow or knee rather than being cut in two. Inside the layer, draw a
`pivot` line with three points: the shoulder (or hip), the elbow (or
knee), the wrist (or ankle). Without a pivot the joint is taken to be the
middle of the layer, top to bottom.

Everything in the layer bends: stripes, seams, cuffs. Anything drawn
beyond the last pivot point (a hand, a shoe) rides on the end and keeps
its shape. You do not need to add points along the limb; the app adds
them where the bend needs them. By default the limb's width follows its
length; `.stretch` keeps the width at the figure's scale, and `.fixed`
keeps the art's own length too. `noodle.svg` is an example to copy from.

A costume can mix both: a rigid `bone:upperArm:left` and
`bone:forearm:left` pair on one side and a bending `bone:arm:right` on
the other, if you like.

## Things that move by themselves

Three words after a dot make a layer ride on another and move with some
life of its own. Each rides on the plain layer of the same name, so draw
it in place: a plait named `head.dangle` goes where you drew it beside
the `head` art.

| Name | What it does | Pivot line |
|---|---|---|
| `head.dangle`, `bone:torso.dangle`, … | hangs and swings: hair, plaits, scarves, tails, earrings | the chain itself, from where it is fixed to its free end (two or more points) |
| `head.spring`, `bone:torso.spring`, … | stays put but lags, overshoots and settles: bobbles, bellies, antennae | two points: where it is fixed, then its middle (without one the whole part just shifts a little) |
| `head.attach`, … | rides along with no movement of its own: a hat, glasses | none |

Loose things are layers named `prop:` and a name of your choosing, such
as `prop:ball`. A prop starts where you drew it, falls, bounces off
people's arms and legs and off the stage edges, and rolls. Add `.rain`
and it falls from the top again and again (leaves, snow, confetti), with
`.count16` saying how many; `.behind` draws it behind people;
`.nocollide` lets a prop or a dangling part pass through bodies.

To tune one part, add a word and a whole number (a percentage of the
app's Physics sliders, so 100 changes nothing): `.stiff40` is floppier,
`.stiff200` stiffer, `.damp150` settles sooner, `.gravity50` is lighter,
`.bounce90` bounces a little less than the slider says. `.nodes8` gives a
chain eight points instead of the number the app would choose. Decimals
cannot be used because the dot separates words.

A dangling part cannot hang from a bending limb (`bone:arm:left`); hang
it from `bone:upperArm:left` or `bone:forearm:left` instead. A cape on a
chain swings and is pushed by arms, but it will not drape like cloth.
`bobble.svg` has plaits, a scarf, a hat with a bobble, a ball and snow to
copy from.

## Pose Animator characters

The app also opens characters made for Google's Pose Animator
(github.com/yemount/pose-animator) as they are. Such a file has a group
named `skeleton` holding small circles named after joints (`leftShoulder`,
`rightElbow`, `leftEye0`, `jawMid` and so on) and a group named
`illustration` holding the drawing as paths. Move the skeleton's circles
to fit your drawing, never rename or delete them, and the whole drawing
bends with the body and the face. `blob.svg` is an example in that
format; Pose Animator's own repository has the skeleton template to start
from and several sample characters.

Layer names from the table above mean nothing in a Pose Animator file,
and the other way round: a file is one kind or the other.

## Characters from drawings

A character can be a drawing rather than an SVG: a picture of a figure,
cut out and bent as one piece. Use **New Character from Drawing…** in the
Costumes tab (or File > New Character from Drawing…, ⌘N).

1. **The drawing.** Open, paste or drop a picture. A drawing on plain
   paper, photographed square-on in even light, works well. One figure,
   facing you, with its arms and legs apart from the body and from each
   other: parts that touch in the drawing are joined in the character.
2. **The mask.** The bright part is the character and the dimmed part is
   left out. The app tries the picture's own transparency (a PNG with a
   clear background), then lifting the figure out as Photos does, then
   the lines on the paper; choose another under **Find it by** if the
   first is wrong, and with **Lines on paper** move **Sensitivity** until
   the whole outline is caught. The outline must be closed for the inside
   to fill. **Add to Mask** and **Erase Mask** are brushes: rub out the
   paper between the legs or under the arms if it was filled in, paint in
   anything missed. **Tidy Up** fills holes and drops loose specks.
3. **The joints.** Sixteen handles, guessed to begin with. Drag each to
   the middle of its joint: "head" to the middle of the head, "chest"
   between the shoulders, "hips" between the hips. Left and right are the
   figure's own, so for a figure facing you its left (orange) is on your
   right. The app warns when a joint is off the drawing.
4. **Wear it.** **Try It On** puts it on the stage as it is; **Save**
   keeps it under **Made here**, where a right-click offers Edit, Reveal
   in Finder, Export a Copy and Move to Trash.

A saved character is a folder of three files, the layout Meta's Animated
Drawings uses (github.com/facebookresearch/AnimatedDrawings), so their
characters open here and these open there:

- `texture.png`: the drawing.
- `mask.png`: white where the character is, black elsewhere, the same
  size as the texture.
- `char_cfg.yaml`: `width`, `height` and a `skeleton` list of sixteen
  joints, each with a `name`, a `parent` and a `loc` of `[x, y]` in pixels
  from the top left: `root`, `hip`, `torso`, `neck` (the middle of the
  head), then `shoulder`, `elbow`, `hand`, `hip`, `knee` and `foot` for
  `left_` and `right_`.

Put such folders in your costumes folder and they appear in the library;
saving `mask.png` or `texture.png` from a painting app reloads the
character. The drawing keeps its own proportions and follows the
directions of your limbs (Display > Limb lengths can stretch it to
yours), and it is never mirrored. Its face does not move, and layer
names, physics flags and props do not apply to it. `Doodle` is the
bundled example.

## Exporting

- **Illustrator**: name layers or groups as above (`bone:torso`). File →
  Export → Export As → SVG, Styling *Internal CSS* or *Presentation
  Attributes*, Object IDs *Layer Names*, Decimal 2, untick Responsive.
  Illustrator writes `:` as `_x3A_` and `.` as `_x2E_` – that is fine.
- **Inkscape**: name layers (Layer → Layers and Objects, double-click a
  name). Save as *Inkscape SVG* or *Plain SVG*; the label is kept either way.
- **Figma**: name the frames or groups and export the top frame as SVG
  with *Include "id" attribute* ticked.
- **Affinity Designer**: name the layers; File → Export → SVG, tick
  *Export text as curves* and *Add line breaks*; the names come through as
  `serif:id`.

Things the app does not draw: gradients and patterns (flatten them),
`<use>` clones (expand them), clip paths, masks, filters, text (convert to
outlines) and embedded images. The inspector lists what was skipped.

Put your files in a folder and choose it with **Choose Folder…**; the app
reloads a costume when you save it, so keep the drawing app open and
watch the stage.
