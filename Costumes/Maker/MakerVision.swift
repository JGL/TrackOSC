//
//  MakerVision.swift
//  TrackOSC Costumes (macOS)
//
//  What Vision can do for a drawing: lift the figure off its background
//  (the same subject lifting as in Photos) and, when the figure is
//  lifelike enough, find its joints. Both are tried and either may come
//  back empty: a child's drawing is not a photograph of a person.
//

import CostumeCore
import CoreGraphics
import CoreVideo
import Foundation
import Vision

enum MakerVision {
    /// The foreground of a picture as a mask, or nil if Vision finds none worth having: it must cover
    /// between 3 % and 70 % of the picture and not be the whole sheet of paper.
    nonisolated static func subjectMask(_ image: CGImage) -> GrayBitmap? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard w > 0, h > 0, CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var pixels = [UInt8](repeating: 0, count: w * h)
        var inside = 0
        for y in 0..<h {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
            for x in 0..<w where row[x] >= 0.5 { pixels[y * w + x] = 255; inside += 1 }
        }
        var mask = GrayBitmap(width: w, height: h, pixels: pixels)
        if w != image.width || h != image.height {
            guard let scaled = mask.cgImage.flatMap({ GrayBitmap($0, width: image.width, height: image.height) }) else { return nil }
            mask = scaled
        }
        let coverage = Double(inside) / Double(w * h)
        guard coverage > 0.03, coverage < 0.7, let box = mask.insideBounds else { return nil }
        // A mask that spans the picture both ways is the sheet of paper, not the figure on it.
        let spansWidth = Double(box.maxX - box.minX) > 0.94 * Double(mask.width), spansHeight = Double(box.maxY - box.minY) > 0.94 * Double(mask.height)
        if spansWidth && spansHeight && coverage > 0.45 { return nil }
        return mask
    }

    /// The figure's joints, if Vision sees a body in it: all twelve limb joints and the nose, each with some confidence.
    nonisolated static func bodyJoints(_ image: CGImage) -> [ADJoint: CGPoint]? {
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let body = request.results?.first,
              let points = try? body.recognizedPoints(.all) else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        func point(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let p = points[name], p.confidence > 0.3 else { return nil }
            return CGPoint(x: p.location.x * w, y: (1 - p.location.y) * h)
        }
        let map: [(ADJoint, VNHumanBodyPoseObservation.JointName)] = [
            (.neck, .nose),
            (.left_shoulder, .leftShoulder), (.left_elbow, .leftElbow), (.left_hand, .leftWrist),
            (.right_shoulder, .rightShoulder), (.right_elbow, .rightElbow), (.right_hand, .rightWrist),
            (.left_hip, .leftHip), (.left_knee, .leftKnee), (.left_foot, .leftAnkle),
            (.right_hip, .rightHip), (.right_knee, .rightKnee), (.right_foot, .rightAnkle),
        ]
        var joints: [ADJoint: CGPoint] = [:]
        for (joint, name) in map {
            guard let p = point(name) else { return nil }
            joints[joint] = p
        }
        guard let ls = joints[.left_shoulder], let rs = joints[.right_shoulder], let lh = joints[.left_hip], let rh = joints[.right_hip] else { return nil }
        joints[.torso] = CGPoint(x: (ls.x + rs.x) / 2, y: (ls.y + rs.y) / 2)
        joints[.root] = CGPoint(x: (lh.x + rh.x) / 2, y: (lh.y + rh.y) / 2)
        joints[.hip] = joints[.root]
        return joints
    }
}
