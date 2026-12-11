import AppKit
import GlanceCore

/// The image area a grid tile (`ThumbnailItem`) and a comparison cell (`ComparisonCellView`) share:
/// TV static until its file's first thumbnail lands, then the image, the can't-open glyph on a
/// failure, and the selection border. One home for how a thumbnail loads, so the folder grid and
/// the comparison grid can't drift apart.
@MainActor
final class ThumbnailSlot {
    let layer = CALayer()
    private let staticLayer = StaticLayer()
    private(set) var isLoading = false {
        didSet { staticLayer.isAnimating = isLoading }
    }
    private var request: ThumbnailRequest?
    private(set) var url: URL?
    private(set) var image: CGImage?

    init() {
        layer.cornerRadius = 4
        layer.masksToBounds = true
        layer.backgroundColor = NSColor(white: 1, alpha: 0.06).cgColor
        layer.borderColor = NSColor.controlAccentColor.cgColor
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "borderWidth": NSNull()]
        layer.addSublayer(staticLayer)
    }

    var isSelected = false {
        didSet { layer.borderWidth = isSelected ? 3 : 0 }
    }

    func layout(_ frame: CGRect) {
        layer.frame = frame
        staticLayer.frame = layer.bounds
    }

    /// Points the slot at `url` (nil: no file), cancelling any request. A different file clears
    /// what was shown; the same one keeps it, so a larger request never blanks the slot.
    func point(at url: URL?) {
        if url != self.url {
            image = nil
            layer.contents = nil
        }
        request?.cancel()
        request = nil
        self.url = url
        isLoading = url != nil && image == nil
    }

    /// Asks for the file's thumbnail at `pixelSize`, keeping what it shows until the answer lands,
    /// so a re-saved file swaps in place; an unchanged one is a cache hit.
    func load(pixelSize: Int, service: ThumbnailService) {
        guard let url else { return }
        request?.cancel()
        request = service.request(url, pixelSize: pixelSize) { [weak self] result in
            guard let self, self.url == url else { return }
            self.isLoading = false
            if case .success(let image) = result { self.image = image }
            self.layer.showThumbnail(try? result.get())
        }
    }

    /// Empties the slot for reuse.
    func clear() {
        point(at: nil)
    }
}
