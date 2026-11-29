import Foundation
import UIKit
import ImageIO
import UniformTypeIdentifiers

/// Progress photo files. Stored in Application Support/ProgressPhotos with complete file
/// protection (unreadable while the iPhone is locked), excluded from iCloud backup, never added
/// to the Photos library. The image is kept as captured; only GPS location metadata is removed,
/// losslessly, so a photo never reveals where it was taken.
enum ProgressPhotoFiles {
    struct Saved: Sendable {
        let fileName: String
        let pixelWidth: Int
        let pixelHeight: Int
    }

    enum SaveError: Error { case unreadableImage }

    static var directory: URL {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        let dir = support.appending(path: "ProgressPhotos", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.complete])
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = dir
        try? mutable.setResourceValues(values)
        return dir
    }

    static func url(for fileName: String) -> URL {
        directory.appending(path: (fileName as NSString).lastPathComponent)
    }

    /// Writes the image. Off the main actor; only Sendable values cross.
    static func save(_ data: Data) async throws -> Saved {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw SaveError.unreadableImage
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        // EXIF orientations 5–8 are rotated a quarter turn.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, (5...8).contains(orientation) { swap(&width, &height) }
        let typeIdentifier = (CGImageSourceGetType(source) as String?) ?? UTType.jpeg.identifier
        let ext = UTType(typeIdentifier)?.preferredFilenameExtension ?? "jpg"

        let output = withoutLocation(source: source, type: typeIdentifier) ?? data
        let fileName = "\(UUID().uuidString).\(ext)"
        let url = url(for: fileName)
        try output.write(to: url, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
        return Saved(fileName: fileName, pixelWidth: width, pixelHeight: height)
    }

    /// Lossless metadata copy without GPS. nil if the format can't be copied that way.
    private static func withoutLocation(source: CGImageSource, type: String) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else { return nil }
        return output as Data
    }

    /// When the camera took the photo, from its metadata, if present.
    static func captureDate(in data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        return captureDate(properties)
    }

    private static func captureDate(_ properties: [CFString: Any]) -> Date? {
        guard let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    static func delete(fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Downsampled, orientation-corrected image for display. Never modifies the file.
    static func image(fileName: String, maxPixel: Int) async -> sending UIImage? {
        let url = url(for: fileName)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
