import CoreGraphics
import Foundation

public struct DecodedImage {
    public let url: URL
    /// Upright, downsampled to the requested long side (never above native for raster).
    public let cgImage: CGImage
    /// Full-resolution upright size; for SVG, the document's nominal size.
    public let pixelSize: CGSize
    public let isAnimated: Bool
    /// Re-rasterisable at any size (SVG), rather than bounded by the file's pixels.
    public let isVector: Bool

    public init(url: URL, cgImage: CGImage, pixelSize: CGSize, isAnimated: Bool, isVector: Bool = false) {
        self.url = url
        self.cgImage = cgImage
        self.pixelSize = pixelSize
        self.isAnimated = isAnimated
        self.isVector = isVector
    }
}

/// Why a file didn't decode. The viewer says "Can't open" for each; the cause reaches the log.
public enum DecodeError: Error, Equatable {
    /// No file there, or its attributes can't be read (permission, an iCloud fetch error).
    case missing
    /// The file isn't an image ImageIO or AppKit can read: corrupt bytes or an unsupported type.
    case notAnImage
    /// The image declares no width or height.
    case emptySize
    /// The image read, but drawing it at the size asked failed.
    case renderFailed
}

public protocol ImageDecoding {
    /// Synchronous; call off the main thread.
    func decode(_ url: URL, maxPixelSize: Int) -> Result<DecodedImage, DecodeError>
}
