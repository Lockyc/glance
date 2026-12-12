import CoreGraphics

/// Where an image sits in the viewer. `scale` is device pixels per image pixel, so 1 means
/// actual size on any display. Geometry is AppKit-style: origin bottom-left, view sizes in points.
public struct Viewport: Equatable {
    public static let maxScale: CGFloat = 32
    /// Largest long side an SVG is re-rasterised at when zoomed: 8192² × 4 bytes ≈ 256 MB.
    public static let vectorPixelCeiling = 8192
    /// Points one line of a notched mouse wheel scrolls: a notch zooms about 10% or pans 10 points.
    public static let pointsPerLine: CGFloat = 10

    /// A scroll delta in points: a trackpad's (precise) already is one, a notched wheel's is in lines.
    public static func scrollPoints(_ delta: CGFloat, precise: Bool) -> CGFloat { precise ? delta : delta * pointsPerLine }

    public private(set) var imageSize: CGSize
    public private(set) var viewSize: CGSize
    public private(set) var backingScale: CGFloat
    public private(set) var scale: CGFloat
    public private(set) var center: CGPoint
    public private(set) var isFit: Bool
    /// Whether fit may go above actual size, up to `maxScale`.
    public private(set) var enlarges: Bool

    public static func fit(imageSize: CGSize, viewSize: CGSize, backingScale: CGFloat, enlarges: Bool = false) -> Viewport {
        var v = Viewport(imageSize: imageSize, viewSize: viewSize, backingScale: backingScale, scale: 1,
                         center: CGPoint(x: imageSize.width / 2, y: imageSize.height / 2), isFit: true, enlarges: enlarges)
        v.scale = v.fitScale
        return v
    }

    /// The largest scale showing the whole image: never above actual size unless `enlarges`, never above `maxScale`.
    public var fitScale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        return min(enlarges ? Self.maxScale : 1,
                   viewSize.width * backingScale / imageSize.width, viewSize.height * backingScale / imageSize.height)
    }

    /// The lowest zoom: fit, or actual size when fit enlarges past it.
    public var minScale: CGFloat { min(fitScale, 1) }

    private var pointsPerPixel: CGFloat { scale / backingScale }

    public var imageFrame: CGRect {
        let k = pointsPerPixel
        return CGRect(x: viewSize.width / 2 - center.x * k, y: viewSize.height / 2 - center.y * k,
                      width: imageSize.width * k, height: imageSize.height * k)
    }

    /// Long side, in device pixels, of a bitmap that shows the current zoom at full detail:
    /// never more than a raster file holds, nor more than `vectorPixelCeiling` for a vector.
    public func detailPixels(isVector: Bool) -> Int {
        let onScreen = Int((max(imageFrame.width, imageFrame.height) * backingScale).rounded(.up))
        let limit = isVector ? Self.vectorPixelCeiling : Int(max(imageSize.width, imageSize.height).rounded(.up))
        return min(onScreen, limit)
    }

    public func fitted() -> Viewport { .fit(imageSize: imageSize, viewSize: viewSize, backingScale: backingScale, enlarges: enlarges) }

    /// This zoom on another image: fit stays fit; otherwise the same scale, within the new image's
    /// range, centred on the same point as a fraction of the image.
    public func carried(to newImageSize: CGSize) -> Viewport {
        var v = Viewport.fit(imageSize: newImageSize, viewSize: viewSize, backingScale: backingScale, enlarges: enlarges)
        guard !isFit, imageSize.width > 0, imageSize.height > 0 else { return v }
        let clampedScale = min(Self.maxScale, max(v.minScale, scale))
        v.scale = clampedScale
        v.center = CGPoint(x: center.x / imageSize.width * newImageSize.width, y: center.y / imageSize.height * newImageSize.height)
        v.isFit = abs(clampedScale - v.fitScale) < 1e-6
        return v.clamped()
    }

    public func zoomed(to newScale: CGFloat, about point: CGPoint) -> Viewport {
        let clampedScale = min(Self.maxScale, max(minScale, newScale))
        let k = pointsPerPixel
        let k2 = clampedScale / backingScale
        let dx = point.x - viewSize.width / 2
        let dy = point.y - viewSize.height / 2
        let anchor = CGPoint(x: center.x + dx / k, y: center.y + dy / k)
        var v = self
        v.scale = clampedScale
        v.center = CGPoint(x: anchor.x - dx / k2, y: anchor.y - dy / k2)
        v.isFit = abs(clampedScale - fitScale) < 1e-6
        return v.clamped()
    }

    public func zoomed(by factor: CGFloat, about point: CGPoint) -> Viewport {
        zoomed(to: scale * factor, about: point)
    }

    public func panned(by delta: CGSize) -> Viewport {
        var v = self
        v.center.x -= delta.width / pointsPerPixel
        v.center.y -= delta.height / pointsPerPixel
        return v.clamped()
    }

    public func resized(to newViewSize: CGSize, backingScale newBacking: CGFloat) -> Viewport {
        if isFit { return .fit(imageSize: imageSize, viewSize: newViewSize, backingScale: newBacking, enlarges: enlarges) }
        var v = self
        v.viewSize = newViewSize
        v.backingScale = newBacking
        v.scale = max(v.scale, v.minScale)
        v.isFit = abs(v.scale - v.fitScale) < 1e-6
        return v.clamped()
    }

    /// An axis smaller than the view is centred; a larger one may not expose empty space.
    private func clamped() -> Viewport {
        let k = pointsPerPixel
        func clamp(_ c: CGFloat, image: CGFloat, view: CGFloat) -> CGFloat {
            if image * k <= view { return image / 2 }
            let half = view / 2 / k
            return min(max(c, half), image - half)
        }
        var v = self
        v.center = CGPoint(x: clamp(center.x, image: imageSize.width, view: viewSize.width),
                           y: clamp(center.y, image: imageSize.height, view: viewSize.height))
        return v
    }
}
