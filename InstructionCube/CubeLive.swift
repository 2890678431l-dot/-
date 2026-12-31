import UIKit
import AVFoundation
import Photos
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

// 自定义 Live 动图壁纸（1.8.18）
// 系统不让 App / 快捷指令直接设 Live Photo 墙纸，所以这里只做：
// 选视频/GIF/实况照片 -> 待办卡逐帧合成 -> 生成真 Live Photo 存相册 -> 用户手动设锁屏。
// 静态刷新快捷指令照常保留；选好的动图封面帧同时设为自定义背景，静态刷新背景一致。

struct CubeLiveError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum CubeLive {
    static let outputSize = CGSize(width: 1080, height: 2340)
    static let maxSeconds: Double = 3

    // MARK: - 源文件（App Group 容器，统一存成 MOV）

    static func sourceURL() -> URL? {
        // 证书不支持 App Group 时容器为 nil（真机已踩），动图源只在主 App 用，
        // 退到 App 自己的 Documents 存，不影响生成。
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: CubeStore.suite) {
            return group.appendingPathComponent("cube-live-source.mov")
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("cube-live-source.mov")
    }

    static func hasSource() -> Bool {
        guard let url = sourceURL(),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.intValue > 0
    }

    private static func saveSource(from tempURL: URL) throws -> URL {
        guard let dest = sourceURL() else { throw CubeLiveError(message: "存不了动图，重启 App 再试") }
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
        try fm.copyItem(at: tempURL, to: dest)
        return dest
    }

    // MARK: - 选动图

    private static var pickerDelegate: CubeLivePickerDelegate?

    static func pick(from presenter: UIViewController,
                     completion: @escaping (Result<String, CubeLiveError>) -> Void) {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .any(of: [.videos, .livePhotos, .images])
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        let delegate = CubeLivePickerDelegate { result in
            pickerDelegate = nil
            completion(result)
        }
        pickerDelegate = delegate
        picker.delegate = delegate
        // 注意：webVC 本身不在视图层级里（只有它的 webView 被挂到 tab 页上），
        // 从 presenter 直接 present 会静默失败。必须从 key window 的 root 一路找到最顶层再弹。
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var top: UIViewController? = keyWindow?.rootViewController
            ?? presenter.view.window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let host = top else {
            completion(.failure(CubeLiveError(message: "相册打不开，重启 App 再试")))
            pickerDelegate = nil
            return
        }
        host.present(picker, animated: true, completion: nil)
    }

    // 选好后：抽封面帧设为自定义背景，返回封面缩略图 data URI 给发现页预览
    static func finishPick(source: URL) async throws -> String {
        let cover = try await coverFrame(source: source)
        _ = CubeStore.setBackground(cover)
        var state = CubeStore.load()
        state.wallpaperPreset = "custom"
        CubeStore.save(state)
        return thumbnailDataURI(cover) ?? ""
    }

    static func coverFrame(source: URL) async throws -> UIImage {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { throw CubeLiveError(message: "这个动图读不出来，换一个试试") }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1290, height: 2796)
        let t = min(max(seconds / 2, 0.1), max(seconds - 0.05, 0.1))
        let (cg, _) = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600))
        return UIImage(cgImage: cg)
    }

    static func coverThumbnailDataURI() -> String? {
        guard hasSource(), let url = sourceURL() else { return nil }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 780)
        let duration = CMTimeGetSeconds(asset.duration)
        let t = duration.isFinite && duration > 0 ? duration / 2 : 0
        guard let cg = try? generator.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) else { return nil }
        return thumbnailDataURI(UIImage(cgImage: cg))
    }

    private static func thumbnailDataURI(_ image: UIImage) -> String? {
        let targetW: CGFloat = 360
        var thumb = image
        if image.size.width > targetW {
            let scale = targetW / image.size.width
            let size = CGSize(width: targetW, height: image.size.height * scale)
            thumb = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard let data = thumb.jpegData(compressionQuality: 0.6) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

    // MARK: - GIF 转 MOV（统一成源视频，后面生成走同一条路）

    static func convertGIF(data: Data) async throws -> URL {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw CubeLiveError(message: "这个 GIF 读不出来，换一个试试")
        }
        let count = CGImageSourceGetCount(src)
        guard count > 0, let firstCG = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw CubeLiveError(message: "这个 GIF 读不出来，换一个试试")
        }
        var delays: [Double] = []
        for i in 0..<count {
            var delay = 0.1
            if let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [String: Any],
               let gif = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] {
                if let d = gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double, d > 0 { delay = d }
                else if let d = gif[kCGImagePropertyGIFDelayTime as String] as? Double, d > 0 { delay = d }
            }
            delays.append(max(delay, 0.02))
        }
        let total = delays.reduce(0, +)
        // 短 GIF 循环补到约 3 秒，长 GIF 截 3 秒
        let clip = min(maxSeconds, total < maxSeconds ? maxSeconds : total)
        let fps: Double = 15
        let frameCount = max(2, Int(clip * fps))
        // 输出尺寸：宽封顶 1080，偶数边
        let scale = min(1, 1080 / CGFloat(firstCG.width))
        let outW = max(2, Int(CGFloat(firstCG.width) * scale) / 2 * 2)
        let outH = max(2, Int(CGFloat(firstCG.height) * scale) / 2 * 2)
        let size = CGSize(width: outW, height: outH)
        var starts: [Double] = []
        var acc = 0.0
        for d in delays { starts.append(acc); acc += d }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cube-live-gif-\(UUID().uuidString).mov")
        try await writeMovie(to: tmp, size: size, frameCount: frameCount, fps: fps,
                             contentIdentifier: nil, stillImageTime: nil) { index in
            let t = (Double(index) / fps).truncatingRemainder(dividingBy: total)
            var idx = 0
            for i in 0..<count where starts[i] <= t { idx = i }
            guard let cg = CGImageSourceCreateImageAtIndex(src, idx, nil) else { return nil }
            let img = UIImage(cgImage: cg)
            return UIGraphicsImageRenderer(size: size).image { _ in
                img.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        return tmp
    }

    // MARK: - 生成 Live Photo 存相册

    static func generate(progress: @escaping (String) -> Void,
                         completion: @escaping (Result<String, CubeLiveError>) -> Void) {
        guard hasSource(), let source = sourceURL() else {
            completion(.failure(CubeLiveError(message: "还没选动图，先点「自定义Live动图」选一个")))
            return
        }
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .denied || status == .restricted {
            completion(.failure(CubeLiveError(message: "相册保存权限没开，去设置里给羊羊指令开「照片-仅添加」")))
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
            guard newStatus == .authorized || newStatus == .limited else {
                completion(.failure(CubeLiveError(message: "相册保存权限没开，去设置里给羊羊指令开「照片-仅添加」")))
                return
            }
            Task {
                do {
                    let message = try await generateAndSave(source: source, progress: progress)
                    completion(.success(message))
                } catch let e as CubeLiveError {
                    completion(.failure(e))
                } catch {
                    completion(.failure(CubeLiveError(message: "生成失败：\(error.localizedDescription)")))
                }
            }
        }
    }

    private static func generateAndSave(source: URL, progress: @escaping (String) -> Void) async throws -> String {
        progress("正在合成待办卡到动图上…")
        CubeStore.cleanupYesterdayCompleted()
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { throw CubeLiveError(message: "动图源文件读不出来，重新选一个") }
        let clip = min(maxSeconds, seconds)
        var nominal: Float = 30
        if let track = try await asset.loadTracks(withMediaType: .video).first {
            nominal = try await track.load(.nominalFrameRate)
        }
        let fps = Double(min(30, max(10, nominal > 0 ? nominal : 30)).rounded())
        let frameCount = max(2, Int(clip * fps))
        let coverIndex = frameCount / 2
        let coverTime = Double(coverIndex) / fps
        let overlay = CubeStore.taskLayerImage()
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1440, height: 2340)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5 / fps, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5 / fps, preferredTimescale: 600)

        let identifier = UUID().uuidString
        let tmpDir = FileManager.default.temporaryDirectory
        let movURL = tmpDir.appendingPathComponent("cube-live-\(identifier).mov")
        let stillURL = tmpDir.appendingPathComponent("cube-live-\(identifier).jpg")
        var stillImage: UIImage? = nil
        try await writeMovie(to: movURL, size: outputSize, frameCount: frameCount, fps: fps,
                             contentIdentifier: identifier,
                             stillImageTime: CMTime(seconds: coverTime, preferredTimescale: 600)) { index in
            let t = min(Double(index) / fps, max(seconds - 0.03, 0))
            guard let (cg, _) = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) else { return nil }
            let composed = CubeStore.liveFrameImage(frame: UIImage(cgImage: cg), overlay: overlay, size: outputSize)
            if index == coverIndex { stillImage = composed }
            if index % 15 == 0 { progress("正在合成…\(index * 100 / frameCount)%") }
            return composed
        }
        guard let still = stillImage, let stillCG = still.cgImage else {
            throw CubeLiveError(message: "封面帧没生成出来，重新选一个动图试试")
        }
        try writeStillJPEG(cgImage: stillCG, identifier: identifier, to: stillURL)

        progress("正在存到相册…")
        let localId = try await saveLivePhoto(stillURL: stillURL, movURL: movURL)
        try? FileManager.default.removeItem(at: movURL)
        try? FileManager.default.removeItem(at: stillURL)
        let ok = await verifyLivePhoto(localIdentifier: localId)
        guard ok else {
            throw CubeLiveError(message: "存进相册了，但系统没识别成实况照片，截图发我看看")
        }
        return "已生成Live动图壁纸存到相册，去相册分享用作墙纸，记得打开播放按钮"
    }

    // 静图：JPEG + MakerApple 字典 key 17 写 content identifier，和 MOV 里的是同一个
    private static func writeStillJPEG(cgImage: CGImage, identifier: String, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CubeLiveError(message: "封面图写不出来")
        }
        let props: [String: Any] = [
            kCGImageDestinationLossyCompressionQuality as String: 0.9,
            kCGImagePropertyMakerAppleDictionary as String: ["17": identifier]
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CubeLiveError(message: "封面图写不出来") }
    }

    private static func saveLivePhoto(stillURL: URL, movURL: URL) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            var placeholderId: String? = nil
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: stillURL, options: nil)
                request.addResource(with: .pairedVideo, fileURL: movURL, options: nil)
                placeholderId = request.placeholderForCreatedAsset?.localIdentifier
            }, completionHandler: { success, error in
                if success, let id = placeholderId {
                    cont.resume(returning: id)
                } else {
                    let ns = error as NSError?
                    cont.resume(throwing: CubeLiveError(message: "存相册失败（\(ns?.domain ?? "?") \(ns?.code ?? 0)）：\(error?.localizedDescription ?? "未知原因")"))
                }
            })
        }
    }

    // 存完校验：相册能识别成 Live Photo 才报成功
    private static func verifyLivePhoto(localIdentifier: String) async -> Bool {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject,
              asset.mediaSubtypes.contains(.photoLive) else { return false }
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let options = PHLivePhotoRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = false
            var resumed = false
            PHImageManager.default().requestLivePhoto(
                for: asset,
                targetSize: CGSize(width: 540, height: 1170),
                contentMode: .aspectFill,
                options: options
            ) { livePhoto, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? NSNumber)?.boolValue ?? false
                if degraded { return }
                if !resumed { resumed = true; cont.resume(returning: livePhoto != nil) }
            }
        }
    }

    // MARK: - 写 MOV（H.264，带 Live Photo 配对元数据）

    private static func writeMovie(to url: URL, size: CGSize, frameCount: Int, fps: Double,
                                   contentIdentifier: String?, stillImageTime: CMTime?,
                                   frameProvider: @escaping (Int) async -> UIImage?) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if let identifier = contentIdentifier {
            let item = AVMutableMetadataItem()
            item.identifier = .quickTimeMetadataContentIdentifier
            item.keySpace = .quickTimeMetadata
            item.key = "com.apple.quicktime.content.identifier" as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            item.value = identifier as NSString
            writer.metadata = [item]
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 8_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 30
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ])
        guard writer.canAdd(input) else { throw CubeLiveError(message: "视频编码器初始化失败") }
        writer.add(input)

        // still-image-time timed metadata track：标记封面帧时刻，Live Photo 配对必需
        var metadataAdaptor: AVAssetWriterInputMetadataAdaptor? = nil
        if let stillTime = stillImageTime {
            let spec: [String: Any] = [
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                    "mdta/com.apple.quicktime.still-image-time",
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                    kCMMetadataBaseDataType_SInt8 as String
            ]
            var formatDesc: CMFormatDescription? = nil
            let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
                allocator: kCFAllocatorDefault,
                metadataType: kCMMetadataFormatType_Boxed,
                metadataSpecifications: NSArray(array: [NSDictionary(dictionary: spec)]) as CFArray,
                formatDescriptionOut: &formatDesc)
            if status == noErr, let formatDesc = formatDesc {
                let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: formatDesc)
                metaInput.expectsMediaDataInRealTime = false
                if writer.canAdd(metaInput) {
                    writer.add(metaInput)
                    metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
                }
            }
            if metadataAdaptor == nil {
                throw CubeLiveError(message: "Live Photo 元数据轨创建失败，生成中止")
            }
        }

        guard writer.startWriting() else {
            throw CubeLiveError(message: "视频写入启动失败：\(writer.error?.localizedDescription ?? "")")
        }
        writer.startSession(atSourceTime: .zero)

        if let adaptor2 = metadataAdaptor, let stillTime = stillImageTime {
            let item = AVMutableMetadataItem()
            item.identifier = AVMetadataIdentifier("mdta/com.apple.quicktime.still-image-time")
            item.dataType = kCMMetadataBaseDataType_SInt8 as String
            item.value = NSNumber(value: Int8(0))
            let group = AVTimedMetadataGroup(
                items: [item],
                timeRange: CMTimeRange(start: stillTime, duration: CMTime(value: 1, timescale: 600)))
            while !adaptor2.assetWriterInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            if !adaptor2.append(group) {
                throw CubeLiveError(message: "Live Photo 元数据写入失败，生成中止")
            }
            adaptor2.assetWriterInput.markAsFinished()
        }

        for index in 0..<frameCount {
            guard let image = await frameProvider(index) else { continue }
            guard let buffer = pixelBuffer(from: image, size: size) else { continue }
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed {
                    throw CubeLiveError(message: "视频写入失败：\(writer.error?.localizedDescription ?? "")")
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            let pts = CMTime(seconds: Double(index) / fps, preferredTimescale: 600)
            if !adaptor.append(buffer, withPresentationTime: pts) {
                throw CubeLiveError(message: "视频帧写入失败：\(writer.error?.localizedDescription ?? "")")
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }
        guard writer.status == .completed else {
            throw CubeLiveError(message: "视频生成失败：\(writer.error?.localizedDescription ?? "未知原因")")
        }
    }

    private static func pixelBuffer(from image: UIImage, size: CGSize) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer? = nil
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height),
                                  kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer) == kCVReturnSuccess,
              let pixelBuffer = buffer else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let cg = image.cgImage else { return nil }
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(origin: .zero, size: size))
        return pixelBuffer
    }
}

// MARK: - PHPicker 代理：视频 / Live Photo / GIF 三种输入统一成源 MOV

final class CubeLivePickerDelegate: NSObject, PHPickerViewControllerDelegate {
    private let completion: (Result<String, CubeLiveError>) -> Void
    init(completion: @escaping (Result<String, CubeLiveError>) -> Void) { self.completion = completion }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        guard let result = results.first else {
            completion(.failure(CubeLiveError(message: "没选动图")))
            return
        }
        Task {
            do {
                let source = try await loadSource(result: result)
                let thumb = try await CubeLive.finishPick(source: source)
                completion(.success(thumb))
            } catch let e as CubeLiveError {
                completion(.failure(e))
            } catch {
                completion(.failure(CubeLiveError(message: "选动图失败：\(error.localizedDescription)")))
            }
        }
    }

    private func loadFromAsset(identifier: String) async throws -> URL? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        // 实况照片取 pairedVideo，普通视频取 video
        if let resource = resources.first(where: { $0.type == .pairedVideo })
            ?? resources.first(where: { $0.type == .video }) {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("cube-live-pick-\(UUID().uuidString).mov")
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().writeData(for: resource, toFile: tmp, options: options) { error in
                    if let error = error { cont.resume(throwing: error) } else { cont.resume() }
                }
            }
            return try CubeLive.saveSourcePublic(from: tmp)
        }
        // GIF：photo 资源且类型是 gif
        if let resource = resources.first(where: { $0.type == .photo }),
           UTType(resource.uniformTypeIdentifier)?.conforms(to: .gif) == true {
            var data = Data()
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().requestData(for: resource, options: options,
                    dataReceivedHandler: { data.append($0) },
                    completionHandler: { error in
                        if let error = error { cont.resume(throwing: error) } else { cont.resume() }
                    })
            }
            let mov = try await CubeLive.convertGIF(data: data)
            return try CubeLive.saveSourcePublic(from: mov)
        }
        return nil
    }

    private func loadSource(result: PHPickerResult) async throws -> URL {
        let provider = result.itemProvider
        // 0) 优先按 assetIdentifier 直接取 PHAsset 资源。
        // 实况照片在 filter 含 images 时，itemProvider 可能只暴露静态图类型，
        // hasItemConformingToTypeIdentifier(livePhoto) 会判 false（真机已踩）。
        if let assetId = result.assetIdentifier {
            if let url = try await loadFromAsset(identifier: assetId) { return url }
        }
        // 1) Live Photo：取 paired video 资源
        if provider.canLoadObject(ofClass: PHLivePhoto.self)
            || provider.hasItemConformingToTypeIdentifier(UTType.livePhoto.identifier) {
            let livePhoto: PHLivePhoto = try await withCheckedThrowingContinuation { cont in
                provider.loadObject(ofClass: PHLivePhoto.self) { object, error in
                    if let live = object as? PHLivePhoto { cont.resume(returning: live) }
                    else { cont.resume(throwing: CubeLiveError(message: "实况照片读不出来：\(error?.localizedDescription ?? "")")) }
                }
            }
            guard let resource = PHAssetResource.assetResources(for: livePhoto)
                .first(where: { $0.type == .pairedVideo }) else {
                throw CubeLiveError(message: "这张实况照片没有视频部分，换一张试试")
            }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("cube-live-pick-\(UUID().uuidString).mov")
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().writeData(for: resource, toFile: tmp, options: options) { error in
                    if let error = error { cont.resume(throwing: error) }
                    else { cont.resume() }
                }
            }
            return try CubeLive.saveSourcePublic(from: tmp)
        }
        // 2) GIF：解帧转 MOV
        if provider.hasItemConformingToTypeIdentifier(UTType.gif.identifier) {
            let data: Data = try await withCheckedThrowingContinuation { cont in
                provider.loadDataRepresentation(forTypeIdentifier: UTType.gif.identifier) { data, error in
                    if let data = data { cont.resume(returning: data) }
                    else { cont.resume(throwing: CubeLiveError(message: "GIF 读不出来：\(error?.localizedDescription ?? "")")) }
                }
            }
            let mov = try await CubeLive.convertGIF(data: data)
            return try CubeLive.saveSourcePublic(from: mov)
        }
        // 3) 视频 MOV/MP4：拷进 App Group
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            let copied: URL = try await withCheckedThrowingContinuation { cont in
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, error in
                    guard let url = url else {
                        cont.resume(throwing: CubeLiveError(message: "视频读不出来：\(error?.localizedDescription ?? "")"))
                        return
                    }
                    // loadFileRepresentation 的临时文件回调结束后就没了，先拷出来
                    let tmp = FileManager.default.temporaryDirectory
                        .appendingPathComponent("cube-live-pick-\(UUID().uuidString).mov")
                    do {
                        try FileManager.default.copyItem(at: url, to: tmp)
                        cont.resume(returning: tmp)
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
            return try CubeLive.saveSourcePublic(from: copied)
        }
        throw CubeLiveError(message: "选视频、GIF 或实况照片，普通照片做不了动图")
    }
}

extension CubeLive {
    static func saveSourcePublic(from tempURL: URL) throws -> URL { try saveSource(from: tempURL) }
}

// MARK: - 上传图片换背景（1.8.25）：选静态图回传 JS 裁剪页拖动缩放
enum CubeBgPicker {
    private static var delegate: CubeBgPickerDelegate?
    static func pick(from presenter: UIViewController, completion: @escaping (Result<String, CubeLiveError>) -> Void) {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        let d = CubeBgPickerDelegate { result in delegate = nil; completion(result) }
        delegate = d
        picker.delegate = d
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }
        var top: UIViewController? = keyWindow?.rootViewController ?? presenter.view.window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let host = top else { completion(.failure(CubeLiveError(message: "相册打不开，重启 App 再试"))); delegate = nil; return }
        host.present(picker, animated: true, completion: nil)
    }
}

final class CubeBgPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    let completion: (Result<String, CubeLiveError>) -> Void
    init(completion: @escaping (Result<String, CubeLiveError>) -> Void) { self.completion = completion }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { completion(.failure(CubeLiveError(message: "没选图片"))); return }
        provider.loadObject(ofClass: UIImage.self) { [completion] object, _ in
            DispatchQueue.main.async {
                guard let image = object as? UIImage else { completion(.failure(CubeLiveError(message: "这张图读不了，换一张试试"))); return }
                var img = image
                let maxSide: CGFloat = 1800
                let longest = max(image.size.width, image.size.height)
                if longest > maxSide {
                    let scale = maxSide / longest
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    img = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                }
                guard let data = img.jpegData(compressionQuality: 0.85) else { completion(.failure(CubeLiveError(message: "这张图读不了，换一张试试"))); return }
                completion(.success("data:image/jpeg;base64," + data.base64EncodedString()))
            }
        }
    }
}
