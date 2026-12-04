# TrackOSC 3D Costumes – models

Three ways to dress the 3D body pose (`/poses3d/arr`, so turn on **3D
Body** on the sender):

1. **Mannequin** – built in. Capsules on every bone; works the moment 3D
   poses arrive. **Blocks** is the same idea with boxes.
2. **A rigged model** (`.usdz`, `.usd`, `.usda`, `.usdc`, `.reality`) on
   any humanoid skeleton. You do not have to rename anything: the app
   reads the joints' names and the skeleton's shape and works out which
   joint is which bone.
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
     Z up.
   - **Getting a USDZ**: Reality Converter (free from Apple) turns glTF,
     USD and FBX files into USDZ; Blender exports USD directly. A Mixamo
     character downloaded as FBX and passed through Reality Converter
     works as it is.
   - **The Rig tab** lists which joint was taken for each bone and how it
     was found (by name, by shape, or chosen by you). If one is wrong,
     pick another from its menu; if the model moves the wrong arm, use
     **Swap left and right**. Your choices are kept in a small file
     beside the model, `<model file>.trackosc.json`, so they travel with
     it; **Forget My Choices** removes it.
   - **What is driven**: hips, spine, neck, head, arms, legs and feet,
     on every skinned mesh in the file. The model keeps its own bone
     lengths and is scaled to the wearer's height. Fingers, the face and
     hair do not move yet.
   - `Blocky.usda` here is a hand-made example on Apple's rig: open it in
     a text editor to see the joint list and bind transforms. The same
     figure in other tools' conventions comes from
     `cd Costume3DCore && swift run costume3d-blocky --scheme mixamo --pose a --axes y --units cm out.usda`
     (schemes `apple`, `mixamo`, `unreal`, `rigify`, `vroid`).
3. **A folder of parts** – no rigging at all. Put one model per bone in a
   folder, named `torso`, `neck`, `head`, `upperArm-left`, `forearm-left`,
   `hand-left`, `thigh-left`, `shin-left`, `foot-left` (and `-right`),
   `shoulders`, `hips`. Each part's longest axis is laid along its bone
   (top to bottom for tall parts, so model a forearm standing up with the
   elbow at the top) and scaled to the bone's length.

Choose a folder with **Choose Folder…**: single model files in it are
rigged costumes, sub-folders of part files are parts costumes. The app
reloads when files change.
