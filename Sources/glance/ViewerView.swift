import AppKit
import GlanceCore

enum ViewerCommand { case next, previous, up, down, first, last, toggleGrid, toggleFullScreen, escape, editInExcerpt }

/// One image on a CALayer: fit / zoom / pan, animation, and an in-place message for a file that
/// fails to open. Holds no navigation state — commands go up through `onCommand`.
final class ViewerView: NSView, ZoomActions {
    var onCommand: ((ViewerCommand) -> Void)?
    /// Asked when the zoom shows more detail than the current bitmap holds (url, long-side px).
    var onNeedsResolution: ((URL, Int) -> Void)?
    /// Runs a resolution request once the zoom has settled for 150 ms. Tests run it themselves.
    var afterZoomSettles: (DispatchWorkItem) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: $0) }

    /// Whether fit enlarges a small image to fill the view: on for a set or comparison.
    var fitEnlarges = false

    let imageLayer = CALayer()
    private let message = NSTextField(labelWithString: "")
    private(set) var image: DecodedImage?
    /// The file on screen, image or message — `nil` for the empty and loading states.
    private(set) var shownURL: URL?
    private(set) var viewport: Viewport? {
        didSet { if let viewport { lastViewport = viewport } }
    }
    /// The last image's zoom, kept through a message so the next image takes it.
    private var lastViewport: Viewport?
    private var shownPixels = 0
    private var requestedPixels = 0
    private var animationGeneration = 0
    private var resolutionWork: DispatchWorkItem?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.glanceBackground.cgColor
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(imageLayer)
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 15)
        message.isHidden = true
        message.translatesAutoresizingMaskIntoConstraints = false
        addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: centerXAnchor),
            message.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var acceptsFirstResponder: Bool { true }

    private var backingScale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    // MARK: Content

    /// Every image takes the last one's zoom and position (`Viewport.carried(to:)`), and asks again
    /// for any extra detail that zoom needs; the first one fits.
    func show(_ result: Result<DecodedImage, DecodeError>, for url: URL) {
        stopAnimation()
        resolutionWork?.cancel()
        switch result {
        case .success(let decoded):
            image = decoded
            shownPixels = max(decoded.cgImage.width, decoded.cgImage.height)
            requestedPixels = shownPixels
            message.isHidden = true
            imageLayer.isHidden = false
            imageLayer.contents = decoded.cgImage
            viewport = lastViewport?.carried(to: decoded.pixelSize).resized(to: bounds.size, backingScale: backingScale)
                ?? .fit(imageSize: decoded.pixelSize, viewSize: bounds.size, backingScale: backingScale, enlarges: fitEnlarges)
            applyViewport()
            if decoded.isAnimated { startAnimation(decoded.url) }
        case .failure:
            showMessage("Can't open \(url.lastPathComponent)")
        }
        shownURL = url
    }

    /// Nothing to show: the window carries the empty folder's message over viewer and grid alike.
    func clear() { showMessage("") }

    func upgrade(_ decoded: DecodedImage) {
        guard decoded.url == image?.url, max(decoded.cgImage.width, decoded.cgImage.height) > shownPixels else { return }
        shownPixels = max(decoded.cgImage.width, decoded.cgImage.height)
        imageLayer.contents = decoded.cgImage
    }

    private func showMessage(_ text: String) {
        stopAnimation()
        resolutionWork?.cancel()
        image = nil
        shownURL = nil
        viewport = nil
        imageLayer.contents = nil
        imageLayer.isHidden = true
        message.stringValue = text
        message.isHidden = false
    }

    private func applyViewport() {
        guard let viewport, let image else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = viewport.imageFrame
        // A zoom of 2× or more shows pixels; an enlarged fit stays smooth.
        imageLayer.magnificationFilter = viewport.scale >= 2 && !viewport.isFit ? .nearest : .linear
        CATransaction.commit()

        let needed = viewport.detailPixels(isVector: image.isVector)
        guard !image.isAnimated, needed > requestedPixels + requestedPixels / 20 else { return }
        requestedPixels = needed
        resolutionWork?.cancel()
        let url = image.url
        let work = DispatchWorkItem { [weak self] in self?.onNeedsResolution?(url, needed) }
        resolutionWork = work
        afterZoomSettles(work)
    }

    override func layout() {
        super.layout()
        if let viewport { self.viewport = viewport.resized(to: bounds.size, backingScale: backingScale) }
        applyViewport()
    }

    // MARK: Animation

    private func startAnimation(_ url: URL) {
        animationGeneration += 1
        let generation = animationGeneration
        CGAnimateImageAtURLWithBlock(url as CFURL, nil) { [weak self] _, frame, stop in
            guard let self, self.animationGeneration == generation else { stop.pointee = true; return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.imageLayer.contents = frame
            CATransaction.commit()
        }
    }

    private func stopAnimation() { animationGeneration += 1 }

    // MARK: Zoom

    private var centrePoint: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    private func zoom(by factor: CGFloat, about point: CGPoint) {
        guard let viewport else { return }
        self.viewport = viewport.zoomed(by: factor, about: point)
        applyViewport()
    }

    @objc func zoomIn(_ sender: Any?) { zoom(by: 1.25, about: centrePoint) }
    @objc func zoomOut(_ sender: Any?) { zoom(by: 0.8, about: centrePoint) }

    @objc func actualSize(_ sender: Any?) {
        guard let viewport else { return }
        self.viewport = viewport.zoomed(to: 1, about: centrePoint)
        applyViewport()
    }

    @objc func zoomToFit(_ sender: Any?) {
        guard let viewport else { return }
        self.viewport = viewport.fitted()
        applyViewport()
    }

    // MARK: Input

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow?: onCommand?(.previous)
        case .rightArrow?: onCommand?(.next)
        case .upArrow?: onCommand?(.up)
        case .downArrow?: onCommand?(.down)
        case .home?: onCommand?(.first)
        case .end?: onCommand?(.last)
        default:
            if event.keyCode == 53 { onCommand?(.escape); return }
            switch event.charactersIgnoringModifiers {
            case "g", " ": onCommand?(.toggleGrid)
            case "f": onCommand?(.toggleFullScreen)
            case "e": onCommand?(.editInExcerpt)
            case "0": zoomToFit(nil)
            case "1": actualSize(nil)
            case "+", "=": zoomIn(nil)
            case "-": zoomOut(nil)
            default: super.keyDown(with: event)
            }
        }
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, about: convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        let precise = event.hasPreciseScrollingDeltas
        let dx = Viewport.scrollPoints(event.scrollingDeltaX, precise: precise)
        let dy = Viewport.scrollPoints(event.scrollingDeltaY, precise: precise)
        if event.modifierFlags.contains(.command) {
            zoom(by: exp(dy * 0.01), about: convert(event.locationInWindow, from: nil))
        } else if let viewport, !viewport.isFit {
            self.viewport = viewport.panned(by: CGSize(width: dx, height: -dy))
            applyViewport()
        } else {
            super.scrollWheel(with: event)
        }
    }

    /// Whether the current click sequence started on this view. Opening from a grid tile happens
    /// on the first click, so the second click of that double-click must not toggle zoom here.
    private var clickSequenceIsOurs = false

    override func viewDidUnhide() {
        super.viewDidUnhide()
        clickSequenceIsOurs = false
    }

    override func menu(for event: NSEvent) -> NSMenu? { MainMenu.contextMenu() }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        mouseDownPoint = event.locationInWindow
        if event.clickCount <= 1 { clickSequenceIsOurs = true }
        guard event.clickCount == 2, clickSequenceIsOurs, let viewport else { return }
        let point = convert(event.locationInWindow, from: nil)
        let closer = viewport.fitScale >= 1 && viewport.fitScale < Viewport.maxScale ? viewport.fitScale * 2 : 1
        self.viewport = viewport.isFit ? viewport.zoomed(to: closer, about: point) : viewport.fitted()
        applyViewport()
    }

    /// Where the last press landed, in window coordinates: a drag out starts only past `dragSlop` from it.
    private var mouseDownPoint: NSPoint?
    private static let dragSlop: CGFloat = 4

    /// A fitted image has nothing to pan, so dragging it carries the file out to another app.
    override func mouseDragged(with event: NSEvent) {
        // The cheap test first: the dragging item reads the whole file, so it is built only once
        // the pointer is past the slop, not on every small move of a press.
        if image != nil, viewport?.isFit == true {
            guard let start = mouseDownPoint,
                  hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > Self.dragSlop,
                  let item = dragOutItem() else { return }
            mouseDownPoint = nil
            beginDraggingSession(with: [item], event: event, source: self)
            return
        }
        guard let viewport else { return }
        self.viewport = viewport.panned(by: CGSize(width: event.deltaX, height: -event.deltaY))
        applyViewport()
    }

    /// The image on screen as a dragged file, while it is fitted; nil once zoomed (a drag pans).
    func dragOutItem() -> NSDraggingItem? {
        guard let image, viewport?.isFit == true else { return nil }
        let item = NSDraggingItem(pasteboardWriter: ImagePasteboard.item(for: image.url, withData: true))
        item.setDraggingFrame(imageLayer.frame, contents: NSImage(cgImage: image.cgImage, size: imageLayer.frame.size))
        return item
    }
}

extension ViewerView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}
