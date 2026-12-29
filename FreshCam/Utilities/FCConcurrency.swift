import Foundation
import CoreMedia
import CoreImage
import OSLog
import UIKit

public struct FCManualBracketExposure: Sendable {
    public let duration: CMTime
    public let iso: Float
    public init(duration: CMTime, iso: Float) {
        self.duration = duration
        self.iso = iso
    }
}

public final class FCLock: @unchecked Sendable {
    private let lock = NSLock()
    public init() {}

    @inline(__always)
    public func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

public final class FCSendableBox<Value>: @unchecked Sendable {
    public let value: Value
    public init(_ value: Value) { self.value = value }
}

public final class FCValueBox<Value: Sendable>: @unchecked Sendable {
    private let lock = FCLock()
    private var storage: Value
    public init(_ initial: Value) { self.storage = initial }
    public func set(_ newValue: Value) { lock.withLock { storage = newValue } }
    public func get() -> Value { lock.withLock { storage } }
}

public final class FCThrowingContinuationGate<T: Sendable>: @unchecked Sendable {
    private let lock = FCLock()
    private var resumed = false
    private let continuation: CheckedContinuation<T, Error>
    public init(_ continuation: CheckedContinuation<T, Error>) { self.continuation = continuation }
    public func resume(with result: Result<T, Error>) {
        let shouldFire = lock.withLock { () -> Bool in
            guard !resumed else { return false }
            resumed = true
            return true
        }
        if shouldFire { continuation.resume(with: result) }
    }
}

public final class FCWatchdog: @unchecked Sendable {
    private let workItem: DispatchWorkItem
    public init(after seconds: TimeInterval, onTimeout: @escaping @Sendable () -> Void) {
        let item = DispatchWorkItem(block: onTimeout)
        self.workItem = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds, execute: item)
    }
    public func cancel() { workItem.cancel() }
}

public enum FCLogger {
    public static let camera = Logger(subsystem: "com.mindgrind.freshcam", category: "camera")
    public static let raw = Logger(subsystem: "com.mindgrind.freshcam", category: "raw")
    public static let hdr = Logger(subsystem: "com.mindgrind.freshcam", category: "hdr")
    public static let metal = Logger(subsystem: "com.mindgrind.freshcam", category: "metal")
    public static let portrait = Logger(subsystem: "com.mindgrind.freshcam", category: "portrait")
    public static let storage = Logger(subsystem: "com.mindgrind.freshcam", category: "storage")
}

public enum FCMath {
    @inline(__always)
    public static func clamp<T: Comparable>(_ value: T, min lo: T, max hi: T) -> T {
        Swift.min(Swift.max(value, lo), hi)
    }

    public static func exposureSchedule(mode: FCHDRMode, count: Int) -> [Float] {
        let n = clamp(count, min: 3, max: 12)
        switch mode {
        case .off:
            return [0.0]
        case .hdrPlus:
            return Array(repeating: Float(-1.5), count: n)
        case .hdrEnhanced:
            let longCount = max(1, min(3, n / 3))
            let shortCount = max(2, n - longCount)
            var schedule = Array(repeating: Float(-1.5), count: shortCount)
            for i in 0..<longCount {
                let ev: Float = (i == longCount - 1 && longCount >= 2) ? 2.0 : 1.5
                schedule.append(ev)
            }
            return schedule
        }
    }

    public static func nightExposureSchedule(count: Int) -> [Float] {
        let n = clamp(count, min: 3, max: 12)
        let longCount = max(1, min(4, n / 2))
        let baseCount = max(2, n - longCount)
        var schedule = Array(repeating: Float(0.0), count: baseCount)
        for i in 0..<longCount {
            let ev: Float = (i >= longCount / 2) ? 2.0 : 1.5
            schedule.append(ev)
        }
        return schedule
    }

    public static func chunkSchedule(_ offsets: [Float], maxBatchSize: Int) -> [[Float]] {
        let cap = max(1, maxBatchSize)
        var chunks: [[Float]] = []
        var idx = 0
        while idx < offsets.count {
            let end = min(idx + cap, offsets.count)
            chunks.append(Array(offsets[idx..<end]))
            idx = end
        }
        return chunks
    }

    /// Center-crops `image` by `zoomFactor` (> 1.0 zooms in). Keeps origin at (0, 0).
    public static func cropCenterZoom(_ image: CIImage, zoomFactor: CGFloat) -> CIImage {
        let z = max(zoomFactor, 1.0)
        guard z > 1.01 else { return image }
        let ext = image.extent
        guard ext.width > 1, ext.height > 1 else { return image }
        let newW = ext.width / z
        let newH = ext.height / z
        let rect = CGRect(
            x: ext.midX - newW * 0.5,
            y: ext.midY - newH * 0.5,
            width: newW,
            height: newH
        ).integral
        let cropped = image.cropped(to: rect)
        return cropped.transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }

    /// Center-crops `image` to match `ratio` exactly (matching the live viewfinder!).
    /// Automatically respects portrait vs landscape image orientation.
    public static func cropToAspectRatio(_ image: CIImage, ratio: FCAspectRatio, screenPortraitRatio: CGFloat) -> CIImage {
        let ext = image.extent
        guard ext.width > 1, ext.height > 1 else { return image }
        let isLandscape = ext.width > ext.height
        let targetAspect = ratio.targetWidthOverHeight(isLandscape: isLandscape, screenPortraitRatio: screenPortraitRatio)
        let currentAspect = ext.width / ext.height
        guard abs(currentAspect - targetAspect) > 0.01 else {
            return ext.origin == .zero ? image : image.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
        }
        let cropW: CGFloat
        let cropH: CGFloat
        if currentAspect > targetAspect {
            // Too wide — crop left/right
            cropH = ext.height
            cropW = cropH * targetAspect
        } else {
            // Too tall — crop top/bottom
            cropW = ext.width
            cropH = cropW / targetAspect
        }
        let rect = CGRect(
            x: ext.midX - cropW * 0.5,
            y: ext.midY - cropH * 0.5,
            width: cropW,
            height: cropH
        ).integral
        let cropped = image.cropped(to: rect)
        return cropped.transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }

    public static func deviceModelIdentifier() -> String {
        var sys = utsname()
        uname(&sys)
        let mirror = Mirror(reflecting: sys.machine)
        let id = mirror.children.reduce("") { acc, elem in
            guard let v = elem.value as? Int8, v != 0 else { return acc }
            return acc + String(UnicodeScalar(UInt8(v)))
        }
        return id.isEmpty ? "iPhone" : id
    }
}

@MainActor
public enum FCHaptics {
    public static func shutter() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    public static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
    public static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    public static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
