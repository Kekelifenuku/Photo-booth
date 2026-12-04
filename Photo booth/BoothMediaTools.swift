import AVFoundation
import CoreImage
import CoreVideo
import UIKit

enum FrameCropMode: String, CaseIterable, Identifiable, Sendable {
    case original = "Original"
    case square = "Square"
    case portrait = "Portrait"
    case landscape = "Landscape"

    var id: String { rawValue }
    nonisolated var aspectRatio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .portrait: return 3.0 / 4.0
        case .landscape: return 4.0 / 3.0
        }
    }
}

nonisolated enum FrameEditRenderer {
    static func render(
        image: UIImage,
        rotationDegrees: Int,
        cropMode: FrameCropMode,
        filter: PhotoFilter
    ) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        var source = CIImage(cgImage: cgImage)

        if rotationDegrees % 360 != 0 {
            let radians = CGFloat(rotationDegrees) * .pi / 180
            let rotated = source.transformed(by: CGAffineTransform(rotationAngle: radians))
            let bounds = rotated.extent
            source = rotated.transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
        }

        let cropRect = centerCrop(source.extent, aspectRatio: cropMode.aspectRatio)
        let cropped = source.cropped(to: cropRect)
        let output = filter.ciOutput(for: cropped).cropped(to: cropRect)
        let context = CIContext()
        guard let result = context.createCGImage(output, from: cropRect) else { return nil }
        return UIImage(cgImage: result)
    }

    private static func centerCrop(_ rect: CGRect, aspectRatio: CGFloat?) -> CGRect {
        guard let aspectRatio, rect.width > 0, rect.height > 0 else { return rect }
        let sourceRatio = rect.width / rect.height
        if sourceRatio > aspectRatio {
            let width = rect.height * aspectRatio
            return CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: rect.height)
        }
        let height = rect.width / aspectRatio
        return CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
    }
}

nonisolated enum BoomerangVideoRenderer {
    static func render(images: [UIImage], to outputURL: URL, completion: @escaping (URL?) -> Void) {
        guard images.count >= 2,
              let firstImage = images.first?.cgImage else {
            completion(nil)
            return
        }

        let maxDimension = 1080
        let scale = min(1, CGFloat(maxDimension) / CGFloat(max(firstImage.width, firstImage.height)))
        let width = max(2, Int((CGFloat(firstImage.width) * scale).rounded(.down)) / 2 * 2)
        let height = max(2, Int((CGFloat(firstImage.height) * scale).rounded(.down)) / 2 * 2)
        let turnaroundFrames = images + Array(images.dropLast().reversed())
        let frames = turnaroundFrames.flatMap { Array(repeating: $0, count: 3) }
        let queue = DispatchQueue(label: "booth.boomerang.writer", qos: .userInitiated)

        queue.async {
            do {
                let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height
                ])
                input.expectsMediaDataInRealTime = false
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: input,
                    sourcePixelBufferAttributes: [
                        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                        kCVPixelBufferWidthKey as String: width,
                        kCVPixelBufferHeightKey as String: height,
                        kCVPixelBufferCGImageCompatibilityKey as String: true,
                        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                        kCVPixelBufferIOSurfacePropertiesKey as String: [:]
                    ]
                )
                guard writer.canAdd(input) else {
                    try? FileManager.default.removeItem(at: outputURL)
                    completion(nil)
                    return
                }
                writer.add(input)
                guard writer.startWriting() else {
                    try? FileManager.default.removeItem(at: outputURL)
                    completion(nil)
                    return
                }
                writer.startSession(atSourceTime: .zero)

                let frameDuration = CMTime(value: 1, timescale: 12)
                var frameIndex = 0
                input.requestMediaDataWhenReady(on: queue) {
                    while input.isReadyForMoreMediaData && frameIndex < frames.count {
                        guard let pixelBuffer = makePixelBuffer(from: frames[frameIndex], width: width, height: height),
                              adaptor.append(pixelBuffer, withPresentationTime: CMTimeMultiply(frameDuration, multiplier: Int32(frameIndex))) else {
                            writer.cancelWriting()
                            try? FileManager.default.removeItem(at: outputURL)
                            completion(nil)
                            return
                        }
                        frameIndex += 1
                    }

                    guard frameIndex == frames.count else { return }
                    input.markAsFinished()
                    writer.finishWriting {
                        let succeeded = writer.status == .completed
                        if !succeeded { try? FileManager.default.removeItem(at: outputURL) }
                        completion(succeeded ? outputURL : nil)
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                completion(nil)
            }
        }
    }

    private static func makePixelBuffer(from image: UIImage, width: Int, height: Int) -> CVPixelBuffer? {
        guard let cgImage = image.cgImage else { return nil }
        var pixelBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer,
              CVPixelBufferLockBaseAddress(pixelBuffer, []) == kCVReturnSuccess,
              let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let scale = max(CGFloat(width) / CGFloat(cgImage.width), CGFloat(height) / CGFloat(cgImage.height))
        let drawWidth = CGFloat(cgImage.width) * scale
        let drawHeight = CGFloat(cgImage.height) * scale
        let drawRect = CGRect(x: (CGFloat(width) - drawWidth) / 2,
                              y: (CGFloat(height) - drawHeight) / 2,
                              width: drawWidth,
                              height: drawHeight)
        context.interpolationQuality = .high
        context.draw(cgImage, in: drawRect)
        return pixelBuffer
    }
}
