import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Shrinks a photo before upload with ImageIO, without decoding the full-size bitmap.
/// Re-encoding drops EXIF and GPS metadata, so the photo's location never leaves the iPhone.
enum ImageDownsampler {
    enum Failure: Error, Sendable { case unreadable, encodeFailed, tooLarge }

    static let defaultMaxPixelSize = 1600
    static let quality: CGFloat = 0.72
    static let maxBytes = 4_000_000

    /// Runs off the main actor. Returns JPEG data.
    static func jpeg(from data: Data, maxPixelSize: Int = ImageDownsampler.defaultMaxPixelSize) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try ImageDownsampler.downsample(data, maxPixelSize: maxPixelSize)
        }.value
    }

    static func downsample(_ data: Data, maxPixelSize: Int) throws -> Data {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { throw Failure.unreadable }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // bake in orientation
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as [CFString: Any] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { throw Failure.unreadable }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.encodeFailed }
        // No metadata dictionary is copied from the source: EXIF, GPS and maker notes are gone.
        let properties = [kCGImageDestinationLossyCompressionQuality: quality] as [CFString: Any] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encodeFailed }
        let result = output as Data
        guard result.count <= maxBytes else { throw Failure.tooLarge }
        return result
    }
}
