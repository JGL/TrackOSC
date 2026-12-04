@testable import AvatarCore
import Foundation
import simd
import Testing

func document(_ json: String) throws -> GLTFDocument { try GLTFDocument.decode(Data(json.utf8)) }

@Suite struct VRMTests {
    @Test func aPlainGLTFIsNotAVRM() throws {
        #expect(VRMModel.read(try document(#"{"asset":{"version":"2.0"},"nodes":[{}]}"#)) == nil)
    }

    @Test func version0IsReadIntoVersion1sTerms() throws {
        let json = #"""
        {"asset":{"version":"2.0"},
         "nodes":[{"name":"hips","children":[1,2,3]},{"name":"thumbA"},{"name":"thumbB"},{"name":"hairRoot","children":[4,6]},
                  {"name":"hairA","children":[5]},{"name":"hairA2"},{"name":"hairB"},{"name":"face","mesh":3}],
         "meshes":[{"primitives":[]},{"primitives":[]},{"primitives":[]},{"primitives":[]}],
         "textures":[{"source":0},{"source":4}],
         "extensions":{"VRM":{"exporterVersion":"UniVRM-0.99","specVersion":"0.0",
           "meta":{"title":" Tester ","version":"2","author":"Somebody","contactInformation":"","reference":"a book","texture":1,
                   "allowedUserName":"OnlyAuthor","violentUssageName":"Disallow","sexualUssageName":"Allow","commercialUssageName":"Disallow",
                   "otherPermissionUrl":"https://example.com/terms","licenseName":"CC_BY_NC","otherLicenseUrl":""},
           "humanoid":{"humanBones":[{"bone":"hips","node":0},{"bone":"leftThumbProximal","node":1},{"bone":"leftThumbIntermediate","node":2},
                                     {"bone":"leftThumbDistal","node":3},{"bone":"head","node":99}]},
           "firstPerson":{"lookAtTypeName":"BlendShape"},
           "blendShapeMaster":{"blendShapeGroups":[
              {"name":"A","presetName":"a","binds":[{"mesh":3,"index":7,"weight":100},{"mesh":3,"index":8,"weight":25},{"mesh":-1,"index":0,"weight":100}],"isBinary":false},
              {"name":"Joy","presetName":"joy","binds":[],"isBinary":true},
              {"name":"Sorrow","presetName":"sorrow","binds":[]},
              {"name":"Fun","presetName":"fun","binds":[]},
              {"name":"Blink_L","presetName":"blink_l","binds":[]},
              {"name":"LookUp","presetName":"lookup","binds":[]},
              {"name":"Wink","presetName":"unknown","binds":[{"mesh":3,"index":1,"weight":250}]}]},
           "secondaryAnimation":{
              "boneGroups":[{"comment":"","stiffiness":0.8,"gravityPower":0.3,"gravityDir":{"x":0,"y":-1,"z":0},"dragForce":0.6,"center":-1,"hitRadius":0.04,
                             "bones":[3],"colliderGroups":[0,5]}],
              "colliderGroups":[{"node":0,"colliders":[{"offset":{"x":0.1,"y":0.2,"z":0.3},"radius":0.09},{"offset":{"x":0,"y":0,"z":-1},"radius":0.5}]}]}}}}
        """#
        let model = try #require(VRMModel.read(try document(json)))
        #expect(model.version == .v0)
        #expect(model.meta.name == "Tester")
        #expect(model.meta.authors == ["Somebody"])
        #expect(model.meta.references == ["a book"])
        #expect(model.meta.licenceURL == "https://example.com/terms")
        #expect(model.meta.thumbnailImage == 4)
        #expect(model.meta.terms.contains(.init("Who may wear it", "only the author")))
        #expect(model.meta.terms.contains(.init("Sexual acts", "allowed")))
        #expect(model.meta.terms.contains(.init("Licence", "CC BY-NC")))
        // The thumb's bones are named one further in, and a bone on a node that is not there is dropped.
        #expect(model.humanoid == ["hips": 0, "leftThumbMetacarpal": 1, "leftThumbProximal": 2, "leftThumbDistal": 3])
        #expect(model.warnings.contains { $0.contains("head") })
        // Presets renamed, weights out of a hundred, a custom one under its own name.
        #expect(model.expressions.map(\.name) == ["aa", "happy", "sad", "relaxed", "blinkLeft", "lookUp", "Wink"])
        #expect(model.expression("aa")?.binds == [.init(mesh: 3, target: 7, weight: 1), .init(mesh: 3, target: 8, weight: 0.25)])
        #expect(model.expression("happy")?.isBinary == true)
        #expect(model.expression("Wink")?.isPreset == false)
        #expect(model.expression("Wink")?.binds.first?.weight == 1)
        #expect(model.lookAtKind == "expression")
        // Colliders leave Unity's axes: z changes sign.
        #expect(model.colliders == [.init(node: 0, shape: .sphere(offset: SIMD3<Float>(0.1, 0.2, -0.3), radius: 0.09)), .init(node: 0, shape: .sphere(offset: SIMD3<Float>(0, 0, 1), radius: 0.5))])
        #expect(model.colliderGroups == [.init(name: "hips", colliders: [0, 1])])
        // One listed bone with a branch below it becomes two chains: down the first children, then the other child.
        #expect(model.springs.map { $0.joints.map(\.node) } == [[3, 4, 5], [6]])
        #expect(model.springs[0].joints[0].stiffness == 0.8)
        #expect(model.springs[0].joints[0].hitRadius == 0.04)
        #expect(model.springs[0].colliderGroups == [0])
        #expect(model.springs[0].centre == nil)
        #expect(model.springs[0].name == "hairRoot")
        #expect(model.referencedNodes == [0, 1, 2, 3, 4, 5, 6])
    }

    @Test func version1IsRead() throws {
        let json = #"""
        {"asset":{"version":"2.0"},
         "nodes":[{"name":"hips"},{"name":"head"},{"name":"face","mesh":2},{"name":"h1","extensions":{"VRMC_node_constraint":{}}},{"name":"h2"}],
         "meshes":[{"primitives":[]},{"primitives":[]},{"primitives":[]}],
         "extensions":{
           "VRMC_vrm":{"specVersion":"1.0",
             "meta":{"name":"One","version":"3","authors":["A","B"],"copyrightInformation":"(c) A","licenseUrl":"https://vrm.dev/licenses/1.0/","thumbnailImage":2,
                     "avatarPermission":"onlySeparatelyLicensedPerson","allowExcessivelyViolentUsage":false,"commercialUsage":"personalNonProfit",
                     "creditNotation":"required","allowRedistribution":false,"modification":"prohibited","references":["x"]},
             "humanoid":{"humanBones":{"hips":{"node":0},"head":{"node":1},"jaw":{"node":44}}},
             "expressions":{"preset":{"aa":{"morphTargetBinds":[{"node":2,"index":5,"weight":0.5},{"node":0,"index":1,"weight":1}]},"blink":{"isBinary":true}},
                            "custom":{"sparkle":{"morphTargetBinds":[{"node":2,"index":9,"weight":3}]}}},
             "lookAt":{"type":"expression"}},
           "VRMC_springBone":{"specVersion":"1.0",
             "colliders":[{"node":1,"shape":{"sphere":{"offset":[0,0.1,0],"radius":0.1}}},
                          {"node":0,"shape":{"capsule":{"offset":[0,0,0],"radius":0.2,"tail":[0,0.3,0]}}},
                          {"node":50,"shape":{"sphere":{"offset":[0,0,0],"radius":1}}}],
             "colliderGroups":[{"name":"all","colliders":[0,1,2,9]}],
             "springs":[{"name":"hair","joints":[{"node":3,"hitRadius":0.02,"stiffness":1.5,"gravityPower":0.1,"gravityDir":[0,-1,0],"dragForce":0.3},{"node":4},{"node":88}],
                         "colliderGroups":[0,4],"center":1},
                        {"name":"empty","joints":[]}]}}}
        """#
        let model = try #require(VRMModel.read(try document(json)))
        #expect(model.version == .v1)
        #expect(model.meta.name == "One" && model.meta.authors == ["A", "B"] && model.meta.copyright == "(c) A")
        #expect(model.meta.thumbnailImage == 2)
        #expect(model.meta.terms.contains(.init("Who may wear it", "only people given permission")))
        #expect(model.meta.terms.contains(.init("Excessive violence", "not allowed")))
        #expect(model.meta.terms.contains(.init("Credit", "required")))
        #expect(model.meta.terms.contains(.init("Changing it", "not allowed")))
        #expect(model.humanoid == ["hips": 0, "head": 1])
        #expect(model.warnings.contains { $0.contains("spine") })
        // Binds name the node that carries the mesh; a node with no mesh gives no bind.
        #expect(model.expression("aa")?.binds == [.init(mesh: 2, target: 5, weight: 0.5)])
        #expect(model.expression("blink")?.isBinary == true)
        #expect(model.expression("sparkle")?.isPreset == false)
        #expect(model.expression("sparkle")?.binds.first?.weight == 1)
        #expect(model.lookAtKind == "expression")
        #expect(model.colliders.count == 3)
        #expect(model.colliders[1].shape == .capsule(offset: .zero, radius: 0.2, tail: SIMD3<Float>(0, 0.3, 0)))
        #expect(model.colliderGroups == [.init(name: "all", colliders: [0, 1])])   // the collider on a missing node is left out
        #expect(model.springs.count == 1)
        #expect(model.springs[0].joints.map(\.node) == [3, 4])
        #expect(model.springs[0].joints[0].stiffness == 1.5 && model.springs[0].joints[0].drag == 0.3)
        #expect(model.springs[0].joints[1].gravityDirection == SIMD3<Float>(0, -1, 0))
        #expect(model.springs[0].colliderGroups == [0])
        #expect(model.springs[0].centre == 1)
        #expect(model.hasNodeConstraints)
    }

    @Test func aLoopInTheHairDoesNotHang() throws {
        let json = #"""
        {"asset":{"version":"2.0"},"nodes":[{"children":[1]},{"children":[0]}],
         "extensions":{"VRM":{"secondaryAnimation":{"boneGroups":[{"bones":[0,0,1,7]}]}}}}
        """#
        let model = try #require(VRMModel.read(try document(json)))
        #expect(model.springs.map { $0.joints.map(\.node) } == [[0, 1]])
    }
}
