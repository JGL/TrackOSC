//
//  FaceLandmarksTests.swift
//  PoseioscSharedTests
//

import Foundation
import Testing
@testable import PoseioscShared

@Suite("Face landmark layout")
struct FaceLandmarksTests {
    private func face(mouthGap: Float) -> [WirePoint] {
        var points = (0..<76).map { _ in WirePoint(x: 0, y: 0, confidence: 1) }
        points[FaceLandmarks.leftPupil] = WirePoint(x: 100, y: 100, confidence: 1)
        points[FaceLandmarks.rightPupil] = WirePoint(x: 160, y: 100, confidence: 1)
        points[FaceLandmarks.innerLipTop] = WirePoint(x: 130, y: 160, confidence: 1)
        points[FaceLandmarks.innerLipBottom] = WirePoint(x: 130, y: 160 + mouthGap, confidence: 1)
        return points
    }

    @Test func rangesCoverAllSeventySixPoints() {
        let ranges = [FaceLandmarks.leftEye, FaceLandmarks.rightEye, FaceLandmarks.leftEyebrow, FaceLandmarks.rightEyebrow,
                      FaceLandmarks.outerLips, FaceLandmarks.innerLips, FaceLandmarks.nose, FaceLandmarks.noseCrest, FaceLandmarks.faceContour]
        var covered = Set<Int>([FaceLandmarks.leftPupil, FaceLandmarks.rightPupil])
        for range in ranges {
            for index in range {
                #expect(!covered.contains(index), "index \(index) claimed twice")
                covered.insert(index)
            }
        }
        #expect(covered == Set(0..<76))
    }

    @Test func mouthOpennessIsRelativeToInterocular() {
        #expect(FaceLandmarks.interocular(face(mouthGap: 0)) == 60)
        #expect(FaceLandmarks.mouthOpenness(face(mouthGap: 0)) == 0)
        #expect(FaceLandmarks.mouthOpenness(face(mouthGap: 30)) == 0.5)
        #expect(FaceLandmarks.mouthOpenness(Array(face(mouthGap: 30).prefix(10))) == nil)
    }

    @Test func canonicalFaceFollowsTheLayout() {
        let face = FaceLandmarks.canonical(mouthOpen: 0.4)
        #expect(face.count == 76)
        // Pupils one unit apart on the eye line, the subject's left at +x.
        #expect(face[FaceLandmarks.leftPupil].x == 0.5 && face[FaceLandmarks.rightPupil].x == -0.5)
        #expect(face[FaceLandmarks.leftEye].allSatisfy { $0.x > 0 })
        #expect(face[FaceLandmarks.rightEyebrow].allSatisfy { $0.x < 0 && $0.y < 0 })
        // The helpers read back what was asked for.
        let wire = face.map { WirePoint(x: $0.x * 100, y: $0.y * 100, confidence: 1) }
        #expect(abs((FaceLandmarks.mouthOpenness(wire) ?? 0) - 0.4) < 1e-4)
        // Chin is the middle of the jaw, below the mouth; the crest runs down the face.
        let chin = face[FaceLandmarks.faceContour.lowerBound + 8]
        #expect(abs(chin.x) < 1e-5 && chin.y > face[FaceLandmarks.innerLipBottom].y)
        let crest = Array(face[FaceLandmarks.noseCrest])
        #expect(zip(crest, crest.dropFirst()).allSatisfy { $0.y < $1.y })
        // A blink closes the eyes without moving the pupils.
        let blink = FaceLandmarks.canonical(eyeOpen: 0)
        #expect(abs(blink[1].y) < 0.01 && blink[FaceLandmarks.leftPupil].y == 0)
    }
}
