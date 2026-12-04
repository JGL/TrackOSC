# TrackOSC 3D Costumes – models

Three ways to dress the 3D body pose (`/poses3d/arr`, so turn on **3D
Body** on the sender):

1. **Mannequin** – built in. Capsules on every bone; works the moment 3D
   poses arrive. **Blocks** is the same idea with boxes.
2. **A rigged model** on any humanoid skeleton, in any of these formats:
   - **VRM** (`.vrm`, versions 0.x and 1.0): the avatar format VRoid
     Studio and many other tools write. A VRM lists its own bones, so
     nothing has to be guessed.
   - **glTF** (`.glb`, or `.gltf` with its `.bin` and pictures beside
     it): what Blender and most web tools export, and what Ready Player
     Me avatars were.
   - **Collada** (`.dae`): Mixamo's downloads work as they come. Unzip
     the download and keep the `.dae` and its `textures` folder
     together; put that folder in your models folder and it is listed
     under the folder's name.
   - **USD** (`.usdz`, `.usd`, `.usda`, `.usdc`, `.reality`).

   You do not have to rename anything: where the file does not list its
   bones, the app reads the joints' names and the skeleton's shape and
   works out which joint is which bone.
   - **Names it reads**: Mixamo (`mixamorig:LeftForeArm`, also without
     the prefix, as Ready Player Me had them), Unreal (`lowerarm_l`),
     Blender's Rigify (`DEF-forearm.L`), VRoid (`J_Bip_L_LowerArm`),
     Apple's motion-capture rig (`left_forearm_joint`) and plain names
     (`Left Elbow`, `L_Wrist`, `Thigh.R`). Left and right can be written
     out, or be an `L`/`R` at either end of the name.
   - **The trunk is found by shape**, not by name: the hips are the joint
     above both legs, the spine runs from there to the joint both arms
     hang from (one joint or seven), and the neck from there to the head.
   - **The rest pose** can be a T-pose or an A-pose. The bones' own axes
     can lie any way. The file can be in metres or centimetres, with Y or
     Z up, facing forwards or backwards, with its skeleton under scaled
     or turned parent nodes.
   - **FBX** cannot be read (nothing on a Mac reads it without extra
     software). From Mixamo, choose Collada (`.dae`) in the download
     box; otherwise Reality Converter (free from Apple) turns FBX and
     glTF into USDZ, and Blender opens FBX and exports glTF or USD.
   - **The Rig tab** lists which joint was taken for each bone and how it
     was found (by name, by shape, or chosen by you). If one is wrong,
     pick another from its menu; if the model moves the wrong arm, use
     **Swap left and right**. Your choices are kept in a small file
     beside the model, `<model file>.trackosc.json`, so they travel with
     it; **Forget My Choices** removes it.
   - **What is driven**: hips, spine, neck, head, arms, legs and feet,
     on every mesh in the file. The model keeps its own bone lengths and
     is scaled to the wearer's height. Fingers, the face and hair do not
     move yet (a VRM's expressions and spring bones are read, and wait
     for the versions that drive them).
   - **How it looks**: an ordinary glTF or Collada material is lit by
     the stage. A VRM's toon material (MToon) cannot be reproduced, so
     it is drawn as flat colour, which is how most VRM models are meant
     to look, without outlines, shading ramps or rim light; **Display ›
     Light toon models (VRM) like the others** lights them in place of
     that. Cut-outs (lashes, hair), see-through parts and two-sided
     parts are kept. Pictures larger than 2048 pixels are made smaller.
   - **Whose model it is**: a VRM says who made it and on what terms
     (who may wear it, commercial use, credit, changes, a licence link).
     The Rig tab shows all of that under **About this model**. TrackOSC
     shows the terms and does not enforce them: keeping to them is up to
     you.
   - **What cannot be read**: Draco or meshopt compressed meshes (export
     without mesh compression), KTX2/Basis pictures (the model shows,
     plain where a picture is missing), points and lines, and anything a
     file keeps outside its own folder. The Rig tab says what was left
     out.
   - **Examples made by code**, so there is something to try that is
     nobody else's artwork. `Springy.vrm` here is a small VRM 1.0 figure
     with a ponytail on four joints, a face drawn on a picture, a mouth
     and eyelids as morph targets, a cape and a hat;
     `cd AvatarCore && swift run avatar-example --format vrm0 out.vrm`
     writes it in the other formats (`vrm1`, `vrm0`, `glb`, `dae`;
     `--armature` puts the skeleton under a node in centimetres with Z
     up, as files converted from FBX often are; `--obscure` gives the
     joints meaningless names). `Blocky.usda` is a hand-made USD example
     on Apple's rig: open it in a text editor to see the joint list and
     bind transforms. The same figure in other tools' conventions comes
     from
     `cd Costume3DCore && swift run costume3d-blocky --scheme mixamo --pose a --axes y --units cm out.usda`
     (schemes `apple`, `mixamo`, `unreal`, `rigify`, `vroid`).
3. **A folder of parts** – no rigging at all. Put one model per bone in a
   folder, named `torso`, `neck`, `head`, `upperArm-left`, `forearm-left`,
   `hand-left`, `thigh-left`, `shin-left`, `foot-left` (and `-right`),
   `shoulders`, `hips`. Each part's longest axis is laid along its bone
   (top to bottom for tall parts, so model a forearm standing up with the
   elbow at the top) and scaled to the bone's length.

Choose a folder with **Choose Folder…**. In it, a model file is a rigged
costume; a sub-folder holding a `.vrm`, `.glb`, `.gltf` or `.dae` file
(with its pictures) is that model; a sub-folder of USD part files is a
parts costume. The app reloads when a model changes.
