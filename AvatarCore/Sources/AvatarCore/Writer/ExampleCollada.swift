//
//  ExampleCollada.swift
//  AvatarCore
//
//  Springy as a Collada (.dae) file laid out the way Mixamo's downloads
//  are: centimetres, +Y up, joints named mixamorig_…, a matrix on every
//  node, skin controllers with a bind shape matrix, and the face picture
//  as a separate file beside it. Collada has no morph targets here, and
//  its cape is not see-through.
//

import Foundation
import simd

extension ExampleAvatar {
    public func collada(pictureName: String = "Springy_face.png") -> (text: String, picture: Data, pictureName: String) {
        var avatar = self
        avatar.format = .plain
        let figure = avatar.figure()
        let scale: Float = 100   // centimetres
        func f(_ v: Float) -> String { abs(v) < 1e-7 ? "0" : String(format: "%.6g", v) }
        func id(_ name: String) -> String { name.replacingOccurrences(of: ":", with: "_") }
        func rows(_ m: simd_float4x4) -> String {
            (0..<4).map { r in [m.columns.0[r], m.columns.1[r], m.columns.2[r], m.columns.3[r]].map(f).joined(separator: " ") }.joined(separator: " ")
        }
        func translation(_ t: SIMD3<Float>, scale s: SIMD3<Float> = SIMD3<Float>(1, 1, 1)) -> simd_float4x4 {
            var m = simd_float4x4(diagonal: SIMD4<Float>(s.x, s.y, s.z, 1))
            m.columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
            return m
        }
        var out = """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
          <asset>
            <contributor><authoring_tool>TrackOSC avatar-example</authoring_tool></contributor>
            <unit meter="0.01" name="centimeter"/>
            <up_axis>Y_UP</up_axis>
          </asset>
          <library_images>
            <image id="face-image" name="face-image"><init_from>\(pictureName)</init_from></image>
          </library_images>
          <library_materials>

        """
        for material in figure.materials { out += "    <material id=\"\(material.name)\" name=\"\(material.name)\"><instance_effect url=\"#\(material.name)-fx\"/></material>\n" }
        out += "  </library_materials>\n  <library_effects>\n"
        for material in figure.materials {
            out += "    <effect id=\"\(material.name)-fx\"><profile_COMMON>\n"
            if material.textured {
                out += "      <newparam sid=\"face-surface\"><surface type=\"2D\"><init_from>face-image</init_from></surface></newparam>\n"
                out += "      <newparam sid=\"face-sampler\"><sampler2D><source>face-surface</source></sampler2D></newparam>\n"
                out += "      <technique sid=\"common\"><phong><diffuse><texture texture=\"face-sampler\" texcoord=\"UVSET0\"/></diffuse></phong></technique>\n"
            } else {
                out += "      <technique sid=\"common\"><phong><diffuse><color>\(f(material.colour.x)) \(f(material.colour.y)) \(f(material.colour.z)) 1</color></diffuse></phong></technique>\n"
            }
            out += "    </profile_COMMON></effect>\n"
        }
        out += "  </library_effects>\n  <library_geometries>\n"

        func geometry(_ name: String, _ parts: [Part], scaled: Bool) -> String {
            let s = scaled ? scale : 1
            let positions = parts.flatMap(\.positions), normals = parts.flatMap(\.normals), uvs = parts.flatMap(\.uvs)
            var text = "    <geometry id=\"\(name)-mesh\" name=\"\(name)\"><mesh>\n"
            func source(_ suffix: String, _ values: [Float], _ stride: Int, _ params: [String]) -> String {
                "      <source id=\"\(name)-\(suffix)\"><float_array id=\"\(name)-\(suffix)-array\" count=\"\(values.count)\">" + values.map(f).joined(separator: " ")
                    + "</float_array><technique_common><accessor source=\"#\(name)-\(suffix)-array\" count=\"\(values.count / stride)\" stride=\"\(stride)\">"
                    + params.map { "<param name=\"\($0)\" type=\"float\"/>" }.joined() + "</accessor></technique_common></source>\n"
            }
            text += source("positions", positions.flatMap { [$0.x * s, $0.y * s, $0.z * s] }, 3, ["X", "Y", "Z"])
            text += source("normals", normals.flatMap { [$0.x, $0.y, $0.z] }, 3, ["X", "Y", "Z"])
            // Collada counts a picture's rows from the bottom.
            text += source("uvs", uvs.flatMap { [$0.x, 1 - $0.y] }, 2, ["S", "T"])
            text += "      <vertices id=\"\(name)-vertices\"><input semantic=\"POSITION\" source=\"#\(name)-positions\"/></vertices>\n"
            var base = 0
            for part in parts {
                let corners = part.indices.map { i in let v = Int(i) + base; return "\(v) \(v) \(v)" }.joined(separator: " ")
                text += "      <triangles material=\"\(figure.materials[part.material].name)\" count=\"\(part.indices.count / 3)\">"
                    + "<input semantic=\"VERTEX\" source=\"#\(name)-vertices\" offset=\"0\"/><input semantic=\"NORMAL\" source=\"#\(name)-normals\" offset=\"1\"/>"
                    + "<input semantic=\"TEXCOORD\" source=\"#\(name)-uvs\" offset=\"2\" set=\"0\"/><p>\(corners)</p></triangles>\n"
                base += part.positions.count
            }
            return text + "    </mesh></geometry>\n"
        }
        out += geometry("Body", figure.body, scaled: true)
        out += geometry("Face", figure.face, scaled: true)
        out += geometry("Hat", [figure.hat], scaled: true)
        out += "  </library_geometries>\n  <library_controllers>\n"

        func controller(_ name: String, _ parts: [Part]) -> String {
            var text = "    <controller id=\"\(name)-skin\" name=\"\(name)-skin\"><skin source=\"#\(name)-mesh\">\n"
            text += "      <bind_shape_matrix>\(rows(matrix_identity_float4x4))</bind_shape_matrix>\n"
            text += "      <source id=\"\(name)-joints\"><Name_array id=\"\(name)-joints-array\" count=\"\(figure.joints.count)\">" + figure.joints.map { id($0.name) }.joined(separator: " ")
                + "</Name_array><technique_common><accessor source=\"#\(name)-joints-array\" count=\"\(figure.joints.count)\" stride=\"1\"><param name=\"JOINT\" type=\"name\"/></accessor></technique_common></source>\n"
            let binds = figure.joints.map { rows(simd_inverse(translation($0.position * scale))) }.joined(separator: " ")
            text += "      <source id=\"\(name)-binds\"><float_array id=\"\(name)-binds-array\" count=\"\(figure.joints.count * 16)\">\(binds)</float_array><technique_common>"
                + "<accessor source=\"#\(name)-binds-array\" count=\"\(figure.joints.count)\" stride=\"16\"><param name=\"TRANSFORM\" type=\"float4x4\"/></accessor></technique_common></source>\n"
            var weights: [Float] = [], counts: [Int] = [], pairs: [Int] = []
            for part in parts {
                for v in part.positions.indices {
                    var n = 0
                    for k in 0..<4 where part.weights[v][k] > 0 {
                        pairs += [Int(part.joints[v][k]), weights.count]
                        weights.append(part.weights[v][k])
                        n += 1
                    }
                    counts.append(n)
                }
            }
            text += "      <source id=\"\(name)-weights\"><float_array id=\"\(name)-weights-array\" count=\"\(weights.count)\">" + weights.map(f).joined(separator: " ")
                + "</float_array><technique_common><accessor source=\"#\(name)-weights-array\" count=\"\(weights.count)\" stride=\"1\"><param name=\"WEIGHT\" type=\"float\"/></accessor></technique_common></source>\n"
            text += "      <joints><input semantic=\"JOINT\" source=\"#\(name)-joints\"/><input semantic=\"INV_BIND_MATRIX\" source=\"#\(name)-binds\"/></joints>\n"
            text += "      <vertex_weights count=\"\(counts.count)\"><input semantic=\"JOINT\" source=\"#\(name)-joints\" offset=\"0\"/><input semantic=\"WEIGHT\" source=\"#\(name)-weights\" offset=\"1\"/>"
                + "<vcount>" + counts.map(String.init).joined(separator: " ") + "</vcount><v>" + pairs.map(String.init).joined(separator: " ") + "</v></vertex_weights>\n"
            return text + "    </skin></controller>\n"
        }
        out += controller("Body", figure.body)
        out += controller("Face", figure.face)
        out += "  </library_controllers>\n  <library_visual_scenes>\n    <visual_scene id=\"Scene\" name=\"Scene\">\n"

        func bindings(_ parts: [Part]) -> String {
            var seen: [String] = []
            for part in parts { let name = figure.materials[part.material].name; if !seen.contains(name) { seen.append(name) } }
            return "<bind_material><technique_common>" + seen.map { "<instance_material symbol=\"\($0)\" target=\"#\($0)\"><bind_vertex_input semantic=\"UVSET0\" input_semantic=\"TEXCOORD\" input_set=\"0\"/></instance_material>" }.joined()
                + "</technique_common></bind_material>"
        }
        var children = [[Int]](repeating: [], count: figure.joints.count)
        for (i, joint) in figure.joints.enumerated() where joint.parent >= 0 { children[joint.parent].append(i) }
        func node(_ index: Int, _ depth: Int) -> String {
            let joint = figure.joints[index]
            let pad = String(repeating: "  ", count: depth + 3)
            let offset = (joint.parent >= 0 ? joint.position - figure.joints[joint.parent].position : joint.position) * scale
            let name = id(joint.name)
            var text = "\(pad)<node id=\"\(name)\" name=\"\(name)\" sid=\"\(name)\" type=\"JOINT\">\n\(pad)  <matrix sid=\"matrix\">\(rows(translation(offset)))</matrix>\n"
            for child in children[index] { text += node(child, depth + 1) }
            if index == figure.hatNode.parent {
                text += "\(pad)  <node id=\"Hat\" name=\"Hat\" type=\"NODE\"><matrix sid=\"matrix\">\(rows(translation(figure.hatNode.translation * scale, scale: figure.hatNode.scale)))</matrix>"
                    + "<instance_geometry url=\"#Hat-mesh\">\(bindings([figure.hat]))</instance_geometry></node>\n"
            }
            return text + "\(pad)</node>\n"
        }
        out += node(0, 0)
        let root = id(figure.joints[0].name)
        for (name, parts) in [("Body", figure.body), ("Face", figure.face)] {
            out += "      <node id=\"\(name)\" name=\"\(name)\" type=\"NODE\"><matrix sid=\"matrix\">\(rows(matrix_identity_float4x4))</matrix>"
                + "<instance_controller url=\"#\(name)-skin\"><skeleton>#\(root)</skeleton>\(bindings(parts))</instance_controller></node>\n"
        }
        out += "    </visual_scene>\n  </library_visual_scenes>\n  <scene><instance_visual_scene url=\"#Scene\"/></scene>\n</COLLADA>\n"
        return (out, figure.picture, pictureName)
    }
}
