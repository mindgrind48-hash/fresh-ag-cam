import XCTest
import CoreImage
@testable import FreshCam

final class FreshCamTests: XCTestCase {
    func testHDRPlusAndEnhancedExposureSchedules() {
        let hdrPlus = FCMath.exposureSchedule(mode: .hdrPlus, count: 6)
        XCTAssertEqual(hdrPlus.count, 6)
        XCTAssertTrue(hdrPlus.allSatisfy { abs($0 - (-1.5)) < 0.001 })

        let hdrEnhanced = FCMath.exposureSchedule(mode: .hdrEnhanced, count: 9)
        XCTAssertEqual(hdrEnhanced.count, 9)
        XCTAssertEqual(hdrEnhanced.first, -1.5)
        XCTAssertTrue(hdrEnhanced.contains(where: { $0 >= 1.5 }))
    }

    func testHardwareBracketChunkingRespectsMax4() {
        let sched = FCMath.exposureSchedule(mode: .hdrEnhanced, count: 12)
        let chunks = FCMath.chunkSchedule(sched, maxBatchSize: 4)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 4 })
        XCTAssertEqual(chunks.flatMap { $0 }, sched)
    }

    func testD50MatrixRowNormalizationEliminatesPinkWhitePoint() {
        let unnormalized: [Float] = [
            0.8, 0.1, 0.1,
            0.1, 0.8, 0.1,
            0.1, 0.1, 0.8
        ]
        let norm = FCBayerRAWCalibration.normalizeRowsToD50White(unnormalized)
        XCTAssertEqual(norm[0] + norm[1] + norm[2], 0.96422, accuracy: 0.001)
        XCTAssertEqual(norm[3] + norm[4] + norm[5], 1.00000, accuracy: 0.001)
        XCTAssertEqual(norm[6] + norm[7] + norm[8], 0.82521, accuracy: 0.001)
    }

    func testChannelLevelMappingPreservesCFAPattern() {
        let levels = FCBayerRAWCalibration.channelLevels(from: [512, 520, 524, 530], pattern: .rggb, fallback: 0)
        XCTAssertEqual(levels.x, 512, accuracy: 0.01)
        XCTAssertEqual(levels.y, 522, accuracy: 0.01)
        XCTAssertEqual(levels.z, 530, accuracy: 0.01)
    }

    func testZoom8xAndAspectRatioCropping() {
        XCTAssertEqual(FCLensChoice.tele8x.displayZoom, 8.0, accuracy: 0.001)
        XCTAssertEqual(FCAspectRatio.fourThree.targetWidthOverHeight(isLandscape: false, screenPortraitRatio: 9.0 / 19.5), 0.75, accuracy: 0.001)
        XCTAssertEqual(FCAspectRatio.sixteenNine.targetWidthOverHeight(isLandscape: false, screenPortraitRatio: 9.0 / 19.5), 9.0 / 16.0, accuracy: 0.001)
        XCTAssertEqual(FCAspectRatio.square.targetWidthOverHeight(isLandscape: false, screenPortraitRatio: 9.0 / 19.5), 1.0, accuracy: 0.001)

        let src = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 3000, height: 4000))
        let sq = FCMath.cropToAspectRatio(src, ratio: .square, screenPortraitRatio: 9.0 / 19.5)
        XCTAssertEqual(sq.extent.width, 3000, accuracy: 1.0)
        XCTAssertEqual(sq.extent.height, 3000, accuracy: 1.0)

        let z2 = FCMath.cropCenterZoom(src, zoomFactor: 2.0)
        XCTAssertEqual(z2.extent.width, 1500, accuracy: 1.0)
        XCTAssertEqual(z2.extent.height, 2000, accuracy: 1.0)
    }
}
