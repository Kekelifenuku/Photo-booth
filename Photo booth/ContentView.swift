// PhotoBoothApp.swift
// Production-ready Photo Booth for iOS 16+ / iPadOS 16+
// Add to Info.plist:
//   NSCameraUsageDescription
//   NSPhotoLibraryAddUsageDescription

import SwiftUI
import AVFoundation
import CoreMedia
import Photos
import ImageIO
import UniformTypeIdentifiers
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

    func ciOutput(for image: CIImage) -> CIImage {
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
        return output
    }

    func apply(to image: CIImage, context: CIContext) -> UIImage? {
        let output = ciOutput(for: image)
        guard let cgImg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImg)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Booth Settings
// ─────────────────────────────────────────────────────────────────
enum BoothDefaults {
    static let countdown = "booth_countdown"
    static let shotGap   = "booth_shot_gap"
    static let flashMode = "booth_flash_mode"

    static let defaultCountdown = 3
    static let defaultShotGap   = 0.6
}

enum BoothFlashMode: String, CaseIterable, Identifiable {
    case off  = "Off"
    case auto = "Auto"
    case on   = "On"

    var id: String { rawValue }
    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off:  return .off
        case .auto: return .auto
        case .on:   return .on
        }
    }
    var icon: String {
        switch self {
        case .off:  return "bolt.slash.fill"
        case .auto: return "bolt.badge.a.fill"
        case .on:   return "bolt.fill"
        }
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
// MARK: - Strip Theme
// ─────────────────────────────────────────────────────────────────
enum StripTheme: String, CaseIterable, Identifiable {
    case classic  = "Classic"
    case noir     = "Noir"
    case gold     = "Gold"
    case mint     = "Mint"
    case rose     = "Rose"
    case birthday = "Birthday"
    case holiday  = "Holiday"
    case wedding  = "Wedding"

    var id: String { rawValue }

    var background: Color {
        switch self {
        case .classic:  return Color(hex: "FAF6EF")
        case .noir:     return Color(hex: "ECECEC")
        case .gold:     return Color(hex: "FBF4DF")
        case .mint:     return Color(hex: "EAF6F0")
        case .rose:     return Color(hex: "FBEEF0")
        case .birthday: return Color(hex: "FFF4E6")
        case .holiday:  return Color(hex: "F1F6F0")
        case .wedding:  return Color(hex: "FBFAF7")
        }
    }
    var accent: Color {
        switch self {
        case .classic:  return Color(hex: "C0392B")
        case .noir:     return Color(hex: "1F1F1F")
        case .gold:     return Color(hex: "C9A84C")
        case .mint:     return Color(hex: "3FA688")
        case .rose:     return Color(hex: "C9788C")
        case .birthday: return Color(hex: "E8654E")
        case .holiday:  return Color(hex: "2E7D4F")
        case .wedding:  return Color(hex: "B9A06A")
        }
    }
    var accentDeep: Color {
        switch self {
        case .classic:  return Color(hex: "96281B")
        case .noir:     return Color(hex: "000000")
        case .gold:     return Color(hex: "9C7F2E")
        case .mint:     return Color(hex: "2E7D63")
        case .rose:     return Color(hex: "A85770")
        case .birthday: return Color(hex: "C24A36")
        case .holiday:  return Color(hex: "1F5C39")
        case .wedding:  return Color(hex: "938049")
        }
    }
    var barText: Color { .white }
    var title: String {
        switch self {
        case .birthday: return "HAPPY BIRTHDAY"
        case .holiday:  return "HAPPY HOLIDAYS"
        case .wedding:  return "JUST MARRIED"
        default:        return "PHOTO BOOTH"
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Sticker
// ─────────────────────────────────────────────────────────────────
struct Sticker: Identifiable, Codable, Equatable {
    var id = UUID()
    var symbol: String
    var x: Double = 0.5        // 0...1 of strip width
    var y: Double = 0.5        // 0...1 of strip height
    var scale: Double = 0.18   // fraction of strip width
    var rotation: Double = 0   // radians
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Photo Strip Model
// ─────────────────────────────────────────────────────────────────
struct PhotoStrip: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date = Date()
    var imageFilenames: [String] = []
    var filterName: String = PhotoFilter.natural.rawValue
    var layoutName: String = StripLayout.classic4.rawValue
    var themeName: String?
    var caption: String?
    var stickers: [Sticker]?
    var favorite: Bool?

    var filter: PhotoFilter { PhotoFilter(rawValue: filterName) ?? .natural }
    var layout: StripLayout { StripLayout(rawValue: layoutName) ?? .classic4 }
    var theme: StripTheme { StripTheme(rawValue: themeName ?? "") ?? .classic }
    var stickerList: [Sticker] {
        get { stickers ?? [] }
        set { stickers = newValue.isEmpty ? nil : newValue }
    }
    var isFavorite: Bool {
        get { favorite ?? false }
        set { favorite = newValue ? true : nil }
    }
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

    var directory: URL { dir }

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
// MARK: - iCloud Sync
// ─────────────────────────────────────────────────────────────────
/// Additive iCloud sync — the local store stays the source of truth; iCloud
/// only contributes strips this device doesn't have yet, so a sync failure can
/// never remove local data. A no-op unless the iCloud capability
/// (Key-Value Storage + iCloud Documents) is enabled for the target.
final class CloudSync {
    static let shared = CloudSync()

    private let kvStore = NSUbiquitousKeyValueStore.default
    private let stripsKey = "booth_strips_cloud_v1"
    private let fm = FileManager.default

    var isAvailable: Bool { fm.ubiquityIdentityToken != nil }

    private func cloudImageDir() -> URL? {
        guard let base = fm.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let dir = base.appendingPathComponent("Documents/BoothStrips", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Mirror the strip index + image files up to iCloud (best effort).
    func push(strips: [PhotoStrip], localImageDir: URL) {
        guard isAvailable else { return }
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(strips) {
                self.kvStore.set(data, forKey: self.stripsKey)
                self.kvStore.synchronize()
            }
            guard let cloudDir = self.cloudImageDir() else { return }
            for strip in strips {
                for name in strip.imageFilenames {
                    let dst = cloudDir.appendingPathComponent(name)
                    guard !self.fm.fileExists(atPath: dst.path) else { continue }
                    let src = localImageDir.appendingPathComponent(name)
                    if self.fm.fileExists(atPath: src.path) {
                        try? self.fm.copyItem(at: src, to: dst)
                    }
                }
            }
        }
    }

    /// Fetch the iCloud strip index, pulling missing image files down to the
    /// local store. Delivers the cloud strips on the main queue.
    func pull(localImageDir: URL, completion: @escaping ([PhotoStrip]) -> Void) {
        guard isAvailable else { completion([]); return }
        DispatchQueue.global(qos: .utility).async {
            guard let data = self.kvStore.data(forKey: self.stripsKey),
                  let cloudStrips = try? JSONDecoder().decode([PhotoStrip].self, from: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            if let cloudDir = self.cloudImageDir() {
                for strip in cloudStrips {
                    for name in strip.imageFilenames {
                        let dst = localImageDir.appendingPathComponent(name)
                        guard !self.fm.fileExists(atPath: dst.path) else { continue }
                        let src = cloudDir.appendingPathComponent(name)
                        if !self.fm.fileExists(atPath: src.path) {
                            try? self.fm.startDownloadingUbiquitousItem(at: src)
                        }
                        if self.fm.fileExists(atPath: src.path) {
                            try? self.fm.copyItem(at: src, to: dst)
                        }
                    }
                }
            }
            DispatchQueue.main.async { completion(cloudStrips) }
        }
    }

    func observeChanges(_ handler: @escaping () -> Void) {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kvStore, queue: .main
        ) { _ in handler() }
        kvStore.synchronize()
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Camera Manager (AVFoundation)
// ─────────────────────────────────────────────────────────────────
final class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isReady = false
    @Published var isFrontCamera = true
    @Published var permissionDenied = false

    let session = AVCaptureSession()
    private let output      = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let videoQueue  = DispatchQueue(label: "booth.camera.video", qos: .userInitiated)
    private let ciContext = CIContext()
    private var currentFilter: PhotoFilter = .natural
    private var captureCompletion: ((UIImage?) -> Void)?
    private var currentInput: AVCaptureDeviceInput?

    // Live filtered preview
    var previewFilter: PhotoFilter = .natural
    weak var previewView: UIView?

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
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        session.commitConfiguration()
        configureVideoConnection()
        DispatchQueue.global(qos: .userInitiated).async {
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isReady = true
            }
        }
    }

    private func configureVideoConnection() {
        guard let conn = videoOutput.connection(with: .video) else { return }
        if conn.isVideoRotationAngleSupported(90) {
            conn.videoRotationAngle = 90
        }
        if conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = isFrontCamera
        }
    }

    private func addInput(front: Bool) {
        session.inputs.forEach { session.removeInput($0) }
        let pos: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        currentInput = input
    }

    func flipCamera() {
        isFrontCamera.toggle()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.addInput(front: self.isFrontCamera)
            self.session.commitConfiguration()
            self.configureVideoConnection()
        }
        Haptics.shared.impact(.light)
    }

    func focus(at viewPoint: CGPoint) {
        guard let device = currentInput?.device else { return }
        // Map a normalized preview point into the device's POI space (portrait).
        let poi = CGPoint(x: viewPoint.y, y: 1.0 - viewPoint.x)
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = poi
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = poi
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch { }
        Haptics.shared.selection()
    }

    func capture(filter: PhotoFilter,
                 flash: AVCaptureDevice.FlashMode = .off,
                 completion: @escaping (UIImage?) -> Void) {
        currentFilter = filter
        captureCompletion = completion
        let settings = AVCapturePhotoSettings()
        settings.flashMode = output.supportedFlashModes.contains(flash) ? flash : .off
        output.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let result: UIImage?
        if error == nil,
           let data = photo.fileDataRepresentation(),
           let raw = UIImage(data: data) {
            // Mirror front camera
            var img = raw
            if isFrontCamera, let cgImg = raw.cgImage {
                img = UIImage(cgImage: cgImg, scale: raw.scale, orientation: .leftMirrored)
            }
            // Apply filter
            if let ciImg = CIImage(image: img) {
                result = currentFilter.apply(to: ciImg, context: ciContext) ?? img
            } else {
                result = img
            }
        } else {
            result = nil
        }
        // Deliver on the main queue regardless of success or failure.
        DispatchQueue.main.async { self.captureCompletion?(result) }
    }

    // MARK: Live preview frames
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let base = CIImage(cvPixelBuffer: pixelBuffer)
        let filtered = previewFilter.ciOutput(for: base)
        guard let cgImage = ciContext.createCGImage(filtered, from: filtered.extent) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.previewView else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.layer.contents = cgImage
            CATransaction.commit()
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Camera Preview (UIViewRepresentable)
// Uses a UIView subclass so layoutSubviews keeps the layer frame
// correct — the only reliable way to size AVCaptureVideoPreviewLayer.
// ─────────────────────────────────────────────────────────────────
struct CameraPreview: UIViewRepresentable {
    let manager: CameraManager

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.layer.contentsGravity = .resizeAspectFill
        view.layer.masksToBounds = true
        manager.previewView = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        manager.previewView = uiView
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Booth ViewModel
// ─────────────────────────────────────────────────────────────────
@MainActor
final class BoothViewModel: ObservableObject {
    @Published var strips:          [PhotoStrip]  = []
    @Published var selectedFilter:  PhotoFilter   = .natural {
        didSet { camera.previewFilter = selectedFilter }
    }
    @Published var selectedLayout:  StripLayout   = .classic4
    @Published var isCapturing:     Bool          = false
    @Published var countdown:       Int?          = nil
    @Published var capturedPhotos:  [UIImage]     = []
    @Published var flashOpacity:    Double        = 0
    @Published var showStrip:       Bool          = false
    @Published var currentStrip:    PhotoStrip?   = nil
    @Published var showGallery:     Bool          = false
    @Published var showSettings:    Bool          = false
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
        // iCloud sync — additive; a no-op unless the iCloud capability is enabled
        CloudSync.shared.observeChanges { [weak self] in self?.mergeFromCloud() }
        mergeFromCloud()
    }

    // ── Capture settings (persisted in UserDefaults) ──
    private var countdownStart: Int {
        let v = UserDefaults.standard.integer(forKey: BoothDefaults.countdown)
        return v > 0 ? v : BoothDefaults.defaultCountdown
    }
    private var shotGap: Double {
        let v = UserDefaults.standard.double(forKey: BoothDefaults.shotGap)
        return v > 0 ? v : BoothDefaults.defaultShotGap
    }
    private var flashMode: BoothFlashMode {
        BoothFlashMode(rawValue: UserDefaults.standard.string(forKey: BoothDefaults.flashMode) ?? "") ?? .off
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

        tick(from: countdownStart) { [weak self] in
            guard let strongSelf = self else { return }
            strongSelf.countdown = nil
            // Flash — use strongSelf to satisfy capture semantics inside withAnimation
            withAnimation(.easeOut(duration: 0.05)) { strongSelf.flashOpacity = 1 }
            withAnimation(.easeIn(duration: 0.35).delay(0.05)) { strongSelf.flashOpacity = 0 }
            Haptics.shared.notification(.success)

            // Capture
            strongSelf.camera.capture(filter: strongSelf.selectedFilter,
                                      flash: strongSelf.flashMode.avFlashMode) { [weak self] img in
                guard let strongSelf = self else { return }
                guard let img else {
                    // Capture failed — abort cleanly instead of hanging the booth.
                    strongSelf.isCapturing = false
                    strongSelf.countdown = nil
                    strongSelf.capturedPhotos = []
                    Haptics.shared.notification(.error)
                    return
                }
                strongSelf.capturedPhotos.append(img)
                // Pause between shots
                DispatchQueue.main.asyncAfter(deadline: .now() + strongSelf.shotGap) {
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

    func savePhotosIndividually(_ images: [UIImage]) {
        let doSave = {
            PHPhotoLibrary.shared().performChanges({
                for image in images {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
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

    func saveGIF(images: [UIImage]) {
        guard let url = GIFRenderer(images: images).render() else { return }
        let doSave = {
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, fileURL: url, options: nil)
            }) { success, _ in
                DispatchQueue.main.async {
                    Haptics.shared.notification(success ? .success : .error)
                    try? FileManager.default.removeItem(at: url)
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

    func updateStrip(_ strip: PhotoStrip) {
        if let idx = strips.firstIndex(where: { $0.id == strip.id }) {
            strips[idx] = strip
            saveStrips()
        }
        if currentStrip?.id == strip.id { currentStrip = strip }
    }

    func toggleFavorite(_ strip: PhotoStrip) {
        guard let idx = strips.firstIndex(where: { $0.id == strip.id }) else { return }
        strips[idx].isFavorite.toggle()
        saveStrips()
        Haptics.shared.selection()
    }

    func imagesFor(_ strip: PhotoStrip) -> [UIImage] {
        strip.imageFilenames.compactMap { ImageStore.shared.load($0) }
    }

    private func saveStrips() {
        if let d = try? JSONEncoder().encode(strips) { UserDefaults.standard.set(d, forKey: "booth_strips_v1") }
        CloudSync.shared.push(strips: strips, localImageDir: ImageStore.shared.directory)
    }
    private func loadStrips() {
        if let d = UserDefaults.standard.data(forKey: "booth_strips_v1"),
           let s = try? JSONDecoder().decode([PhotoStrip].self, from: d) { strips = s }
    }

    private func mergeFromCloud() {
        CloudSync.shared.pull(localImageDir: ImageStore.shared.directory) { [weak self] cloudStrips in
            guard let self else { return }
            let localIDs = Set(self.strips.map(\.id))
            let additions = cloudStrips.filter { !localIDs.contains($0.id) }
            guard !additions.isEmpty else { return }
            self.strips.append(contentsOf: additions)
            self.strips.sort { $0.date > $1.date }
            self.saveStrips()
        }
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
            UIColor(strip.theme.background).setFill()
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
            UIColor(strip.theme.accent).setFill()
            UIBezierPath(roundedRect: footerRect, cornerRadius: 6).fill()

            // Footer text
            let title = strip.theme.title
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
            let dateStr: String
            if let cap = strip.caption, !cap.isEmpty {
                dateStr = cap.uppercased()
            } else {
                dateStr = strip.date.formatted(date: .abbreviated, time: .omitted)
            }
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

            // Stickers
            for sticker in strip.stickerList {
                let fontSize = CGFloat(sticker.scale) * stripW
                let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize)]
                let str = sticker.symbol as NSString
                let textSize = str.size(withAttributes: attr)
                c.saveGState()
                c.translateBy(x: CGFloat(sticker.x) * stripW, y: CGFloat(sticker.y) * totalH)
                c.rotate(by: CGFloat(sticker.rotation))
                str.draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2),
                         withAttributes: attr)
                c.restoreGState()
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Animated GIF Renderer
// ─────────────────────────────────────────────────────────────────
struct GIFRenderer {
    let images: [UIImage]
    var frameDelay: Double = 0.5
    var maxSize: CGFloat = 640

    func render() -> URL? {
        guard !images.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoBooth-\(UUID().uuidString).gif")
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, images.count, nil
        ) else { return nil }

        let fileProps = [kCGImagePropertyGIFDictionary as String:
                            [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, fileProps)

        let frameProps = [kCGImagePropertyGIFDictionary as String:
                            [kCGImagePropertyGIFUnclampedDelayTime as String: frameDelay]] as CFDictionary
        for image in images {
            guard let cg = resized(image)?.cgImage else { continue }
            CGImageDestinationAddImage(dest, cg, frameProps)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return url
    }

    private func resized(_ image: UIImage) -> UIImage? {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSize else { return image }
        let scale = maxSize / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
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
                .overlay(alignment: .topTrailing) {
                    Button {
                        Haptics.shared.impact(.light)
                        vm.showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.boothBrown.opacity(0.6))
                            .padding(16)
                    }
                }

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
    @State private var focusPoint: CGPoint?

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
        .sheet(isPresented: $vm.showSettings) {
            BoothSettingsSheet()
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
            HStack(spacing: 8) {
                Button {
                    Haptics.shared.impact(.light)
                    vm.showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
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
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                guard !vm.isCapturing else { return }
                                vm.camera.focus(at: CGPoint(
                                    x: value.location.x / geo.size.width,
                                    y: value.location.y / geo.size.height))
                                focusPoint = value.location
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                                    if focusPoint == value.location { focusPoint = nil }
                                }
                            }
                    )

                // Focus reticle
                if let fp = focusPoint {
                    FocusReticle()
                        .position(fp)
                        .id("\(fp.x),\(fp.y)")
                }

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
    let images: [UIImage]
    @Environment(\.dismiss) var dismiss
    @State private var strip: PhotoStrip
    @State private var appeared = false
    @State private var showStickers = false

    init(strip: PhotoStrip, images: [UIImage]) {
        self.images = images
        _strip = State(initialValue: strip)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        // The photo strip
                        PhotoStripView(images: images, strip: strip)
                            .scaleEffect(appeared ? 1 : 0.85)
                            .opacity(appeared ? 1 : 0)
                            .padding(.horizontal, 40)

                        themePicker
                        captionField

                        // Action buttons
                        HStack(spacing: 12) {
                            // Retake
                            ActionButton(icon: "arrow.counterclockwise", label: "Retake", color: .boothBrown) {
                                Haptics.shared.impact(.medium)
                                dismiss()
                            }
                            // Save — strip image or the individual photos
                            Menu {
                                Button {
                                    vm.saveStripToPhotos(images: images, strip: strip)
                                } label: { Label("Save Strip", systemImage: "rectangle.portrait") }
                                Button {
                                    vm.savePhotosIndividually(images)
                                } label: { Label("Save Photos", systemImage: "photo.on.rectangle") }
                                Button {
                                    vm.saveGIF(images: images)
                                } label: { Label("Save GIF", systemImage: "play.rectangle") }
                            } label: {
                                ActionButtonLabel(icon: "square.and.arrow.down", label: "Save", color: .boothRed)
                            }
                            // Print
                            ActionButton(icon: "printer", label: "Print", color: .boothBrown) {
                                printStrip()
                            }
                            // Share
                            Menu {
                                Button {
                                    shareStrip()
                                } label: { Label("Share Strip", systemImage: "rectangle.portrait") }
                                Button {
                                    shareGIF()
                                } label: { Label("Share GIF", systemImage: "play.rectangle") }
                            } label: {
                                ActionButtonLabel(icon: "square.and.arrow.up", label: "Share", color: .boothBrown)
                            }
                        }
                        .padding(.horizontal, 32)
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.shared.impact(.light)
                        showStickers = true
                    } label: {
                        Label("Props", systemImage: "face.smiling")
                    }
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
        .onChange(of: strip) { _, newValue in
            vm.updateStrip(newValue)
        }
        .sheet(isPresented: $showStickers) {
            StickerEditorSheet(strip: $strip, images: images)
        }
    }

    // MARK: Theme picker
    private var themePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THEME")
                .font(.system(size: 10, weight: .bold))
                .tracking(3)
                .foregroundColor(.boothBrown.opacity(0.5))
                .padding(.horizontal, 40)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(StripTheme.allCases) { t in
                        Button {
                            Haptics.shared.selection()
                            strip.themeName = t.rawValue
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(t.background)
                                        .frame(width: 46, height: 46)
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(t.accent)
                                        .frame(width: 32, height: 13)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(strip.theme == t ? t.accent : Color.boothBrown.opacity(0.15),
                                                lineWidth: strip.theme == t ? 2.5 : 1)
                                )
                                Text(t.rawValue)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(strip.theme == t ? .boothInk : .boothBrown.opacity(0.5))
                            }
                        }
                    }
                }
                .padding(.horizontal, 40)
            }
        }
    }

    // MARK: Caption field
    private var captionField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CAPTION")
                .font(.system(size: 10, weight: .bold))
                .tracking(3)
                .foregroundColor(.boothBrown.opacity(0.5))
            TextField("Add a caption…", text: Binding(
                get: { strip.caption ?? "" },
                set: { strip.caption = $0.isEmpty ? nil : $0 }
            ))
            .font(.system(size: 15))
            .foregroundColor(.boothInk)
            .padding(12)
            .background(Color.boothPaper)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.boothBrown.opacity(0.15), lineWidth: 1))
        }
        .padding(.horizontal, 40)
    }

    private func presentShare(items: [Any]) {
        let av = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root  = scene.windows.first?.rootViewController {
            var presenter = root
            while let p = presenter.presentedViewController { presenter = p }
            av.popoverPresentationController?.sourceView = presenter.view
            presenter.present(av, animated: true)
        }
        Haptics.shared.impact(.medium)
    }

    func shareStrip() {
        guard let img = StripRenderer(images: images, strip: strip).render() else { return }
        presentShare(items: [img])
    }

    func shareGIF() {
        guard let url = GIFRenderer(images: images).render() else { return }
        presentShare(items: [url])
    }

    func printStrip() {
        guard let img = StripRenderer(images: images, strip: strip).render() else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .photo
        info.jobName = "Photo Booth Strip"
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = img
        Haptics.shared.impact(.medium)
        controller.present(animated: true, completionHandler: nil)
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
            StripHeader(theme: strip.theme)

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
            StripFooter(theme: strip.theme, date: strip.date, caption: strip.caption)
        }
        .background(strip.theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .boothInk.opacity(0.25), radius: 24, x: 0, y: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.boothBrown.opacity(0.12), lineWidth: 1)
        )
        .overlay(
            GeometryReader { geo in
                ForEach(strip.stickerList) { s in
                    Text(s.symbol)
                        .font(.system(size: CGFloat(s.scale) * geo.size.width))
                        .rotationEffect(.radians(s.rotation))
                        .position(x: CGFloat(s.x) * geo.size.width,
                                  y: CGFloat(s.y) * geo.size.height)
                }
            }
            .allowsHitTesting(false)
        )
    }
}

struct StripHeader: View {
    let theme: StripTheme
    var body: some View {
        ZStack {
            theme.accent
            HStack {
                // Film perforations
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(theme.accentDeep)
                        .frame(width: 14, height: 9)
                }
                Spacer()
                Text(theme.title)
                    .font(.custom("Georgia-Bold", size: 13))
                    .tracking(4)
                    .foregroundColor(theme.barText)
                Spacer()
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(theme.accentDeep)
                        .frame(width: 14, height: 9)
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 36)
    }
}

struct StripFooter: View {
    let theme: StripTheme
    let date: Date
    var caption: String? = nil

    private var footerText: String {
        if let caption, !caption.isEmpty { return caption.uppercased() }
        return date.formatted(date: .abbreviated, time: .omitted).uppercased()
    }

    var body: some View {
        ZStack {
            theme.accent
            HStack {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(theme.accentDeep)
                        .frame(width: 14, height: 9)
                }
                Spacer()
                Text(footerText)
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.5)
                    .foregroundColor(theme.barText.opacity(0.8))
                    .lineLimit(1)
                Spacer()
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(theme.accentDeep)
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
struct ActionButtonLabel: View {
    let icon: String
    let label: String
    let color: Color

    var body: some View {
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

struct ActionButton: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionButtonLabel(icon: icon, label: label, color: color)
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
    @State private var favoritesOnly = false

    var displayedStrips: [PhotoStrip] {
        favoritesOnly ? vm.strips.filter(\.isFavorite) : vm.strips
    }

    var columns: [GridItem] {
        hSC == .regular
            ? [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                if displayedStrips.isEmpty {
                    galleryEmpty
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(displayedStrips) { strip in
                                GalleryCard(strip: strip)
                                    .onTapGesture {
                                        Haptics.shared.impact(.light)
                                        selectedStrip = strip
                                    }
                                    .contextMenu {
                                        Button {
                                            vm.toggleFavorite(strip)
                                        } label: {
                                            Label(strip.isFavorite ? "Unfavorite" : "Favorite",
                                                  systemImage: strip.isFavorite ? "heart.slash" : "heart")
                                        }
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
                    Button {
                        Haptics.shared.selection()
                        favoritesOnly.toggle()
                    } label: {
                        Image(systemName: favoritesOnly ? "heart.fill" : "heart")
                            .foregroundColor(.boothRed)
                    }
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
            Image(systemName: favoritesOnly ? "heart" : "film")
                .font(.system(size: 52, weight: .thin))
                .foregroundColor(.boothBrown.opacity(0.3))
            Text(favoritesOnly ? "No Favorites Yet" : "No Strips Yet")
                .font(.custom("Georgia-Bold", size: 22))
                .foregroundColor(.boothBrown.opacity(0.5))
            Text(favoritesOnly
                 ? "Mark strips as favorites\nto find them here."
                 : "Take your first photo booth session\nto see strips here.")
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
                strip.theme.accent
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
                strip.theme.accent
                Text(strip.date.formatted(date: .numeric, time: .omitted))
                    .font(.system(size: 7, weight: .bold))
                    .tracking(1)
                    .foregroundColor(.white.opacity(0.8))
            }.frame(height: 16)
        }
        .background(strip.theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .boothInk.opacity(0.18), radius: 10, x: 0, y: 5)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.boothBrown.opacity(0.1), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if strip.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .padding(5)
                    .background(Color.boothRed)
                    .clipShape(Circle())
                    .padding(6)
            }
        }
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
// MARK: - Sticker Editor
// ─────────────────────────────────────────────────────────────────
struct StickerEditorSheet: View {
    @Binding var strip: PhotoStrip
    let images: [UIImage]
    @Environment(\.dismiss) private var dismiss
    @State private var backdrop: UIImage?
    @State private var stickers: [Sticker]

    private let props = ["🎩","👓","🕶️","👑","🥸","💋","⭐️","🌟","❤️","🎀","🔥","✨","🎉","😎","🦄","🌈"]

    init(strip: Binding<PhotoStrip>, images: [UIImage]) {
        _strip = strip
        self.images = images
        _stickers = State(initialValue: strip.wrappedValue.stickerList)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothInk.ignoresSafeArea()
                VStack(spacing: 0) {
                    GeometryReader { outer in
                        canvas(in: outer.size)
                    }
                    propPalette
                }
            }
            .navigationTitle("Add Props")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        strip.stickerList = stickers
                        dismiss()
                    }
                    .foregroundColor(.boothGold).fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") {
                        stickers.removeAll()
                        Haptics.shared.impact(.rigid)
                    }
                    .foregroundColor(.boothGold.opacity(stickers.isEmpty ? 0.3 : 1))
                    .disabled(stickers.isEmpty)
                }
            }
        }
        .onAppear(perform: renderBackdrop)
    }

    private func canvas(in available: CGSize) -> some View {
        let aspect = backdrop.map { $0.size.width / max($0.size.height, 1) } ?? 0.5
        let w = min(available.width - 32, max(available.height - 32, 1) * aspect)
        let h = w / aspect
        return ZStack {
            if let backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            ForEach($stickers) { $sticker in
                EditableSticker(sticker: $sticker, canvas: CGSize(width: w, height: h))
            }
        }
        .frame(width: w, height: h)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var propPalette: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(props, id: \.self) { p in
                    Button {
                        Haptics.shared.selection()
                        stickers.append(Sticker(symbol: p))
                    } label: {
                        Text(p)
                            .font(.system(size: 34))
                            .frame(width: 52, height: 52)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Color.boothInk)
    }

    private func renderBackdrop() {
        var bare = strip
        bare.stickers = nil
        backdrop = StripRenderer(images: images, strip: bare).render()
    }
}

struct EditableSticker: View {
    @Binding var sticker: Sticker
    let canvas: CGSize
    @GestureState private var dragOffset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var twist: Angle = .zero

    var body: some View {
        Text(sticker.symbol)
            .font(.system(size: CGFloat(sticker.scale) * canvas.width))
            .scaleEffect(pinch)
            .rotationEffect(.radians(sticker.rotation + twist.radians))
            .position(x: CGFloat(sticker.x) * canvas.width + dragOffset.width,
                      y: CGFloat(sticker.y) * canvas.height + dragOffset.height)
            .gesture(
                DragGesture()
                    .updating($dragOffset) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        sticker.x += Double(value.translation.width / canvas.width)
                        sticker.y += Double(value.translation.height / canvas.height)
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in sticker.scale *= Double(value.magnification) }
            )
            .simultaneousGesture(
                RotateGesture()
                    .updating($twist) { value, state, _ in state = value.rotation }
                    .onEnded { value in sticker.rotation += value.rotation.radians }
            )
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Settings Sheet
// ─────────────────────────────────────────────────────────────────
struct BoothSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BoothDefaults.countdown) private var countdown = BoothDefaults.defaultCountdown
    @AppStorage(BoothDefaults.shotGap)   private var shotGap   = BoothDefaults.defaultShotGap
    @AppStorage(BoothDefaults.flashMode) private var flash     = BoothFlashMode.off

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        countdownCard
                        pacingCard
                        flashCard
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.boothRed)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var countdownCard: some View {
        settingCard(title: "COUNTDOWN", icon: "timer") {
            Picker("Countdown", selection: $countdown) {
                Text("3s").tag(3)
                Text("5s").tag(5)
                Text("10s").tag(10)
            }
            .pickerStyle(.segmented)
        }
    }

    private var pacingCard: some View {
        settingCard(title: "PACING", icon: "metronome") {
            VStack(alignment: .leading, spacing: 8) {
                Slider(value: $shotGap, in: 0.3...2.5, step: 0.1)
                    .tint(.boothRed)
                Text(String(format: "%.1fs between shots", shotGap))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.boothBrown.opacity(0.6))
            }
        }
    }

    private var flashCard: some View {
        settingCard(title: "FLASH", icon: "bolt.fill") {
            Picker("Flash", selection: $flash) {
                ForEach(BoothFlashMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func settingCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.boothRed)
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(2.5)
                    .foregroundColor(.boothBrown.opacity(0.6))
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.boothPaper)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.boothBrown.opacity(0.12), lineWidth: 1)
        )
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Focus Reticle
// ─────────────────────────────────────────────────────────────────
struct FocusReticle: View {
    @State private var scale: CGFloat = 1.4
    @State private var opacity: Double = 0

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .stroke(Color.boothGold, lineWidth: 1.5)
            .frame(width: 72, height: 72)
            .scaleEffect(scale)
            .opacity(opacity)
            .onAppear {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    scale = 1.0; opacity = 1
                }
                withAnimation(.easeOut(duration: 0.4).delay(0.65)) {
                    opacity = 0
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
