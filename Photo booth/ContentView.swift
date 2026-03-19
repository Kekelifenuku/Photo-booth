// PhotoBoothApp.swift
// Production-ready Photo Booth for iOS 16+ / iPadOS 16+
// Add to Info.plist:
//   NSCameraUsageDescription
//   NSPhotoLibraryAddUsageDescription

import SwiftUI
import AVFoundation
import Photos
import CoreImage
import CoreImage.CIFilterBuiltins
import Combine


final class Haptics {
    static let shared = Haptics()
    private init() {}
    func impact(_ s: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let g = UIImpactFeedbackGenerator(style: s); g.prepare(); g.impactOccurred()
    }
    func notification(_ t: UINotificationFeedbackGenerator.FeedbackType) {
        let g = UINotificationFeedbackGenerator(); g.prepare(); g.notificationOccurred(t)
    }
    func selection() {
        let g = UISelectionFeedbackGenerator(); g.prepare(); g.selectionChanged()
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Color Palette
// ─────────────────────────────────────────────────────────────────
extension Color {
    static let boothCream   = Color(hex: "FAF6EF")
    static let boothPaper   = Color(hex: "F0E8D8")
    static let boothRed     = Color(hex: "C0392B")
    static let boothRedDeep = Color(hex: "96281B")
    static let boothGold    = Color(hex: "C9A84C")
    static let boothInk     = Color(hex: "1A1008")
    static let boothBrown   = Color(hex: "5C3D2E")

    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var n: UInt64 = 0; Scanner(string: h).scanHexInt64(&n)
        let a, r, g, b: UInt64
        switch h.count {
        case 3: (a,r,g,b) = (255,(n>>8)*17,(n>>4&0xF)*17,(n&0xF)*17)
        case 6: (a,r,g,b) = (255,n>>16,n>>8 & 0xFF,n & 0xFF)
        case 8: (a,r,g,b) = (n>>24,n>>16 & 0xFF,n>>8 & 0xFF,n & 0xFF)
        default: (a,r,g,b) = (255,180,180,180)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255,
                  blue: Double(b)/255, opacity: Double(a)/255)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Photo Filter
// ─────────────────────────────────────────────────────────────────
enum PhotoFilter: String, CaseIterable, Identifiable {
    case natural  = "Natural"
    case chrome   = "Chrome"
    case noir     = "Noir"
    case sepia    = "Sepia"
    case vivid    = "Vivid"
    case fade     = "Fade"
    case warm     = "Warm"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .natural: return "circle.lefthalf.filled"
        case .chrome:  return "circle.fill"
        case .noir:    return "moon.fill"
        case .sepia:   return "sun.max.fill"
        case .vivid:   return "sparkles"
        case .fade:    return "cloud.fill"
        case .warm:    return "flame.fill"
        }
    }
    var accent: Color {
        switch self {
        case .natural: return .boothInk
        case .chrome:  return Color(hex: "8E9BAD")
        case .noir:    return Color(hex: "2C2C2C")
        case .sepia:   return Color(hex: "8B6914")
        case .vivid:   return Color(hex: "E8365D")
        case .fade:    return Color(hex: "7899AA")
        case .warm:    return Color(hex: "D4783A")
        }
    }

    func apply(to image: CIImage, context: CIContext) -> UIImage? {
        var output: CIImage = image
        switch self {
        case .natural:
            break
        case .chrome:
            let f = CIFilter.photoEffectChrome(); f.inputImage = output
            output = f.outputImage ?? output
        case .noir:
            let f = CIFilter.photoEffectNoir(); f.inputImage = output
            output = f.outputImage ?? output
        case .sepia:
            let f = CIFilter.sepiaTone(); f.inputImage = output; f.intensity = 0.75
            output = f.outputImage ?? output
        case .vivid:
            let f = CIFilter.vibrance(); f.inputImage = output; f.amount = 1.2
            output = f.outputImage ?? output
            let s = CIFilter.colorControls(); s.inputImage = output
            s.saturation = 1.4; s.contrast = 1.1
            output = s.outputImage ?? output
        case .fade:
            let f = CIFilter.photoEffectFade(); f.inputImage = output
            output = f.outputImage ?? output
        case .warm:
            let f = CIFilter.temperatureAndTint()
            f.inputImage = output
            f.neutral = CIVector(x: 4500, y: 0)
            f.targetNeutral = CIVector(x: 6500, y: 0)
            output = f.outputImage ?? output
        }
        guard let cgImg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImg)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Strip Layout
// ─────────────────────────────────────────────────────────────────
enum StripLayout: String, CaseIterable, Identifiable {
    case classic4 = "4 Photos"
    case trio3    = "3 Photos"
    case duo2     = "2 Photos"

    var id: String { rawValue }
    var count: Int {
        switch self { case .classic4: return 4; case .trio3: return 3; case .duo2: return 2 }
    }
    var icon: String {
        switch self { case .classic4: return "rectangle.grid.1x2"; case .trio3: return "square.3.layers.3d"; case .duo2: return "rectangle.split.2x1" }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Photo Strip Model
// ─────────────────────────────────────────────────────────────────
struct PhotoStrip: Identifiable, Codable {
    var id = UUID()
    var date: Date = Date()
    var imageFilenames: [String] = []
    var filterName: String = PhotoFilter.natural.rawValue
    var layoutName: String = StripLayout.classic4.rawValue

    var filter: PhotoFilter { PhotoFilter(rawValue: filterName) ?? .natural }
    var layout: StripLayout { StripLayout(rawValue: layoutName) ?? .classic4 }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Image Store
// ─────────────────────────────────────────────────────────────────
final class ImageStore {
    static let shared = ImageStore()
    private let fm = FileManager.default
    private let dir: URL
    private init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("BoothStrips", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    func save(_ image: UIImage) -> String? {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.jpegData(compressionQuality: 0.92),
              (try? data.write(to: dir.appendingPathComponent(name))) != nil else { return nil }
        return name
    }
    func load(_ name: String) -> UIImage? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return UIImage(data: data)
    }
    func delete(_ name: String) {
        try? fm.removeItem(at: dir.appendingPathComponent(name))
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Camera Manager (AVFoundation)
// ─────────────────────────────────────────────────────────────────
final class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    @Published var isReady = false
    @Published var isFrontCamera = true
    @Published var permissionDenied = false

    let session = AVCaptureSession()          // public — PreviewView reads it directly
    private let output   = AVCapturePhotoOutput()
    private let ciContext = CIContext()
    private var currentFilter: PhotoFilter = .natural
    private var captureCompletion: ((UIImage?) -> Void)?

    override init() {
        super.init()
        checkPermission()
    }

    func checkPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:   setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.setupSession() }
                    else { self?.permissionDenied = true }
                }
            }
        default:
            DispatchQueue.main.async { self.permissionDenied = true }
        }
    }

    func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo
        addInput(front: isFrontCamera)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        DispatchQueue.global(qos: .userInitiated).async {
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isReady = true
            }
        }
    }

    private func addInput(front: Bool) {
        session.inputs.forEach { session.removeInput($0) }
        let pos: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
    }

    func flipCamera() {
        isFrontCamera.toggle()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.addInput(front: self.isFrontCamera)
            self.session.commitConfiguration()
        }
        Haptics.shared.impact(.light)
    }

    func capture(filter: PhotoFilter, completion: @escaping (UIImage?) -> Void) {
        currentFilter = filter
        captureCompletion = completion
        let settings = AVCapturePhotoSettings()
        settings.flashMode = .off
        output.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let raw  = UIImage(data: data) else {
            captureCompletion?(nil); return
        }
        // Mirror front camera
        var img = raw
        if isFrontCamera, let cgImg = raw.cgImage {
            img = UIImage(cgImage: cgImg, scale: raw.scale, orientation: .leftMirrored)
        }
        // Apply filter
        guard let ciImg = CIImage(image: img) else { captureCompletion?(img); return }
        let filtered = currentFilter.apply(to: ciImg, context: ciContext) ?? img
        DispatchQueue.main.async { self.captureCompletion?(filtered) }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Camera Preview (UIViewRepresentable)
// Uses a UIView subclass so layoutSubviews keeps the layer frame
// correct — the only reliable way to size AVCaptureVideoPreviewLayer.
// ─────────────────────────────────────────────────────────────────
struct CameraPreview: UIViewRepresentable {
    let manager: CameraManager

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        view.videoPreviewLayer.session = manager.session
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        // Frame is handled by PreviewView.layoutSubviews — nothing needed here.
    }

    // MARK: - PreviewView
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            videoPreviewLayer.frame = bounds
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Booth ViewModel
// ─────────────────────────────────────────────────────────────────
@MainActor
final class BoothViewModel: ObservableObject {
    @Published var strips:          [PhotoStrip]  = []
    @Published var selectedFilter:  PhotoFilter   = .natural
    @Published var selectedLayout:  StripLayout   = .classic4
    @Published var isCapturing:     Bool          = false
    @Published var countdown:       Int?          = nil
    @Published var capturedPhotos:  [UIImage]     = []
    @Published var flashOpacity:    Double        = 0
    @Published var showStrip:       Bool          = false
    @Published var currentStrip:    PhotoStrip?   = nil
    @Published var showGallery:     Bool          = false
    @Published var selectedStrip:   PhotoStrip?   = nil
    @Published var stripImages:     [UIImage]     = []

    let camera = CameraManager()
    private var cameraCancellable: AnyCancellable?

    init() {
        loadStrips()
        // Forward camera @Published changes into SwiftUI's update cycle
        cameraCancellable = camera.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
    }

    // ── Start the photo sequence ──
    func startSequence() {
        guard !isCapturing else { return }
        isCapturing = true
        capturedPhotos = []
        Haptics.shared.impact(.heavy)
        shootNext()
    }

    private func shootNext() {
        let total   = selectedLayout.count
        let current = capturedPhotos.count
        guard current < total else { finishSequence(); return }

        tick(from: 3) { [weak self] in
            guard let strongSelf = self else { return }
            strongSelf.countdown = nil
            // Flash — use strongSelf to satisfy capture semantics inside withAnimation
            withAnimation(.easeOut(duration: 0.05)) { strongSelf.flashOpacity = 1 }
            withAnimation(.easeIn(duration: 0.35).delay(0.05)) { strongSelf.flashOpacity = 0 }
            Haptics.shared.notification(.success)

            // Capture
            strongSelf.camera.capture(filter: strongSelf.selectedFilter) { [weak self] img in
                guard let strongSelf = self, let img else { return }
                strongSelf.capturedPhotos.append(img)
                // Pause between shots
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    strongSelf.shootNext()
                }
            }
        }
    }

    private func tick(from n: Int, completion: @escaping () -> Void) {
        if n == 0 { completion(); return }
        countdown = n
        Haptics.shared.impact(n == 1 ? .heavy : .medium)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.tick(from: n - 1, completion: completion)
        }
    }

    private func finishSequence() {
        isCapturing = false
        Haptics.shared.notification(.success)
        // Save to model
        var strip = PhotoStrip()
        strip.filterName = selectedFilter.rawValue
        strip.layoutName = selectedLayout.rawValue
        let names = capturedPhotos.compactMap { ImageStore.shared.save($0) }
        strip.imageFilenames = names
        strips.insert(strip, at: 0)
        currentStrip = strip
        stripImages  = capturedPhotos
        saveStrips()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.3)) {
            showStrip = true
        }
    }

    func saveStripToPhotos(images: [UIImage], strip: PhotoStrip) {
        guard let rendered = StripRenderer(images: images, strip: strip).render() else { return }
        let doSave = {
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: rendered)
            }) { success, _ in
                DispatchQueue.main.async {
                    Haptics.shared.notification(success ? .success : .error)
                }
            }
        }
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .authorized || status == .limited {
            doSave()
        } else {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                if newStatus == .authorized || newStatus == .limited { doSave() }
            }
        }
    }

    func deleteStrip(_ strip: PhotoStrip) {
        strip.imageFilenames.forEach { ImageStore.shared.delete($0) }
        strips.removeAll { $0.id == strip.id }
        saveStrips()
        Haptics.shared.notification(.warning)
    }

    func imagesFor(_ strip: PhotoStrip) -> [UIImage] {
        strip.imageFilenames.compactMap { ImageStore.shared.load($0) }
    }

    private func saveStrips() {
        if let d = try? JSONEncoder().encode(strips) { UserDefaults.standard.set(d, forKey: "booth_strips_v1") }
    }
    private func loadStrips() {
        if let d = UserDefaults.standard.data(forKey: "booth_strips_v1"),
           let s = try? JSONDecoder().decode([PhotoStrip].self, from: d) { strips = s }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Strip Renderer (for export)
// ─────────────────────────────────────────────────────────────────
struct StripRenderer {
    let images: [UIImage]
    let strip:  PhotoStrip
    let stripW: CGFloat = 480
    let photoH: CGFloat = 360
    let gap:    CGFloat = 12
    let pad:    CGFloat = 24
    let footerH: CGFloat = 80

    func render() -> UIImage? {
        let count   = CGFloat(images.count)
        let totalH  = pad + count * photoH + (count - 1) * gap + footerH + pad
        let size    = CGSize(width: stripW, height: totalH)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let c = ctx.cgContext
            UIColor(red: 0.98, green: 0.965, blue: 0.937, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))

            for (i, img) in images.enumerated() {
                let y = pad + CGFloat(i) * (photoH + gap)
                let rect = CGRect(x: pad, y: y, width: stripW - pad * 2, height: photoH)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 6)
                c.saveGState(); path.addClip()
                img.draw(in: rect)
                c.restoreGState()
                UIColor(white: 0, alpha: 0.1).setStroke()
                path.lineWidth = 1; path.stroke()
            }

            let footerY = pad + count * photoH + (count - 1) * gap + gap / 2
            let footerRect = CGRect(x: pad, y: footerY, width: stripW - pad * 2, height: footerH - 12)
            UIColor(red: 0.75, green: 0.22, blue: 0.17, alpha: 1).setFill()
            UIBezierPath(roundedRect: footerRect, cornerRadius: 6).fill()

            // Footer text
            let title = "PHOTO BOOTH"
            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia-Bold", size: 18) ?? UIFont.boldSystemFont(ofSize: 18),
                .foregroundColor: UIColor.white,
                .kern: 6.0
            ]
            let titleSize = (title as NSString).size(withAttributes: titleAttr)
            (title as NSString).draw(
                at: CGPoint(x: pad + (stripW - pad * 2 - titleSize.width) / 2,
                            y: footerY + (footerH - 12 - titleSize.height) / 2 - 6),
                withAttributes: titleAttr
            )
            let dateStr = strip.date.formatted(date: .abbreviated, time: .omitted)
            let dateAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.7),
                .kern: 2.0
            ]
            let dateSize = (dateStr as NSString).size(withAttributes: dateAttr)
            (dateStr as NSString).draw(
                at: CGPoint(x: pad + (stripW - pad * 2 - dateSize.width) / 2,
                            y: footerY + (footerH - 12 - titleSize.height) / 2 + titleSize.height),
                withAttributes: dateAttr
            )
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Root View (iPad split / iPhone stack)
// ─────────────────────────────────────────────────────────────────
struct RootView: View {
    @StateObject var vm = BoothViewModel()
    @Environment(\.horizontalSizeClass) var hSC

    var body: some View {
        if hSC == .regular {
            // iPad: side-by-side
            HStack(spacing: 0) {
                BoothCameraView()
                    .frame(maxWidth: .infinity)
                Divider()
                iPadSidePanel()
                    .frame(width: 340)
            }
            .environmentObject(vm)
            .background(Color.boothCream.ignoresSafeArea())
        } else {
            // iPhone: navigation stack
            NavigationStack {
                BoothCameraView()
            }
            .environmentObject(vm)
        }
    }

    @ViewBuilder
    func iPadSidePanel() -> some View {
        ScrollView {
            VStack(spacing: 0) {
                // Header
                VStack(spacing: 4) {
                    Text("PHOTO BOOTH")
                        .font(.custom("Georgia-Bold", size: 22))
                        .tracking(4)
                        .foregroundColor(.boothRed)
                    Text("STUDIO")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(6)
                        .foregroundColor(.boothBrown.opacity(0.5))
                }
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
                .background(Color.boothPaper)

                Divider().overlay(Color.boothBrown.opacity(0.15))

                // Filter picker
                FilterPickerPanel()
                    .padding(20)

                Divider().overlay(Color.boothBrown.opacity(0.1))

                // Layout picker
                LayoutPickerPanel()
                    .padding(20)

                Divider().overlay(Color.boothBrown.opacity(0.1))

                // Gallery strip thumbnails
                if !vm.strips.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("RECENT STRIPS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(3)
                            .foregroundColor(.boothBrown.opacity(0.5))
                        ForEach(vm.strips.prefix(5)) { strip in
                            MiniStripCard(strip: strip)
                                .onTapGesture {
                                    Haptics.shared.selection()
                                    vm.selectedStrip = strip
                                    vm.showGallery   = true
                                }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Color.boothCream)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Main Booth Camera View
// ─────────────────────────────────────────────────────────────────
struct BoothCameraView: View {
    @EnvironmentObject var vm: BoothViewModel
    @Environment(\.horizontalSizeClass) var hSC

    var body: some View {
        ZStack {
            Color.boothInk.ignoresSafeArea()

            VStack(spacing: 0) {
                if hSC != .regular {
                    topBar
                }
                cameraFrame
                if hSC != .regular {
                    bottomControls
                }
            }

            // Flash overlay
            Color.white
                .opacity(vm.flashOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            // Countdown overlay
            if let n = vm.countdown {
                CountdownOverlay(number: n)
            }
        }
        .sheet(isPresented: $vm.showStrip, onDismiss: { vm.showStrip = false }) {
            if let strip = vm.currentStrip, !vm.stripImages.isEmpty {
                StripPreviewSheet(strip: strip, images: vm.stripImages)
            }
        }
        .sheet(isPresented: $vm.showGallery) {
            GalleryView()
        }
        .navigationBarHidden(true)
    }

    // MARK: Top bar (iPhone only)
    var topBar: some View {
        HStack {
            Button {
                Haptics.shared.impact(.light)
                vm.showGallery = true
            } label: {
                Image(systemName: "photo.stack")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            Spacer()
            Text("PHOTO BOOTH")
                .font(.custom("Georgia-Bold", size: 16))
                .tracking(4)
                .foregroundColor(.boothGold)
            Spacer()
            Button {
                vm.camera.flipCamera()
            } label: {
                Image(systemName: "camera.rotate")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: Camera frame (the viewfinder)
    var cameraFrame: some View {
        GeometryReader { geo in
            ZStack {
                // Camera preview
                CameraPreview(manager: vm.camera)
                    .ignoresSafeArea(edges: hSC == .regular ? .all : [])

                // No permission
                if vm.camera.permissionDenied {
                    PermissionDeniedView()
                }

                // Viewfinder corner marks
                ViewfinderCorners()
                    .padding(20)

                // Strip photo counter (during sequence)
                if vm.isCapturing {
                    VStack {
                        HStack {
                            Spacer()
                            PhotoCountBubble(
                                current: vm.capturedPhotos.count,
                                total: vm.selectedLayout.count
                            )
                            .padding(20)
                        }
                        Spacer()
                    }
                }

                // iPad: shutter + filter row inside the frame at bottom
                if hSC == .regular {
                    VStack {
                        Spacer()
                        iPadInFrameControls
                    }
                }
            }
        }
    }

    var iPadInFrameControls: some View {
        HStack(spacing: 24) {
            // Filter strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PhotoFilter.allCases) { f in
                        FilterPill(filter: f, isSelected: vm.selectedFilter == f) {
                            Haptics.shared.selection()
                            vm.selectedFilter = f
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            // Shutter
            ShutterButton(isCapturing: vm.isCapturing) {
                vm.startSequence()
            }
            // Camera flip
            Button {
                vm.camera.flipCamera()
            } label: {
                Image(systemName: "camera.rotate.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial)
    }

    // MARK: Bottom controls (iPhone)
    var bottomControls: some View {
        VStack(spacing: 0) {
            // Filter row
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PhotoFilter.allCases) { f in
                        FilterPill(filter: f, isSelected: vm.selectedFilter == f) {
                            Haptics.shared.selection()
                            vm.selectedFilter = f
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }

            // Layout selector + shutter + gallery
            HStack(spacing: 0) {
                // Layout selector
                Button {
                    Haptics.shared.selection()
                    let all = StripLayout.allCases
                    if let i = all.firstIndex(of: vm.selectedLayout) {
                        vm.selectedLayout = all[(i + 1) % all.count]
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: vm.selectedLayout.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(vm.selectedLayout.rawValue)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.5)
                    }
                    .foregroundColor(.white)
                    .frame(width: 72, height: 72)
                }

                Spacer()

                // Shutter
                ShutterButton(isCapturing: vm.isCapturing) {
                    vm.startSequence()
                }

                Spacer()

                // Gallery
                Button {
                    Haptics.shared.impact(.light)
                    vm.showGallery = true
                } label: {
                    ZStack {
                        if let first = vm.strips.first,
                           let name = first.imageFilenames.first,
                           let img  = ImageStore.shared.load(name) {
                            Image(uiImage: img)
                                .resizable().scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.3), lineWidth: 1))
                        } else {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.white.opacity(0.12))
                                .frame(width: 48, height: 48)
                                .overlay(
                                    Image(systemName: "photo.stack")
                                        .foregroundColor(.white.opacity(0.5))
                                )
                        }
                        if !vm.strips.isEmpty {
                            Text("\(vm.strips.count)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(3)
                                .background(Color.boothRed)
                                .clipShape(Circle())
                                .offset(x: 18, y: -18)
                        }
                    }
                    .frame(width: 72, height: 72)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .background(Color.boothInk)
        }
        .background(Color.boothInk)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Shutter Button
// ─────────────────────────────────────────────────────────────────
struct ShutterButton: View {
    let isCapturing: Bool
    let action: () -> Void
    @State private var pressed = false

    var body: some View {
        Button(action: { if !isCapturing { action() } }) {
            ZStack {
                // Outer ring
                Circle()
                    .stroke(Color.white, lineWidth: 3)
                    .frame(width: 80, height: 80)
                // Inner fill
                Circle()
                    .fill(isCapturing ? Color.boothRed : Color.white)
                    .frame(width: 66, height: 66)
                    .scaleEffect(pressed ? 0.92 : 1.0)
                    .animation(.spring(response: 0.2, dampingFraction: 0.6), value: pressed)

                if isCapturing {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.2)
                }
            }
        }
        .disabled(isCapturing)
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in pressed = true }
            .onEnded { _ in pressed = false }
        )
        .frame(width: 88, height: 88)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Countdown Overlay
// ─────────────────────────────────────────────────────────────────
struct CountdownOverlay: View {
    let number: Int
    @State private var scale: CGFloat = 0.4
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
            ZStack {
                Circle()
                    .fill(Color.boothRed.opacity(0.85))
                    .frame(width: 160, height: 160)
                    .shadow(color: Color.boothRed.opacity(0.5), radius: 40)
                Text("\(number)")
                    .font(.custom("Georgia-Bold", size: 90))
                    .foregroundColor(.white)
                    .monospacedDigit()
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            scale = 0.4; opacity = 0
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                scale = 1.0; opacity = 1
            }
            withAnimation(.easeIn(duration: 0.25).delay(0.65)) {
                opacity = 0; scale = 1.3
            }
        }
        .id(number)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Viewfinder Corners
// ─────────────────────────────────────────────────────────────────
struct ViewfinderCorners: View {
    let size: CGFloat = 24
    let thickness: CGFloat = 2.5

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // TL
                corner(x: 0, y: 0, flipH: false, flipV: false, w: geo.size.width, h: geo.size.height)
                corner(x: geo.size.width, y: 0, flipH: true, flipV: false, w: geo.size.width, h: geo.size.height)
                corner(x: 0, y: geo.size.height, flipH: false, flipV: true, w: geo.size.width, h: geo.size.height)
                corner(x: geo.size.width, y: geo.size.height, flipH: true, flipV: true, w: geo.size.width, h: geo.size.height)
            }
        }
    }

    func corner(x: CGFloat, y: CGFloat, flipH: Bool, flipV: Bool, w: CGFloat, h: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: x + (flipH ? -size : size), y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + (flipV ? -size : size)))
        }
        .stroke(Color.boothGold, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Photo Count Bubble
// ─────────────────────────────────────────────────────────────────
struct PhotoCountBubble: View {
    let current: Int
    let total: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < current ? Color.boothGold : Color.white.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .scaleEffect(i < current ? 1.2 : 1.0)
                    .animation(.spring(response: 0.3), value: current)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.boothGold.opacity(0.4), lineWidth: 1))
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Filter Pill
// ─────────────────────────────────────────────────────────────────
struct FilterPill: View {
    let filter: PhotoFilter
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: filter.icon)
                    .font(.system(size: 15, weight: isSelected ? .bold : .regular))
                    .foregroundColor(isSelected ? filter.accent : .white.opacity(0.5))
                Text(filter.rawValue)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(isSelected ? .white : .white.opacity(0.4))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(isSelected ? Color.white.opacity(0.15) : Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(
                isSelected ? filter.accent.opacity(0.6) : Color.clear, lineWidth: 1.5
            ))
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Filter Picker Panel (iPad sidebar)
// ─────────────────────────────────────────────────────────────────
struct FilterPickerPanel: View {
    @EnvironmentObject var vm: BoothViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("FILTER")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(PhotoFilter.allCases) { f in
                    Button {
                        Haptics.shared.selection(); vm.selectedFilter = f
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: f.icon)
                                .font(.system(size: 18, weight: vm.selectedFilter == f ? .bold : .regular))
                                .foregroundColor(vm.selectedFilter == f ? f.accent : .boothBrown.opacity(0.4))
                            Text(f.rawValue)
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.5)
                                .foregroundColor(vm.selectedFilter == f ? .boothInk : .boothBrown.opacity(0.4))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(vm.selectedFilter == f ? f.accent.opacity(0.1) : Color.boothPaper)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                            vm.selectedFilter == f ? f.accent.opacity(0.5) : Color.boothBrown.opacity(0.1), lineWidth: 1
                        ))
                    }
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Layout Picker Panel (iPad sidebar)
// ─────────────────────────────────────────────────────────────────
struct LayoutPickerPanel: View {
    @EnvironmentObject var vm: BoothViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("LAYOUT")
            HStack(spacing: 10) {
                ForEach(StripLayout.allCases) { l in
                    Button {
                        Haptics.shared.selection(); vm.selectedLayout = l
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: l.icon)
                                .font(.system(size: 18, weight: vm.selectedLayout == l ? .bold : .regular))
                                .foregroundColor(vm.selectedLayout == l ? .boothRed : .boothBrown.opacity(0.4))
                            Text(l.rawValue)
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.5)
                                .foregroundColor(vm.selectedLayout == l ? .boothInk : .boothBrown.opacity(0.4))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(vm.selectedLayout == l ? Color.boothRed.opacity(0.08) : Color.boothPaper)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                            vm.selectedLayout == l ? Color.boothRed.opacity(0.4) : Color.boothBrown.opacity(0.1), lineWidth: 1
                        ))
                    }
                }
            }
        }
    }
}

private func sectionHeader(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 9, weight: .bold))
        .tracking(3.5)
        .foregroundColor(.boothBrown.opacity(0.4))
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Strip Preview Sheet
// ─────────────────────────────────────────────────────────────────
struct StripPreviewSheet: View {
    @EnvironmentObject var vm: BoothViewModel
    let strip: PhotoStrip
    let images: [UIImage]
    @Environment(\.dismiss) var dismiss
    @State private var appeared = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 28) {
                        // The photo strip
                        PhotoStripView(images: images, strip: strip)
                            .scaleEffect(appeared ? 1 : 0.85)
                            .opacity(appeared ? 1 : 0)
                            .padding(.horizontal, 40)

                        // Action buttons
                        HStack(spacing: 14) {
                            // Retake
                            ActionButton(icon: "arrow.counterclockwise", label: "Retake", color: .boothBrown) {
                                Haptics.shared.impact(.medium)
                                dismiss()
                            }
                            // Save
                            ActionButton(icon: "square.and.arrow.down", label: "Save", color: .boothRed) {
                                vm.saveStripToPhotos(images: images, strip: strip)
                            }
                            // Share
                            ActionButton(icon: "square.and.arrow.up", label: "Share", color: .boothBrown) {
                                shareStrip()
                            }
                        }
                        .padding(.horizontal, 40)
                    }
                    .padding(.top, 32).padding(.bottom, 48)
                }
            }
            .navigationTitle("Your Strip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.boothRed).fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.75).delay(0.1)) {
                appeared = true
            }
            Haptics.shared.notification(.success)
        }
    }

    func shareStrip() {
        guard let img = StripRenderer(images: images, strip: strip).render() else { return }
        let av = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root  = scene.windows.first?.rootViewController {
            var presenter = root
            while let p = presenter.presentedViewController { presenter = p }
            av.popoverPresentationController?.sourceView = presenter.view
            presenter.present(av, animated: true)
        }
        Haptics.shared.impact(.medium)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Photo Strip View (the film strip UI)
// ─────────────────────────────────────────────────────────────────
struct PhotoStripView: View {
    let images: [UIImage]
    let strip: PhotoStrip

    var body: some View {
        VStack(spacing: 0) {
            // Top tape / label
            StripHeader()

            // Photos
            VStack(spacing: 8) {
                ForEach(images.indices, id: \.self) { i in
                    ZStack {
                        Image(uiImage: images[i])
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 200)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 4))

                        // Slight film grain/vignette overlay
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                RadialGradient(colors: [.clear, .black.opacity(0.18)],
                                               center: .center, startRadius: 50, endRadius: 150)
                            )
                    }
                    .padding(.horizontal, 12)
                }
            }
            .padding(.vertical, 12)

            // Footer
            StripFooter(date: strip.date)
        }
        .background(Color.boothCream)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .boothInk.opacity(0.25), radius: 24, x: 0, y: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.boothBrown.opacity(0.12), lineWidth: 1)
        )
    }
}

struct StripHeader: View {
    var body: some View {
        ZStack {
            Color.boothRed
            HStack {
                // Film perforations
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.boothRedDeep)
                        .frame(width: 14, height: 9)
                }
                Spacer()
                Text("PHOTO BOOTH")
                    .font(.custom("Georgia-Bold", size: 13))
                    .tracking(4)
                    .foregroundColor(.white)
                Spacer()
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.boothRedDeep)
                        .frame(width: 14, height: 9)
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 36)
    }
}

struct StripFooter: View {
    let date: Date
    var body: some View {
        ZStack {
            Color.boothRed
            HStack {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.boothRedDeep)
                        .frame(width: 14, height: 9)
                }
                Spacer()
                Text(date.formatted(date: .abbreviated, time: .omitted).uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.5)
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.boothRedDeep)
                        .frame(width: 14, height: 9)
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 36)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Action Button
// ─────────────────────────────────────────────────────────────────
struct ActionButton: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                Text(label)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1)
            }
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(color.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.2), lineWidth: 1))
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Gallery View
// ─────────────────────────────────────────────────────────────────
struct GalleryView: View {
    @EnvironmentObject var vm: BoothViewModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.horizontalSizeClass) var hSC
    @State private var deleteTarget: PhotoStrip? = nil
    @State private var selectedStrip: PhotoStrip? = nil

    var columns: [GridItem] {
        hSC == .regular
            ? [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                if vm.strips.isEmpty {
                    galleryEmpty
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(vm.strips) { strip in
                                GalleryCard(strip: strip)
                                    .onTapGesture {
                                        Haptics.shared.impact(.light)
                                        selectedStrip = strip
                                    }
                                    .contextMenu {
                                        Button {
                                            let imgs = vm.imagesFor(strip)
                                            vm.saveStripToPhotos(images: imgs, strip: strip)
                                        } label: { Label("Save to Photos", systemImage: "square.and.arrow.down") }
                                        Button(role: .destructive) {
                                            deleteTarget = strip
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Strip Gallery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.boothRed).fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(vm.strips.count) strips")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.boothBrown.opacity(0.5))
                }
            }
            .alert("Delete Strip?", isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            )) {
                Button("Delete", role: .destructive) {
                    if let s = deleteTarget { vm.deleteStrip(s) }
                    deleteTarget = nil
                }
                Button("Cancel", role: .cancel) { deleteTarget = nil }
            } message: { Text("This cannot be undone.") }
            .sheet(item: $selectedStrip) { strip in
                let imgs = vm.imagesFor(strip)
                StripPreviewSheet(strip: strip, images: imgs)
            }
        }
    }

    var galleryEmpty: some View {
        VStack(spacing: 16) {
            Image(systemName: "film")
                .font(.system(size: 52, weight: .thin))
                .foregroundColor(.boothBrown.opacity(0.3))
            Text("No Strips Yet")
                .font(.custom("Georgia-Bold", size: 22))
                .foregroundColor(.boothBrown.opacity(0.5))
            Text("Take your first photo booth session\nto see strips here.")
                .font(.system(size: 14))
                .foregroundColor(.boothBrown.opacity(0.4))
                .multilineTextAlignment(.center)
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Gallery Card
// ─────────────────────────────────────────────────────────────────
struct GalleryCard: View {
    let strip: PhotoStrip
    @State private var images: [UIImage] = []

    var body: some View {
        VStack(spacing: 0) {
            // Strip header bar
            ZStack {
                Color.boothRed
                Text("●  ●  ●")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))
            }.frame(height: 16)

            // Photo stack
            VStack(spacing: 4) {
                ForEach(0..<strip.layout.count, id: \.self) { i in
                    if i < images.count {
                        Image(uiImage: images[i])
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .clipped()
                    } else {
                        Color.boothPaper.frame(maxWidth: .infinity).frame(height: 70)
                    }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 6)

            // Footer bar
            ZStack {
                Color.boothRed
                Text(strip.date.formatted(date: .numeric, time: .omitted))
                    .font(.system(size: 7, weight: .bold))
                    .tracking(1)
                    .foregroundColor(.white.opacity(0.8))
            }.frame(height: 16)
        }
        .background(Color.boothCream)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .boothInk.opacity(0.18), radius: 10, x: 0, y: 5)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.boothBrown.opacity(0.1), lineWidth: 1))
        .onAppear { images = strip.imageFilenames.compactMap { ImageStore.shared.load($0) } }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Mini Strip Card (iPad sidebar)
// ─────────────────────────────────────────────────────────────────
struct MiniStripCard: View {
    let strip: PhotoStrip
    @State private var firstImage: UIImage? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let img = firstImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 52, height: 40)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.boothPaper)
                    .frame(width: 52, height: 40)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(strip.filter.rawValue + " · " + strip.layout.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.boothInk)
                Text(strip.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11))
                    .foregroundColor(.boothBrown.opacity(0.5))
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(.boothBrown.opacity(0.3))
        }
        .padding(12)
        .background(Color.boothPaper)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.boothBrown.opacity(0.1), lineWidth: 1))
        .onAppear {
            if let name = strip.imageFilenames.first {
                firstImage = ImageStore.shared.load(name)
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Permission Denied View
// ─────────────────────────────────────────────────────────────────
struct PermissionDeniedView: View {
    var body: some View {
        ZStack {
            Color.boothInk.opacity(0.95)
            VStack(spacing: 18) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 44, weight: .thin))
                    .foregroundColor(.boothGold)
                Text("Camera Access Required")
                    .font(.custom("Georgia-Bold", size: 20))
                    .foregroundColor(.white)
                Text("Please enable camera access\nin Settings to use Photo Booth.")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Open Settings")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.boothInk)
                        .padding(.horizontal, 28).padding(.vertical, 14)
                        .background(Color.boothGold)
                        .clipShape(Capsule())
                }
            }
            .padding(40)
        }
    }
}
