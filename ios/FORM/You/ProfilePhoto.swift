import Foundation
import UIKit
import ImageIO
import UniformTypeIdentifiers

/// The profile photo. One downscaled JPEG (about 512 px on the long side, orientation applied,
/// no metadata) in Application Support, protected until first unlock and excluded from iCloud
/// backup. Never added to the Photos library.
enum ProfilePhoto {
    enum SaveError: Error { case unreadableImage, encodeFailed }

    static let maxPixel = 512

    static var url: URL {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        return support.appending(path: "ProfilePhoto.jpg")
    }

    /// Downscales and writes the picked image, replacing any earlier one. Off the main actor.
    static func save(_ data: Data) async throws -> sending UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw SaveError.unreadableImage
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw SaveError.unreadableImage
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw SaveError.encodeFailed
        }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw SaveError.encodeFailed }

        var fileURL = url
        try (output as Data).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? fileURL.setResourceValues(values)
        return UIImage(cgImage: cgImage)
    }

    /// The saved photo, or nil when there is none.
    static func load() async -> sending UIImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
