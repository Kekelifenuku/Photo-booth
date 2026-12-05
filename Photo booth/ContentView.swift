// PhotoBoothApp.swift
// Photo Booth for iOS 17.6+ / iPadOS 17.6+
// Add to Info.plist:
//   NSCameraUsageDescription
//   NSPhotoLibraryAddUsageDescription

import SwiftUI
import AVFoundation
import CoreMedia
import Photos
import PhotosUI
import ImageIO
import UniformTypeIdentifiers
import CoreImage
import CoreImage.CIFilterBuiltins
import Combine
import MessageUI
import StoreKit
import UIKit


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
// MARK: - Photo Filter
// ─────────────────────────────────────────────────────────────────
enum PhotoFilter: String, CaseIterable, Identifiable, Sendable {
    case natural  = "Natural"
    case chrome   = "Chrome"
    case noir     = "Noir"
    case sepia    = "Sepia"
    case vivid    = "Vivid"
    case fade     = "Fade"
    case warm     = "Warm"

    var id: String { rawValue }
    var requiresPremium: Bool { self != .natural }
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

    nonisolated func ciOutput(for image: CIImage) -> CIImage {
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

    nonisolated func apply(to image: CIImage, context: CIContext) -> UIImage? {
        let output = ciOutput(for: image).cropped(to: image.extent)
        let maxDimension = max(output.extent.width, output.extent.height)
        guard maxDimension.isFinite, maxDimension > 0 else { return nil }
        let scale = min(1, CGFloat(2048) / maxDimension)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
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
    static let posePrompts = "booth_pose_prompts_enabled"
    static let cloudSyncEnabled = "booth_cloud_sync_enabled"
    static let cloudSyncWarning = "booth_cloud_sync_warning"

    static let defaultCountdown = 3
    static let defaultShotGap   = 0.6
}

enum BoothPosePrompt {
    static let all: [LocalizedStringResource] = [
        "Make your best album cover face",
        "Turn toward your neighbor",
        "Strike a red carpet pose",
        "Give the camera a big laugh",
        "Show off a peace sign",
        "Look over your shoulder",
        "Make a silly face together",
        "Pose like it is a magazine cover"
    ]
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
    var requiresPremium: Bool { self != .classic }

    var background: Color {
        switch self {
        case .classic:  return Color(hex: "F5F0E8")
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
        case .classic:  return Color(hex: "96383B")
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
        case .classic:  return Color(hex: "692629")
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
    var albumName: String?
    var trashedAt: Date?
    var permanentlyDeletedAt: Date?
    var updatedAt: Date?
    var frameFilterNames: [String]?

    var filter: PhotoFilter { PhotoFilter(rawValue: filterName) ?? .natural }
    var filterDisplayName: String {
        let names = Set(frameFilterList)
        return names.count > 1 ? "Mixed" : (names.first ?? filterName)
    }
    var frameFilterList: [String] {
        imageFilenames.indices.map { index in
            frameFilterNames.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? filterName
        }
    }
    func filter(at index: Int) -> PhotoFilter {
        guard frameFilterList.indices.contains(index) else { return filter }
        return PhotoFilter(rawValue: frameFilterList[index]) ?? filter
    }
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
    var isTrashed: Bool { trashedAt != nil }
    var isPermanentlyDeleted: Bool { permanentlyDeletedAt != nil }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Image Store
// ─────────────────────────────────────────────────────────────────
// Immutable storage location and UUID filenames make file operations safe across queues.
nonisolated final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()
    private let fm = FileManager.default
    private let dir: URL
    private init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("BoothStrips", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    var directory: URL { dir }

    nonisolated static func isValidImageFilename(_ name: String) -> Bool {
        let path = name as NSString
        guard path.lastPathComponent == name,
              path.pathExtension.lowercased() == "jpg" else { return false }
        return UUID(uuidString: path.deletingPathExtension) != nil
    }

    func save(_ image: UIImage) -> String? {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.jpegData(compressionQuality: 0.92),
              (try? data.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        return name
    }
    func load(_ name: String) -> UIImage? {
        loadThumbnail(name, maxPixelSize: 2048)
    }
    func loadThumbnail(_ name: String, maxPixelSize: Int) -> UIImage? {
        guard Self.isValidImageFilename(name) else { return nil }
        let url = dir.appendingPathComponent(name)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
    func delete(_ name: String) {
        guard Self.isValidImageFilename(name) else { return }
        try? fm.removeItem(at: dir.appendingPathComponent(name))
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - iCloud Sync
// ─────────────────────────────────────────────────────────────────
/// Timestamp-based iCloud sync for strip metadata, album names, and image files.
/// Local files remain available when iCloud is unavailable or a transfer fails.
final class CloudSync {
    static let shared = CloudSync()

    private let kvStore = NSUbiquitousKeyValueStore.default
    private let stripsKey = "booth_strips_cloud_v1"
    private let albumsKey = "booth_albums_cloud_v1"
    private let fm = FileManager.default
    private let syncQueue = DispatchQueue(label: "booth.icloud.sync", qos: .utility)
    private let maximumMetadataBytes = 900 * 1024
    private var observerToken: NSObjectProtocol?
    private var changeHandler: (() -> Void)?

    var isAvailable: Bool {
        fm.ubiquityIdentityToken != nil && fm.url(forUbiquityContainerIdentifier: nil) != nil
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: BoothDefaults.cloudSyncEnabled) }

    func configure(onChange: @escaping () -> Void) {
        changeHandler = onChange
        if isEnabled { setEnabled(true) }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            installObserver()
            syncQueue.async { [weak self] in
                guard let self, self.isEnabled else { return }
                self.kvStore.synchronize()
                DispatchQueue.main.async { self.changeHandler?() }
            }
        } else {
            removeObserver()
        }
    }

    private func installObserver() {
        guard observerToken == nil else { return }
        observerToken = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kvStore, queue: .main
        ) { [weak self] _ in
            guard let self, self.isEnabled else { return }
            self.changeHandler?()
        }
    }

    private func removeObserver() {
        if let observerToken {
            NotificationCenter.default.removeObserver(observerToken)
            self.observerToken = nil
        }
    }

    deinit {
        if let observerToken { NotificationCenter.default.removeObserver(observerToken) }
    }

    private func cloudImageDir() -> URL? {
        guard let base = fm.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let dir = base.appendingPathComponent("Documents/BoothStrips", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Mirror the strip index + image files up to iCloud (best effort).
    func push(strips: [PhotoStrip], localImageDir: URL) {
        guard isEnabled, isAvailable,
              let data = try? JSONEncoder().encode(strips) else { return }
        syncQueue.async {
            guard self.isEnabled,
                  self.isWithinMetadataLimit(data, replacing: self.stripsKey),
                  let cloudDir = self.cloudImageDir() else { return }
            for strip in strips {
                guard self.isEnabled else { return }
                for name in strip.imageFilenames {
                    guard self.isEnabled else { return }
                    guard ImageStore.isValidImageFilename(name) else { continue }
                    let dst = cloudDir.appendingPathComponent(name)
                    if strip.isPermanentlyDeleted {
                        try? self.fm.removeItem(at: dst)
                        continue
                    }
                    guard !self.fm.fileExists(atPath: dst.path) else { continue }
                    let src = localImageDir.appendingPathComponent(name)
                    if self.fm.fileExists(atPath: src.path) {
                        try? self.fm.copyItem(at: src, to: dst)
                    }
                }
            }
            guard self.isEnabled else { return }
            self.kvStore.set(data, forKey: self.stripsKey)
            self.clearWarning()
        }
    }

    func pushAlbums(_ albums: [String], updatedAt: Date) {
        guard isEnabled, isAvailable,
              let data = try? JSONEncoder().encode(CloudAlbumState(names: albums, updatedAt: updatedAt)) else { return }
        syncQueue.async {
            guard self.isEnabled, self.isWithinMetadataLimit(data, replacing: self.albumsKey) else { return }
            self.kvStore.set(data, forKey: self.albumsKey)
            self.clearWarning()
        }
    }

    func pullAlbums(completion: @escaping ([String], Date?) -> Void) {
        guard isEnabled, isAvailable else {
            DispatchQueue.main.async { completion([], nil) }
            return
        }
        syncQueue.async {
            guard self.isEnabled,
                  let data = self.kvStore.data(forKey: self.albumsKey),
                  let state = try? JSONDecoder().decode(CloudAlbumState.self, from: data) else {
                DispatchQueue.main.async { completion([], nil) }
                return
            }
            DispatchQueue.main.async {
                guard self.isEnabled else { completion([], nil); return }
                completion(state.names, state.updatedAt)
            }
        }
    }

    /// Fetch the iCloud strip index, pulling missing image files down to the
    /// local store. Delivers the cloud strips on the main queue.
    func pull(localStrips: [PhotoStrip], localImageDir: URL, completion: @escaping ([PhotoStrip]) -> Void) {
        guard isEnabled, isAvailable else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        syncQueue.async {
            guard self.isEnabled else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            guard let data = self.kvStore.data(forKey: self.stripsKey),
                  let decodedStrips = try? JSONDecoder().decode([PhotoStrip].self, from: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let cloudStrips = decodedStrips.map { strip -> PhotoStrip in
                var safeStrip = strip
                safeStrip.imageFilenames = strip.imageFilenames.filter(ImageStore.isValidImageFilename)
                if strip.isPermanentlyDeleted {
                    return PhotoStrip(
                        id: strip.id,
                        date: strip.date,
                        imageFilenames: safeStrip.imageFilenames,
                        permanentlyDeletedAt: strip.permanentlyDeletedAt,
                        updatedAt: strip.updatedAt
                    )
                }
                return safeStrip
            }
            var localByID: [UUID: PhotoStrip] = [:]
            for strip in localStrips { localByID[strip.id] = strip }
            if let cloudDir = self.cloudImageDir() {
                for strip in cloudStrips {
                    guard self.isEnabled else { break }
                    let cloudRevision = strip.updatedAt ?? strip.date
                    if let localStrip = localByID[strip.id],
                       (localStrip.updatedAt ?? localStrip.date) >= cloudRevision { continue }
                    if strip.isPermanentlyDeleted { continue }
                    for name in strip.imageFilenames {
                        guard self.isEnabled else { break }
                        let dst = localImageDir.appendingPathComponent(name)
                        guard !self.fm.fileExists(atPath: dst.path) else { continue }
                        let src = cloudDir.appendingPathComponent(name)
                        if !self.fm.fileExists(atPath: src.path) {
                            try? self.fm.startDownloadingUbiquitousItem(at: src)
                        }
                        self.copyDownloadedFile(from: src, to: dst)
                    }
                }
            }
            DispatchQueue.main.async {
                completion(self.isEnabled ? cloudStrips : [])
            }
        }
    }

    func deleteRemoteImage(_ name: String) {
        guard isEnabled, ImageStore.isValidImageFilename(name) else { return }
        syncQueue.async {
            guard self.isEnabled, let cloudDir = self.cloudImageDir() else { return }
            try? self.fm.removeItem(at: cloudDir.appendingPathComponent(name))
        }
    }

    private func isWithinMetadataLimit(_ data: Data, replacing key: String) -> Bool {
        let otherKey = key == stripsKey ? albumsKey : stripsKey
        let total = data.count + (kvStore.data(forKey: otherKey)?.count ?? 0)
        guard data.count <= maximumMetadataBytes, total <= maximumMetadataBytes else {
            UserDefaults.standard.set(
                "iCloud sync is paused because your strip details exceed iCloud’s 1 MB preference limit. Your originals remain on this device.",
                forKey: BoothDefaults.cloudSyncWarning
            )
            return false
        }
        return true
    }

    private func clearWarning() {
        UserDefaults.standard.removeObject(forKey: BoothDefaults.cloudSyncWarning)
    }

    private func copyDownloadedFile(from source: URL, to destination: URL) {
        guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: destination.path) else { return }
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        let initialValues = try? source.resourceValues(forKeys: keys)
        if initialValues?.isUbiquitousItem != true {
            try? fm.copyItem(at: source, to: destination)
            return
        }

        if initialValues?.ubiquitousItemDownloadingStatus != .current {
            try? fm.startDownloadingUbiquitousItem(at: source)
        }
        let deadline = Date().addingTimeInterval(18)
        var isReady = false
        while Date() < deadline {
            let status = try? source.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                .ubiquitousItemDownloadingStatus
            if status == .current {
                isReady = true
                break
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        guard isReady else { return }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
            try? self.fm.copyItem(at: coordinatedURL, to: destination)
        }
    }
}

private nonisolated struct CloudAlbumState: Codable, Sendable {
    var names: [String]
    var updatedAt: Date
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Camera Manager (AVFoundation)
// ─────────────────────────────────────────────────────────────────
nonisolated final class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    @MainActor @Published var isReady = false
    @MainActor @Published var isFrontCamera = true
    @MainActor @Published var permissionDenied = false
    @MainActor @Published var cameraUnavailable = false
    @MainActor @Published var isSwitchingCamera = false
    @MainActor @Published var zoomFactor: CGFloat = 1
    @MainActor @Published var maxZoomFactor: CGFloat = 1

    @MainActor
    var zoomPresetValues: [CGFloat] {
        [1, 1.5, 2, 3, 4, 6, 8].filter { $0 <= maxZoomFactor }
    }

    let session = AVCaptureSession()
    private let output      = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "booth.camera.session", qos: .userInitiated)
    private let videoQueue  = DispatchQueue(label: "booth.camera.video", qos: .userInitiated)
    private let ciContext = CIContext()
    private struct PendingCapture {
        let id: UUID
        let filter: PhotoFilter
        let shouldMirror: Bool
        let completion: (UIImage?) -> Void
    }
    private let captureLock = NSLock()
    private var pendingCapture: PendingCapture?
    private var currentInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var hasCameraAndPhotoOutput = false
    private var shouldRunSession = false
    private var frontCameraValue = true
    private var rotationAngle: CGFloat = 90
    private var lastPreviewTimestamp: TimeInterval = 0
    @MainActor private var permissionRequestInFlight = false

    // Live filtered preview
    private var previewFilter: PhotoFilter = .natural // Read and written on videoQueue.
    @MainActor weak var previewView: UIView?

    @MainActor
    override init() {
        super.init()
        checkPermission()
    }

    @MainActor
    func checkPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permissionDenied = false
            configureSession()
        case .notDetermined:
            guard !permissionRequestInFlight else { return }
            permissionRequestInFlight = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.permissionRequestInFlight = false
                    self.permissionDenied = !granted
                    if granted { self.configureSession() }
                    else { self.setSessionActive(false) }
                }
            }
        default:
            permissionDenied = true
            setSessionActive(false)
        }
    }

    private func configureSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard !self.isConfigured else {
                self.applySessionState()
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = self.session.canSetSessionPreset(.photo) ? .photo : .high
            var hasInput = self.addInput(front: self.frontCameraValue)
            if !hasInput {
                hasInput = self.addInput(front: !self.frontCameraValue)
                if hasInput { self.frontCameraValue.toggle() }
            }

            let hasPhotoOutput = self.session.canAddOutput(self.output)
            if hasPhotoOutput { self.session.addOutput(self.output) }
            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
            let hasVideoOutput = self.session.canAddOutput(self.videoOutput)
            if hasVideoOutput { self.session.addOutput(self.videoOutput) }
            self.session.commitConfiguration()

            self.isConfigured = true
            self.hasCameraAndPhotoOutput = hasInput && hasPhotoOutput && hasVideoOutput
            self.configureConnections()
            if hasInput { self.resetZoomForCurrentCamera() }
            let activeFrontCamera = self.frontCameraValue
            DispatchQueue.main.async { [weak self] in
                self?.isFrontCamera = activeFrontCamera
            }
            self.applySessionState()
        }
    }

    func setSessionActive(_ active: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldRunSession = active
            self.applySessionState()
        }
    }

    func setPreviewFilter(_ filter: PhotoFilter) {
        videoQueue.async { [weak self] in self?.previewFilter = filter }
    }

    @MainActor
    func setZoomFactor(_ requestedFactor: CGFloat) {
        let targetFactor = min(max(requestedFactor, 1), maxZoomFactor)
        guard abs(targetFactor - zoomFactor) > 0.01 else { return }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentInput?.device else { return }
            let supportedMaximum = min(device.activeFormat.videoMaxZoomFactor, 8)
            let factor = min(max(targetFactor, 1), supportedMaximum)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = factor
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = factor }
            } catch { }
        }
    }

    private func resetZoomForCurrentCamera() {
        guard let device = currentInput?.device else { return }
        let maximum = max(1, min(device.activeFormat.videoMaxZoomFactor, 8))
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = 1
            device.unlockForConfiguration()
        } catch { }
        DispatchQueue.main.async { [weak self] in
            self?.zoomFactor = 1
            self?.maxZoomFactor = maximum
        }
    }

    func setVideoRotationAngle(_ angle: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.rotationAngle = angle
            self.configureConnections()
        }
    }

    private func applySessionState() {
        if shouldRunSession && hasCameraAndPhotoOutput {
            if !session.isRunning { session.startRunning() }
        } else if session.isRunning {
            session.stopRunning()
        }

        let ready = shouldRunSession && hasCameraAndPhotoOutput && session.isRunning
        let unavailable = isConfigured && !hasCameraAndPhotoOutput
        DispatchQueue.main.async { [weak self] in
            self?.isReady = ready
            self?.cameraUnavailable = unavailable
            if !ready { self?.previewView?.layer.contents = nil }
        }
    }

    private func configureConnections() {
        configureVideoConnection()
        configurePhotoConnection()
    }

    private func configureVideoConnection() {
        guard let conn = videoOutput.connection(with: .video) else { return }
        if conn.isVideoRotationAngleSupported(rotationAngle) {
            conn.videoRotationAngle = rotationAngle
        }
        if conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = frontCameraValue
        }
    }

    private func configurePhotoConnection() {
        guard let conn = output.connection(with: .video) else { return }
        if conn.isVideoRotationAngleSupported(rotationAngle) {
            conn.videoRotationAngle = rotationAngle
        }
        if conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = false
        }
    }

    @discardableResult
    private func addInput(front: Bool) -> Bool {
        let pos: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return false }
        session.addInput(input)
        currentInput = input
        return true
    }

    @MainActor
    func flipCamera() {
        guard !isSwitchingCamera, isReady else { return }
        let targetFront = !isFrontCamera
        isSwitchingCamera = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.isConfigured,
                  let device = AVCaptureDevice.default(
                    .builtInWideAngleCamera,
                    for: .video,
                    position: targetFront ? .front : .back
                  ),
                  let newInput = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async { self.isSwitchingCamera = false }
                return
            }

            self.session.beginConfiguration()
            let oldInput = self.currentInput
            if let oldInput { self.session.removeInput(oldInput) }
            let switched = self.session.canAddInput(newInput)
            if switched {
                self.session.addInput(newInput)
                self.currentInput = newInput
                self.frontCameraValue = targetFront
            } else if let oldInput, self.session.canAddInput(oldInput) {
                self.session.addInput(oldInput)
                self.currentInput = oldInput
            }
            self.session.commitConfiguration()

            if switched {
                self.configureConnections()
                self.resetZoomForCurrentCamera()
            }
            DispatchQueue.main.async {
                if switched { self.isFrontCamera = targetFront }
                self.isSwitchingCamera = false
            }
        }
        Haptics.shared.impact(.light)
    }

    func updateRotation(for orientation: UIInterfaceOrientation) {
        let angle: CGFloat
        switch orientation {
        case .portrait: angle = 90
        case .portraitUpsideDown: angle = 270
        case .landscapeLeft: angle = 180
        case .landscapeRight: angle = 0
        default: return
        }
        setVideoRotationAngle(angle)
    }

    func focus(at viewPoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentInput?.device else { return }
            // The custom preview is rotated in the capture connection, so rotate
            // the tap back into the device's normalized point-of-interest space.
            var visiblePoint = viewPoint
            if self.frontCameraValue { visiblePoint.x = 1 - visiblePoint.x }
            let point: CGPoint
            switch self.rotationAngle {
            case 45..<135: point = CGPoint(x: visiblePoint.y, y: 1 - visiblePoint.x)
            case 135..<225: point = CGPoint(x: 1 - visiblePoint.x, y: 1 - visiblePoint.y)
            case 225..<315: point = CGPoint(x: 1 - visiblePoint.y, y: visiblePoint.x)
            default: point = visiblePoint
            }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
            } catch { }
            DispatchQueue.main.async { Haptics.shared.selection() }
        }
    }

    @MainActor
    func capture(filter: PhotoFilter,
                 flash: AVCaptureDevice.FlashMode = .off,
                 completion: @escaping (UIImage?) -> Void) {
        guard isReady else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        captureLock.lock()
        guard pendingCapture == nil else {
            captureLock.unlock()
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let captureID = UUID()
        pendingCapture = PendingCapture(id: captureID, filter: filter, shouldMirror: isFrontCamera, completion: completion)
        captureLock.unlock()

        let requestedFlashRawValue = flash.rawValue
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.shouldRunSession, self.session.isRunning, self.hasCameraAndPhotoOutput else {
                self.captureLock.lock()
                let pending = self.pendingCapture?.id == captureID ? self.pendingCapture : nil
                if pending != nil { self.pendingCapture = nil }
                self.captureLock.unlock()
                DispatchQueue.main.async { pending?.completion(nil) }
                return
            }
            let requestedFlash = AVCaptureDevice.FlashMode(rawValue: requestedFlashRawValue) ?? .off
            let settings = AVCapturePhotoSettings()
            settings.flashMode = self.output.supportedFlashModes.contains(requestedFlash) ? requestedFlash : .off
            self.output.capturePhoto(with: settings, delegate: self)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self else { return }
            self.captureLock.lock()
            let timedOutCapture = self.pendingCapture?.id == captureID ? self.pendingCapture : nil
            if timedOutCapture != nil { self.pendingCapture = nil }
            self.captureLock.unlock()
            timedOutCapture?.completion(nil)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        captureLock.lock()
        let pending = pendingCapture
        pendingCapture = nil
        captureLock.unlock()
        guard let pending else { return }

        let result: UIImage?
        if error == nil,
           let data = photo.fileDataRepresentation(),
           let source = CIImage(data: data, options: [.applyOrientationProperty: true]) {
            let oriented = pending.shouldMirror ? source.oriented(.upMirrored) : source
            if let filtered = pending.filter.apply(to: oriented, context: ciContext) {
                result = filtered
            } else if let cgImage = ciContext.createCGImage(oriented, from: oriented.extent) {
                result = UIImage(cgImage: cgImage)
            } else {
                result = nil
            }
        } else {
            result = nil
        }
        // Deliver on the main queue regardless of success or failure.
        DispatchQueue.main.async { pending.completion(result) }
    }

    // MARK: Live preview frames
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        if timestamp.isFinite {
            guard timestamp - lastPreviewTimestamp >= 1.0 / 24.0 else { return }
            lastPreviewTimestamp = timestamp
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let base = CIImage(cvPixelBuffer: pixelBuffer)
        let maxDimension = max(base.extent.width, base.extent.height)
        guard maxDimension > 0 else { return }
        let scale = min(1, 720 / maxDimension)
        let previewBase = base.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let filter = previewFilter
        let previewImage = filter == .natural ? previewBase : filter.ciOutput(for: previewBase)
        guard let cgImage = ciContext.createCGImage(previewImage, from: previewImage.extent) else { return }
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

private struct CameraZoomPicker: View {
    @ObservedObject var manager: CameraManager
    var isDisabled = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(manager.zoomPresetValues, id: \.self) { factor in
                let isSelected = abs(manager.zoomFactor - factor) < 0.05
                Button {
                    Haptics.shared.selection()
                    manager.setZoomFactor(factor)
                } label: {
                    Text(label(for: factor))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.boothInkFixed : Color.boothOverlayText)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(isSelected ? Color.boothGold : Color.boothOverlay.opacity(0.82), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .accessibilityLabel("\(label(for: factor)) zoom")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(isDisabled ? 0.58 : 1)
    }

    private func label(for factor: CGFloat) -> String {
        factor == factor.rounded() ? "\(Int(factor))×" : String(format: "%.1f×", factor)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Booth ViewModel
// ─────────────────────────────────────────────────────────────────
@MainActor
final class BoothViewModel: ObservableObject {
    @Published var strips:          [PhotoStrip]  = []
    @Published var albums: [String] = []
    private var albumsUpdatedAt = Date.distantPast
    @Published var selectedFilter:  PhotoFilter   = .natural {
        didSet { camera.setPreviewFilter(selectedFilter) }
    }
    @Published var selectedLayout:  StripLayout   = .classic4
    @Published var isCapturing:     Bool          = false
    @Published var countdown:       Int?          = nil
    @Published var capturedPhotos:  [UIImage]     = []
    @Published var flashOpacity:    Double        = 0
    @Published var showStrip:       Bool          = false
    @Published var isSavingStrip:   Bool          = false
    @Published var captureError:    String?       = nil
    @Published var currentStrip:    PhotoStrip?   = nil
    @Published var showGallery:     Bool          = false
    @Published var showSettings:    Bool          = false
    @Published var selectedStrip:   PhotoStrip?   = nil
    @Published var stripImages:     [UIImage]     = []
    @Published var isRetakingFrame = false
    @Published var currentPosePrompt: LocalizedStringResource?
    @Published private(set) var successfulStripCreationCount = 0

    let camera = CameraManager()
    private var cameraCancellable: AnyCancellable?
    private var sequenceID = UUID()
    private var sequenceFilter: PhotoFilter = .natural
    private var sequenceLayout: StripLayout = .classic4
    private var sequenceFlash: BoothFlashMode = .off
    private var sequenceCountdown = BoothDefaults.defaultCountdown
    private var sequenceShotGap = BoothDefaults.defaultShotGap
    private var sequencePosePrompts: [LocalizedStringResource] = []

    var isBusy: Bool { isCapturing || isSavingStrip }

    init() {
        // Start each camera session in the unfiltered state.
        if let savedLayout = UserDefaults.standard.string(forKey: "booth_default_layout"),
           let layout = StripLayout(rawValue: savedLayout) {
            selectedLayout = layout
        }
        camera.setPreviewFilter(selectedFilter)
        loadStrips()
        loadAlbums()
        // Forward camera @Published changes into SwiftUI's update cycle
        cameraCancellable = camera.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
        // iCloud sync — no-op unless the account and container are available.
        CloudSync.shared.configure { [weak self] in self?.mergeFromCloud() }
        mergeFromCloud()
    }

    // ── Capture settings (persisted in UserDefaults) ──
    private var countdownStart: Int {
        guard UserDefaults.standard.object(forKey: BoothDefaults.countdown) != nil else {
            return BoothDefaults.defaultCountdown
        }
        let v = UserDefaults.standard.integer(forKey: BoothDefaults.countdown)
        return max(0, v)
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
        guard !isBusy, camera.isReady, !camera.isSwitchingCamera else { return }
        sequenceID = UUID()
        sequenceFilter = selectedFilter
        sequenceLayout = selectedLayout
        sequenceFlash = flashMode
        sequenceCountdown = countdownStart
        sequenceShotGap = shotGap
        sequencePosePrompts = UserDefaults.standard.bool(forKey: BoothDefaults.posePrompts)
            ? Array(BoothPosePrompt.all.shuffled().prefix(sequenceLayout.count))
            : []
        currentPosePrompt = nil
        captureError = nil
        isCapturing = true
        capturedPhotos = []
        Haptics.shared.impact(.heavy)
        shootNext(sequenceID: sequenceID)
    }

    func cancelSequence() {
        guard isCapturing else { return }
        sequenceID = UUID()
        isCapturing = false
        countdown = nil
        capturedPhotos = []
        flashOpacity = 0
        currentPosePrompt = nil
        Haptics.shared.notification(.warning)
    }

    private func shootNext(sequenceID: UUID) {
        guard self.sequenceID == sequenceID, isCapturing else { return }
        let total   = sequenceLayout.count
        let current = capturedPhotos.count
        guard current < total else { finishSequence(sequenceID: sequenceID); return }
        currentPosePrompt = sequencePosePrompts.indices.contains(current) ? sequencePosePrompts[current] : nil

        tick(from: sequenceCountdown, sequenceID: sequenceID) { [weak self] in
            guard let strongSelf = self,
                  strongSelf.sequenceID == sequenceID,
                  strongSelf.isCapturing else { return }
            guard strongSelf.camera.isReady else {
                strongSelf.failSequence("The camera stopped before the next photo. Please try again.", sequenceID: sequenceID)
                return
            }
            strongSelf.countdown = nil
            // Flash — use strongSelf to satisfy capture semantics inside withAnimation
            withAnimation(.easeOut(duration: 0.05)) { strongSelf.flashOpacity = 1 }
            withAnimation(.easeIn(duration: 0.35).delay(0.05)) { strongSelf.flashOpacity = 0 }
            Haptics.shared.notification(.success)

            // Capture
            strongSelf.camera.capture(filter: strongSelf.sequenceFilter,
                                      flash: strongSelf.sequenceFlash.avFlashMode) { [weak self] img in
                guard let strongSelf = self,
                      strongSelf.sequenceID == sequenceID,
                      strongSelf.isCapturing else { return }
                guard let img else {
                    strongSelf.failSequence("A photo couldn’t be captured. Your session was canceled; please try again.", sequenceID: sequenceID)
                    return
                }
                strongSelf.capturedPhotos.append(img)
                // Pause between shots
                DispatchQueue.main.asyncAfter(deadline: .now() + strongSelf.sequenceShotGap) {
                    guard strongSelf.sequenceID == sequenceID, strongSelf.isCapturing else { return }
                    strongSelf.shootNext(sequenceID: sequenceID)
                }
            }
        }
    }

    private func tick(from n: Int, sequenceID: UUID, completion: @escaping () -> Void) {
        guard self.sequenceID == sequenceID, isCapturing else { return }
        if n <= 0 { completion(); return }
        countdown = n
        Haptics.shared.impact(n == 1 ? .heavy : .medium)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.tick(from: n - 1, sequenceID: sequenceID, completion: completion)
        }
    }

    private func failSequence(_ message: String, sequenceID: UUID) {
        guard self.sequenceID == sequenceID else { return }
        isCapturing = false
        countdown = nil
        capturedPhotos = []
        flashOpacity = 0
        currentPosePrompt = nil
        captureError = message
        Haptics.shared.notification(.error)
    }

    private func finishSequence(sequenceID: UUID) {
        guard self.sequenceID == sequenceID, isCapturing else { return }
        isCapturing = false
        isSavingStrip = true
        countdown = nil
        currentPosePrompt = nil
        let photos = capturedPhotos
        let strip = PhotoStrip(
            filterName: sequenceFilter.rawValue,
            layoutName: sequenceLayout.rawValue
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var savedNames: [String] = []
            for image in photos {
                guard let name = ImageStore.shared.save(image) else {
                    savedNames.forEach { ImageStore.shared.delete($0) }
                    DispatchQueue.main.async {
                        guard let self, self.sequenceID == sequenceID else { return }
                        self.isSavingStrip = false
                        self.capturedPhotos = []
                        self.captureError = "Your photos couldn’t be saved on this device. Please try another session."
                        Haptics.shared.notification(.error)
                    }
                    return
                }
                savedNames.append(name)
            }

            DispatchQueue.main.async {
                guard let self, self.sequenceID == sequenceID else {
                    savedNames.forEach { ImageStore.shared.delete($0) }
                    return
                }
                var savedStrip = strip
                savedStrip.imageFilenames = savedNames
                savedStrip.updatedAt = Date()
                self.strips.insert(savedStrip, at: 0)
                self.currentStrip = savedStrip
                self.stripImages = photos
                self.isSavingStrip = false
                self.saveStrips()
                self.successfulStripCreationCount += 1
                Haptics.shared.notification(.success)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.3)) {
                    self.showStrip = true
                }
            }
        }
    }

    func createImportedStrip(images: [UIImage], filter: PhotoFilter, completion: @escaping (PhotoStrip?) -> Void) {
        guard (2...4).contains(images.count),
              let layout = StripLayout.allCases.first(where: { $0.count == images.count }) else {
            completion(nil)
            return
        }

        let draft = PhotoStrip(filterName: filter.rawValue, layoutName: layout.rawValue)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var savedNames: [String] = []
            for image in images {
                guard let name = ImageStore.shared.save(image) else {
                    savedNames.forEach { ImageStore.shared.delete($0) }
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                savedNames.append(name)
            }

            DispatchQueue.main.async {
                guard let self else {
                    savedNames.forEach { ImageStore.shared.delete($0) }
                    completion(nil)
                    return
                }
                var strip = draft
                strip.imageFilenames = savedNames
                strip.updatedAt = Date()
                self.strips.insert(strip, at: 0)
                self.saveStrips()
                self.successfulStripCreationCount += 1
                Haptics.shared.notification(.success)
                completion(strip)
            }
        }
    }

    func replacePhoto(at index: Int, in strip: PhotoStrip, with image: UIImage, completion: @escaping (PhotoStrip?) -> Void) {
        guard strip.imageFilenames.indices.contains(index) else {
            completion(nil)
            return
        }
        let oldName = strip.imageFilenames[index]

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let newName = ImageStore.shared.save(image) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            DispatchQueue.main.async {
                guard let self,
                      let stripIndex = self.strips.firstIndex(where: { $0.id == strip.id }),
                      self.strips[stripIndex].imageFilenames.indices.contains(index) else {
                    ImageStore.shared.delete(newName)
                    completion(nil)
                    return
                }

                var updated = self.strips[stripIndex]
                updated.imageFilenames[index] = newName
                updated.updatedAt = Date()
                self.strips[stripIndex] = updated
                if self.currentStrip?.id == updated.id {
                    self.currentStrip = updated
                    if self.stripImages.indices.contains(index) { self.stripImages[index] = image }
                }
                self.saveStrips()
                CloudSync.shared.deleteRemoteImage(oldName)
                ImageStore.shared.delete(oldName)
                Haptics.shared.notification(.success)
                completion(updated)
            }
        }
    }

    func saveStripToPhotos(images: [UIImage], strip: PhotoStrip, completion: @escaping (Bool) -> Void = { _ in }) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rendered = StripRenderer(images: images, strip: strip).render()
            DispatchQueue.main.async {
                guard let self, let rendered else {
                    completion(false)
                    return
                }
                self.performPhotoLibrarySave({
                    PHAssetChangeRequest.creationRequestForAsset(from: rendered)
                }, completion: completion)
            }
        }
    }

    func saveStoredStripToPhotos(_ strip: PhotoStrip, completion: @escaping (Bool) -> Void) {
        let filenames = strip.imageFilenames
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let images = filenames.compactMap { ImageStore.shared.load($0) }
            DispatchQueue.main.async {
                guard let self, !images.isEmpty, images.count == filenames.count else {
                    completion(false)
                    return
                }
                self.saveStripToPhotos(images: images, strip: strip, completion: completion)
            }
        }
    }

    func savePhotosIndividually(_ images: [UIImage], completion: @escaping (Bool) -> Void = { _ in }) {
        performPhotoLibrarySave({
            for image in images {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }, completion: completion)
    }

    func saveGIF(images: [UIImage], completion: @escaping (Bool) -> Void = { _ in }) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let url = GIFRenderer(images: images).render()
            DispatchQueue.main.async {
                guard let self, let url else {
                    completion(false)
                    return
                }
                self.performPhotoLibrarySave({
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: url, options: nil)
                }) { success in
                    try? FileManager.default.removeItem(at: url)
                    completion(success)
                }
            }
        }
    }

    func makeBoomerangVideo(images: [UIImage], completion: @escaping (URL?) -> Void) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Booth-\(UUID().uuidString).mov")
        BoomerangVideoRenderer.render(images: images, to: url) { result in
            DispatchQueue.main.async { completion(result) }
        }
    }

    func saveBoomerangVideo(images: [UIImage], completion: @escaping (Bool) -> Void) {
        makeBoomerangVideo(images: images) { [weak self] url in
            guard let self, let url else {
                completion(false)
                return
            }
            self.performPhotoLibrarySave({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .video, fileURL: url, options: nil)
            }) { success in
                try? FileManager.default.removeItem(at: url)
                completion(success)
            }
        }
    }

    private func performPhotoLibrarySave(
        _ changes: @escaping () -> Void,
        completion: @escaping (Bool) -> Void
    ) {
        let commit = {
            PHPhotoLibrary.shared().performChanges(changes) { success, _ in
                DispatchQueue.main.async {
                    Haptics.shared.notification(success ? .success : .error)
                    completion(success)
                }
            }
        }

        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            commit()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    DispatchQueue.main.async {
                        Haptics.shared.notification(.error)
                        completion(false)
                    }
                    return
                }
                commit()
            }
        default:
            DispatchQueue.main.async {
                Haptics.shared.notification(.error)
                completion(false)
            }
        }
    }

    func deleteStrip(_ strip: PhotoStrip) {
        moveToTrash(ids: [strip.id])
    }

    func moveToTrash(ids: Set<UUID>) {
        var changed = false
        for index in strips.indices where ids.contains(strips[index].id)
            && !strips[index].isTrashed && !strips[index].isPermanentlyDeleted {
            strips[index].trashedAt = Date()
            strips[index].updatedAt = Date()
            changed = true
        }
        if changed { saveStrips() }
        Haptics.shared.notification(.warning)
    }

    func restoreFromTrash(_ strip: PhotoStrip) {
        guard let index = strips.firstIndex(where: { $0.id == strip.id }),
              strips[index].isTrashed,
              !strips[index].isPermanentlyDeleted else { return }
        strips[index].trashedAt = nil
        strips[index].updatedAt = Date()
        saveStrips()
        Haptics.shared.notification(.success)
    }

    func permanentlyDelete(_ strip: PhotoStrip) {
        permanentlyDelete(ids: [strip.id])
    }

    func permanentlyDelete(ids: Set<UUID>) {
        let timestamp = Date()
        var changed = false
        for index in strips.indices where ids.contains(strips[index].id) && !strips[index].isPermanentlyDeleted {
            let filenames = strips[index].imageFilenames.filter(ImageStore.isValidImageFilename)
            filenames.forEach { ImageStore.shared.delete($0) }
            strips[index].imageFilenames = filenames
            strips[index].filterName = PhotoFilter.natural.rawValue
            strips[index].layoutName = StripLayout.classic4.rawValue
            strips[index].themeName = nil
            strips[index].caption = nil
            strips[index].stickers = nil
            strips[index].favorite = nil
            strips[index].albumName = nil
            strips[index].trashedAt = nil
            strips[index].frameFilterNames = nil
            strips[index].permanentlyDeletedAt = timestamp
            strips[index].updatedAt = timestamp
            changed = true
        }
        if changed {
            saveStrips()
            Haptics.shared.notification(.warning)
        }
    }

    func updateStrip(_ strip: PhotoStrip) {
        if let idx = strips.firstIndex(where: { $0.id == strip.id }) {
            var updated = strip
            updated.updatedAt = Date()
            strips[idx] = updated
            saveStrips()
        }
        if currentStrip?.id == strip.id { currentStrip = strips.first(where: { $0.id == strip.id }) }
    }

    func toggleFavorite(_ strip: PhotoStrip) {
        setFavorite(!strip.isFavorite, ids: [strip.id])
        Haptics.shared.selection()
    }

    func setFavorite(_ isFavorite: Bool, ids: Set<UUID>) {
        var changed = false
        for index in strips.indices where ids.contains(strips[index].id)
            && !strips[index].isTrashed && !strips[index].isPermanentlyDeleted
            && strips[index].isFavorite != isFavorite {
            strips[index].isFavorite = isFavorite
            strips[index].updatedAt = Date()
            changed = true
        }
        if changed { saveStrips() }
    }

    @discardableResult
    func createAlbum(named rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              !albums.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { return false }
        albums.append(name)
        albums.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        saveAlbums()
        return true
    }

    func renameAlbum(from oldName: String, to rawName: String) -> Bool {
        let newName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty,
              albums.contains(oldName),
              oldName.localizedCaseInsensitiveCompare(newName) == .orderedSame ||
                !albums.contains(where: { $0.localizedCaseInsensitiveCompare(newName) == .orderedSame }) else { return false }
        if oldName == newName { return true }
        albums = albums.map { $0 == oldName ? newName : $0 }
        for index in strips.indices where strips[index].albumName == oldName {
            strips[index].albumName = newName
            strips[index].updatedAt = Date()
        }
        albums.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        saveAlbums()
        saveStrips()
        return true
    }

    func deleteAlbum(_ name: String) {
        albums.removeAll { $0 == name }
        for index in strips.indices where strips[index].albumName == name {
            strips[index].albumName = nil
            strips[index].updatedAt = Date()
        }
        saveAlbums()
        saveStrips()
    }

    func assign(_ strip: PhotoStrip, toAlbum name: String?) {
        assign(ids: [strip.id], toAlbum: name)
    }

    func assign(ids: Set<UUID>, toAlbum name: String?) {
        let timestamp = Date()
        var changed = false
        for index in strips.indices where ids.contains(strips[index].id)
            && !strips[index].isTrashed && !strips[index].isPermanentlyDeleted
            && strips[index].albumName != name {
            strips[index].albumName = name
            strips[index].updatedAt = timestamp
            changed = true
        }
        if changed { saveStrips() }
    }

    private func saveStrips() {
        if let d = try? JSONEncoder().encode(strips) { UserDefaults.standard.set(d, forKey: "booth_strips_v1") }
        CloudSync.shared.push(strips: strips, localImageDir: ImageStore.shared.directory)
    }
    private func loadStrips() {
        if let d = UserDefaults.standard.data(forKey: "booth_strips_v1"),
           let saved = try? JSONDecoder().decode([PhotoStrip].self, from: d) {
            strips = saved.map { strip in
                var safeStrip = strip
                safeStrip.imageFilenames = strip.imageFilenames.filter(ImageStore.isValidImageFilename)
                if strip.isPermanentlyDeleted {
                    safeStrip.filterName = PhotoFilter.natural.rawValue
                    safeStrip.layoutName = StripLayout.classic4.rawValue
                    safeStrip.themeName = nil
                    safeStrip.caption = nil
                    safeStrip.stickers = nil
                    safeStrip.favorite = nil
                    safeStrip.albumName = nil
                    safeStrip.trashedAt = nil
                    safeStrip.frameFilterNames = nil
                }
                return safeStrip
            }
        }
    }

    private func saveAlbums() {
        albumsUpdatedAt = Date()
        if let data = try? JSONEncoder().encode(albums) {
            UserDefaults.standard.set(data, forKey: "booth_albums_v1")
        }
        UserDefaults.standard.set(albumsUpdatedAt.timeIntervalSince1970, forKey: "booth_albums_updated_at_v1")
        CloudSync.shared.pushAlbums(albums, updatedAt: albumsUpdatedAt)
    }

    private func loadAlbums() {
        if UserDefaults.standard.object(forKey: "booth_albums_updated_at_v1") != nil {
            albumsUpdatedAt = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "booth_albums_updated_at_v1"))
        }
        if let data = UserDefaults.standard.data(forKey: "booth_albums_v1"),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            albums = saved
        }
    }

    func syncWithCloud() {
        guard CloudSync.shared.isEnabled, CloudSync.shared.isAvailable else { return }
        mergeFromCloud()
    }

    private func mergeFromCloud() {
        guard CloudSync.shared.isEnabled, CloudSync.shared.isAvailable else { return }
        CloudSync.shared.pullAlbums { [weak self] cloudAlbums, cloudUpdatedAt in
            guard let self else { return }
            guard let cloudUpdatedAt else {
                if !self.albums.isEmpty { CloudSync.shared.pushAlbums(self.albums, updatedAt: self.albumsUpdatedAt) }
                return
            }
            if cloudUpdatedAt > self.albumsUpdatedAt {
                self.albums = cloudAlbums
                self.albumsUpdatedAt = cloudUpdatedAt
                if let data = try? JSONEncoder().encode(cloudAlbums) {
                    UserDefaults.standard.set(data, forKey: "booth_albums_v1")
                }
                UserDefaults.standard.set(cloudUpdatedAt.timeIntervalSince1970, forKey: "booth_albums_updated_at_v1")
            } else if self.albumsUpdatedAt > cloudUpdatedAt {
                CloudSync.shared.pushAlbums(self.albums, updatedAt: self.albumsUpdatedAt)
            }
        }
        CloudSync.shared.pull(localStrips: strips, localImageDir: ImageStore.shared.directory) { [weak self] cloudStrips in
            guard let self else { return }
            if cloudStrips.isEmpty {
                if !self.strips.isEmpty {
                    CloudSync.shared.push(strips: self.strips, localImageDir: ImageStore.shared.directory)
                }
                return
            }
            var changed = false
            var localHasNewerChanges = false
            for cloudStrip in cloudStrips {
                if let localIndex = self.strips.firstIndex(where: { $0.id == cloudStrip.id }) {
                    let localRevision = self.strips[localIndex].updatedAt ?? self.strips[localIndex].date
                    let cloudRevision = cloudStrip.updatedAt ?? cloudStrip.date
                    if cloudRevision > localRevision {
                        if cloudStrip.isPermanentlyDeleted {
                            self.strips[localIndex].imageFilenames.forEach { ImageStore.shared.delete($0) }
                        }
                        self.strips[localIndex] = cloudStrip
                        changed = true
                    } else if localRevision > cloudRevision {
                        localHasNewerChanges = true
                    }
                } else {
                    self.strips.append(cloudStrip)
                    changed = true
                }
            }

            let cloudAlbumNames = Set(cloudStrips.compactMap(\.albumName))
            let missingAlbums = cloudAlbumNames.filter { name in
                !self.albums.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame })
            }
            if !missingAlbums.isEmpty {
                self.albums.append(contentsOf: missingAlbums)
                self.albums.sort { $0.localizedStandardCompare($1) == .orderedAscending }
                self.saveAlbums()
                changed = true
            }

            if changed {
                self.strips.sort { $0.date > $1.date }
                self.saveStrips()
            } else if localHasNewerChanges {
                CloudSync.shared.push(strips: self.strips, localImageDir: ImageStore.shared.directory)
            }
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
                let imageSize = img.size
                let fillScale = max(rect.width / imageSize.width, rect.height / imageSize.height)
                let drawSize = CGSize(width: imageSize.width * fillScale, height: imageSize.height * fillScale)
                let drawRect = CGRect(
                    x: rect.midX - drawSize.width / 2,
                    y: rect.midY - drawSize.height / 2,
                    width: drawSize.width,
                    height: drawSize.height
                )
                img.draw(in: drawRect)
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
        let frames = images.compactMap { resized($0)?.cgImage }
        guard !frames.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoBooth-\(UUID().uuidString).gif")
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, frames.count, nil
        ) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }

        let fileProps = [kCGImagePropertyGIFDictionary as String:
                            [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, fileProps)

        let frameProps = [kCGImagePropertyGIFDictionary as String:
                            [kCGImagePropertyGIFUnclampedDelayTime as String: frameDelay]] as CFDictionary
        for frame in frames { CGImageDestinationAddImage(dest, frame, frameProps) }
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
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
    @StateObject private var reviewRequestManager = ReviewRequestManager()
    @Environment(\.horizontalSizeClass) var hSC
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @State private var reviewRequestPending = false
    @State private var reviewRequestTask: Task<Void, Never>?

    var body: some View {
        Group {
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
        .onChange(of: vm.successfulStripCreationCount) { _, _ in
            if reviewRequestManager.recordSuccessfulAction() {
                reviewRequestPending = true
                scheduleReviewRequest()
            }
        }
        .onChange(of: reviewPresentationBlocked) { wasBlocked, isBlocked in
            if wasBlocked && !isBlocked && reviewRequestPending {
                scheduleReviewRequest()
            }
        }
        .onChange(of: vm.captureError != nil) { _, hasError in
            guard hasError else { return }
            reviewRequestPending = false
            reviewRequestTask?.cancel()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && reviewRequestPending {
                scheduleReviewRequest()
            }
        }
        .onChange(of: revenueCat.hasCheckedEntitlements) { _, isLoaded in
            guard isLoaded, !revenueCat.hasPremium, vm.selectedFilter.requiresPremium else { return }
            vm.selectedFilter = .natural
        }
        .task {
            if revenueCat.hasCheckedEntitlements && !revenueCat.hasPremium && vm.selectedFilter.requiresPremium {
                vm.selectedFilter = .natural
            }
        }
    }

    private var reviewPresentationBlocked: Bool {
        scenePhase != .active ||
        vm.showStrip || vm.showGallery || vm.showSettings || vm.selectedStrip != nil ||
        vm.isBusy || vm.captureError != nil ||
        vm.camera.permissionDenied || vm.camera.cameraUnavailable ||
        revenueCat.isShowingPaywall || revenueCat.isShowingConfigurationAlert
    }

    private func scheduleReviewRequest() {
        reviewRequestTask?.cancel()
        reviewRequestTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(1_500))
            } catch {
                return
            }

            guard !Task.isCancelled, reviewRequestPending else { return }
            guard !reviewPresentationBlocked else { return }
            guard reviewRequestManager.markRequestMade(presentationAllowed: true) else {
                reviewRequestPending = false
                return
            }

            reviewRequestPending = false
            requestReview()
        }
    }

    @ViewBuilder
    func iPadSidePanel() -> some View {
        ScrollView {
            VStack(spacing: 0) {
                // Header
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PHOTO BOOTH")
                            .font(BoothType.editorial(20, relativeTo: .title3))
                            .tracking(3)
                            .foregroundColor(.boothRed)
                        Text("STUDIO")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(5)
                            .foregroundColor(.boothBrown.opacity(0.5))
                    }

                    Spacer(minLength: 8)

                    Button {
                        Haptics.shared.impact(.light)
                        vm.showGallery = true
                    } label: {
                        Image(systemName: "square.stack")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.boothBrown.opacity(0.7))
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Open photo strip gallery")
                    .disabled(vm.isBusy)

                    Button {
                        Haptics.shared.impact(.light)
                        vm.showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.boothBrown.opacity(0.6))
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Camera settings")
                    .disabled(vm.isBusy)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color.boothPaper)

                Divider().overlay(Color.boothBrown.opacity(0.15))

                // Filter picker
                FilterPickerPanel()
                    .padding(20)
                    .disabled(vm.isBusy)

                Divider().overlay(Color.boothBrown.opacity(0.1))

                // Layout picker
                LayoutPickerPanel()
                    .padding(20)
                    .disabled(vm.isBusy)

                Divider().overlay(Color.boothBrown.opacity(0.1))

                // Gallery strip thumbnails
                if !vm.strips.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("RECENT STRIPS")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(3)
                                .foregroundColor(.boothBrown.opacity(0.5))
                            Spacer()
                            Button("See all") { vm.showGallery = true }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.boothRed)
                                .disabled(vm.isBusy)
                        }
                        ForEach(vm.strips.prefix(5)) { strip in
                            Button {
                                Haptics.shared.selection()
                                vm.selectedStrip = strip
                            } label: {
                                MiniStripCard(strip: strip)
                            }
                            .buttonStyle(.plain)
                            .disabled(vm.isBusy)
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
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @Environment(\.horizontalSizeClass) var hSC
    @Environment(\.scenePhase) private var scenePhase
    @State private var focusPoint: CGPoint?

    var body: some View {
        ZStack {
            Color.boothCream.ignoresSafeArea()

            VStack(spacing: 0) {
                if hSC != .regular {
                    topBar
                }
                cameraFrame
                    .padding(.horizontal, hSC == .regular ? 0 : 14)
                    .padding(.vertical, hSC == .regular ? 0 : 8)
                    .clipShape(RoundedRectangle(cornerRadius: hSC == .regular ? 0 : 28, style: .continuous))
                    .overlay {
                        if hSC != .regular {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .stroke(Color.boothGold.opacity(0.5), lineWidth: 1)
                        }
                    }
                    .shadow(color: Color.boothInk.opacity(0.14), radius: 14, x: 0, y: 6)
                if hSC != .regular {
                    bottomControls
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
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
        .sheet(item: $vm.selectedStrip) { strip in
            StripPreviewLoader(strip: strip)
        }
        .onAppear {
            vm.camera.checkPermission()
            updateCameraRotation()
            updateCameraActivity()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                vm.camera.checkPermission()
                updateCameraRotation()
                vm.syncWithCloud()
            } else {
                vm.cancelSequence()
            }
            updateCameraActivity()
        }
        .onChange(of: vm.showStrip) { _, _ in updateCameraActivity() }
        .onChange(of: vm.showGallery) { _, _ in updateCameraActivity() }
        .onChange(of: vm.showSettings) { _, _ in updateCameraActivity() }
        .onChange(of: vm.selectedStrip) { _, _ in updateCameraActivity() }
        .onChange(of: vm.isRetakingFrame) { _, _ in updateCameraActivity() }
        .onChange(of: hSC) { _, _ in updateCameraRotation() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateCameraRotation()
        }
        .alert("Photo session interrupted", isPresented: Binding(
            get: { vm.captureError != nil },
            set: { if !$0 { vm.captureError = nil } }
        )) {
            Button("OK", role: .cancel) { vm.captureError = nil }
        } message: {
            Text(vm.captureError ?? "Please try again.")
        }
        .navigationBarHidden(true)
    }

    private func selectFilter(_ filter: PhotoFilter) {
        let applyFilter: @MainActor @Sendable () -> Void = {
            Haptics.shared.selection()
            withAnimation(.easeInOut(duration: 0.18)) {
                vm.selectedFilter = filter
            }
        }
        if filter.requiresPremium {
            revenueCat.requestPremiumAccess(onUnlock: applyFilter)
        } else {
            applyFilter()
        }
    }

    private func beginSequence() {
        if vm.selectedFilter.requiresPremium {
            revenueCat.requestPremiumAccess { vm.startSequence() }
        } else {
            vm.startSequence()
        }
    }

    private func updateCameraActivity() {
        let shouldRun = scenePhase == .active && (
            vm.isRetakingFrame ||
            (!vm.showStrip && !vm.showGallery && !vm.showSettings && vm.selectedStrip == nil)
        )
        vm.camera.setSessionActive(shouldRun)
    }

    private func updateCameraRotation() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        vm.camera.updateRotation(for: scene.interfaceOrientation)
    }

    // MARK: Top bar (iPhone only)
    var topBar: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.shared.impact(.light)
                vm.showGallery = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "square.stack")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.boothInk)
                        .frame(width: 44, height: 44)
                        .background(Color.boothPaper, in: Circle())
                    if !vm.strips.isEmpty {
                        Circle()
                            .fill(Color.boothRed)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.boothCream, lineWidth: 1.5))
                            .offset(x: -1, y: 1)
                    }
                }
            }
            .accessibilityLabel("Open your photo strips")
            .buttonStyle(BoothPressStyle())
            .disabled(vm.isBusy)

            Spacer()

            VStack(spacing: 2) {
                Text("PHOTO BOOTH")
                    .font(BoothType.editorial(15, relativeTo: .headline))
                    .tracking(2.2)
                    .foregroundStyle(Color.boothRedDeep)
                Text("YOUR POCKET STUDIO")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(2.4)
                    .foregroundStyle(Color.boothBrown.opacity(0.68))
            }

            Spacer()

            Button {
                vm.camera.flipCamera()
                Haptics.shared.impact(.light)
            } label: {
                Image(systemName: "camera.rotate")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.boothInk)
                    .frame(width: 44, height: 44)
                    .background(Color.boothPaper, in: Circle())
            }
            .accessibilityLabel("Switch camera")
            .buttonStyle(BoothPressStyle())
            .disabled(vm.isBusy || !vm.camera.isReady || vm.camera.isSwitchingCamera)

            Button {
                Haptics.shared.impact(.light)
                vm.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.boothInk)
                    .frame(width: 44, height: 44)
                    .background(Color.boothPaper, in: Circle())
            }
            .accessibilityLabel("Camera settings")
            .buttonStyle(BoothPressStyle())
            .disabled(vm.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(Color.boothCream)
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
                                guard !vm.isBusy else { return }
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
                } else if vm.camera.cameraUnavailable {
                    CameraUnavailableView()
                } else if !vm.camera.isReady {
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(Color.boothOverlayText)
                        Text("Preparing camera")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.boothOverlayText.opacity(0.9))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Color.boothOverlay.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
                    .transition(.opacity)
                }

                // Viewfinder corner marks
                ViewfinderCorners()
                    .padding(20)

                if vm.camera.isReady && !vm.isCapturing && !vm.isSavingStrip {
                    VStack {
                        CameraPreviewStatus(filter: vm.selectedFilter)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .allowsHitTesting(false)
                }

                // Strip photo counter (during sequence)
                if vm.isCapturing {
                    VStack {
                        HStack {
                            PhotoCountBubble(
                                current: vm.capturedPhotos.count,
                                total: vm.selectedLayout.count
                            )
                            Spacer()
                            Button("Cancel") { vm.cancelSequence() }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.boothInk)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Color.boothPaper.opacity(0.94), in: Capsule())
                                .accessibilityHint("Stops the current photo sequence")
                        }
                        .padding(20)
                        Spacer()
                    }
                }

                if vm.isSavingStrip {
                    VStack {
                        HStack {
                            Spacer()
                            Label("Preparing your strip", systemImage: "photo.stack")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.boothInk)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.boothPaper.opacity(0.95), in: Capsule())
                        }
                        .padding(20)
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

                if vm.camera.zoomPresetValues.count > 1 {
                    VStack {
                        Spacer()
                        CameraZoomPicker(
                            manager: vm.camera,
                            isDisabled: vm.isBusy || !vm.camera.isReady || vm.camera.isSwitchingCamera
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, hSC == .regular ? 108 : 14)
                    }
                }

                if let prompt = vm.currentPosePrompt {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(Color.boothGold)
                            Text(prompt)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.boothOverlay.opacity(0.86), in: Capsule())
                        .padding(.bottom, hSC == .regular ? 165 : 12)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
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
                        FilterPill(
                            filter: f,
                            isSelected: vm.selectedFilter == f,
                            isLocked: f.requiresPremium && !revenueCat.hasPremium
                        ) { selectFilter(f) }
                    }
                }
                .padding(.horizontal, 16)
            }
            .disabled(vm.isBusy)
            // Shutter
            ShutterButton(isCapturing: vm.isBusy, isEnabled: vm.camera.isReady && !vm.camera.permissionDenied && !vm.camera.cameraUnavailable && !vm.camera.isSwitchingCamera) {
                beginSequence()
            }
            // Camera flip
            Button {
                vm.camera.flipCamera()
            } label: {
                Image(systemName: "camera.rotate.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Color.boothOverlayText)
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
            .disabled(vm.isBusy || !vm.camera.isReady || vm.camera.isSwitchingCamera)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial)
    }

    // MARK: Bottom controls (iPhone)
    var bottomControls: some View {
        VStack(spacing: 0) {
            HStack {
                Text("LIVE LOOK")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2.4)
                    .foregroundStyle(Color.boothBrown.opacity(0.68))
                Spacer()
                Text(vm.selectedFilter == .natural ? "NO FILTER" : vm.selectedFilter.rawValue.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.boothRed)
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PhotoFilter.allCases) { f in
                        FilterPill(
                            filter: f,
                            isSelected: vm.selectedFilter == f,
                            isLocked: f.requiresPremium && !revenueCat.hasPremium
                        ) { selectFilter(f) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .disabled(vm.isBusy)

            Divider().overlay(Color.boothBrown.opacity(0.12))

            HStack(spacing: 0) {
                Menu {
                    ForEach(StripLayout.allCases) { layout in
                        Button {
                            Haptics.shared.selection()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                vm.selectedLayout = layout
                            }
                        } label: {
                            if vm.selectedLayout == layout {
                                Label(layout.rawValue, systemImage: "checkmark")
                            } else {
                                Text(layout.rawValue)
                            }
                        }
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                            .font(.system(size: 19, weight: .medium))
                        Text("\(vm.selectedLayout.count) FRAMES")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(1.1)
                    }
                    .foregroundStyle(Color.boothInk)
                    .frame(width: 72, height: 68)
                }
                .accessibilityLabel("Photo layout: \(vm.selectedLayout.rawValue)")
                .disabled(vm.isBusy)

                Spacer()

                // Shutter
                ShutterButton(isCapturing: vm.isBusy, isEnabled: vm.camera.isReady && !vm.camera.permissionDenied && !vm.camera.cameraUnavailable && !vm.camera.isSwitchingCamera) {
                    beginSequence()
                }

                Spacer()

                // Gallery
                GalleryShortcut(
                    firstImageFilename: vm.strips.first?.imageFilenames.first,
                    stripCount: vm.strips.count,
                    isDisabled: vm.isBusy,
                    action: {
                        Haptics.shared.impact(.light)
                        vm.showGallery = true
                    }
                )
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
        .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .top) {
            Capsule()
                .fill(Color.boothGold.opacity(0.46))
                .frame(width: 42, height: 3)
                .padding(.top, 7)
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Shutter Button
// ─────────────────────────────────────────────────────────────────
struct ShutterButton: View {
    let isCapturing: Bool
    var isEnabled: Bool = true
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    var body: some View {
        Button(action: { if !isCapturing && isEnabled { action() } }) {
            ZStack {
                // Outer ring
                Circle()
                    .stroke(Color.boothRedDeep, lineWidth: 2.5)
                    .frame(width: 80, height: 80)
                // Inner fill
                Circle()
                    .fill(Color.boothPaper)
                    .frame(width: 66, height: 66)
                    .overlay(Circle().stroke(Color.boothRed.opacity(0.2), lineWidth: 1))
                    .scaleEffect(pressed ? 0.92 : 1.0)
                    .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.6), value: pressed)

                if isCapturing {
                    ProgressView()
                        .tint(.boothRed)
                        .scaleEffect(1.2)
                } else {
                    Circle()
                        .fill(Color.boothRed)
                        .frame(width: 12, height: 12)
                }
            }
        }
        .disabled(isCapturing || !isEnabled)
        .opacity(isEnabled ? 1 : 0.56)
        .accessibilityLabel(isCapturing ? "Taking your photos" : (isEnabled ? "Start photo booth session" : "Camera unavailable"))
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard isEnabled && !isCapturing else { return }
                pressed = true
            }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .foregroundColor(Color.boothOverlayText)
                    .monospacedDigit()
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            if reduceMotion {
                scale = 1
                opacity = 1
                return
            }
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

private struct CameraPreviewStatus: View {
    let filter: PhotoFilter

    var body: some View {
        HStack {
            HStack(spacing: 7) {
                Circle()
                    .fill(Color.boothRed)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1))
                Text("LIVE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.3)
            }
            .statusCapsule()

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: filter == .natural ? "circle.lefthalf.filled" : filter.icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(filter == .natural ? "NO FILTER" : filter.rawValue.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
            }
            .statusCapsule()
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(filter == .natural ? "Live preview, no filter" : "Live preview, \(filter.rawValue) filter")
    }
}

private extension View {
    func statusCapsule() -> some View {
        padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.42), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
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
            Text("\(current) / \(total)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.boothInk)
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < current ? Color.boothRed : Color.boothBrown.opacity(0.18))
                    .frame(width: 8, height: 8)
                    .scaleEffect(i < current ? 1.2 : 1.0)
                    .animation(.spring(response: 0.3), value: current)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Color.boothPaper.opacity(0.94), in: Capsule())
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.boothCream.opacity(0.7), lineWidth: 1))
        .accessibilityLabel("\(current) of \(total) photos captured")
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Filter Pill
// ─────────────────────────────────────────────────────────────────
struct FilterPill: View {
    let filter: PhotoFilter
    let isSelected: Bool
    var isLocked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Circle()
                    .fill(filter.accent)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color.boothBrown.opacity(0.18), lineWidth: 0.5))
                Text(filter == .natural ? "No filter" : filter.rawValue)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.boothRedDeep : Color.boothBrown.opacity(0.78))
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.boothBrown.opacity(0.55))
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background(isSelected ? Color.boothPaper : Color.boothPaper.opacity(0.55), in: Capsule())
            .overlay(Capsule().stroke(isSelected ? Color.boothRed.opacity(0.45) : Color.boothBrown.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(BoothPressStyle())
        .accessibilityLabel("\(filter == .natural ? "No filter" : filter.rawValue)\(isLocked ? ", Photo Booth Pro" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Filter Picker Panel (iPad sidebar)
// ─────────────────────────────────────────────────────────────────
struct FilterPickerPanel: View {
    @EnvironmentObject var vm: BoothViewModel
    @EnvironmentObject private var revenueCat: RevenueCatManager
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("FILTER")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(PhotoFilter.allCases) { f in
                    Button {
                        let applyFilter: @MainActor @Sendable () -> Void = {
                            Haptics.shared.selection()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                vm.selectedFilter = f
                            }
                        }
                        if f.requiresPremium {
                            revenueCat.requestPremiumAccess(onUnlock: applyFilter)
                        } else {
                            applyFilter()
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: f.icon)
                                .font(.system(size: 18, weight: vm.selectedFilter == f ? .bold : .regular))
                                .foregroundColor(vm.selectedFilter == f ? f.accent : .boothBrown.opacity(0.4))
                            Text(f.rawValue)
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.5)
                                .foregroundColor(vm.selectedFilter == f ? .boothInk : .boothBrown.opacity(0.4))
                            if f.requiresPremium && !revenueCat.hasPremium {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 8, weight: .semibold))
                                    .foregroundStyle(Color.boothBrown.opacity(0.55))
                            }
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
                        Haptics.shared.selection()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.selectedLayout = l
                        }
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
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var images: [UIImage]
    @Environment(\.dismiss) var dismiss
    @State private var strip: PhotoStrip
    @State private var appeared = false
    @State private var showStickers = false
    @State private var showFrameRetake = false
    @State private var showFrameEditor = false
    @State private var isSaving = false
    @State private var saveFeedback: String?
    @State private var feedbackID = UUID()

    init(strip: PhotoStrip, images: [UIImage]) {
        _images = State(initialValue: images)
        _strip = State(initialValue: strip)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: BoothSpacing.section) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Your photo strip")
                                .font(BoothType.editorial(25, relativeTo: .title))
                                .foregroundStyle(Color.boothInk)
                            Text("Choose a finish, then save or share.")
                                .font(.subheadline)
                                .foregroundStyle(Color.boothBrown.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: 520, alignment: .leading)
                        .padding(.horizontal, BoothSpacing.page)

                        // The photo strip
                        PhotoStripView(images: images, strip: strip)
                            .scaleEffect(appeared ? 1 : 0.85)
                            .offset(y: appeared ? 0 : -22)
                            .opacity(appeared ? 1 : 0)
                            .frame(maxWidth: 520)
                            .padding(.horizontal, BoothSpacing.page)

                        HStack(spacing: 10) {
                            Button {
                                Haptics.shared.impact(.light)
                                showFrameEditor = true
                            } label: {
                                Label("Edit frame", systemImage: "slider.horizontal.3")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.boothRed)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.boothRed.opacity(0.16), lineWidth: 1))
                            }
                            .buttonStyle(BoothPressStyle())
                            Button {
                                Haptics.shared.impact(.light)
                                showFrameRetake = true
                            } label: {
                                Label("Retake frame", systemImage: "arrow.triangle.2.circlepath.camera")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.boothRed)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.boothRed.opacity(0.16), lineWidth: 1))
                            }
                            .buttonStyle(BoothPressStyle())
                        }
                        .frame(maxWidth: 520)
                        .padding(.horizontal, BoothSpacing.page)

                        themePicker
                        captionField
                        retakePrintActions
                    }
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)

                if let saveFeedback {
                    BoothToast(message: saveFeedback)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(1)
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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                previewActionBar
            }
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.56, dampingFraction: 0.88).delay(0.05)) {
                    appeared = true
                }
            }
            Haptics.shared.notification(.success)
        }
        .onChange(of: strip) { _, newValue in
            vm.updateStrip(newValue)
        }
        .sheet(isPresented: $showStickers) {
            StickerEditorSheet(strip: $strip, images: images)
        }
        .sheet(isPresented: $showFrameRetake) {
            FrameRetakeSheet(strip: strip, images: images) { index, image in
                vm.replacePhoto(at: index, in: strip, with: image) { updatedStrip in
                    guard let updatedStrip, images.indices.contains(index) else {
                        showSaveFeedback(false)
                        return
                    }
                    strip = updatedStrip
                    images[index] = image
                    showSaveFeedback(true, message: "Frame \(index + 1) replaced")
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFrameEditor) {
            FrameEditorSheet(strip: strip, images: images) { index, image, filter in
                vm.replacePhoto(at: index, in: strip, with: image) { savedStrip in
                    guard var updatedStrip = savedStrip, images.indices.contains(index) else {
                        showSaveFeedback(false, message: "Couldn’t save the frame edits. Please try again.")
                        return
                    }
                    var frameFilters = updatedStrip.frameFilterList
                    frameFilters[index] = filter.rawValue
                    if Set(frameFilters).count == 1 {
                        updatedStrip.filterName = frameFilters[0]
                        updatedStrip.frameFilterNames = nil
                    } else {
                        updatedStrip.frameFilterNames = frameFilters
                    }
                    updatedStrip.updatedAt = Date()
                    vm.updateStrip(updatedStrip)
                    strip = updatedStrip
                    images[index] = image
                    showSaveFeedback(true, message: "Frame edits saved")
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: Theme picker
    private var themePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THEME")
                .font(.system(size: 10, weight: .bold))
                .tracking(3)
                .foregroundColor(.boothBrown.opacity(0.5))
                .padding(.horizontal, BoothSpacing.page)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(StripTheme.allCases) { t in
                        Button {
                            let applyTheme: @MainActor @Sendable () -> Void = {
                                Haptics.shared.selection()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    strip.themeName = t.rawValue
                                }
                            }
                            if t.requiresPremium {
                                revenueCat.requestPremiumAccess(onUnlock: applyTheme)
                            } else {
                                applyTheme()
                            }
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
                                .overlay(alignment: .topTrailing) {
                                    if t.requiresPremium && !revenueCat.hasPremium {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(Color.boothBrown)
                                            .padding(4)
                                            .background(Color.boothPaper.opacity(0.9), in: Circle())
                                            .offset(x: 3, y: -3)
                                    }
                                }
                                .scaleEffect(strip.theme == t ? 1.04 : 1)
                                Text(t.rawValue)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(strip.theme == t ? .boothInk : .boothBrown.opacity(0.5))
                            }
                        }
                        .buttonStyle(BoothPressStyle())
                        .accessibilityLabel("\(t.rawValue) theme")
                        .accessibilityAddTraits(strip.theme == t ? .isSelected : [])
                    }
                }
                .padding(.horizontal, BoothSpacing.page)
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
            .font(.body)
            .foregroundColor(.boothInk)
            .padding(12)
            .background(Color.boothPaper)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.boothBrown.opacity(0.15), lineWidth: 1))
        }
        .padding(.horizontal, BoothSpacing.page)
    }

    private var retakePrintActions: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.shared.impact(.medium)
                dismiss()
            } label: {
                Label("Retake all", systemImage: "arrow.counterclockwise.camera")
                    .font(.system(.subheadline, design: .default, weight: .semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: BoothSpacing.controlHeight)
                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.boothRed.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(BoothPressStyle())

            Button(action: printStrip) {
                Label("Print", systemImage: "printer")
                    .font(.system(.subheadline, design: .default, weight: .semibold))
                    .foregroundStyle(Color.boothInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: BoothSpacing.controlHeight)
                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.boothBrown.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(BoothPressStyle())
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, BoothSpacing.page)
    }

    private var previewActionBar: some View {
        HStack(spacing: 10) {
            Button {
                revenueCat.requestExportAccess {
                    performSave { completion in
                        vm.saveStripToPhotos(images: images, strip: strip) { success in
                            if success { revenueCat.recordSuccessfulExport() }
                            completion(success)
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "square.and.arrow.down")
                    }
                    Text(isSaving ? "Saving…" : "Save strip")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.system(.subheadline, design: .default, weight: .semibold))
                .foregroundStyle(Color.boothActionText)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .background(Color.boothAction, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(BoothPressStyle())
            .accessibilityLabel(isSaving ? "Saving your photo strip" : "Save photo strip to Photos")
            .disabled(isSaving)

            Button {
                shareStrip()
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
                    .font(.system(.subheadline, design: .default, weight: .semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(minWidth: 88, minHeight: 54)
                    .padding(.horizontal, 8)
                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.boothRed.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(BoothPressStyle())
            .accessibilityLabel("Share photo strip")

            Menu { exportMenu } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.boothInk)
                    .frame(width: 50, height: 54)
                    .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.boothBrown.opacity(0.16), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .accessibilityLabel("More save and share options")
            .buttonStyle(BoothPressStyle())
            .disabled(isSaving)
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, BoothSpacing.page)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background {
            Color.boothCream.opacity(0.97)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(Color.boothBrown.opacity(0.12)).frame(height: 1) }
        }
    }

    @ViewBuilder
    private var exportMenu: some View {
        Section("Save to Photos") {
            Button {
                revenueCat.requestExportAccess {
                    performSave { completion in
                        vm.savePhotosIndividually(images) { success in
                            if success { revenueCat.recordSuccessfulExport() }
                            completion(success)
                        }
                    }
                }
            } label: {
                Label("Individual photos", systemImage: "photo.on.rectangle")
            }
            Button {
                revenueCat.requestPremiumAccess {
                    performSave { vm.saveGIF(images: images, completion: $0) }
                }
            } label: {
                Label("Animated GIF", systemImage: "play.rectangle")
            }
            Button {
                revenueCat.requestPremiumAccess {
                    performSave { vm.saveBoomerangVideo(images: images, completion: $0) }
                }
            } label: {
                Label("Boomerang video", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
            }
        }
        Section("Share") {
            Button {
                revenueCat.requestPremiumAccess { shareGIF() }
            } label: {
                Label("Animated GIF", systemImage: "play.rectangle")
            }
            Button {
                revenueCat.requestPremiumAccess { shareBoomerangVideo() }
            } label: {
                Label("Boomerang video", systemImage: "video")
            }
        }
    }

    private func presentShare(
        items: [Any],
        temporaryFile: URL? = nil,
        onComplete: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        let av = UIActivityViewController(activityItems: items, applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
            if let temporaryFile { try? FileManager.default.removeItem(at: temporaryFile) }
            return
        }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        if let popover = av.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        av.completionWithItemsHandler = { _, completed, _, _ in
            if let temporaryFile { try? FileManager.default.removeItem(at: temporaryFile) }
            if let onComplete {
                Task { @MainActor in onComplete(completed) }
            }
        }
        presenter.present(av, animated: true)
        Haptics.shared.impact(.medium)
    }

    private func showSaveFeedback(_ success: Bool, message: String? = nil) {
        let messageID = UUID()
        feedbackID = messageID
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            saveFeedback = message ?? (success ? "Saved to Photos" : "Couldn’t save this strip. Check Photos access and try again.")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            guard feedbackID == messageID else { return }
            withAnimation(.easeOut(duration: 0.2)) { saveFeedback = nil }
        }
    }

    private func performSave(_ operation: (@escaping (Bool) -> Void) -> Void) {
        guard !isSaving else { return }
        isSaving = true
        operation { success in
            isSaving = false
            showSaveFeedback(success)
        }
    }

    func shareStrip() {
        guard let img = StripRenderer(images: images, strip: strip).render() else { return }
        revenueCat.requestExportAccess {
            presentShare(items: [img]) { completed in
                if completed { revenueCat.recordSuccessfulExport() }
            }
        }
    }

    func shareGIF() {
        guard let url = GIFRenderer(images: images).render() else { return }
        presentShare(items: [url], temporaryFile: url)
    }

    private func shareBoomerangVideo() {
        guard !isSaving else { return }
        isSaving = true
        vm.makeBoomerangVideo(images: images) { url in
            isSaving = false
            guard let url else {
                showSaveFeedback(false, message: "Couldn’t create the boomerang video. Please try again.")
                return
            }
            presentShare(items: [url], temporaryFile: url)
        }
    }

    func printStrip() {
        guard let img = StripRenderer(images: images, strip: strip).render() else { return }
        revenueCat.requestExportAccess {
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .photo
            info.jobName = "Photo Booth Strip"
            let controller = UIPrintInteractionController.shared
            controller.printInfo = info
            controller.printingItem = img
            Haptics.shared.impact(.medium)
            controller.present(animated: true) { _, completed, error in
                guard completed, error == nil else { return }
                Task { @MainActor in revenueCat.recordSuccessfulExport() }
            }
        }
    }
}

private struct FrameRetakeSheet: View {
    @EnvironmentObject private var vm: BoothViewModel
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let strip: PhotoStrip
    let images: [UIImage]
    let onReplacement: (Int, UIImage) -> Void

    @AppStorage(BoothDefaults.countdown) private var countdownDuration = BoothDefaults.defaultCountdown
    @AppStorage(BoothDefaults.flashMode) private var flashMode = BoothFlashMode.off
    @State private var selectedIndex = 0
    @State private var isActive = false
    @State private var isCapturing = false
    @State private var countdown: Int?
    @State private var feedback: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                    VStack(spacing: 5) {
                        Text("Replace a frame")
                            .font(BoothType.editorial(24, relativeTo: .title2))
                            .foregroundStyle(Color.boothInk)
                        Text("Choose a photo below, then take a new one.")
                            .font(.body)
                            .foregroundStyle(Color.boothBrown.opacity(0.8))
                            .multilineTextAlignment(.center)
                        Text("Using the \(strip.filter(at: selectedIndex).rawValue) filter")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.boothRed.opacity(0.82))
                    }

                    ZStack {
                        CameraPreview(manager: vm.camera)
                        if vm.camera.permissionDenied {
                            PermissionDeniedView()
                        } else if vm.camera.cameraUnavailable {
                            CameraUnavailableView()
                        } else if !vm.camera.isReady {
                            VStack(spacing: 10) {
                                ProgressView().tint(Color.boothOverlayText)
                                Text("Preparing camera")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color.boothOverlayText.opacity(0.9))
                            }
                            .padding(18)
                            .background(Color.boothOverlay.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
                        }
                        ViewfinderCorners().padding(20)
                        if let countdown {
                            CountdownOverlay(number: countdown)
                        }
                    }
                    .frame(height: horizontalSizeClass == .regular ? 420 : 300)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.boothBrown.opacity(0.12), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 9) {
                        Text("FRAME TO REPLACE")
                            .font(.caption.weight(.bold))
                            .tracking(2.4)
                            .foregroundStyle(Color.boothBrown.opacity(0.6))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(images.indices, id: \.self) { index in
                                    Button {
                                        guard !isCapturing else { return }
                                        selectedIndex = index
                                        Haptics.shared.selection()
                                    } label: {
                                        VStack(spacing: 5) {
                                            Image(uiImage: images[index])
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 58, height: 64)
                                                .clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(
                                                    selectedIndex == index ? Color.boothRed : Color.clear,
                                                    lineWidth: 3
                                                ))
                                            Text("\(index + 1)")
                                                .font(.footnote.weight(.semibold))
                                                .foregroundStyle(selectedIndex == index ? Color.boothRed : Color.boothBrown)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Replace frame \(index + 1)")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if vm.camera.zoomPresetValues.count > 1 {
                        CameraZoomPicker(
                            manager: vm.camera,
                            isDisabled: isCapturing || !vm.camera.isReady || vm.camera.isSwitchingCamera
                        )
                    }

                    Button(action: beginCapture) {
                        HStack(spacing: 9) {
                            if isCapturing {
                                ProgressView().tint(.white)
                                Text(countdown == nil ? "Replacing frame…" : "Get ready…")
                            } else {
                                Label("Retake frame \(selectedIndex + 1)", systemImage: "camera.fill")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(Color.boothActionText)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 54)
                        .background(Color.boothAction, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(BoothPressStyle())
                    .disabled(!canCapture)
                    .opacity(canCapture ? 1 : 0.55)

                    if let feedback {
                        Text(feedback)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.boothRed)
                            .multilineTextAlignment(.center)
                    }
                }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Retake frame")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.boothRed)
                        .disabled(isCapturing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        vm.camera.flipCamera()
                        Haptics.shared.impact(.light)
                    } label: {
                        Image(systemName: "camera.rotate")
                    }
                    .foregroundStyle(Color.boothRed)
                    .disabled(isCapturing || !vm.camera.isReady || vm.camera.isSwitchingCamera)
                    .accessibilityLabel("Switch camera")
                }
            }
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(.boothRed)
        }
        .interactiveDismissDisabled(isCapturing)
        .onAppear {
            isActive = true
            vm.isRetakingFrame = true
            vm.camera.setPreviewFilter(strip.filter(at: selectedIndex))
            vm.camera.checkPermission()
        }
        .onDisappear {
            isActive = false
            isCapturing = false
            countdown = nil
            vm.camera.setPreviewFilter(vm.selectedFilter)
            vm.isRetakingFrame = false
        }
        .onChange(of: selectedIndex) { _, index in
            vm.camera.setPreviewFilter(strip.filter(at: index))
        }
    }

    private var canCapture: Bool {
        !isCapturing && vm.camera.isReady && !vm.camera.isSwitchingCamera
            && images.indices.contains(selectedIndex)
            && strip.imageFilenames.indices.contains(selectedIndex)
    }

    private func beginCapture() {
        guard canCapture else { return }
        let startRetake: @MainActor @Sendable () -> Void = {
            isCapturing = true
            feedback = nil
            Haptics.shared.impact(.medium)
            tick(from: max(0, countdownDuration))
        }
        if strip.filter(at: selectedIndex).requiresPremium {
            revenueCat.requestPremiumAccess(onUnlock: startRetake)
        } else {
            startRetake()
        }
    }

    private func tick(from value: Int) {
        guard isActive, isCapturing else { return }
        guard value > 0 else {
            countdown = nil
            captureSelectedFrame()
            return
        }
        countdown = value
        Haptics.shared.impact(value == 1 ? .heavy : .medium)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            tick(from: value - 1)
        }
    }

    private func captureSelectedFrame() {
        let index = selectedIndex
        vm.camera.capture(filter: strip.filter(at: selectedIndex), flash: flashMode.avFlashMode) { image in
            guard isActive else { return }
            guard let image else {
                isCapturing = false
                feedback = "The camera couldn’t take that photo. Please try again."
                Haptics.shared.notification(.error)
                return
            }
            onReplacement(index, image)
            isCapturing = false
            dismiss()
        }
    }
}

private struct FrameEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var revenueCat: RevenueCatManager

    let strip: PhotoStrip
    let images: [UIImage]
    let onSave: (Int, UIImage, PhotoFilter) -> Void

    @State private var selectedIndex = 0
    @State private var rotationDegrees = 0
    @State private var cropMode: FrameCropMode = .original
    @State private var selectedFilter: PhotoFilter
    @State private var previewImage: UIImage?
    @State private var isRendering = false
    @State private var isSaving = false
    @State private var feedback: String?

    init(strip: PhotoStrip, images: [UIImage], onSave: @escaping (Int, UIImage, PhotoFilter) -> Void) {
        self.strip = strip
        self.images = images
        self.onSave = onSave
        _selectedFilter = State(initialValue: strip.filter(at: 0))
    }

    private var renderKey: String {
        "\(selectedIndex)-\(rotationDegrees)-\(cropMode.rawValue)-\(selectedFilter.rawValue)"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 17) {
                        VStack(spacing: 5) {
                            Text("Edit a frame")
                                .font(BoothType.editorial(24, relativeTo: .title2))
                                .foregroundStyle(Color.boothInk)
                            Text("Crop, rotate, or change the filter.")
                                .font(.body)
                                .foregroundStyle(Color.boothBrown.opacity(0.8))
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 20)
                                .fill(Color.boothPaper)
                            if let previewImage {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(10)
                            } else if images.indices.contains(selectedIndex) {
                                Image(uiImage: images[selectedIndex])
                                    .resizable()
                                    .scaledToFit()
                                    .padding(10)
                            }
                            if isRendering {
                                ProgressView().tint(Color.boothRed)
                                    .padding(12)
                                    .background(Color.boothPaper.opacity(0.9), in: Capsule())
                            }
                        }
                        .frame(height: horizontalSizeClass == .regular ? 430 : 290)
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.boothBrown.opacity(0.12), lineWidth: 1))

                        frameSelector
                        cropSelector
                        rotationControls
                        filterSelector

                        Button(action: saveEdits) {
                            HStack(spacing: 9) {
                                if isSaving {
                                    ProgressView().tint(.white)
                                    Text("Saving edits…")
                                } else {
                                    Label("Save frame edits", systemImage: "checkmark")
                                }
                            }
                            .font(.headline)
                            .foregroundStyle(Color.boothActionText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 54)
                            .background(Color.boothAction, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(BoothPressStyle())
                        .disabled(isSaving || images.isEmpty)

                        if let feedback {
                            Text(feedback)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.boothRed)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Frame editor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.boothRed)
                        .disabled(isSaving)
                }
            }
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(.boothRed)
        }
        .interactiveDismissDisabled(isSaving)
        .task(id: renderKey) {
            guard images.indices.contains(selectedIndex) else { return }
            isRendering = true
            let source = images[selectedIndex]
            let rotation = rotationDegrees
            let crop = cropMode
            let filter = selectedFilter
            let rendered = await Task.detached(priority: .userInitiated) {
                FrameEditRenderer.render(image: source, rotationDegrees: rotation, cropMode: crop, filter: filter)
            }.value
            guard !Task.isCancelled else { return }
            previewImage = rendered
            isRendering = false
        }
    }

    private var frameSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(images.indices, id: \.self) { index in
                    Button {
                        guard !isSaving else { return }
                        selectedIndex = index
                        rotationDegrees = 0
                        cropMode = .original
                        selectedFilter = strip.filter(at: index)
                        Haptics.shared.selection()
                    } label: {
                        Image(uiImage: images[index])
                            .resizable()
                            .scaledToFill()
                            .frame(width: 52, height: 62)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(
                                selectedIndex == index ? Color.boothRed : Color.clear,
                                lineWidth: 3
                            ))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit frame \(index + 1)")
                }
            }
        }
    }

    private var cropSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CROP")
                .font(.system(size: 10, weight: .bold))
                .tracking(2.2)
                .foregroundStyle(Color.boothBrown.opacity(0.6))
            HStack(spacing: 8) {
                ForEach(FrameCropMode.allCases) { mode in
                    Button {
                        cropMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(cropMode == mode ? .white : Color.boothBrown)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(cropMode == mode ? Color.boothRed : Color.boothPaper, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                }
            }
        }
    }

    private var rotationControls: some View {
        HStack(spacing: 12) {
            Button {
                rotationDegrees = (rotationDegrees - 90 + 360) % 360
                Haptics.shared.selection()
            } label: {
                Label("Rotate left", systemImage: "rotate.left")
                    .frame(minHeight: 44)
            }
            Button {
                rotationDegrees = (rotationDegrees + 90) % 360
                Haptics.shared.selection()
            } label: {
                Label("Rotate right", systemImage: "rotate.right")
                    .frame(minHeight: 44)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Color.boothRed)
        .disabled(isSaving)
    }

    private var filterSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FILTER")
                .font(.system(size: 10, weight: .bold))
                .tracking(2.2)
                .foregroundStyle(Color.boothBrown.opacity(0.6))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(PhotoFilter.allCases) { filter in
                        FilterPill(
                            filter: filter,
                            isSelected: selectedFilter == filter,
                            isLocked: filter.requiresPremium && !revenueCat.hasPremium
                        ) {
                            let applyFilter: @MainActor @Sendable () -> Void = {
                                selectedFilter = filter
                                Haptics.shared.selection()
                            }
                            if filter.requiresPremium {
                                revenueCat.requestPremiumAccess(onUnlock: applyFilter)
                            } else {
                                applyFilter()
                            }
                        }
                    }
                }
            }
            .disabled(isSaving)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func saveEdits() {
        guard !isSaving, images.indices.contains(selectedIndex) else { return }
        if selectedFilter.requiresPremium {
            revenueCat.requestPremiumAccess { renderAndSaveEdits() }
        } else {
            renderAndSaveEdits()
        }
    }

    private func renderAndSaveEdits() {
        guard !isSaving, images.indices.contains(selectedIndex) else { return }
        isSaving = true
        let index = selectedIndex
        let source = images[index]
        let rotation = rotationDegrees
        let crop = cropMode
        let filter = selectedFilter
        Task {
            let rendered = await Task.detached(priority: .userInitiated) {
                FrameEditRenderer.render(image: source, rotationDegrees: rotation, cropMode: crop, filter: filter)
            }.value
            guard let rendered else {
                isSaving = false
                feedback = "Couldn’t render these edits. Please try again."
                return
            }
            onSave(index, rendered, filter)
            dismiss()
        }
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
                    .font(BoothType.editorial(13, relativeTo: .headline))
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

private struct BoothToast: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.boothOverlay.opacity(0.96), in: Capsule())
            .shadow(color: Color.boothInk.opacity(0.18), radius: 12, x: 0, y: 5)
            .accessibilityLabel(message)
    }
}

private struct GalleryShortcut: View {
    let firstImageFilename: String?
    let stripCount: Int
    let isDisabled: Bool
    let action: () -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        Button(action: action) {
            ZStack {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.boothBrown.opacity(0.14), lineWidth: 1))
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.boothPaper)
                        .frame(width: 42, height: 42)
                        .overlay {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.boothBrown.opacity(0.52))
                        }
                }
                if stripCount > 0 {
                    Text("\(stripCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.boothActionText)
                        .padding(3)
                        .background(Color.boothAction)
                        .clipShape(Circle())
                        .offset(x: 18, y: -18)
                }
            }
            .frame(width: 72, height: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel("Open photo strip gallery, \(stripCount) strips")
        .task(id: firstImageFilename) {
            guard let firstImageFilename else {
                thumbnail = nil
                return
            }
            let image = await Task.detached(priority: .userInitiated) {
                ImageStore.shared.loadThumbnail(firstImageFilename, maxPixelSize: 160)
            }.value
            guard !Task.isCancelled else { return }
            thumbnail = image
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Gallery View
// ─────────────────────────────────────────────────────────────────
private enum GallerySortOrder: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case oldest = "Oldest first"

    var id: String { rawValue }
}

struct GalleryView: View {
    @EnvironmentObject var vm: BoothViewModel
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.horizontalSizeClass) var hSC
    @State private var deleteTarget: PhotoStrip? = nil
    @State private var deletePermanently = false
    @State private var confirmBulkPermanentDelete = false

    private var isDeleteAlertPresented: Binding<Bool> {
        Binding(
            get: { deleteTarget != nil || confirmBulkPermanentDelete },
            set: { isPresented in
                if !isPresented { clearDeleteAlert() }
            }
        )
    }

    @State private var selectedStrip: PhotoStrip? = nil
    @State private var favoritesOnly = false
    @State private var showingTrash = false
    @State private var selectedAlbumName: String?
    @State private var showingAlbumManager = false
    @State private var isSelectionMode = false
    @State private var selectedStripIDs: Set<UUID> = []
    @State private var searchText = ""
    @State private var sortOrder = GallerySortOrder.newest
    @State private var saveFeedback: String?
    @State private var isSavingToPhotos = false
    @State private var isImportingPhotos = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var feedbackID = UUID()

    var displayedStrips: [PhotoStrip] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = vm.strips.filter { !$0.isPermanentlyDeleted && $0.isTrashed == showingTrash }
        if favoritesOnly && !showingTrash { results = results.filter(\.isFavorite) }
        if let selectedAlbumName { results = results.filter { $0.albumName == selectedAlbumName } }
        if !query.isEmpty {
            results = results.filter { strip in
                let searchableText = [
                    strip.caption ?? "",
                    strip.filterDisplayName,
                    strip.frameFilterNames?.joined(separator: " ") ?? "",
                    strip.layoutName,
                    strip.themeName ?? "",
                    strip.albumName ?? "",
                    "\(strip.layout.count) photos",
                    strip.date.formatted(date: .abbreviated, time: .omitted)
                ]
                return searchableText.contains { $0.localizedCaseInsensitiveContains(query) }
            }
        }
        return results.sorted {
            sortOrder == .newest ? $0.date > $1.date : $0.date < $1.date
        }
    }

    private var selectedStrips: [PhotoStrip] {
        vm.strips.filter { selectedStripIDs.contains($0.id) && !$0.isPermanentlyDeleted }
    }

    private var indexedStrips: [(offset: Int, element: PhotoStrip)] {
        Array(displayedStrips.enumerated())
    }

    var columns: [GridItem] {
        hSC == .regular
            ? [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
    }

    private var galleryGrid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(indexedStrips, id: \.element.id) { index, strip in
                    Button {
                        Haptics.shared.impact(.light)
                        if isSelectionMode {
                            toggleSelection(strip)
                        } else {
                            selectedStrip = strip
                        }
                    } label: {
                        GalleryCard(strip: strip, index: index)
                            .overlay(alignment: .topLeading) {
                                if isSelectionMode {
                                    Image(systemName: selectedStripIDs.contains(strip.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 22, weight: .semibold))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Color.boothActionText, selectedStripIDs.contains(strip.id) ? Color.boothAction : Color.boothInk.opacity(0.4))
                                        .padding(8)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo strip from \(strip.date.formatted(date: .abbreviated, time: .omitted)), \(strip.layout.count) photos")
                    .contextMenu {
                        GalleryStripContextMenu(
                            isInTrash: showingTrash,
                            isFavorite: strip.isFavorite,
                            albumNames: vm.albums,
                            isSaving: isSavingToPhotos,
                            onRestore: { vm.restoreFromTrash(strip) },
                            onDeletePermanently: {
                                deleteTarget = strip
                                deletePermanently = true
                            },
                            onFavorite: { vm.toggleFavorite(strip) },
                            onAssignAlbum: { vm.assign(strip, toAlbum: $0) },
                            onManageAlbums: { showingAlbumManager = true },
                            onSaveToPhotos: { saveStripToPhotos(strip) },
                            onMoveToTrash: {
                                deleteTarget = strip
                                deletePermanently = false
                            }
                        )
                    }
                }
            }
            .padding(16)
        }
    }

    private var galleryCanvas: some View {
        ZStack {
            Color.boothCream.ignoresSafeArea()
            galleryResults
            galleryProgressFeedback
        }
    }

    @ViewBuilder
    private var galleryResults: some View {
        if displayedStrips.isEmpty {
            galleryEmpty
        } else {
            galleryGrid
        }
    }

    @ViewBuilder
    private var galleryProgressFeedback: some View {
        if isSavingToPhotos || isImportingPhotos || saveFeedback != nil {
            BoothToast(message: toastMessage)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(1)
        }
    }

    private var toastMessage: String {
        if isSavingToPhotos { return "Saving to Photos…" }
        if isImportingPhotos { return "Building your strip…" }
        return saveFeedback ?? ""
    }

    var body: some View {
        NavigationStack {
            galleryCanvas
            .navigationTitle(showingTrash ? "Trash" : (favoritesOnly ? "Favorites" : (selectedAlbumName ?? "Your strips")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.boothRed).fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    GalleryToolbarControls(
                        selectedPhotoItems: $selectedPhotoItems,
                        isImportingPhotos: isImportingPhotos,
                        isSavingToPhotos: isSavingToPhotos,
                        isSelectionMode: $isSelectionMode,
                        selectedStripIDs: $selectedStripIDs,
                        showingTrash: $showingTrash,
                        favoritesOnly: $favoritesOnly,
                        selectedAlbumName: $selectedAlbumName,
                        showingAlbumManager: $showingAlbumManager,
                        sortOrder: $sortOrder,
                        albums: vm.albums
                    )
                }
            }
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(.boothRed)
            .alert("Confirm deletion", isPresented: isDeleteAlertPresented) {
                Button("Confirm", role: .destructive, action: confirmDelete)
                Button("Cancel", role: .cancel, action: clearDeleteAlert)
            } message: {
                Text("Items in Trash can be restored. Permanent deletion cannot be undone.")
            }
            .sheet(item: $selectedStrip) { strip in
                StripPreviewLoader(strip: strip)
            }
            .sheet(isPresented: $showingAlbumManager) {
                AlbumManagerSheet()
            }
            .onChange(of: selectedPhotoItems) { _, items in
                guard !items.isEmpty else { return }
                importPhotos(items)
            }
            .onChange(of: vm.albums) { _, albums in handleAlbumsChanged(albums) }
            .onChange(of: selectedAlbumName) { _, _ in handleAlbumFilterChanged() }
            .searchable(text: $searchText, prompt: "Caption, theme, or filter")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSelectionMode {
                    GallerySelectionBar(
                        selectedCount: selectedStripIDs.count,
                        showingTrash: showingTrash,
                        albums: vm.albums,
                        onFavorite: { setSelectedFavorite(true) },
                        onUnfavorite: { setSelectedFavorite(false) },
                        onSave: saveSelectedStrips,
                        onMoveToAlbum: moveSelectedToAlbum,
                        onTrash: moveSelectedToTrash,
                        onRestore: restoreSelectedStrips,
                        onDeletePermanently: { confirmBulkPermanentDelete = true },
                        onDone: endSelectionMode
                    )
                }
            }
        }
    }

    private func confirmDelete() {
        if confirmBulkPermanentDelete {
            deleteSelectedPermanently()
            clearDeleteAlert()
            return
        }
        guard let strip = deleteTarget else {
            clearDeleteAlert()
            return
        }
        if deletePermanently {
            vm.permanentlyDelete(strip)
        } else {
            vm.deleteStrip(strip)
        }
        clearDeleteAlert()
    }

    private func saveStripToPhotos(_ strip: PhotoStrip) {
        guard !isSavingToPhotos else { return }
        revenueCat.requestExportAccess {
            guard !isSavingToPhotos else { return }
            isSavingToPhotos = true
            vm.saveStoredStripToPhotos(strip) { success in
                isSavingToPhotos = false
                if success { revenueCat.recordSuccessfulExport() }
                showSaveFeedback(success)
            }
        }
    }

    private func clearDeleteAlert() {
        deleteTarget = nil
        deletePermanently = false
        confirmBulkPermanentDelete = false
    }

    private func showSaveFeedback(_ success: Bool) {
        showFeedback(success
                     ? "Saved to Photos"
                     : "Couldn’t save this strip. Check Photos access and try again.")
    }

    private func handleAlbumsChanged(_ albums: [String]) {
        guard let selected = selectedAlbumName, !albums.contains(selected) else { return }
        selectedAlbumName = nil
    }

    private func handleAlbumFilterChanged() {
        guard isSelectionMode else { return }
        selectedStripIDs.removeAll()
    }

    private func showFeedback(_ message: String) {
        let messageID = UUID()
        feedbackID = messageID
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            saveFeedback = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            guard feedbackID == messageID else { return }
            withAnimation(.easeOut(duration: 0.2)) { saveFeedback = nil }
        }
    }

    private func toggleSelection(_ strip: PhotoStrip) {
        if selectedStripIDs.contains(strip.id) {
            selectedStripIDs.remove(strip.id)
        } else {
            selectedStripIDs.insert(strip.id)
        }
        Haptics.shared.selection()
    }

    private func endSelectionMode() {
        isSelectionMode = false
        selectedStripIDs.removeAll()
    }

    private func setSelectedFavorite(_ favorite: Bool) {
        guard !selectedStripIDs.isEmpty else { return }
        vm.setFavorite(favorite, ids: selectedStripIDs)
        showFeedback(favorite ? "Added to favorites" : "Removed from favorites")
        endSelectionMode()
    }

    private func moveSelectedToTrash() {
        let count = selectedStrips.filter { !$0.isTrashed }.count
        guard count > 0 else { return }
        vm.moveToTrash(ids: selectedStripIDs)
        showFeedback("Moved \(count) strips to Trash")
        endSelectionMode()
    }

    private func restoreSelectedStrips() {
        let items = selectedStrips.filter(\.isTrashed)
        guard !items.isEmpty else { return }
        items.forEach(vm.restoreFromTrash)
        showFeedback("Restored \(items.count) strips")
        endSelectionMode()
    }

    private func deleteSelectedPermanently() {
        let ids = Set(selectedStrips.filter(\.isTrashed).map(\.id))
        guard !ids.isEmpty else { return }
        vm.permanentlyDelete(ids: ids)
        showFeedback("Permanently deleted \(ids.count) strips")
        endSelectionMode()
    }

    private func moveSelectedToAlbum(_ album: String?) {
        let eligible = Set(selectedStrips.filter { !$0.isTrashed }.map(\.id))
        guard !eligible.isEmpty else { return }
        vm.assign(ids: eligible, toAlbum: album)
        showFeedback(album.map { "Moved \(eligible.count) strips to \($0)" } ?? "Removed \(eligible.count) strips from albums")
        endSelectionMode()
    }

    private func saveSelectedStrips() {
        let items = selectedStrips.filter { !$0.isTrashed }
        guard !items.isEmpty, !isSavingToPhotos else { return }
        let startSaving: @MainActor @Sendable () -> Void = {
            isSavingToPhotos = true
            saveNextSelectedStrip(items, index: 0, savedCount: 0)
        }
        if items.count > 1 && !revenueCat.hasPremium {
            revenueCat.requestPremiumAccess(onUnlock: startSaving)
        } else {
            revenueCat.requestExportAccess(onUnlock: startSaving)
        }
    }

    private func saveNextSelectedStrip(_ items: [PhotoStrip], index: Int, savedCount: Int) {
        guard index < items.count else {
            isSavingToPhotos = false
            showFeedback(savedCount == items.count
                         ? "Saved \(savedCount) strips to Photos"
                         : "Saved \(savedCount) of \(items.count) strips")
            endSelectionMode()
            return
        }
        vm.saveStoredStripToPhotos(items[index]) { success in
            if success { revenueCat.recordSuccessfulExport() }
            saveNextSelectedStrip(items, index: index + 1, savedCount: savedCount + (success ? 1 : 0))
        }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty, !isImportingPhotos else { return }
        isImportingPhotos = true
        let selectedFilter = vm.selectedFilter
        let filterName = selectedFilter.rawValue

        Task {
            var photoData: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    photoData.append(data)
                }
            }

            let images = await Task.detached(priority: .userInitiated) {
                let context = CIContext()
                let filter = PhotoFilter(rawValue: filterName) ?? .natural
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048
                ]
                return photoData.compactMap { data -> UIImage? in
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                        return nil
                    }
                    let image = UIImage(cgImage: cgImage)
                    guard filter != .natural,
                          let filtered = filter.apply(to: CIImage(cgImage: cgImage), context: context) else {
                        return image
                    }
                    return filtered
                }
            }.value

            selectedPhotoItems = []
            guard images.count == items.count else {
                isImportingPhotos = false
                showFeedback("Some selected photos couldn’t be read. Please choose them again.")
                return
            }
            guard (2...4).contains(images.count) else {
                isImportingPhotos = false
                showFeedback("Choose 2–4 photos to make a strip.")
                return
            }

            vm.createImportedStrip(images: images, filter: selectedFilter) { strip in
                isImportingPhotos = false
                guard let strip else {
                    showFeedback("Your strip couldn’t be created. Please try again.")
                    return
                }
                favoritesOnly = false
                selectedStrip = strip
                Haptics.shared.notification(.success)
            }
        }
    }

    @ViewBuilder
    private var galleryEmptyArtwork: some View {
        if !hasSearch && !showingTrash && !favoritesOnly {
            Image("BoothEmptyStrip")
                .resizable()
                .scaledToFit()
                .frame(width: 104, height: 292)
                .shadow(color: Color.boothInk.opacity(0.18), radius: 14, x: 0, y: 8)
                .accessibilityHidden(true)
                .padding(.bottom, 4)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.boothPaper)
                    .frame(width: 76, height: 76)
                Image(systemName: hasSearch ? "magnifyingglass" : (showingTrash ? "trash" : "heart"))
                    .font(.system(size: 29, weight: .regular))
                    .foregroundStyle(Color.boothRed)
            }
            .padding(.bottom, 4)
        }
    }

    var galleryEmpty: some View {
        VStack(spacing: 14) {
            galleryEmptyArtwork

            Text(hasSearch ? "No matching strips" : (showingTrash ? "Trash is empty" : (favoritesOnly ? "No favorites yet" : "Your first strip starts here")))
                .font(BoothType.editorial(23, relativeTo: .title2))
                .foregroundStyle(Color.boothInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(hasSearch
                 ? "Try a different caption, theme, filter, or date."
                 : (showingTrash
                    ? "Strips you move here stay available until you delete them permanently."
                    : (favoritesOnly
                       ? "Tap the heart on any strip to keep it close."
                       : "Set the timer, find your pose, and we’ll save every frame here.")))
                .font(.body)
                .foregroundStyle(Color.boothBrown.opacity(0.8))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 300)
                .fixedSize(horizontal: false, vertical: true)

            if hasSearch {
                Button {
                    searchText = ""
                } label: {
                    Label("Clear search", systemImage: "xmark.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.boothRed)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 13)
                        .background(Color.boothPaper, in: Capsule())
                        .frame(minHeight: BoothSpacing.minimumTapTarget)
                }
                .padding(.top, 8)
            } else if !favoritesOnly && !showingTrash {
                Button {
                    dismiss()
                } label: {
                    Label("Back to the booth", systemImage: "camera")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 13)
                        .background(Color.boothAction, in: Capsule())
                        .frame(minHeight: 52)
                }
                .padding(.top, 8)
            }
        }
        .padding(28)
    }

    private var hasSearch: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct GalleryToolbarControls: View {
    @Binding var selectedPhotoItems: [PhotosPickerItem]
    let isImportingPhotos: Bool
    let isSavingToPhotos: Bool
    @Binding var isSelectionMode: Bool
    @Binding var selectedStripIDs: Set<UUID>
    @Binding var showingTrash: Bool
    @Binding var favoritesOnly: Bool
    @Binding var selectedAlbumName: String?
    @Binding var showingAlbumManager: Bool
    @Binding var sortOrder: GallerySortOrder
    let albums: [String]

    @ViewBuilder
    var body: some View {
        if !showingTrash {
            PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 4, matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .foregroundStyle(Color.boothRed)
            }
            .accessibilityLabel("Create a strip from Photos")
            .disabled(isImportingPhotos || isSavingToPhotos || isSelectionMode)
        }

        GalleryOptionsMenu(
            isSelectionMode: $isSelectionMode,
            selectedStripIDs: $selectedStripIDs,
            showingTrash: $showingTrash,
            favoritesOnly: $favoritesOnly,
            selectedAlbumName: $selectedAlbumName,
            showingAlbumManager: $showingAlbumManager,
            sortOrder: $sortOrder,
            albums: albums
        )
    }
}

private struct GalleryOptionsMenu: View {
    @Binding var isSelectionMode: Bool
    @Binding var selectedStripIDs: Set<UUID>
    @Binding var showingTrash: Bool
    @Binding var favoritesOnly: Bool
    @Binding var selectedAlbumName: String?
    @Binding var showingAlbumManager: Bool
    @Binding var sortOrder: GallerySortOrder
    let albums: [String]

    var body: some View {
        Menu {
            Button(action: toggleSelectionMode) {
                Label(isSelectionMode ? "Done selecting" : "Select strips",
                      systemImage: isSelectionMode ? "checkmark" : "checkmark.circle")
            }
            Button(action: toggleTrash) {
                Label(showingTrash ? "Show photo strips" : "Open Trash", systemImage: "trash")
            }
            if !showingTrash {
                GalleryAlbumFilterMenu(
                    selectedAlbumName: $selectedAlbumName,
                    favoritesOnly: $favoritesOnly,
                    showingAlbumManager: $showingAlbumManager,
                    albums: albums
                )
                GallerySortMenu(sortOrder: $sortOrder)
                Button(action: toggleFavorites) {
                    Label(favoritesOnly ? "Show all strips" : "Show favorites",
                          systemImage: favoritesOnly ? "heart.fill" : "heart")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(Color.boothRed)
        }
        .accessibilityLabel("Gallery options")
    }

    private func toggleSelectionMode() {
        isSelectionMode.toggle()
        if !isSelectionMode { selectedStripIDs.removeAll() }
    }

    private func toggleTrash() {
        showingTrash.toggle()
        isSelectionMode = false
        selectedStripIDs.removeAll()
        favoritesOnly = false
        selectedAlbumName = nil
    }

    private func toggleFavorites() {
        favoritesOnly.toggle()
        if favoritesOnly { selectedAlbumName = nil }
    }
}

private struct GalleryAlbumFilterMenu: View {
    @Binding var selectedAlbumName: String?
    @Binding var favoritesOnly: Bool
    @Binding var showingAlbumManager: Bool
    let albums: [String]

    var body: some View {
        Menu {
            Button(action: { selectedAlbumName = nil }) {
                Label("All strips", systemImage: selectedAlbumName == nil ? "checkmark" : "square.stack")
            }
            ForEach(albums, id: \.self) { album in
                Button(action: { select(album) }) {
                    Label(album, systemImage: selectedAlbumName == album ? "checkmark" : "folder")
                }
            }
            Divider()
            Button(action: { showingAlbumManager = true }) {
                Label("Manage albums", systemImage: "folder.badge.gearshape")
            }
        } label: {
            Label(selectedAlbumName ?? "Albums", systemImage: "folder")
        }
    }

    private func select(_ album: String) {
        selectedAlbumName = album
        favoritesOnly = false
    }
}

private struct GallerySortMenu: View {
    @Binding var sortOrder: GallerySortOrder

    var body: some View {
        Menu {
            ForEach(GallerySortOrder.allCases) { order in
                Button(action: { sortOrder = order }) {
                    Label(order.rawValue,
                          systemImage: sortOrder == order ? "checkmark" : "arrow.up.arrow.down")
                }
            }
        } label: {
            Label("Sort by", systemImage: "arrow.up.arrow.down")
        }
    }
}

private struct GalleryStripContextMenu: View {
    let isInTrash: Bool
    let isFavorite: Bool
    let albumNames: [String]
    let isSaving: Bool
    let onRestore: () -> Void
    let onDeletePermanently: () -> Void
    let onFavorite: () -> Void
    let onAssignAlbum: (String?) -> Void
    let onManageAlbums: () -> Void
    let onSaveToPhotos: () -> Void
    let onMoveToTrash: () -> Void

    @ViewBuilder
    var body: some View {
        if isInTrash {
            Button(action: onRestore) {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive, action: onDeletePermanently) {
                Label("Delete permanently", systemImage: "trash.slash")
            }
        } else {
            Button(action: onFavorite) {
                Label(isFavorite ? "Unfavorite" : "Favorite",
                      systemImage: isFavorite ? "heart.slash" : "heart")
            }
            AlbumAssignmentMenu(albums: albumNames, onAssign: onAssignAlbum, onManage: onManageAlbums)
            Button(action: onSaveToPhotos) {
                Label("Save to Photos", systemImage: "square.and.arrow.down")
            }
            .disabled(isSaving)
            Button(role: .destructive, action: onMoveToTrash) {
                Label("Move to Trash", systemImage: "trash")
            }
        }
    }
}

private struct AlbumAssignmentMenu: View {
    let albums: [String]
    let onAssign: (String?) -> Void
    let onManage: () -> Void

    var body: some View {
        Menu {
            Button(action: { onAssign(nil) }) {
                Label("No album", systemImage: "folder")
            }
            ForEach(albums, id: \.self) { album in
                Button(action: { onAssign(album) }) {
                    Label(album, systemImage: "folder")
                }
            }
            Divider()
            Button(action: onManage) {
                Label("Manage albums", systemImage: "folder.badge.gearshape")
            }
        } label: {
            Label("Move to album", systemImage: "folder")
        }
    }
}

private struct GallerySelectionBar: View {
    let selectedCount: Int
    let showingTrash: Bool
    let albums: [String]
    let onFavorite: () -> Void
    let onUnfavorite: () -> Void
    let onSave: () -> Void
    let onMoveToAlbum: (String?) -> Void
    let onTrash: () -> Void
    let onRestore: () -> Void
    let onDeletePermanently: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text("\(selectedCount) selected")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.boothInk)
            Spacer()
            Menu {
                if showingTrash {
                    Button(action: onRestore) {
                        Label("Restore selected", systemImage: "arrow.uturn.backward")
                    }
                    Button(role: .destructive, action: onDeletePermanently) {
                        Label("Delete selected permanently", systemImage: "trash.slash")
                    }
                } else {
                    Button(action: onFavorite) {
                        Label("Favorite selected", systemImage: "heart")
                    }
                    Button(action: onUnfavorite) {
                        Label("Unfavorite selected", systemImage: "heart.slash")
                    }
                    Divider()
                    Button(action: onSave) {
                        Label("Save selected to Photos", systemImage: "square.and.arrow.down")
                    }
                    Menu {
                        Button("No album", systemImage: "folder", action: { onMoveToAlbum(nil) })
                        ForEach(albums, id: \.self) { album in
                            Button(album, systemImage: "folder", action: { onMoveToAlbum(album) })
                        }
                    } label: {
                        Label("Move selected to album", systemImage: "folder.badge.plus")
                    }
                    Button(role: .destructive, action: onTrash) {
                        Label("Move selected to Trash", systemImage: "trash")
                    }
                }
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(minHeight: 44)
            }
            .disabled(selectedCount == 0)
            Button("Done", action: onDone)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.boothRed)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .background(Color.boothPaper)
        .overlay(alignment: .top) { Divider().overlay(Color.boothBrown.opacity(0.15)) }
    }
}

private struct AlbumManagerSheet: View {
    @EnvironmentObject private var vm: BoothViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var newAlbumName = ""
    @State private var renameTarget: String?
    @State private var feedback: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Create an album") {
                    HStack(spacing: 10) {
                        TextField("Album name", text: $newAlbumName)
                            .accessibilityLabel("New album name")
                            .onSubmit(createAlbum)
                        Button("Add", action: createAlbum)
                            .fontWeight(.semibold)
                            .disabled(newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let feedback {
                        Text(feedback)
                            .font(.footnote)
                            .foregroundStyle(Color.boothRed)
                    }
                }

                Section("Your albums") {
                    if vm.albums.isEmpty {
                        Text("Albums you create will appear here.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.albums, id: \.self) { album in
                            HStack(spacing: 12) {
                                Image(systemName: "folder")
                                    .foregroundStyle(Color.boothGold)
                                Text(album)
                                Spacer()
                                Menu {
                                    Button("Rename") { renameTarget = album }
                                    Button(role: .destructive) { vm.deleteAlbum(album) } label: {
                                        Label("Delete album", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 44, height: 44)
                                        .foregroundStyle(Color.boothBrown)
                                }
                                .accessibilityLabel("Options for \(album)")
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.boothCream)
            .navigationTitle("Manage albums")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.boothRed)
                }
            }
            .sheet(isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                if let renameTarget {
                    AlbumRenameSheet(albumName: renameTarget)
                }
            }
        }
    }

    private func createAlbum() {
        guard vm.createAlbum(named: newAlbumName) else {
            feedback = "Enter a unique album name."
            return
        }
        newAlbumName = ""
        feedback = nil
        Haptics.shared.notification(.success)
    }
}

private struct AlbumRenameSheet: View {
    @EnvironmentObject private var vm: BoothViewModel
    @Environment(\.dismiss) private var dismiss
    let albumName: String
    @State private var newName: String

    init(albumName: String) {
        self.albumName = albumName
        _newName = State(initialValue: albumName)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Album name", text: $newName)
                    .accessibilityLabel("Album name")
            }
            .navigationTitle("Rename album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if vm.renameAlbum(from: albumName, to: newName) { dismiss() }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Gallery Card
// ─────────────────────────────────────────────────────────────────
struct GalleryCard: View {
    let strip: PhotoStrip
    var index: Int = 0
    @State private var images: [UIImage] = []
    @State private var appeared = false

    private var imageNames: [String] {
        Array(strip.imageFilenames.prefix(strip.layout.count))
    }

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
                            .frame(height: 76)
                            .clipped()
                    } else {
                        Color.boothPaper.frame(maxWidth: .infinity).frame(height: 76)
                    }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 6)

            // Footer bar
            HStack(spacing: 5) {
                Image(systemName: strip.isFavorite ? "heart.fill" : "calendar")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(strip.theme.accent)
                Text(strip.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.boothBrown.opacity(0.85))
                Spacer(minLength: 2)
                Text(strip.filterDisplayName)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.boothBrown.opacity(0.62))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(strip.theme.background)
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
                    .background(Color.boothAction)
                    .clipShape(Circle())
                    .padding(6)
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.9).delay(min(Double(index) * 0.045, 0.27))) {
                appeared = true
            }
        }
        .task(id: imageNames) {
            let names = imageNames
            let thumbnails = await Task.detached(priority: .userInitiated) {
                names.compactMap { ImageStore.shared.loadThumbnail($0, maxPixelSize: 256) }
            }.value
            guard !Task.isCancelled else { return }
            images = thumbnails
        }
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
                Text(strip.filterDisplayName + " · " + strip.layout.rawValue)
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
        .task(id: strip.imageFilenames.first) {
            guard let name = strip.imageFilenames.first else {
                firstImage = nil
                return
            }
            let thumbnail = await Task.detached(priority: .userInitiated) {
                ImageStore.shared.loadThumbnail(name, maxPixelSize: 160)
            }.value
            guard !Task.isCancelled else { return }
            firstImage = thumbnail
        }
    }
}

private struct StripPreviewLoader: View {
    @Environment(\.dismiss) private var dismiss
    let strip: PhotoStrip
    @State private var images: [UIImage] = []
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                unavailableContent(isLoading: true)
            } else if images.isEmpty {
                unavailableContent(isLoading: false)
            } else {
                StripPreviewSheet(strip: strip, images: images)
            }
        }
        .task(id: strip.imageFilenames) {
            isLoading = true
            let names = strip.imageFilenames
            let loadedImages = await Task.detached(priority: .userInitiated) {
                names.compactMap { ImageStore.shared.load($0) }
            }.value
            guard !Task.isCancelled else { return }
            images = loadedImages
            isLoading = false
        }
    }

    private func unavailableContent(isLoading: Bool) -> some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                if isLoading {
                    ProgressView("Loading your strip…")
                        .tint(Color.boothRed)
                        .foregroundStyle(Color.boothBrown)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(Color.boothRed)
                        Text("Photos unavailable")
                            .font(BoothType.editorial(22, relativeTo: .title2))
                            .foregroundStyle(Color.boothInk)
                        Text("The images for this strip could not be loaded from this device.")
                        .font(.body)
                            .foregroundStyle(Color.boothBrown.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 280)
                    }
                    .padding(28)
                }
            }
            .navigationTitle("Your Strip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.boothRed)
                        .fontWeight(.semibold)
                }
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
                Color.boothCream.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack(spacing: 7) {
                        Image(systemName: "hand.draw")
                            .foregroundStyle(Color.boothRed)
                        Text("Drag to move · pinch to resize")
                            .foregroundStyle(Color.boothBrown.opacity(0.78))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.vertical, 12)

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
                    .foregroundColor(.boothRed).fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") {
                        stickers.removeAll()
                        Haptics.shared.impact(.rigid)
                    }
                    .foregroundColor(.boothRed.opacity(stickers.isEmpty ? 0.3 : 1))
                    .disabled(stickers.isEmpty)
                }
            }
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(.boothRed)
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
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                            stickers.append(Sticker(symbol: p))
                        }
                    } label: {
                        Text(p)
                            .font(.system(size: 34))
                            .frame(width: 52, height: 52)
                            .background(Color.boothPaper)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Color.boothCream)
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
                        sticker.x = min(max(sticker.x + Double(value.translation.width / canvas.width), 0.06), 0.94)
                        sticker.y = min(max(sticker.y + Double(value.translation.height / canvas.height), 0.06), 0.94)
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in
                        sticker.scale = min(max(sticker.scale * Double(value.magnification), 0.08), 0.34)
                    }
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
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @AppStorage(BoothDefaults.countdown) private var countdown = BoothDefaults.defaultCountdown
    @AppStorage(BoothDefaults.shotGap)   private var shotGap   = BoothDefaults.defaultShotGap
    @AppStorage(BoothDefaults.flashMode) private var flash     = BoothFlashMode.off
    @AppStorage(BoothDefaults.posePrompts) private var posePromptsEnabled = false
    @AppStorage(BoothDefaults.cloudSyncEnabled) private var cloudSyncEnabled = false
    @AppStorage(BoothDefaults.cloudSyncWarning) private var cloudSyncWarning = ""
    @State private var showPrivacyPolicy = false
    @State private var isShowingFeedbackComposer = false
    @State private var isShowingMailUnavailable = false
    @State private var isRestoringPurchases = false
    @State private var restoreMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Make it yours")
                                .font(BoothType.editorial(27, relativeTo: .title))
                                .foregroundStyle(Color.boothInk)
                            Text("Your choices are saved automatically.")
                                .font(.body)
                                .foregroundStyle(Color.boothBrown.opacity(0.76))
                        }
                        .padding(.bottom, 4)

                        proCard
                        countdownCard
                        posePromptsCard
                        pacingCard
                        flashCard
                        cloudSyncCard
                        privacyCard
                        feedbackCard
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
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(.boothRed)
            .sheet(isPresented: $showPrivacyPolicy) {
                BoothPrivacyPolicyView()
            }
            .sheet(isPresented: $revenueCat.isShowingSettingsPaywall, onDismiss: {
                revenueCat.cancelPendingAccessAction()
            }) {
                RevenueCatPaywallSheet()
            }
            .alert("Purchases unavailable", isPresented: $revenueCat.isShowingSettingsConfigurationAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Add the RevenueCat public iOS key to RevenueCat.local.xcconfig, then rebuild the app.")
            }
            .onChange(of: cloudSyncEnabled) { _, enabled in
                CloudSync.shared.setEnabled(enabled)
            }
        }
    }

    private var proCard: some View {
        settingCard(
            title: revenueCat.hasPremium ? "Photo Booth Pro is on" : "Make every strip your own",
            detail: revenueCat.hasPremium
                ? "Your premium filters, themes, and animated exports are unlocked."
                : "Your first export is free. Pro unlocks unlimited strip and photo exports, every filter and theme, GIFs, and boomerang videos.",
            icon: revenueCat.hasPremium ? "checkmark.seal.fill" : "sparkles"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !revenueCat.hasPremium {
                    Button {
                        revenueCat.requestPremiumAccess(presentation: .settings)
                    } label: {
                        Text("Explore Photo Booth Pro")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.boothActionText)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.boothAction, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(BoothPressStyle())
                }

                Button {
                    Task {
                        isRestoringPurchases = true
                        let restored = await revenueCat.restorePurchases(presentation: .settings)
                        isRestoringPurchases = false
                        restoreMessage = restored
                            ? "Your Photo Booth Pro access is restored."
                            : "No active Photo Booth Pro purchase was found."
                    }
                } label: {
                    HStack(spacing: 7) {
                        if isRestoringPurchases {
                            ProgressView().controlSize(.small)
                        }
                        Text(isRestoringPurchases ? "Restoring…" : "Restore purchases")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                .disabled(isRestoringPurchases)

                if let restoreMessage {
                    Text(restoreMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.boothBrown.opacity(0.78))
                }
            }
        }
    }

    private var countdownCard: some View {
        settingCard(title: "Photo timer", detail: "Choose an instant, preset, or custom countdown.", icon: "timer") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Countdown", selection: countdownPreset) {
                    Text("Off").tag(0)
                    Text("3s").tag(3)
                    Text("5s").tag(5)
                    Text("10s").tag(10)
                    Text("Custom").tag(-1)
                }
                .pickerStyle(.menu)

                if countdown != 0 && ![3, 5, 10].contains(countdown) {
                    VStack(alignment: .leading, spacing: 7) {
                        Slider(value: Binding(
                            get: { Double(countdown) },
                            set: { countdown = Int($0.rounded()) }
                        ), in: 1...15, step: 1)
                        .tint(.boothRed)
                        Text("\(countdown) seconds")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.boothBrown.opacity(0.7))
                    }
                }
            }
        }
    }

    private var countdownPreset: Binding<Int> {
        Binding(
            get: { [0, 3, 5, 10].contains(countdown) ? countdown : -1 },
            set: { selection in
                if selection == -1 {
                    if [0, 3, 5, 10].contains(countdown) { countdown = 7 }
                } else {
                    countdown = selection
                }
            }
        )
    }

    private var posePromptsCard: some View {
        settingCard(title: "Pose prompts", detail: "A playful idea before each frame.", icon: "sparkles") {
            Toggle("Show pose prompts", isOn: $posePromptsEnabled)
                .tint(.boothRed)
        }
    }

    private var pacingCard: some View {
        settingCard(title: "Time between photos", detail: "A little breathing room between poses.", icon: "metronome") {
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
        settingCard(title: "Camera flash", detail: "Used when the selected camera supports flash.", icon: "bolt.fill") {
            Picker("Flash", selection: $flash) {
                ForEach(BoothFlashMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var cloudSyncCard: some View {
        settingCard(
            title: "iCloud sync",
            detail: CloudSync.shared.isAvailable
                ? "Sync your strips and originals through your personal iCloud account."
                : "Sign in to iCloud on a supported build to sync across devices.",
            icon: "icloud"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Sync to iCloud", isOn: $cloudSyncEnabled)
                    .tint(.boothRed)
                    .disabled(!CloudSync.shared.isAvailable)
                Text(CloudSync.shared.isAvailable
                     ? (cloudSyncEnabled ? "On. New and changed strips will sync." : "Off. Your strips stay on this device.")
                     : "iCloud isn’t available in this build or account.")
                    .font(.footnote)
                    .foregroundStyle(Color.boothBrown.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
                if cloudSyncEnabled && !cloudSyncWarning.isEmpty {
                    Label(cloudSyncWarning, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.boothRedDeep)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var privacyCard: some View {
        settingCard(title: "Privacy & data", detail: "How your photos and settings are used.", icon: "hand.raised.fill") {
            Button("Read privacy policy") { showPrivacyPolicy = true }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.boothRed)
                .accessibilityIdentifier("privacyPolicyButton")
        }
    }

    private var feedbackCard: some View {
        settingCard(title: "Send feedback", detail: "Share an idea or tell us how Photo Booth is working for you.", icon: "envelope.fill") {
            Button {
                if MFMailComposeViewController.canSendMail() {
                    isShowingFeedbackComposer = true
                } else {
                    isShowingMailUnavailable = true
                }
            } label: {
                Label("Send Feedback", systemImage: "paperplane.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("sendFeedbackButton")
        }
        .sheet(isPresented: $isShowingFeedbackComposer) {
            BoothFeedbackMailComposer(isPresented: $isShowingFeedbackComposer)
        }
        .alert("Mail isn’t set up", isPresented: $isShowingMailUnavailable) {
            Button("Copy feedback email") {
                UIPasteboard.general.string = BoothFeedbackContact.email
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Set up Mail to send feedback, or email \(BoothFeedbackContact.email) directly.")
        }
    }

    private func settingCard<Content: View>(
        title: String,
        detail: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.boothRed)
                    .frame(width: 34, height: 34)
                    .background(Color.boothRed.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Color.boothInk)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.boothBrown.opacity(0.76))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct BoothPrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.boothCream.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text("Your photos belong to you.")
                            .font(BoothType.editorial(28, relativeTo: .title))
                            .foregroundStyle(Color.boothInk)

                        policySection("Photos on this device", text: "Photo Booth stores the strips you create in the app’s private storage. They stay on this device until you delete them. Photos you save to the Photos app are separate copies; deleting a strip in Photo Booth does not remove those exported copies.")

                        policySection("Camera and photo access", text: "Camera access is used to take the frames in a booth session. You can import only the photos you select with Apple’s photo picker. Photo Library add access is used only when you choose to save a strip, GIF, or video to Photos. Capturing and editing strips in the app do not require photo-library access.")

                        policySection("iCloud sync", text: "iCloud sync is off until you enable it in Settings. When enabled and available, strip details, album names, and strip images are copied to your personal iCloud account so your booth library can sync between your devices. Turning sync off stops future syncing; copies already in iCloud remain there. Re-enable sync and delete a strip in the app to send that deletion to your other devices.")

                        policySection("Sharing and analytics", text: "Photo Booth does not include an account, advertising, or analytics service. If you choose Share, iOS presents the system share sheet and sends the selected item only to the destination you choose.")

                        policySection("Your choices", text: "You can deny camera or Photos permissions in iOS Settings. You can delete strips from the app’s gallery. When iCloud sync is off, your local strips remain on this device.")
                    }
                    .padding(22)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .navigationTitle("Privacy Policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.boothRed)
                }
            }
            .toolbarBackground(Color.boothCream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private func policySection(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.boothInk)
            Text(text)
                .font(.body)
                .foregroundStyle(Color.boothBrown.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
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
            Color.boothOverlay.opacity(0.98)
            VStack(spacing: 18) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 44, weight: .thin))
                    .foregroundColor(.boothGold)
                Text("Camera Access Required")
                    .font(BoothType.editorial(20, relativeTo: .title2))
                    .foregroundColor(Color.boothOverlayText)
                Text("Please enable camera access\nin Settings to use Photo Booth.")
                    .font(.body)
                    .foregroundColor(Color.boothOverlayText.opacity(0.72))
                    .multilineTextAlignment(.center)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Open Settings")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.boothInkFixed)
                        .padding(.horizontal, 28).padding(.vertical, 14)
                        .background(Color.boothGold)
                        .clipShape(Capsule())
                }
            }
            .padding(40)
        }
    }
}

private struct CameraUnavailableView: View {
    var body: some View {
        ZStack {
            Color.boothOverlay.opacity(0.96)
            VStack(spacing: 14) {
                Image(systemName: "camera.metering.unknown")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(Color.boothGold)
                Text("Camera unavailable")
                    .font(BoothType.editorial(20, relativeTo: .title2))
                    .foregroundStyle(Color.boothActionText)
                Text("No compatible camera is available on this device.")
                    .font(.body)
                    .foregroundStyle(Color.boothOverlayText.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 260)
            }
            .padding(32)
        }
    }
}
