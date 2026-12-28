import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum CompressionEngineError: LocalizedError {
    case unsupportedFormat
    case animatedPNG
    case animatedImage(LitheImageFormat)
    case unsupportedColorModelOrBitDepth(String)
    case decodeFailed
    case encodeFailed(LitheImageFormat)
    case validationFailed(String)
    case cancelled

    var isUnsupportedInput: Bool {
        switch self {
        case .unsupportedFormat, .animatedPNG, .animatedImage, .unsupportedColorModelOrBitDepth:
            true
        case .decodeFailed, .encodeFailed, .validationFailed, .cancelled:
            false
        }
    }

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            L10n.tr("error.engine.unsupportedFormat", fallback: "仅支持静态 JPG、PNG、WebP、HEIC、AVIF、TIFF 和 BMP")
        case .animatedPNG:
            L10n.tr("error.engine.animatedPNG", fallback: "暂不支持动态 PNG")
        case let .animatedImage(format):
            if format == .tiff {
                L10n.tr("error.engine.multiPageTIFF", fallback: "暂不支持多页 TIFF")
            } else {
                L10n.fmt("error.engine.animatedImage", fallback: "暂不支持动态或多帧 %@", format.displayName)
            }
        case let .unsupportedColorModelOrBitDepth(reason):
            L10n.fmt("error.engine.unsupportedColorModelOrBitDepth", fallback: "暂不支持该色彩模式或位深：%@", reason)
        case .decodeFailed:
            L10n.tr("error.engine.decodeFailed", fallback: "图片无法解码")
        case let .encodeFailed(format):
            L10n.fmt("error.engine.encodeFailed", fallback: "无法生成 %@", format.displayName)
        case let .validationFailed(reason):
            L10n.fmt("error.engine.validationFailed", fallback: "图片验证失败：%@", reason)
        case .cancelled:
            L10n.tr("error.engine.cancelled", fallback: "压缩已取消")
        }
    }
}

struct DecodedImage: @unchecked Sendable {
    static let standardSRGBICCData: Data? = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() as Data?

    let image: CGImage
    let format: LitheImageFormat
    let hasTransparency: Bool
    let sourceOrientation: Int32
    let dpiWidth: Double?
    let dpiHeight: Double?
    let iccProfile: Data?
    let hasEmbeddedICCProfile: Bool
    let sourceJPEGSubsampling: JPEGChromaSubsampling?
    let hasHDRGainMap: Bool

    init(
        image: CGImage,
        format: LitheImageFormat,
        hasTransparency: Bool,
        sourceOrientation: Int32,
        dpiWidth: Double?,
        dpiHeight: Double?,
        iccProfile: Data?,
        hasEmbeddedICCProfile: Bool,
        sourceJPEGSubsampling: JPEGChromaSubsampling?,
        hasHDRGainMap: Bool = false
    ) {
        self.image = image
        self.format = format
        self.hasTransparency = hasTransparency
        self.sourceOrientation = sourceOrientation
        self.dpiWidth = dpiWidth
        self.dpiHeight = dpiHeight
        self.iccProfile = iccProfile
        self.hasEmbeddedICCProfile = hasEmbeddedICCProfile
        self.sourceJPEGSubsampling = sourceJPEGSubsampling
        self.hasHDRGainMap = hasHDRGainMap
    }

    var pixelSize: ImagePixelSize {
        ImagePixelSize(width: image.width, height: image.height)
    }

    var isStandardSRGB: Bool {
        Self.isStandardSRGB(image: image, iccProfile: iccProfile)
    }

    static func isStandardSRGB(image: CGImage, iccProfile: Data? = nil) -> Bool {
        if image.colorSpace?.name == CGColorSpace.sRGB {
            return true
        }
        let resolvedICC = iccProfile ?? (image.colorSpace?.copyICCData() as Data?)
        if let resolvedICC, let standardData = Self.standardSRGBICCData {
            return resolvedICC == standardData
        }
        return false
    }
}

struct ImageHeaderInfo: Equatable, Sendable {
    let pixelSize: ImagePixelSize
    let byteCount: Int64
}

enum ImageHeaderInspector {
    static func inspect(_ url: URL) -> ImageHeaderInfo? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let fileSize = values.fileSize,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              rawWidth > 0, rawHeight > 0 else {
            return nil
        }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        let swapsDimensions = (5 ... 8).contains(orientation)
        let pixelSize = ImagePixelSize(
            width: swapsDimensions ? rawHeight : rawWidth,
            height: swapsDimensions ? rawWidth : rawHeight
        )
        return ImageHeaderInfo(pixelSize: pixelSize, byteCount: Int64(fileSize))
    }
}

enum JPEGChromaSubsamplingDetector {
    static func detect(at url: URL) -> JPEGChromaSubsampling? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return detect(in: data)
    }

    static func detect(in data: Data) -> JPEGChromaSubsampling? {
        guard data.count >= 4, data[0] == 0xFF, data[1] == 0xD8 else { return nil }
        var offset = 2
        while offset + 4 <= data.count {
            while offset < data.count, data[offset] == 0xFF { offset += 1 }
            guard offset < data.count else { return nil }
            let marker = data[offset]
            offset += 1
            if marker == 0xD9 || marker == 0xDA { return nil }
            if marker == 0x01 || (0xD0 ... 0xD7).contains(marker) { continue }
            guard offset + 2 <= data.count else { return nil }
            let length = (Int(data[offset]) << 8) | Int(data[offset + 1])
            guard length >= 2, offset + length <= data.count else { return nil }
            if marker == 0xC0 || marker == 0xC1 || marker == 0xC2 {
                let payloadStart = offset + 2
                guard payloadStart + 6 <= offset + length else { return nil }
                let componentCount = Int(data[payloadStart + 5])
                guard componentCount == 3, payloadStart + 15 <= offset + length else { return nil }
                let s0 = data[payloadStart + 7]
                let s1 = data[payloadStart + 10]
                let s2 = data[payloadStart + 13]
                let h0 = s0 >> 4
                let v0 = s0 & 0x0F
                let h1 = s1 >> 4
                let v1 = s1 & 0x0F
                let h2 = s2 >> 4
                let v2 = s2 & 0x0F
                if h0 == 2 && v0 == 2 && h1 == 1 && v1 == 1 && h2 == 1 && v2 == 1 {
                    return .subsample420
                }
                if h0 == 1 && v0 == 1 && h1 == 1 && v1 == 1 && h2 == 1 && v2 == 1 {
                    return .subsample444
                }
                return nil
            }
            offset += length
        }
        return nil
    }
}

enum ImageResizer {
    static func resize(_ decoded: DecodedImage, to targetSize: ImagePixelSize) throws -> DecodedImage {
        guard targetSize.isValid else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidTargetSize", fallback: "目标尺寸无效"))
        }
        if decoded.image.width == targetSize.width, decoded.image.height == targetSize.height {
            return decoded
        }
        let sourceSpace = decoded.image.colorSpace?.model == .indexed
            ? decoded.image.colorSpace?.baseColorSpace
            : decoded.image.colorSpace
        let preferredSpace: CGColorSpace
        if let sourceSpace, sourceSpace.model == .rgb {
            preferredSpace = sourceSpace
        } else {
            preferredSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }
        let alphaInfo: CGImageAlphaInfo = decoded.hasTransparency
            ? .premultipliedLast
            : .noneSkipLast
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: alphaInfo.rawValue)
        ).rawValue
        let context = CGContext(
            data: nil,
            width: targetSize.width,
            height: targetSize.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: preferredSpace,
            bitmapInfo: bitmapInfo
        ) ?? CGContext(
            data: nil,
            width: targetSize.width,
            height: targetSize.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        )
        guard let context else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.resizeCanvasFailed", fallback: "无法创建缩放画布"))
        }
        context.interpolationQuality = .high
        context.clear(CGRect(x: 0, y: 0, width: targetSize.width, height: targetSize.height))
        context.draw(
            decoded.image,
            in: CGRect(x: 0, y: 0, width: targetSize.width, height: targetSize.height)
        )
        guard let resizedImage = context.makeImage() else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.resizeFailed", fallback: "图片缩放失败"))
        }
        return DecodedImage(
            image: resizedImage,
            format: decoded.format,
            hasTransparency: decoded.hasTransparency && ImageDecoder.containsTransparentPixel(resizedImage),
            sourceOrientation: 1,
            dpiWidth: decoded.dpiWidth,
            dpiHeight: decoded.dpiHeight,
            iccProfile: resizedImage.colorSpace?.copyICCData() as Data? ?? decoded.iccProfile,
            hasEmbeddedICCProfile: decoded.hasEmbeddedICCProfile,
            sourceJPEGSubsampling: decoded.sourceJPEGSubsampling,
            hasHDRGainMap: decoded.hasHDRGainMap
        )
    }
}

enum EmbeddedICCProfileDetector {
    static func containsProfile(at url: URL, format: LitheImageFormat) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        switch format {
        case .png:
            return pngContainsProfile(data)
        case .jpeg:
            return jpegContainsProfile(data)
        case .webp:
            return webpContainsProfile(data)
        case .heic, .avif, .tiff, .bmp:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetCount(source) > 0,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return false
            }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            return imageContainsProfile(image: image, properties: properties)
        }
    }

    static func containsProfile(
        at url: URL,
        format: LitheImageFormat,
        properties: [CFString: Any]?,
        image: CGImage
    ) -> Bool {
        switch format {
        case .png, .jpeg:
            return containsProfile(at: url, format: format)
        case .webp:
            if containsProfile(at: url, format: .webp) {
                return true
            }
            return imageContainsProfile(image: image, properties: properties)
        case .heic, .avif, .tiff, .bmp:
            return imageContainsProfile(image: image, properties: properties)
        }
    }

    private static func imageContainsProfile(
        image: CGImage,
        properties: [CFString: Any]?
    ) -> Bool {
        guard let iccData = image.colorSpace?.copyICCData() as Data?, !iccData.isEmpty else {
            return false
        }
        if !DecodedImage.isStandardSRGB(image: image, iccProfile: iccData) {
            return true
        }
        return properties?[kCGImagePropertyProfileName] != nil
    }

    private static func webpContainsProfile(_ data: Data) -> Bool {
        guard data.count >= 12,
              data[0] == 0x52, data[1] == 0x49, data[2] == 0x46, data[3] == 0x46, // RIFF
              data[8] == 0x57, data[9] == 0x45, data[10] == 0x42, data[11] == 0x50 // WEBP
        else { return false }
        var offset = 12
        while offset + 8 <= data.count {
            let chunkType = data[offset ..< (offset + 4)]
            let length = Int(data[offset + 4])
                | (Int(data[offset + 5]) << 8)
                | (Int(data[offset + 6]) << 16)
                | (Int(data[offset + 7]) << 24)
            let payloadStart = offset + 8
            let paddedLength = length + (length & 1)
            guard length >= 0, payloadStart + length <= data.count else { return false }
            if chunkType.elementsEqual([0x49, 0x43, 0x43, 0x50]) { // ICCP
                return true
            }
            offset = payloadStart + paddedLength
        }
        return false
    }

    private static func pngContainsProfile(_ data: Data) -> Bool {
        let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard data.count >= signature.count,
              Array(data.prefix(signature.count)) == signature else { return false }

        var offset = signature.count
        while offset + 12 <= data.count {
            let length = data[offset ..< offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let chunkEnd = offset + 12 + length
            guard length >= 0, chunkEnd <= data.count else { return false }
            if data[offset + 4] == 0x69,
               data[offset + 5] == 0x43,
               data[offset + 6] == 0x43,
               data[offset + 7] == 0x50 {
                return true
            }
            offset = chunkEnd
        }
        return false
    }

    private static func jpegContainsProfile(_ data: Data) -> Bool {
        guard data.count >= 4, data[0] == 0xFF, data[1] == 0xD8 else { return false }
        let signature = Data("ICC_PROFILE\0".utf8)
        var offset = 2
        while offset + 4 <= data.count {
            while offset < data.count, data[offset] == 0xFF { offset += 1 }
            guard offset < data.count else { return false }
            let marker = data[offset]
            offset += 1
            if marker == 0xD9 || marker == 0xDA { return false }
            if marker == 0x01 || (0xD0 ... 0xD7).contains(marker) { continue }
            guard offset + 2 <= data.count else { return false }
            let length = (Int(data[offset]) << 8) | Int(data[offset + 1])
            guard length >= 2, offset + length <= data.count else { return false }
            let payloadStart = offset + 2
            if marker == 0xE2,
               payloadStart + signature.count <= offset + length,
               data[payloadStart ..< payloadStart + signature.count].elementsEqual(signature) {
                return true
            }
            offset += length
        }
        return false
    }
}

enum PNGRenderingMetadataRestorer {
    private struct Chunk {
        let type: String
        let range: Range<Int>
    }

    private static let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])

    static func restore(
        from sourceURL: URL,
        to outputURL: URL,
        preserveICCP: Bool = true
    ) throws {
        let source = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let output = try Data(contentsOf: outputURL, options: .mappedIfSafe)
        let sourceChunks = try chunks(in: source)
        let typesToRestore: Set<String> = preserveICCP ? ["iCCP", "pHYs"] : ["pHYs"]
        let renderingChunks = sourceChunks.filter { typesToRestore.contains($0.type) }
        guard !renderingChunks.isEmpty else { return }

        let restoringICCP = preserveICCP && renderingChunks.contains { $0.type == "iCCP" }
        var typesToStrip = Set(renderingChunks.map(\.type))
        if restoringICCP {
            typesToStrip.insert("sRGB")
        }

        let outputChunks = try chunks(in: output)
        var restored = Data(signature)
        for chunk in outputChunks {
            guard !typesToStrip.contains(chunk.type) else { continue }
            restored.append(output[chunk.range])
            if chunk.type == "IHDR" {
                for renderingChunk in renderingChunks {
                    restored.append(source[renderingChunk.range])
                }
            }
        }
        try restored.write(to: outputURL, options: .atomic)
    }

    private static func chunks(in data: Data) throws -> [Chunk] {
        guard data.count >= signature.count,
              data.prefix(signature.count) == signature else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidPNGSignature", fallback: "PNG 签名无效"))
        }
        var chunks: [Chunk] = []
        var offset = signature.count
        while offset + 12 <= data.count {
            let length = data[offset ..< offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let end = offset + 12 + length
            guard end <= data.count,
                  let type = String(
                    data: data[(offset + 4) ..< (offset + 8)],
                    encoding: .ascii
                  ) else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidPNGChunk", fallback: "PNG 数据块无效"))
            }
            chunks.append(Chunk(type: type, range: offset ..< end))
            offset = end
            if type == "IEND" { break }
        }
        guard chunks.last?.type == "IEND", offset == data.count else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.incompletePNG", fallback: "PNG 数据不完整"))
        }
        return chunks
    }
}

enum ImageDecoder {
    static func decode(_ url: URL) throws -> DecodedImage {
        if PNGAnimationDetector.containsAnimationControl(at: url) {
            throw CompressionEngineError.animatedPNG
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CompressionEngineError.decodeFailed
        }
        let imageCount = CGImageSourceGetCount(source)
        guard imageCount > 0 else {
            throw CompressionEngineError.decodeFailed
        }
        let type = CGImageSourceGetType(source) as String?
        let format: LitheImageFormat
        switch type {
        case UTType.png.identifier:
            guard imageCount == 1 else {
                throw CompressionEngineError.animatedPNG
            }
            format = .png
        case UTType.jpeg.identifier:
            format = .jpeg
        case UTType.webP.identifier:
            if imageCount > 1 || WebPAnimationDetector.containsAnimation(at: url) {
                throw CompressionEngineError.animatedImage(.webp)
            }
            format = .webp
        case UTType.heic.identifier, UTType.heif.identifier, "public.heics":
            if type == "public.heics" || imageCount > 1 {
                throw CompressionEngineError.animatedImage(.heic)
            }
            format = .heic
        case "public.avif", "public.avis":
            if type == "public.avis" || imageCount > 1 {
                throw CompressionEngineError.animatedImage(.avif)
            }
            format = .avif
        case UTType.tiff.identifier:
            guard imageCount == 1 else {
                throw CompressionEngineError.animatedImage(.tiff)
            }
            format = .tiff
        case UTType.bmp.identifier:
            guard imageCount == 1 else {
                throw CompressionEngineError.animatedImage(.bmp)
            }
            format = .bmp
        default:
            throw CompressionEngineError.unsupportedFormat
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard let rawImage = CGImageSourceCreateImageAtIndex(source, 0, [
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldAllowFloat: false,
        ] as CFDictionary) else {
            throw CompressionEngineError.decodeFailed
        }

        if format == .tiff {
            try validateTIFFColorModelAndBitDepth(rawImage: rawImage, properties: properties)
        }

        let orientationValue = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        let normalized = normalize(rawImage, exifOrientation: orientationValue)
        let dpiWidth = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
        let dpiHeight = (properties?[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue
        let hasTransparency = format.supportsTransparency && containsTransparentPixel(normalized)
        let hasHDRGainMap = format.supportsHDRGainMap && Self.hasHDRGainMap(in: source)
        let hasEmbeddedICCProfile = EmbeddedICCProfileDetector.containsProfile(
            at: url,
            format: format,
            properties: properties,
            image: normalized
        )
        return DecodedImage(
            image: normalized,
            format: format,
            hasTransparency: hasTransparency,
            sourceOrientation: orientationValue,
            dpiWidth: dpiWidth,
            dpiHeight: dpiHeight,
            iccProfile: normalized.colorSpace?.copyICCData() as Data?,
            hasEmbeddedICCProfile: hasEmbeddedICCProfile,
            sourceJPEGSubsampling: format == .jpeg ? JPEGChromaSubsamplingDetector.detect(at: url) : nil,
            hasHDRGainMap: hasHDRGainMap
        )
    }

    static func hasHDRGainMap(in source: CGImageSource) -> Bool {
        if CGImageSourceCopyAuxiliaryDataInfoAtIndex(
            source,
            0,
            kCGImageAuxiliaryDataTypeHDRGainMap
        ) != nil {
            return true
        }
        if #available(macOS 15, *) {
            if CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source,
                0,
                kCGImageAuxiliaryDataTypeISOGainMap
            ) != nil {
                return true
            }
        }
        return false
    }

    static func hasHDRGainMap(at url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            return false
        }
        return hasHDRGainMap(in: source)
    }

    private static func validateTIFFColorModelAndBitDepth(
        rawImage: CGImage,
        properties: [CFString: Any]?
    ) throws {
        let propertyDepth = (properties?[kCGImagePropertyDepth] as? NSNumber)?.intValue ?? rawImage.bitsPerComponent
        let maxBitDepth = max(propertyDepth, rawImage.bitsPerComponent)
        if maxBitDepth > 8 {
            throw CompressionEngineError.unsupportedColorModelOrBitDepth("\(maxBitDepth)-bit TIFF")
        }
        let colorModelProperty = properties?[kCGImagePropertyColorModel] as? String
        if rawImage.colorSpace?.model == .cmyk
            || colorModelProperty == (kCGImagePropertyColorModelCMYK as String) {
            throw CompressionEngineError.unsupportedColorModelOrBitDepth("CMYK")
        }
        if colorModelProperty == (kCGImagePropertyColorModelLab as String) {
            throw CompressionEngineError.unsupportedColorModelOrBitDepth("Lab")
        }
        if let model = rawImage.colorSpace?.model,
           model != .rgb,
           model != .monochrome,
           model != .indexed {
            throw CompressionEngineError.unsupportedColorModelOrBitDepth("Non-RGB/Gray")
        }
    }

    private static func normalize(_ image: CGImage, exifOrientation: Int32) -> CGImage {
        guard exifOrientation != 1,
              let orientation = CGImagePropertyOrientation(rawValue: UInt32(exifOrientation)) else {
            return image
        }
        let ciImage = CIImage(cgImage: image).oriented(orientation)
        let context = CIContext(options: [.cacheIntermediates: false])
        let targetColorSpace: CGColorSpace = {
            if let space = image.colorSpace,
               space.model == .rgb,
               space.supportsOutput,
               let icc = space.copyICCData() as Data?, !icc.isEmpty {
                return space
            }
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }()
        return context.createCGImage(
            ciImage,
            from: ciImage.extent,
            format: .RGBA8,
            colorSpace: targetColorSpace
        ) ?? image
    }

    static func containsTransparentPixel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            break
        }

        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return false }
        var alpha = [UInt8](repeating: 0, count: width * height)
        let rendered = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return true }
        return alpha.withUnsafeBytes { raw in
            let count = raw.count
            let wordCount = count / MemoryLayout<UInt64>.stride
            let words = raw.bindMemory(to: UInt64.self)
            for i in 0 ..< wordCount {
                if words[i] != UInt64.max {
                    return true
                }
            }
            for i in (wordCount * MemoryLayout<UInt64>.stride) ..< count {
                if raw[i] < 255 {
                    return true
                }
            }
            return false
        }
    }
}

enum PNGAnimationDetector {
    private static let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
    private static let animationChunk: [UInt8] = [97, 99, 84, 76] // acTL

    static func containsAnimationControl(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              data.count >= 20,
              Array(data.prefix(8)) == signature else { return false }
        var offset = 8
        while offset <= data.count - 12 {
            let length = data[offset..<(offset + 4)].reduce(UInt32(0)) {
                ($0 << 8) | UInt32($1)
            }
            let typeStart = offset + 4
            let typeEnd = typeStart + 4
            if Array(data[typeStart..<typeEnd]) == animationChunk { return true }
            let chunkSize = Int64(length) + 12
            guard chunkSize <= Int64(data.count - offset) else { return false }
            offset += Int(chunkSize)
        }
        return false
    }
}

enum WebPAnimationDetector {
    static func containsAnimation(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              data.count >= 12,
              data[0] == 0x52, data[1] == 0x49, data[2] == 0x46, data[3] == 0x46, // RIFF
              data[8] == 0x57, data[9] == 0x45, data[10] == 0x42, data[11] == 0x50 // WEBP
        else { return false }
        var offset = 12
        while offset + 8 <= data.count {
            let chunkType = data[offset ..< (offset + 4)]
            let length = Int(data[offset + 4])
                | (Int(data[offset + 5]) << 8)
                | (Int(data[offset + 6]) << 16)
                | (Int(data[offset + 7]) << 24)
            let payloadStart = offset + 8
            let paddedLength = length + (length & 1)
            guard length >= 0, payloadStart + length <= data.count else { return false }
            if chunkType.elementsEqual([0x41, 0x4E, 0x49, 0x4D]) { // ANIM
                return true
            }
            if chunkType.elementsEqual([0x56, 0x50, 0x38, 0x58]), length >= 1 { // VP8X
                let flags = data[payloadStart]
                if (flags & 0x02) != 0 { return true }
            }
            offset = payloadStart + paddedLength
        }
        return false
    }
}

enum ImageEncoder {
    static func utTypeIdentifier(for format: LitheImageFormat) -> String? {
        switch format {
        case .jpeg: UTType.jpeg.identifier
        case .png: UTType.png.identifier
        case .heic: UTType.heic.identifier
        case .avif: "public.avif"
        case .tiff: UTType.tiff.identifier
        case .bmp: UTType.bmp.identifier
        case .webp: nil
        }
    }

    static func encode(
        _ decoded: DecodedImage,
        format: LitheImageFormat,
        quality: Double,
        tiffCompression: Int? = nil,
        to outputURL: URL
    ) throws {
        try? FileManager.default.removeItem(at: outputURL)
        guard let typeIdentifier = utTypeIdentifier(for: format),
              let destination = CGImageDestinationCreateWithURL(
                  outputURL as CFURL,
                  typeIdentifier as CFString,
                  1,
                  nil
              ) else {
            throw CompressionEngineError.encodeFailed(format)
        }
        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: 1,
        ]
        switch format {
        case .jpeg:
            properties[kCGImageDestinationLossyCompressionQuality] = quality
            properties[kCGImagePropertyJFIFDictionary] = [
                kCGImagePropertyJFIFIsProgressive: true,
            ] as CFDictionary
        case .heic, .avif:
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        case .tiff:
            if let tiffCompression {
                properties[kCGImagePropertyTIFFDictionary] = [
                    kCGImagePropertyTIFFCompression: tiffCompression,
                ] as CFDictionary
            }
        case .png, .bmp, .webp:
            break
        }
        if let dpi = decoded.dpiWidth { properties[kCGImagePropertyDPIWidth] = dpi }
        if let dpi = decoded.dpiHeight { properties[kCGImagePropertyDPIHeight] = dpi }
        CGImageDestinationAddImage(destination, decoded.image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CompressionEngineError.encodeFailed(format)
        }
    }

    static func encodeHDR(
        _ decoded: DecodedImage,
        sourceURL: URL,
        format: LitheImageFormat,
        quality: Double,
        isResized: Bool,
        rawPixelSize: ImagePixelSize,
        to outputURL: URL
    ) throws {
        guard format.supportsHDRGainMap else {
            throw CompressionEngineError.encodeFailed(format)
        }
        try? FileManager.default.removeItem(at: outputURL)

        let outputColorSpace: CGColorSpace = {
            if let space = decoded.image.colorSpace,
               space.model == .rgb,
               space.supportsOutput,
               let icc = space.copyICCData() as Data?, !icc.isEmpty {
                return space
            }
            return CGColorSpace(name: CGColorSpace.displayP3)
                ?? CGColorSpace(name: CGColorSpace.sRGB)
                ?? CGColorSpaceCreateDeviceRGB()
        }()

        var sdrProperties: [String: Any] = [
            kCGImagePropertyOrientation as String: 1,
        ]
        if let dpi = decoded.dpiWidth {
            sdrProperties[kCGImagePropertyDPIWidth as String] = dpi
        }
        if let dpi = decoded.dpiHeight {
            sdrProperties[kCGImagePropertyDPIHeight as String] = dpi
        }

        let targetWidth = decoded.image.width
        let targetHeight = decoded.image.height
        let targetRect = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        let ciContext = CIContext(options: [.cacheIntermediates: false])

        // Primary path: encode main image via CGImageDestination (honors quality cleanly without
        // CIContext.heifRepresentation's 2-3x gain-map bitrate inflation) and preserve the
        // auxiliary gain map (ISO 21496-1 or Apple HDRGainMap + MakerApple headroom keys 33/48).
        if let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
           let typeIdentifier = utTypeIdentifier(for: format) {
            let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let sourceAuxType: CFString? = {
                if #available(macOS 15, *),
                   CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                       source,
                       0,
                       kCGImageAuxiliaryDataTypeISOGainMap
                   ) != nil {
                    return kCGImageAuxiliaryDataTypeISOGainMap
                }
                if CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                    source,
                    0,
                    kCGImageAuxiliaryDataTypeHDRGainMap
                ) != nil {
                    return kCGImageAuxiliaryDataTypeHDRGainMap
                }
                return nil
            }()

            var destinationProperties: [CFString: Any] = [
                kCGImagePropertyOrientation: 1,
                kCGImageDestinationLossyCompressionQuality: quality,
            ]
            if format == .jpeg {
                destinationProperties[kCGImagePropertyJFIFDictionary] = [
                    kCGImagePropertyJFIFIsProgressive: true,
                ] as CFDictionary
            }
            if let dpi = decoded.dpiWidth { destinationProperties[kCGImagePropertyDPIWidth] = dpi }
            if let dpi = decoded.dpiHeight { destinationProperties[kCGImagePropertyDPIHeight] = dpi }
            if let makerApple = sourceProperties?[kCGImagePropertyMakerAppleDictionary] as? [String: Any] {
                var hdrMakerApple: [String: Any] = [:]
                if let gain = makerApple["33"] { hdrMakerApple["33"] = gain }
                if let headroom = makerApple["48"] { hdrMakerApple["48"] = headroom }
                if !hdrMakerApple.isEmpty {
                    destinationProperties[kCGImagePropertyMakerAppleDictionary] = hdrMakerApple
                }
            }

            if !isResized,
               decoded.sourceOrientation == 1,
               let sourceAuxType,
               let auxDict = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, sourceAuxType),
               let destination = CGImageDestinationCreateWithURL(
                   outputURL as CFURL,
                   typeIdentifier as CFString,
                   1,
                   nil
               ) {
                CGImageDestinationAddImage(destination, decoded.image, destinationProperties as CFDictionary)
                CGImageDestinationAddAuxiliaryDataInfo(destination, sourceAuxType, auxDict)
                if CGImageDestinationFinalize(destination),
                   ImageDecoder.hasHDRGainMap(at: outputURL) {
                    return
                }
            }

            if let sourceAuxType,
               let originalAux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                   source,
                   0,
                   sourceAuxType
               ) as? [CFString: Any],
               var gainMapCI = CIImage(
                   contentsOf: sourceURL,
                   options: [
                       .auxiliaryHDRGainMap: true,
                       .applyOrientationProperty: true,
                       .colorSpace: NSNull(),
                   ]
               ),
               gainMapCI.extent.width > 0,
               gainMapCI.extent.height > 0 {
                let rawGainMapContext = CIContext(options: [
                    .workingColorSpace: NSNull(),
                    .outputColorSpace: NSNull(),
                    .cacheIntermediates: false,
                ])
                if gainMapCI.extent.origin != .zero {
                    gainMapCI = gainMapCI.transformed(by: CGAffineTransform(
                        translationX: -gainMapCI.extent.origin.x,
                        y: -gainMapCI.extent.origin.y
                    ))
                }
                if isResized, rawPixelSize.width > 0, rawPixelSize.height > 0 {
                    let scaleX = CGFloat(targetWidth) / CGFloat(rawPixelSize.width)
                    let scaleY = CGFloat(targetHeight) / CGFloat(rawPixelSize.height)
                    let scaledGainWidth = max(1, (gainMapCI.extent.width * scaleX).rounded())
                    let scaledGainHeight = max(1, (gainMapCI.extent.height * scaleY).rounded())
                    gainMapCI = gainMapCI
                        .samplingLinear()
                        .transformed(by: CGAffineTransform(
                            scaleX: scaledGainWidth / gainMapCI.extent.width,
                            y: scaledGainHeight / gainMapCI.extent.height
                        ))
                        .cropped(to: CGRect(x: 0, y: 0, width: scaledGainWidth, height: scaledGainHeight))
                }

                let gainWidth = max(1, Int(gainMapCI.extent.width.rounded()))
                let gainHeight = max(1, Int(gainMapCI.extent.height.rounded()))
                let origDesc = originalAux[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any]
                let origPixelFormat = (origDesc?[kCGImagePropertyPixelFormat] as? NSNumber)?.uint32Value
                let isMonochromeGainMap = origPixelFormat == nil
                    || origPixelFormat == UInt32(kCVPixelFormatType_OneComponent8)

                var newAux: [CFString: Any]
                if isMonochromeGainMap {
                    var gainBytes = [UInt8](repeating: 0, count: gainWidth * gainHeight)
                    rawGainMapContext.render(
                        gainMapCI,
                        toBitmap: &gainBytes,
                        rowBytes: gainWidth,
                        bounds: CGRect(x: 0, y: 0, width: gainWidth, height: gainHeight),
                        format: .L8,
                        colorSpace: nil
                    )
                    newAux = [
                        kCGImageAuxiliaryDataInfoData: Data(gainBytes),
                        kCGImageAuxiliaryDataInfoDataDescription: [
                            kCGImagePropertyWidth: gainWidth,
                            kCGImagePropertyHeight: gainHeight,
                            kCGImagePropertyBytesPerRow: gainWidth,
                            kCGImagePropertyPixelFormat: kCVPixelFormatType_OneComponent8,
                        ] as [CFString: Any],
                    ]
                } else {
                    let bytesPerRow = gainWidth * 4
                    var gainBytes = [UInt8](repeating: 0, count: bytesPerRow * gainHeight)
                    rawGainMapContext.render(
                        gainMapCI,
                        toBitmap: &gainBytes,
                        rowBytes: bytesPerRow,
                        bounds: CGRect(x: 0, y: 0, width: gainWidth, height: gainHeight),
                        format: .BGRA8,
                        colorSpace: nil
                    )
                    newAux = [
                        kCGImageAuxiliaryDataInfoData: Data(gainBytes),
                        kCGImageAuxiliaryDataInfoDataDescription: [
                            kCGImagePropertyWidth: gainWidth,
                            kCGImagePropertyHeight: gainHeight,
                            kCGImagePropertyBytesPerRow: bytesPerRow,
                            kCGImagePropertyPixelFormat: kCVPixelFormatType_32BGRA,
                        ] as [CFString: Any],
                    ]
                    if #available(macOS 15, *),
                       let cs = originalAux[kCGImageAuxiliaryDataInfoColorSpace] {
                        newAux[kCGImageAuxiliaryDataInfoColorSpace] = cs
                    }
                }
                if let metadata = originalAux[kCGImageAuxiliaryDataInfoMetadata] {
                    newAux[kCGImageAuxiliaryDataInfoMetadata] = metadata
                }
                if let destination = CGImageDestinationCreateWithURL(
                    outputURL as CFURL,
                    typeIdentifier as CFString,
                    1,
                    nil
                ) {
                    CGImageDestinationAddImage(
                        destination,
                        decoded.image,
                        destinationProperties as CFDictionary
                    )
                    CGImageDestinationAddAuxiliaryDataInfo(
                        destination,
                        sourceAuxType,
                        newAux as CFDictionary
                    )
                    if CGImageDestinationFinalize(destination),
                       ImageDecoder.hasHDRGainMap(at: outputURL) {
                        return
                    }
                }
            }
        }

        // Fallback (macOS 15+): synthesize ISO gain map via CoreImage .hdrImage when direct
        // auxiliary preservation could not produce an HDR gain map.
        if #available(macOS 15, *),
           var hdrCI = CIImage(
               contentsOf: sourceURL,
               options: [
                   .expandToHDR: true,
                   .applyOrientationProperty: true,
               ]
           ), hdrCI.extent.width > 0, hdrCI.extent.height > 0 {
            if hdrCI.extent.origin != .zero {
                hdrCI = hdrCI.transformed(by: CGAffineTransform(
                    translationX: -hdrCI.extent.origin.x,
                    y: -hdrCI.extent.origin.y
                ))
            }
            if Int(hdrCI.extent.width.rounded()) != targetWidth
                || Int(hdrCI.extent.height.rounded()) != targetHeight {
                let scaleX = CGFloat(targetWidth) / hdrCI.extent.width
                let scaleY = CGFloat(targetHeight) / hdrCI.extent.height
                hdrCI = hdrCI
                    .samplingLinear()
                    .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            }
            hdrCI = hdrCI.cropped(to: targetRect)

            let sdrCI = CIImage(cgImage: decoded.image).settingProperties(sdrProperties)
            let options: [CIImageRepresentationOption: Any] = [
                .hdrImage: hdrCI,
                CIImageRepresentationOption(
                    rawValue: kCGImageDestinationLossyCompressionQuality as String
                ): quality,
            ]
            let encodedData: Data?
            switch format {
            case .jpeg:
                encodedData = ciContext.jpegRepresentation(
                    of: sdrCI,
                    colorSpace: outputColorSpace,
                    options: options
                )
            case .heic:
                encodedData = ciContext.heifRepresentation(
                    of: sdrCI,
                    format: .RGBA8,
                    colorSpace: outputColorSpace,
                    options: options
                )
            default:
                encodedData = nil
            }
            if let encodedData, !encodedData.isEmpty {
                try encodedData.write(to: outputURL, options: .atomic)
                return
            }
        }

        throw CompressionEngineError.encodeFailed(format)
    }

    static func encodePPM(_ decoded: DecodedImage, to outputURL: URL) throws {
        try? FileManager.default.removeItem(at: outputURL)
        let width = decoded.image.width
        let height = decoded.image.height
        guard width > 0, height > 0 else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }
        let pixelCount = width * height
        var rgba = [UInt8](repeating: 0, count: pixelCount * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        ).rawValue
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.draw(decoded.image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }

        let header = Data("P6\n\(width) \(height)\n255\n".utf8)
        let headerCount = header.count
        var output = Data(count: headerCount + pixelCount * 3)
        output.withUnsafeMutableBytes { outRaw in
            guard let dst = outRaw.bindMemory(to: UInt8.self).baseAddress else { return }
            header.copyBytes(to: dst, count: headerCount)
            rgba.withUnsafeBufferPointer { srcBuf in
                guard let src = srcBuf.baseAddress else { return }
                var s = 0
                var d = headerCount
                let end = pixelCount * 4
                while s < end {
                    dst[d] = src[s]
                    dst[d + 1] = src[s + 1]
                    dst[d + 2] = src[s + 2]
                    s += 4
                    d += 3
                }
            }
        }
        try output.write(to: outputURL)
    }
}

enum StructuralSimilarity {
    /// Standard block SSIM applied to color-managed RGB channels. Alpha is
    /// included when either rendered image contains transparency so a color
    /// shift or changed transparency cannot hide behind an identical luma.
    static func score(reference: CGImage, candidate: CGImage) -> Double {
        guard reference.width == candidate.width,
              reference.height == candidate.height,
              reference.width > 0,
              reference.height > 0 else { return 0 }

        let target = comparisonSize(width: reference.width, height: reference.height)
        guard let left = rgba(reference, width: target.width, height: target.height),
              let right = rgba(candidate, width: target.width, height: target.height) else {
            return 0
        }

        let includeAlpha = left.hasTransparency || right.hasTransparency
        return combinedChannelScore(
            left.bytes,
            right.bytes,
            includeAlpha: includeAlpha,
            width: target.width,
            height: target.height
        )
    }

    private static func combinedChannelScore(
        _ left: [UInt8],
        _ right: [UInt8],
        includeAlpha: Bool,
        width: Int,
        height: Int
    ) -> Double {
        let c1: Double = (0.01 * 255.0) * (0.01 * 255.0)
        let c2: Double = (0.03 * 255.0) * (0.03 * 255.0)
        let blockSize = 8
        let channelCount = includeAlpha ? 4 : 3
        var totals = SIMD4<Double>(repeating: 0)
        var blockCount = 0

        left.withUnsafeBufferPointer { leftBuf in
            right.withUnsafeBufferPointer { rightBuf in
                guard let lp = leftBuf.baseAddress, let rp = rightBuf.baseAddress else { return }
                for y in stride(from: 0, to: height, by: blockSize) {
                    let maxY = min(y + blockSize, height)
                    for x in stride(from: 0, to: width, by: blockSize) {
                        let maxX = min(x + blockSize, width)
                        let n = (maxX - x) * (maxY - y)
                        guard n > 1 else { continue }
                        var sumL = SIMD4<Int32>(repeating: 0)
                        var sumR = SIMD4<Int32>(repeating: 0)
                        var sumL2 = SIMD4<Int32>(repeating: 0)
                        var sumR2 = SIMD4<Int32>(repeating: 0)
                        var sumLR = SIMD4<Int32>(repeating: 0)
                        for row in y ..< maxY {
                            var idx = (row * width + x) * 4
                            let rowEnd = (row * width + maxX) * 4
                            while idx < rowEnd {
                                let lv = SIMD4<Int32>(
                                    Int32(lp[idx]),
                                    Int32(lp[idx + 1]),
                                    Int32(lp[idx + 2]),
                                    Int32(lp[idx + 3])
                                )
                                let rv = SIMD4<Int32>(
                                    Int32(rp[idx]),
                                    Int32(rp[idx + 1]),
                                    Int32(rp[idx + 2]),
                                    Int32(rp[idx + 3])
                                )
                                sumL &+= lv
                                sumR &+= rv
                                sumL2 &+= lv &* lv
                                sumR2 &+= rv &* rv
                                sumLR &+= lv &* rv
                                idx += 4
                            }
                        }
                        let count = Double(n)
                        let invCount = 1.0 / count
                        let invCountMinus1 = 1.0 / Double(n - 1)
                        let dSumL = SIMD4<Double>(Double(sumL[0]), Double(sumL[1]), Double(sumL[2]), Double(sumL[3]))
                        let dSumR = SIMD4<Double>(Double(sumR[0]), Double(sumR[1]), Double(sumR[2]), Double(sumR[3]))
                        let meanL = dSumL * invCount
                        let meanR = dSumR * invCount
                        let dSumL2 = SIMD4<Double>(Double(sumL2[0]), Double(sumL2[1]), Double(sumL2[2]), Double(sumL2[3]))
                        let dSumR2 = SIMD4<Double>(Double(sumR2[0]), Double(sumR2[1]), Double(sumR2[2]), Double(sumR2[3]))
                        let dSumLR = SIMD4<Double>(Double(sumLR[0]), Double(sumLR[1]), Double(sumLR[2]), Double(sumLR[3]))
                        let varL = (dSumL2 - dSumL * meanL) * invCountMinus1
                        let varR = (dSumR2 - dSumR * meanR) * invCountMinus1
                        let cov = (dSumLR - dSumL * meanR) * invCountMinus1
                        let numerator = (2.0 * meanL * meanR + c1) * (2.0 * cov + c2)
                        let denominator = (meanL * meanL + meanR * meanR + c1) * (varL + varR + c2)
                        for ch in 0 ..< channelCount {
                            let den = denominator[ch]
                            totals[ch] += den == 0 ? 1.0 : numerator[ch] / den
                        }
                        blockCount += 1
                    }
                }
            }
        }
        guard blockCount > 0 else { return 0 }
        let invBlocks = 1.0 / Double(blockCount)
        var sum = 0.0
        for ch in 0 ..< channelCount {
            sum += max(0.0, min(1.0, totals[ch] * invBlocks))
        }
        return sum / Double(channelCount)
    }

    private static func comparisonSize(width: Int, height: Int) -> (width: Int, height: Int) {
        let largest = max(width, height)
        guard largest > 1_024 else { return (width, height) }
        let scale = 1_024.0 / Double(largest)
        return (max(1, Int(Double(width) * scale)), max(1, Int(Double(height) * scale)))
    }

    private static func rgba(
        _ image: CGImage,
        width: Int,
        height: Int
    ) -> (bytes: [UInt8], hasTransparency: Bool)? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let alpha = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.union(alpha).rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let mayHaveTransparency: Bool = switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
        var hasTransparency = false
        if mayHaveTransparency {
            bytes.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                var offset = 3
                let end = buf.count
                while offset < end {
                    if base[offset] < 255 {
                        hasTransparency = true
                        break
                    }
                    offset += 4
                }
            }
        }
        return (bytes, hasTransparency)
    }
}

final class CompressionEngine: @unchecked Sendable {
    private struct OperationKey: Hashable {
        let itemID: UUID
        let generation: Int
    }

    private struct CandidateBranchResult {
        let candidates: [CompressionCandidate]
        let selectedCandidateID: UUID?
        let failures: [String]

        var selectedCandidate: CompressionCandidate? {
            selectedCandidateID.flatMap { selectedID in
                candidates.first { $0.id == selectedID }
            }
        }
    }

    private final class CandidateBranchResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<CandidateBranchResult, Error>?

        func store(_ result: Result<CandidateBranchResult, Error>) {
            lock.lock()
            self.result = result
            lock.unlock()
        }

        func load() -> Result<CandidateBranchResult, Error> {
            lock.lock()
            defer { lock.unlock() }
            return result!
        }
    }

    let toolRunner: ToolRunner
    private let activeOperationLock = NSLock()
    private var activeOperation: OperationKey?
    private var cancelledOperations: Set<OperationKey> = []
    private var allOperationsCancelled = false

    init(toolRunner: ToolRunner = ToolRunner()) {
        self.toolRunner = toolRunner
    }

    func compress(
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        preset: QualityPreset,
        resize: ResizeOption? = nil,
        preferences: CompressionPreferences = .default,
        preserveHDR: Bool? = nil,
        fileStore: SessionFileStore
    ) throws -> CompressionResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        try throwIfCancelled(operation)
        let rawDecoded = try ImageDecoder.decode(snapshotURL)
        let originalPixelSize = rawDecoded.pixelSize
        let targetPixelSize = resize?.targetSize(for: originalPixelSize)
        let isResized = targetPixelSize != nil
        let decoded = try targetPixelSize.map { try ImageResizer.resize(rawDecoded, to: $0) } ?? rawDecoded
        let appliedResize: ResizeOption? = isResized ? resize : nil
        let originalBytes = try fileSize(snapshotURL)
        let quality = CompressionQuality.preset(preset)
        let effectivePreserveHDR = preserveHDR ?? preferences.preserveHDRGainMap
        let shouldAutoWebP = preferences.allowAutoConvertToWebP && decoded.format.isTraditionalFormat

        // BMP without resize and without auto-WebP skips encoding and requests user conversion.
        if decoded.format == .bmp, !isResized, !shouldAutoWebP {
            return CompressionResult(
                inputFormat: .bmp,
                hasTransparency: decoded.hasTransparency,
                hasHDRGainMap: false,
                preserveHDR: effectivePreserveHDR,
                originalByteCount: originalBytes,
                originalPixelSize: originalPixelSize,
                appliedResize: nil,
                pngCandidates: [],
                selectedPNGCandidateID: nil,
                candidatesByFormat: [:],
                selectedFormat: nil,
                selection: .needsFormatConversion,
                reviewRecommended: false,
                candidateFailureMessage: nil
            )
        }

        let candidateFormats = plannedCandidateFormats(
            for: decoded,
            preferences: preferences,
            isResized: isResized
        )
        let toolInputURL = try toolInputIfNeeded(
            decoded: decoded,
            sourceURL: snapshotURL,
            itemID: itemID,
            operation: operation,
            candidateFormats: candidateFormats,
            isResized: isResized,
            preserveHDR: effectivePreserveHDR,
            fileStore: fileStore
        )

        var pngCandidates: [CompressionCandidate] = []
        var selectedPNGCandidateID: UUID?
        var candidatesByFormat: [LitheImageFormat: CompressionCandidate] = [:]
        var candidateFailures: [String] = []

        switch decoded.format {
        case .jpeg:
            if shouldAutoWebP {
                let jpegBox = CandidateBranchResultBox()
                let webpBox = CandidateBranchResultBox()
                let group = DispatchGroup()
                let queue = DispatchQueue.global(qos: .userInitiated)

                group.enter()
                queue.async {
                    defer { group.leave() }
                    jpegBox.store(Result {
                        try self.makeJPEGCandidateBranch(
                            decoded: decoded,
                            rawPixelSize: originalPixelSize,
                            sourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            toolInputURL: toolInputURL,
                            originalBytes: originalBytes,
                            preset: preset,
                            isResized: isResized,
                            preserveHDR: effectivePreserveHDR,
                            fileStore: fileStore
                        )
                    })
                }
                group.enter()
                queue.async {
                    defer { group.leave() }
                    webpBox.store(Result {
                        try self.makeWebPCandidateBranch(
                            decoded: decoded,
                            rawPixelSize: originalPixelSize,
                            sourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            toolInputURL: toolInputURL,
                            originalBytes: originalBytes,
                            preset: preset,
                            isResized: isResized,
                            preserveHDR: effectivePreserveHDR,
                            fileStore: fileStore
                        )
                    })
                }
                group.wait()

                let jpegBranch = try jpegBox.load().get()
                let webpBranch = try webpBox.load().get()
                if let candidate = jpegBranch.selectedCandidate {
                    candidatesByFormat[.jpeg] = candidate
                }
                if let candidate = webpBranch.selectedCandidate {
                    candidatesByFormat[.webp] = candidate
                }
                candidateFailures.append(contentsOf: jpegBranch.failures)
                candidateFailures.append(contentsOf: webpBranch.failures)
                try throwIfCancelled(operation)
            } else {
                let jpegBranch = try makeJPEGCandidateBranch(
                    decoded: decoded,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    toolInputURL: toolInputURL,
                    originalBytes: originalBytes,
                    preset: preset,
                    isResized: isResized,
                    preserveHDR: effectivePreserveHDR,
                    fileStore: fileStore
                )
                if let candidate = jpegBranch.selectedCandidate {
                    candidatesByFormat[.jpeg] = candidate
                }
                candidateFailures.append(contentsOf: jpegBranch.failures)
            }
            if candidatesByFormat[.jpeg] == nil, candidatesByFormat[.webp] == nil {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .png:
            let shouldTryJPEG = !decoded.hasTransparency && preferences.allowAutoConvertOpaquePNGToJPEG
            if !shouldTryJPEG, !shouldAutoWebP {
                let pngBranch = try makePNGCandidateBranch(
                    decoded: decoded,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    toolInputURL: toolInputURL,
                    originalBytes: originalBytes,
                    preset: preset,
                    isResized: isResized,
                    fileStore: fileStore
                )
                pngCandidates = pngBranch.candidates
                selectedPNGCandidateID = pngBranch.selectedCandidateID
                if let selectedPNG = pngBranch.selectedCandidate {
                    candidatesByFormat[.png] = selectedPNG
                }
                candidateFailures.append(contentsOf: pngBranch.failures)
            } else {
                let pngBox = CandidateBranchResultBox()
                let jpegBox = shouldTryJPEG ? CandidateBranchResultBox() : nil
                let webpBox = shouldAutoWebP ? CandidateBranchResultBox() : nil
                let group = DispatchGroup()
                let queue = DispatchQueue.global(qos: .userInitiated)

                group.enter()
                queue.async {
                    defer { group.leave() }
                    pngBox.store(Result {
                        try self.makePNGCandidateBranch(
                            decoded: decoded,
                            rawPixelSize: originalPixelSize,
                            sourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            toolInputURL: toolInputURL,
                            originalBytes: originalBytes,
                            preset: preset,
                            isResized: isResized,
                            fileStore: fileStore
                        )
                    })
                }
                if let jpegBox {
                    group.enter()
                    queue.async {
                        defer { group.leave() }
                        jpegBox.store(Result {
                            try self.makeOpaquePNGJPEGCandidateBranch(
                                decoded: decoded,
                                rawPixelSize: originalPixelSize,
                                sourceURL: snapshotURL,
                                itemID: itemID,
                                generation: generation,
                                quality: quality,
                                toolInputURL: toolInputURL,
                                isResized: isResized,
                                fileStore: fileStore
                            )
                        })
                    }
                }
                if let webpBox {
                    group.enter()
                    queue.async {
                        defer { group.leave() }
                        webpBox.store(Result {
                            try self.makeWebPCandidateBranch(
                                decoded: decoded,
                                rawPixelSize: originalPixelSize,
                                sourceURL: snapshotURL,
                                itemID: itemID,
                                generation: generation,
                                quality: quality,
                                toolInputURL: toolInputURL,
                                originalBytes: originalBytes,
                                preset: preset,
                                isResized: isResized,
                                preserveHDR: effectivePreserveHDR,
                                fileStore: fileStore
                            )
                        })
                    }
                }
                group.wait()

                let pngBranch = try pngBox.load().get()
                pngCandidates = pngBranch.candidates
                selectedPNGCandidateID = pngBranch.selectedCandidateID
                if let selectedPNG = pngBranch.selectedCandidate {
                    candidatesByFormat[.png] = selectedPNG
                }
                candidateFailures.append(contentsOf: pngBranch.failures)

                if let jpegBox {
                    let jpegBranch = try jpegBox.load().get()
                    if let candidate = jpegBranch.selectedCandidate {
                        candidatesByFormat[.jpeg] = candidate
                    }
                    candidateFailures.append(contentsOf: jpegBranch.failures)
                }
                if let webpBox {
                    let webpBranch = try webpBox.load().get()
                    if let candidate = webpBranch.selectedCandidate {
                        candidatesByFormat[.webp] = candidate
                    }
                    candidateFailures.append(contentsOf: webpBranch.failures)
                }
                try throwIfCancelled(operation)
            }
            if selectedPNGCandidateID == nil,
               candidatesByFormat[.jpeg] == nil,
               candidatesByFormat[.webp] == nil {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .webp:
            let webpBranch = try makeWebPCandidateBranch(
                decoded: decoded,
                rawPixelSize: originalPixelSize,
                sourceURL: snapshotURL,
                itemID: itemID,
                generation: generation,
                quality: quality,
                toolInputURL: toolInputURL,
                originalBytes: originalBytes,
                preset: preset,
                isResized: isResized,
                preserveHDR: effectivePreserveHDR,
                fileStore: fileStore
            )
            if let candidate = webpBranch.selectedCandidate {
                candidatesByFormat[.webp] = candidate
            }
            candidateFailures.append(contentsOf: webpBranch.failures)
            guard candidatesByFormat[.webp] != nil else {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .heic:
            do {
                candidatesByFormat[.heic] = try makeHEICCandidateWithSSIMStepUp(
                    decoded: decoded,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    preset: preset,
                    toolInputURL: toolInputURL,
                    isResized: isResized,
                    preserveHDR: effectivePreserveHDR,
                    fileStore: fileStore
                )
            } catch {
                try propagateCancellation(error)
                candidateFailures.append("HEIC：\(error.localizedDescription)")
            }
            guard candidatesByFormat[.heic] != nil else {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .avif:
            do {
                candidatesByFormat[.avif] = try makeCandidate(
                    decoded: decoded,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    format: .avif,
                    quality: quality,
                    toolInputURL: toolInputURL,
                    isResized: isResized,
                    preserveHDR: effectivePreserveHDR,
                    variant: "lossy",
                    fileStore: fileStore
                )
            } catch {
                try propagateCancellation(error)
                candidateFailures.append("AVIF：\(error.localizedDescription)")
            }
            guard candidatesByFormat[.avif] != nil else {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .tiff:
            if shouldAutoWebP {
                let tiffBox = CandidateBranchResultBox()
                let webpBox = CandidateBranchResultBox()
                let group = DispatchGroup()
                let queue = DispatchQueue.global(qos: .userInitiated)

                group.enter()
                queue.async {
                    defer { group.leave() }
                    tiffBox.store(Result {
                        try self.makeTIFFCandidateBranch(
                            decoded: decoded,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            preset: preset,
                            fileStore: fileStore
                        )
                    })
                }
                group.enter()
                queue.async {
                    defer { group.leave() }
                    webpBox.store(Result {
                        try self.makeWebPCandidateBranch(
                            decoded: decoded,
                            rawPixelSize: originalPixelSize,
                            sourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            toolInputURL: toolInputURL,
                            originalBytes: originalBytes,
                            preset: preset,
                            isResized: isResized,
                            preserveHDR: effectivePreserveHDR,
                            fileStore: fileStore
                        )
                    })
                }
                group.wait()

                let tiffBranch = try tiffBox.load().get()
                let webpBranch = try webpBox.load().get()
                if let candidate = tiffBranch.selectedCandidate {
                    candidatesByFormat[.tiff] = candidate
                }
                if let candidate = webpBranch.selectedCandidate {
                    candidatesByFormat[.webp] = candidate
                }
                candidateFailures.append(contentsOf: tiffBranch.failures)
                candidateFailures.append(contentsOf: webpBranch.failures)
                try throwIfCancelled(operation)
            } else {
                let tiffBranch = try makeTIFFCandidateBranch(
                    decoded: decoded,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    preset: preset,
                    fileStore: fileStore
                )
                if let candidate = tiffBranch.selectedCandidate {
                    candidatesByFormat[.tiff] = candidate
                }
                candidateFailures.append(contentsOf: tiffBranch.failures)
            }
            if candidatesByFormat[.tiff] == nil, candidatesByFormat[.webp] == nil {
                throw CompressionEngineError.validationFailed(
                    candidateFailures.joined(separator: "；")
                )
            }

        case .bmp:
            if shouldAutoWebP {
                let webpBranch = try makeWebPCandidateBranch(
                    decoded: decoded,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    toolInputURL: toolInputURL,
                    originalBytes: originalBytes,
                    preset: preset,
                    isResized: isResized,
                    preserveHDR: effectivePreserveHDR,
                    fileStore: fileStore
                )
                if let candidate = webpBranch.selectedCandidate {
                    candidatesByFormat[.webp] = candidate
                }
                candidateFailures.append(contentsOf: webpBranch.failures)
            }
            if isResized, candidatesByFormat[.webp] == nil {
                do {
                    candidatesByFormat[.bmp] = try makeCandidate(
                        decoded: decoded,
                        rawPixelSize: originalPixelSize,
                        sourceURL: snapshotURL,
                        itemID: itemID,
                        generation: generation,
                        format: .bmp,
                        quality: quality,
                        toolInputURL: toolInputURL,
                        isResized: isResized,
                        preserveHDR: effectivePreserveHDR,
                        variant: "resized",
                        fileStore: fileStore
                    )
                } catch {
                    try propagateCancellation(error)
                    candidateFailures.append("BMP：\(error.localizedDescription)")
                }
            }
        }

        let pngCandidate = selectedPNGCandidateID.flatMap { selectedID in
            pngCandidates.first { $0.id == selectedID }
        }
        var factsByFormat: [LitheImageFormat: CandidateFacts] = [:]
        for (format, candidate) in candidatesByFormat {
            factsByFormat[format] = CandidateFacts(
                format: format,
                byteCount: candidate.byteCount,
                ssim: candidate.ssim
            )
        }
        if let pngCandidate {
            factsByFormat[.png] = CandidateFacts(
                format: .png,
                byteCount: pngCandidate.byteCount,
                ssim: pngCandidate.ssim
            )
        }

        let decision = CompressionPolicy.choose(
            inputFormat: decoded.format,
            hasTransparency: decoded.hasTransparency,
            originalBytes: originalBytes,
            preset: preset,
            candidates: factsByFormat,
            preferences: preferences,
            isResized: isResized
        )
        let selectedFormat: LitheImageFormat?
        let review: Bool
        switch decision {
        case let .candidate(format, reviewRecommended):
            selectedFormat = format
            review = reviewRecommended
                || (format == .png && pngCandidate?.isBelowReferenceQuality == true)
        case .noBenefit, .needsFormatConversion:
            selectedFormat = nil
            review = false
        }
        return CompressionResult(
            inputFormat: decoded.format,
            hasTransparency: decoded.hasTransparency,
            hasHDRGainMap: decoded.hasHDRGainMap,
            preserveHDR: effectivePreserveHDR,
            originalByteCount: originalBytes,
            originalPixelSize: originalPixelSize,
            appliedResize: appliedResize,
            pngCandidates: pngCandidates,
            selectedPNGCandidateID: selectedPNGCandidateID,
            candidatesByFormat: candidatesByFormat,
            selectedFormat: selectedFormat,
            selection: decision,
            reviewRecommended: review,
            candidateFailureMessage: candidateFailures.isEmpty
                ? nil
                : candidateFailures.joined(separator: "；")
        )
    }

    func recompress(
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        format: LitheImageFormat,
        quality: CompressionQuality,
        resize: ResizeOption? = nil,
        preserveHDR: Bool = true,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        try throwIfCancelled(operation)
        let rawDecoded = try ImageDecoder.decode(snapshotURL)
        let originalPixelSize = rawDecoded.pixelSize
        let targetPixelSize = resize?.targetSize(for: originalPixelSize)
        let isResized = targetPixelSize != nil
        let decoded = try targetPixelSize.map { try ImageResizer.resize(rawDecoded, to: $0) } ?? rawDecoded
        if format == .jpeg, decoded.hasTransparency {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.transparentToJPEG", fallback: "透明图片不能转为 JPEG"))
        }
        if format == .bmp, decoded.hasTransparency {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.transparentToBMP", fallback: "透明图片不能转为 BMP"))
        }
        let toolInputURL = try toolInputIfNeeded(
            decoded: decoded,
            sourceURL: snapshotURL,
            itemID: itemID,
            operation: operation,
            candidateFormats: [format],
            isResized: isResized,
            preserveHDR: preserveHDR,
            fileStore: fileStore
        )
        if format == .heic, case let .preset(preset) = quality {
            return try makeHEICCandidateWithSSIMStepUp(
                decoded: decoded,
                rawPixelSize: originalPixelSize,
                sourceURL: snapshotURL,
                itemID: itemID,
                generation: generation,
                preset: preset,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: preserveHDR,
                fileStore: fileStore
            )
        }
        return try makeCandidate(
            decoded: decoded,
            rawPixelSize: originalPixelSize,
            sourceURL: snapshotURL,
            itemID: itemID,
            generation: generation,
            format: format,
            quality: quality,
            toolInputURL: toolInputURL,
            isResized: isResized,
            preserveHDR: preserveHDR,
            fileStore: fileStore
        )
    }

    func preparePNGPaletteCandidates(
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        existingCandidates: [CompressionCandidate],
        resize: ResizeOption? = nil,
        fileStore: SessionFileStore
    ) throws -> [CompressionCandidate] {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        try throwIfCancelled(operation)

        let rawDecoded = try ImageDecoder.decode(snapshotURL)
        guard rawDecoded.format == .png || !existingCandidates.isEmpty else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.palettePNGOnly", fallback: "只有 PNG 可以准备调色板候选"))
        }
        let targetPixelSize = resize?.targetSize(for: rawDecoded.pixelSize)
        let isResized = targetPixelSize != nil
        let decoded = try targetPixelSize.map { try ImageResizer.resize(rawDecoded, to: $0) } ?? rawDecoded
        let existingMaximumColors = Set(existingCandidates.compactMap(\.pngPaletteMaximumColors))
        let preparationOrder = PNGPaletteCandidatePolicy.additionalPreparationOrder
            + [PNGPaletteCandidatePolicy.initialMaximumColors]
        let missingMaximumColors = preparationOrder.filter { !existingMaximumColors.contains($0) }
        guard !missingMaximumColors.isEmpty else { return [] }

        guard let normalizedInput = try toolInputIfNeeded(
            decoded: decoded,
            sourceURL: snapshotURL,
            itemID: itemID,
            operation: operation,
            candidateFormats: [.png],
            isResized: isResized,
            preserveHDR: false,
            fileStore: fileStore
        ) else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.missingNormalizedInput", fallback: "缺少规范化工具输入"))
        }
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        for maximumColors in missingMaximumColors {
            try throwIfCancelled(operation)
            do {
                candidates.append(try makePNGPaletteCandidate(
                    decoded: decoded,
                    normalizedInput: normalizedInput,
                    metadataSourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    maximumColors: maximumColors,
                    quality: existingCandidates.first?.quality ?? .default,
                    operation: operation,
                    fileStore: fileStore
                ))
            } catch {
                try propagateCancellation(error)
                failures.append(L10n.fmt("error.engine.paletteProbeFailed", fallback: "%lld 色探测：%@", maximumColors, error.localizedDescription))
            }
        }
        try throwIfCancelled(operation)
        guard !candidates.isEmpty else {
            throw CompressionEngineError.validationFailed(
                failures.isEmpty
                    ? L10n.tr("error.engine.noNewPNGCandidate", fallback: "没有生成新的 PNG 候选")
                    : failures.joined(separator: L10n.tr("common.listSeparator", fallback: "；"))
            )
        }
        return candidates
    }

    private func plannedCandidateFormats(
        for decoded: DecodedImage,
        preferences: CompressionPreferences,
        isResized: Bool
    ) -> [LitheImageFormat] {
        let shouldAutoWebP = preferences.allowAutoConvertToWebP && decoded.format.isTraditionalFormat
        switch decoded.format {
        case .jpeg:
            return shouldAutoWebP ? [.jpeg, .webp] : [.jpeg]
        case .png:
            var formats: [LitheImageFormat] = [.png]
            if !decoded.hasTransparency && preferences.allowAutoConvertOpaquePNGToJPEG {
                formats.append(.jpeg)
            }
            if shouldAutoWebP {
                formats.append(.webp)
            }
            return formats
        case .webp:
            return [.webp]
        case .heic:
            return [.heic]
        case .avif:
            return [.avif]
        case .tiff:
            return shouldAutoWebP ? [.tiff, .webp] : [.tiff]
        case .bmp:
            if shouldAutoWebP {
                return isResized ? [.webp, .bmp] : [.webp]
            }
            return isResized ? [.bmp] : []
        }
    }

    func cancel() {
        activeOperationLock.lock()
        allOperationsCancelled = true
        if let activeOperation { cancelledOperations.insert(activeOperation) }
        activeOperationLock.unlock()
        toolRunner.cancel()
    }

    func cancel(itemID: UUID) {
        activeOperationLock.lock()
        let operation = activeOperation
        let shouldCancel = operation?.itemID == itemID
        if shouldCancel, let operation { cancelledOperations.insert(operation) }
        activeOperationLock.unlock()
        if shouldCancel { toolRunner.cancel() }
    }

    func cancel(itemID: UUID, generation: Int) {
        let operation = OperationKey(itemID: itemID, generation: generation)
        activeOperationLock.lock()
        cancelledOperations.insert(operation)
        let shouldCancel = activeOperation == operation
        activeOperationLock.unlock()
        if shouldCancel { toolRunner.cancel() }
    }

    private func beginOperation(_ operation: OperationKey) {
        activeOperationLock.lock()
        activeOperation = operation
        activeOperationLock.unlock()
    }

    private func endOperation(_ operation: OperationKey) {
        activeOperationLock.lock()
        if activeOperation == operation { activeOperation = nil }
        cancelledOperations.remove(operation)
        activeOperationLock.unlock()
    }

    private func throwIfCancelled(_ operation: OperationKey) throws {
        if isCancelled(operation) { throw CompressionEngineError.cancelled }
    }

    private func isCancelled(_ operation: OperationKey) -> Bool {
        activeOperationLock.lock()
        let cancelled = allOperationsCancelled || cancelledOperations.contains(operation)
        activeOperationLock.unlock()
        return cancelled
    }

    private func propagateCancellation(_ error: Error) throws {
        if case CompressionEngineError.cancelled = error { throw error }
        if let toolError = error as? ToolRunnerError,
           case .cancelled = toolError {
            throw error
        }
    }

    private func makeJPEGCandidateBranch(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        toolInputURL: URL?,
        originalBytes: Int64,
        preset: QualityPreset,
        isResized: Bool,
        preserveHDR: Bool,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        do {
            candidates.append(try makeCandidate(
                decoded: decoded,
                rawPixelSize: rawPixelSize,
                sourceURL: sourceURL,
                itemID: itemID,
                generation: generation,
                format: .jpeg,
                quality: quality,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: preserveHDR,
                variant: "lossy",
                fileStore: fileStore
            ))
        } catch {
            try propagateCancellation(error)
            failures.append("JPEG：\(error.localizedDescription)")
        }
        try throwIfCancelled(operation)
        let preservesHDR = decoded.hasHDRGainMap && preserveHDR
        if !isResized,
           !preservesHDR,
           candidates.first.map({
               !isAcceptable($0, originalBytes: originalBytes, preset: preset)
           }) ?? true {
            do {
                if let lossless = try makeLosslessJPEGCandidate(
                    decoded: decoded,
                    sourceURL: sourceURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    preserveHDR: preserveHDR,
                    fileStore: fileStore
                ) {
                    candidates.append(lossless)
                }
            } catch {
                try propagateCancellation(error)
                failures.append(L10n.fmt("error.engine.jpegLosslessFailed", fallback: "JPEG 无损优化：%@", error.localizedDescription))
            }
        }
        return CandidateBranchResult(
            candidates: candidates,
            selectedCandidateID: preferredCandidate(candidates, preset: preset)?.id,
            failures: failures
        )
    }

    private func makePNGCandidateBranch(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        toolInputURL: URL?,
        originalBytes: Int64,
        preset: QualityPreset,
        isResized: Bool,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        do {
            candidates.append(try makeCandidate(
                decoded: decoded,
                rawPixelSize: rawPixelSize,
                sourceURL: sourceURL,
                itemID: itemID,
                generation: generation,
                format: .png,
                quality: quality,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: false,
                variant: "lossy",
                fileStore: fileStore
            ))
        } catch {
            try propagateCancellation(error)
            failures.append("PNG：\(error.localizedDescription)")
        }
        try throwIfCancelled(operation)
        let needsLosslessFallback = candidates.first.map { candidate in
            isResized
                ? candidate.ssim < preset.minimumSSIM
                : !isAcceptable(candidate, originalBytes: originalBytes, preset: preset)
        } ?? true
        if needsLosslessFallback {
            do {
                candidates.append(try makeLosslessPNGCandidate(
                    decoded: decoded,
                    metadataSourceURL: sourceURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    fileStore: fileStore
                ))
            } catch {
                try propagateCancellation(error)
                failures.append(L10n.fmt("error.engine.pngLosslessFailed", fallback: "PNG 无损优化：%@", error.localizedDescription))
            }
        }
        return CandidateBranchResult(
            candidates: candidates,
            selectedCandidateID: preferredCandidate(candidates, preset: preset)?.id,
            failures: failures
        )
    }

    private func makeOpaquePNGJPEGCandidateBranch(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        toolInputURL: URL?,
        isResized: Bool,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        do {
            let candidate = try makeCandidate(
                decoded: decoded,
                rawPixelSize: rawPixelSize,
                sourceURL: sourceURL,
                itemID: itemID,
                generation: generation,
                format: .jpeg,
                quality: quality,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: false,
                variant: "lossy",
                fileStore: fileStore
            )
            return CandidateBranchResult(
                candidates: [candidate],
                selectedCandidateID: candidate.id,
                failures: []
            )
        } catch {
            try propagateCancellation(error)
            return CandidateBranchResult(
                candidates: [],
                selectedCandidateID: nil,
                failures: ["JPEG：\(error.localizedDescription)"]
            )
        }
    }

    private func makeWebPCandidateBranch(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        toolInputURL: URL?,
        originalBytes: Int64,
        preset: QualityPreset,
        isResized: Bool,
        preserveHDR: Bool,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        do {
            candidates.append(try makeCandidate(
                decoded: decoded,
                rawPixelSize: rawPixelSize,
                sourceURL: sourceURL,
                itemID: itemID,
                generation: generation,
                format: .webp,
                quality: quality,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: preserveHDR,
                variant: "webp-lossy",
                fileStore: fileStore
            ))
        } catch {
            try propagateCancellation(error)
            failures.append("WebP：\(error.localizedDescription)")
        }
        try throwIfCancelled(operation)
        let shouldTryLossless: Bool = {
            guard toolRunner.bundledTool(named: "cwebp") != nil else { return false }
            if candidates.isEmpty {
                return decoded.format != .jpeg
            }
            guard decoded.format != .jpeg, let lossy = candidates.first else { return false }
            return isResized
                ? lossy.ssim < preset.minimumSSIM
                : !isAcceptable(lossy, originalBytes: originalBytes, preset: preset)
        }()
        if shouldTryLossless {
            do {
                candidates.append(try makeLosslessWebPCandidate(
                    decoded: decoded,
                    toolInputURL: toolInputURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    preserveHDR: preserveHDR,
                    fileStore: fileStore
                ))
            } catch {
                try propagateCancellation(error)
                failures.append(L10n.fmt("error.engine.webpLosslessFailed", fallback: "WebP 无损优化：%@", error.localizedDescription))
            }
        }
        return CandidateBranchResult(
            candidates: candidates,
            selectedCandidateID: preferredCandidate(candidates, preset: preset)?.id,
            failures: failures
        )
    }

    private func makeTIFFCandidateBranch(
        decoded: DecodedImage,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        preset: QualityPreset,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        let compressions: [(name: String, code: Int)] = [
            ("tiff-zip", 8),
            ("tiff-lzw", 5),
        ]
        for entry in compressions {
            try throwIfCancelled(operation)
            do {
                let outputURL = try fileStore.candidateURL(
                    itemID: itemID,
                    format: .tiff,
                    generation: generation,
                    variant: entry.name
                )
                try ImageEncoder.encode(
                    decoded,
                    format: .tiff,
                    quality: 1,
                    tiffCompression: entry.code,
                    to: outputURL
                )
                candidates.append(try validatedCandidate(
                    decoded: decoded,
                    outputURL: outputURL,
                    format: .tiff,
                    quality: quality,
                    backend: .imageIO,
                    preserveHDR: false
                ))
            } catch {
                try propagateCancellation(error)
                failures.append("TIFF (\(entry.name))：\(error.localizedDescription)")
            }
        }
        return CandidateBranchResult(
            candidates: candidates,
            selectedCandidateID: preferredCandidate(candidates, preset: preset)?.id,
            failures: failures
        )
    }

    private func makeHEICCandidateWithSSIMStepUp(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        preset: QualityPreset,
        toolInputURL: URL?,
        isResized: Bool,
        preserveHDR: Bool,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        let presetQuality: CompressionQuality = .preset(preset)
        let initial = try makeCandidate(
            decoded: decoded,
            rawPixelSize: rawPixelSize,
            sourceURL: sourceURL,
            itemID: itemID,
            generation: generation,
            format: .heic,
            quality: presetQuality,
            toolInputURL: toolInputURL,
            isResized: isResized,
            preserveHDR: preserveHDR,
            variant: "lossy",
            fileStore: fileStore
        )
        if initial.ssim >= preset.minimumSSIM {
            return initial
        }

        var candidates = [initial]
        for fallbackLevel in preset.heicStepUpFallbackLevels {
            try throwIfCancelled(operation)
            do {
                let stepped = try makeCandidate(
                    decoded: decoded,
                    rawPixelSize: rawPixelSize,
                    sourceURL: sourceURL,
                    itemID: itemID,
                    generation: generation,
                    format: .heic,
                    quality: .advanced(fallbackLevel),
                    toolInputURL: toolInputURL,
                    isResized: isResized,
                    preserveHDR: preserveHDR,
                    variant: "lossy-stepup-\(fallbackLevel.rawValue)",
                    fileStore: fileStore
                )
                let labeled = CompressionCandidate(
                    id: stepped.id,
                    format: stepped.format,
                    url: stepped.url,
                    byteCount: stepped.byteCount,
                    ssim: stepped.ssim,
                    quality: presetQuality,
                    backend: stepped.backend,
                    pngPaletteMaximumColors: stepped.pngPaletteMaximumColors,
                    pixelSize: stepped.pixelSize,
                    preservesHDRGainMap: stepped.preservesHDRGainMap
                )
                candidates.append(labeled)
                if labeled.ssim >= preset.minimumSSIM {
                    break
                }
            } catch {
                try propagateCancellation(error)
            }
        }
        return preferredCandidate(candidates, preset: preset) ?? initial
    }

    private func makeCandidate(
        decoded: DecodedImage,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        format: LitheImageFormat,
        quality: CompressionQuality,
        toolInputURL: URL?,
        isResized: Bool,
        preserveHDR: Bool,
        variant: String? = nil,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        try throwIfCancelled(operation)

        if format == .tiff {
            let tiffBranch = try makeTIFFCandidateBranch(
                decoded: decoded,
                itemID: itemID,
                generation: generation,
                quality: quality,
                preset: quality.preset ?? .balanced,
                fileStore: fileStore
            )
            if let winner = tiffBranch.selectedCandidate {
                return winner
            }
            throw CompressionEngineError.validationFailed(
                tiffBranch.failures.isEmpty
                    ? L10n.fmt("error.engine.encodeFailed", fallback: "无法生成 %@", format.displayName)
                    : tiffBranch.failures.joined(separator: "；")
            )
        }

        let outputURL = try fileStore.candidateURL(
            itemID: itemID,
            format: format,
            generation: generation,
            variant: variant
        )

        if format == .webp {
            guard toolRunner.bundledTool(named: "cwebp") != nil else {
                throw ToolRunnerError.unavailable("cwebp")
            }
            guard let toolInputURL else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.missingNormalizedInput", fallback: "缺少规范化工具输入"))
            }
            try encodeWebPWithBundledTool(
                sourceURL: toolInputURL,
                outputURL: outputURL,
                quality: quality,
                lossless: false,
                operation: operation
            )
            try throwIfCancelled(operation)
            return try validatedCandidate(
                decoded: decoded,
                outputURL: outputURL,
                format: .webp,
                quality: quality,
                backend: .cwebp,
                preserveHDR: preserveHDR
            )
        }

        if decoded.hasHDRGainMap, preserveHDR, format.supportsHDRGainMap {
            try ImageEncoder.encodeHDR(
                decoded,
                sourceURL: sourceURL,
                format: format,
                quality: quality.level.imageIOQuality(for: format),
                isResized: isResized,
                rawPixelSize: rawPixelSize,
                to: outputURL
            )
            try throwIfCancelled(operation)
            return try validatedCandidate(
                decoded: decoded,
                outputURL: outputURL,
                format: format,
                quality: quality,
                backend: .imageIO,
                preserveHDR: true
            )
        }

        if format == .heic || format == .avif || format == .bmp {
            try ImageEncoder.encode(
                decoded,
                format: format,
                quality: quality.level.imageIOQuality(for: format),
                to: outputURL
            )
            try throwIfCancelled(operation)
            return try validatedCandidate(
                decoded: decoded,
                outputURL: outputURL,
                format: format,
                quality: quality,
                backend: .imageIO,
                preserveHDR: preserveHDR
            )
        }

        var usedBundledTool = false
        if (format == .png && toolRunner.bundledTool(named: "pngquant") != nil)
            || (format == .jpeg && toolRunner.bundledTool(named: "cjpegli") != nil) {
            do {
                guard let toolInputURL else {
                    throw CompressionEngineError.validationFailed(L10n.tr("error.engine.missingNormalizedInput", fallback: "缺少规范化工具输入"))
                }
                switch format {
                case .png:
                    usedBundledTool = try encodePNGWithBundledToolsIfAvailable(
                        decoded: decoded,
                        sourceURL: toolInputURL,
                        metadataSourceURL: sourceURL,
                        outputURL: outputURL,
                        maximumColors: PNGPaletteCandidatePolicy.initialMaximumColors,
                        requireOxiPNG: false,
                        preserveICCP: !decoded.isStandardSRGB,
                        operation: operation
                    )
                case .jpeg:
                    usedBundledTool = try encodeJPEGWithBundledToolIfAvailable(
                        decoded: decoded,
                        sourceURL: toolInputURL,
                        outputURL: outputURL,
                        quality: quality,
                        operation: operation
                    )
                default:
                    usedBundledTool = false
                }
            } catch {
                try propagateCancellation(error)
                usedBundledTool = false
            }
        }
        if usedBundledTool, format == .jpeg {
            do {
                try JPEGMetadataSanitizer.sanitize(
                    outputURL,
                    dpiWidth: decoded.dpiWidth,
                    dpiHeight: decoded.dpiHeight
                )
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                usedBundledTool = false
            }
        }
        if !usedBundledTool {
            try throwIfCancelled(operation)
            try encodeImageIOFallback(
                decoded: decoded,
                metadataSourceURL: sourceURL,
                format: format,
                quality: quality,
                outputURL: outputURL,
                operation: operation
            )
        }
        try throwIfCancelled(operation)

        do {
            return try validatedCandidate(
                decoded: decoded,
                outputURL: outputURL,
                format: format,
                quality: quality,
                backend: usedBundledTool
                    ? (format == .png ? .pngquant : .cjpegli)
                    : .imageIO,
                pngPaletteMaximumColors: usedBundledTool && format == .png
                    ? PNGPaletteCandidatePolicy.initialMaximumColors
                    : nil,
                preserveHDR: preserveHDR
            )
        } catch {
            guard usedBundledTool else { throw error }
            try encodeImageIOFallback(
                decoded: decoded,
                metadataSourceURL: sourceURL,
                format: format,
                quality: quality,
                outputURL: outputURL,
                operation: operation
            )
            return try validatedCandidate(
                decoded: decoded,
                outputURL: outputURL,
                format: format,
                quality: quality,
                backend: .imageIO,
                pngPaletteMaximumColors: nil,
                preserveHDR: preserveHDR
            )
        }
    }

    private func makeLosslessWebPCandidate(
        decoded: DecodedImage,
        toolInputURL: URL?,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        preserveHDR: Bool,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        try throwIfCancelled(operation)
        guard toolRunner.bundledTool(named: "cwebp") != nil else {
            throw ToolRunnerError.unavailable("cwebp")
        }
        guard let toolInputURL else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.missingNormalizedInput", fallback: "缺少规范化工具输入"))
        }
        let outputURL = try fileStore.candidateURL(
            itemID: itemID,
            format: .webp,
            generation: generation,
            variant: "webp-lossless"
        )
        try encodeWebPWithBundledTool(
            sourceURL: toolInputURL,
            outputURL: outputURL,
            quality: quality,
            lossless: true,
            operation: operation
        )
        try throwIfCancelled(operation)
        return try validatedCandidate(
            decoded: decoded,
            outputURL: outputURL,
            format: .webp,
            quality: quality,
            backend: .cwebp,
            preserveHDR: preserveHDR
        )
    }

    private func makePNGPaletteCandidate(
        decoded: DecodedImage,
        normalizedInput: URL,
        metadataSourceURL: URL,
        itemID: UUID,
        generation: Int,
        maximumColors: Int,
        quality: CompressionQuality,
        operation: OperationKey,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let outputURL = try fileStore.candidateURL(
            itemID: itemID,
            format: .png,
            generation: generation,
            variant: "palette-\(maximumColors)"
        )
        let encoded = try encodePNGWithBundledToolsIfAvailable(
            decoded: decoded,
            sourceURL: normalizedInput,
            metadataSourceURL: metadataSourceURL,
            outputURL: outputURL,
            maximumColors: maximumColors,
            requireOxiPNG: true,
            preserveICCP: !decoded.isStandardSRGB,
            operation: operation
        )
        guard encoded else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.pngToolsFailed", fallback: "pngquant 或 OxiPNG 编码失败"))
        }
        return try validatedCandidate(
            decoded: decoded,
            outputURL: outputURL,
            format: .png,
            quality: quality,
            backend: .pngquant,
            pngPaletteMaximumColors: maximumColors,
            preserveHDR: false
        )
    }

    private func validatedCandidate(
        decoded: DecodedImage,
        outputURL: URL,
        format: LitheImageFormat,
        quality: CompressionQuality,
        backend: CompressionBackend,
        pngPaletteMaximumColors: Int? = nil,
        preserveHDR: Bool = false
    ) throws -> CompressionCandidate {
        let candidateDecoded = try ImageDecoder.decode(outputURL)
        guard candidateDecoded.format == format else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.formatMismatch", fallback: "格式与扩展名不一致"))
        }
        guard candidateDecoded.image.width == decoded.image.width,
              candidateDecoded.image.height == decoded.image.height else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.dimensionsChanged", fallback: "像素尺寸发生变化"))
        }
        if decoded.hasTransparency, format.supportsTransparency, !candidateDecoded.hasTransparency {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.transparencyLost", fallback: "透明区域丢失"))
        }
        guard candidateDecoded.sourceOrientation == 1 else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.orientationNotNormalized", fallback: "输出方向未规范化"))
        }
        if decoded.hasEmbeddedICCProfile, format.supportsWideGamutICC {
            if decoded.isStandardSRGB {
                let preservesEmbeddedProfile = candidateDecoded.hasEmbeddedICCProfile
                    && candidateDecoded.iccProfile != nil
                guard preservesEmbeddedProfile || candidateDecoded.isStandardSRGB else {
                    throw CompressionEngineError.validationFailed(L10n.tr("error.engine.iccLost", fallback: "ICC 色彩配置丢失"))
                }
            } else {
                guard candidateDecoded.hasEmbeddedICCProfile,
                      candidateDecoded.iccProfile != nil else {
                    throw CompressionEngineError.validationFailed(L10n.tr("error.engine.iccLost", fallback: "ICC 色彩配置丢失"))
                }
            }
        }
        if format.supportsDPIPreservation {
            if let sourceDPI = decoded.dpiWidth,
               candidateDecoded.dpiWidth.map({ abs(sourceDPI - $0) > 0.5 }) != false {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.dpiXChanged", fallback: "水平像素密度发生变化"))
            }
            if let sourceDPI = decoded.dpiHeight,
               candidateDecoded.dpiHeight.map({ abs(sourceDPI - $0) > 0.5 }) != false {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.dpiYChanged", fallback: "垂直像素密度发生变化"))
            }
        }
        let expectHDRGainMap = decoded.hasHDRGainMap && preserveHDR && format.supportsHDRGainMap
        if expectHDRGainMap {
            guard candidateDecoded.hasHDRGainMap else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.hdrGainMapLost", fallback: "HDR 增益图丢失"))
            }
        } else if decoded.hasHDRGainMap, !preserveHDR {
            guard !candidateDecoded.hasHDRGainMap else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.hdrGainMapNotStripped", fallback: "HDR 增益图未移除"))
            }
        }
        let score = StructuralSimilarity.score(
            reference: decoded.image,
            candidate: candidateDecoded.image
        )
        return CompressionCandidate(
            format: format,
            url: outputURL,
            byteCount: try fileSize(outputURL),
            ssim: score,
            quality: quality,
            backend: backend,
            pngPaletteMaximumColors: pngPaletteMaximumColors,
            pixelSize: candidateDecoded.pixelSize,
            preservesHDRGainMap: candidateDecoded.hasHDRGainMap
        )
    }

    private func toolInputIfNeeded(
        decoded: DecodedImage,
        sourceURL: URL,
        itemID: UUID,
        operation: OperationKey,
        candidateFormats: [LitheImageFormat],
        isResized: Bool = false,
        preserveHDR: Bool = true,
        fileStore: SessionFileStore
    ) throws -> URL? {
        let needsBundledToolInput = candidateFormats.contains { format in
            switch format {
            case .png:
                toolRunner.bundledTool(named: "pngquant") != nil
            case .jpeg:
                !(decoded.hasHDRGainMap && preserveHDR)
                    && toolRunner.bundledTool(named: "cjpegli") != nil
            case .webp:
                toolRunner.bundledTool(named: "cwebp") != nil
            case .heic, .avif, .tiff, .bmp:
                false
            }
        }
        guard needsBundledToolInput else { return nil }
        do {
            try throwIfCancelled(operation)
            if !isResized, decoded.format == .png, decoded.sourceOrientation == 1 {
                return sourceURL
            }

            let pngInputURL = try fileStore.normalizedInputURL(itemID: itemID)
            if isReusableNormalizedInput(pngInputURL, decoded: decoded) {
                return pngInputURL
            }

            if canUseFastPPMInput(
                decoded: decoded,
                candidateFormats: candidateFormats,
                fileStore: fileStore
            ) {
                let ppmInputURL = try fileStore.normalizedPPMInputURL(itemID: itemID)
                if isReusableNormalizedPPMInput(ppmInputURL, decoded: decoded) {
                    return ppmInputURL
                }
                try? FileManager.default.removeItem(at: ppmInputURL)

                let temporaryPPMURL = try fileStore.temporaryNormalizedPPMInputURL(itemID: itemID)
                defer { try? FileManager.default.removeItem(at: temporaryPPMURL) }
                try ImageEncoder.encodePPM(decoded, to: temporaryPPMURL)
                try throwIfCancelled(operation)
                do {
                    try FileManager.default.moveItem(at: temporaryPPMURL, to: ppmInputURL)
                } catch {
                    guard isReusableNormalizedPPMInput(ppmInputURL, decoded: decoded) else {
                        throw error
                    }
                }
                return ppmInputURL
            }

            try? FileManager.default.removeItem(at: pngInputURL)

            let temporaryURL = try fileStore.temporaryNormalizedInputURL(itemID: itemID)
            defer { try? FileManager.default.removeItem(at: temporaryURL) }
            try ImageEncoder.encode(
                decoded,
                format: .png,
                quality: 1,
                to: temporaryURL
            )
            try throwIfCancelled(operation)
            do {
                try FileManager.default.moveItem(at: temporaryURL, to: pngInputURL)
            } catch {
                guard isReusableNormalizedInput(pngInputURL, decoded: decoded) else { throw error }
            }
            return pngInputURL
        } catch {
            try propagateCancellation(error)
            return nil
        }
    }

    private func canUseFastPPMInput(
        decoded: DecodedImage,
        candidateFormats: [LitheImageFormat],
        fileStore: SessionFileStore
    ) -> Bool {
        let externalToolFormats = candidateFormats.filter { $0 == .png || $0 == .jpeg || $0 == .webp }
        guard !externalToolFormats.isEmpty,
              externalToolFormats.allSatisfy({ $0 == .jpeg || $0 == .webp }),
              !decoded.hasTransparency else {
            return false
        }
        let safeSRGBForPPM: Bool
        if decoded.hasEmbeddedICCProfile {
            safeSRGBForPPM = decoded.isStandardSRGB
        } else {
            safeSRGBForPPM = decoded.image.colorSpace == nil
                || decoded.image.colorSpace?.model == .rgb
        }
        guard safeSRGBForPPM else { return false }
        let expectedBytes = Int64(decoded.image.width) * Int64(decoded.image.height) * 3
            + 32 * 1_024 * 1_024
        return fileStore.hasAvailableTemporaryCapacity(bytes: expectedBytes)
    }

    private func isReusableNormalizedPPMInput(_ url: URL, decoded: DecodedImage) -> Bool {
        let expectedHeader = Data("P6\n\(decoded.image.width) \(decoded.image.height)\n255\n".utf8)
        let expectedSize = Int64(expectedHeader.count)
            + Int64(decoded.image.width) * Int64(decoded.image.height) * 3
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let actualSize = values.fileSize,
              Int64(actualSize) == expectedSize,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: expectedHeader.count) else {
            return false
        }
        return header == expectedHeader
    }

    private func isReusableNormalizedInput(_ url: URL, decoded: DecodedImage) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(
                source,
                0,
                nil
              ) as? [CFString: Any],
              (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
                == decoded.image.width,
              (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
                == decoded.image.height,
              ((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) == 1 else {
            return false
        }
        return true
    }

    private func encodeImageIOFallback(
        decoded: DecodedImage,
        metadataSourceURL: URL,
        format: LitheImageFormat,
        quality: CompressionQuality,
        outputURL: URL,
        operation: OperationKey
    ) throws {
        try ImageEncoder.encode(
            decoded,
            format: format,
            quality: quality.level.parameters.jpegQuality,
            to: outputURL
        )
        if format == .png,
           let oxipng = toolRunner.bundledTool(named: "oxipng") {
            do {
                _ = try toolRunner.run(executableURL: oxipng, arguments: [
                    "-o", "4", "-a", "--strip", "safe", outputURL.path,
                ], cancellationCheck: { self.isCancelled(operation) })
            } catch let error as ToolRunnerError {
                if case .cancelled = error { throw error }
                try ImageEncoder.encode(
                    decoded,
                    format: .png,
                    quality: 1,
                    to: outputURL
                )
            } catch {
                try ImageEncoder.encode(
                    decoded,
                    format: .png,
                    quality: 1,
                    to: outputURL
                )
            }
        }
        if format == .png,
           decoded.format == .png,
           decoded.hasEmbeddedICCProfile,
           !decoded.isStandardSRGB,
           !EmbeddedICCProfileDetector.containsProfile(at: outputURL, format: .png) {
            try PNGRenderingMetadataRestorer.restore(
                from: metadataSourceURL,
                to: outputURL,
                preserveICCP: true
            )
        }
    }

    private func makeLosslessPNGCandidate(
        decoded: DecodedImage,
        metadataSourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let outputURL = try fileStore.candidateURL(
            itemID: itemID,
            format: .png,
            generation: generation,
            variant: "lossless"
        )
        let operation = OperationKey(itemID: itemID, generation: generation)
        try encodeImageIOFallback(
            decoded: decoded,
            metadataSourceURL: metadataSourceURL,
            format: .png,
            quality: quality,
            outputURL: outputURL,
            operation: operation
        )
        return try validatedCandidate(
            decoded: decoded,
            outputURL: outputURL,
            format: .png,
            quality: quality,
            backend: .imageIO
        )
    }

    private func makeLosslessJPEGCandidate(
        decoded: DecodedImage,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        preserveHDR: Bool,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate? {
        guard let jpegtran = toolRunner.bundledTool(named: "jpegtran") else { return nil }
        let outputURL = try fileStore.candidateURL(
            itemID: itemID,
            format: .jpeg,
            generation: generation,
            variant: "lossless"
        )
        try? FileManager.default.removeItem(at: outputURL)
        var arguments = ["-copy", "all", "-optimize", "-progressive"]
        let transformArguments = jpegtranTransformArguments(for: decoded.sourceOrientation)
        if !transformArguments.isEmpty { arguments.append("-perfect") }
        arguments.append(contentsOf: transformArguments)
        arguments.append(contentsOf: ["-outfile", outputURL.path, sourceURL.path])
        let operation = OperationKey(itemID: itemID, generation: generation)
        _ = try toolRunner.run(
            executableURL: jpegtran,
            arguments: arguments,
            cancellationCheck: { self.isCancelled(operation) }
        )
        try JPEGMetadataSanitizer.sanitize(
            outputURL,
            dpiWidth: decoded.dpiWidth,
            dpiHeight: decoded.dpiHeight
        )
        return try validatedCandidate(
            decoded: decoded,
            outputURL: outputURL,
            format: .jpeg,
            quality: quality,
            backend: .jpegtran,
            preserveHDR: preserveHDR
        )
    }

    private func jpegtranTransformArguments(for orientation: Int32) -> [String] {
        switch orientation {
        case 2: ["-flip", "horizontal"]
        case 3: ["-rotate", "180"]
        case 4: ["-flip", "vertical"]
        case 5: ["-transpose"]
        case 6: ["-rotate", "90"]
        case 7: ["-transverse"]
        case 8: ["-rotate", "270"]
        default: []
        }
    }

    private func isAcceptable(
        _ candidate: CompressionCandidate,
        originalBytes: Int64,
        preset: QualityPreset
    ) -> Bool {
        candidate.ssim >= preset.minimumSSIM
            && CompressionPolicy.hasEffectiveSaving(
                originalBytes: originalBytes,
                resultBytes: candidate.byteCount
            )
    }

    private func preferredCandidate(
        _ candidates: [CompressionCandidate],
        preset: QualityPreset
    ) -> CompressionCandidate? {
        let qualityPassing = candidates.filter { $0.ssim >= preset.minimumSSIM }
        if !qualityPassing.isEmpty {
            return qualityPassing.min { $0.byteCount < $1.byteCount }
        }
        return candidates.max { $0.ssim < $1.ssim }
    }

    private func encodePNGWithBundledToolsIfAvailable(
        decoded: DecodedImage,
        sourceURL: URL,
        metadataSourceURL: URL,
        outputURL: URL,
        maximumColors: Int,
        requireOxiPNG: Bool,
        preserveICCP: Bool,
        operation: OperationKey
    ) throws -> Bool {
        guard let pngquant = toolRunner.bundledTool(named: "pngquant") else { return false }
        do {
            _ = try toolRunner.run(executableURL: pngquant, arguments: [
                "--force",
                "--speed", "3",
                "--quality", "0-100",
                "\(maximumColors)",
                "--output", outputURL.path,
                sourceURL.path,
            ], cancellationCheck: { self.isCancelled(operation) })
            if let oxipng = toolRunner.bundledTool(named: "oxipng") {
                _ = try toolRunner.run(executableURL: oxipng, arguments: [
                    "-o", "3", "-a", "--strip", "safe", outputURL.path,
                ], cancellationCheck: { self.isCancelled(operation) })
            } else if requireOxiPNG {
                try? FileManager.default.removeItem(at: outputURL)
                return false
            }
            let effectiveMetadataSource = decoded.format == .png ? metadataSourceURL : sourceURL
            try PNGRenderingMetadataRestorer.restore(
                from: effectiveMetadataSource,
                to: outputURL,
                preserveICCP: preserveICCP
            )
            return true
        } catch let error as ToolRunnerError {
            if case .cancelled = error { throw error }
            try? FileManager.default.removeItem(at: outputURL)
            return false
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            return false
        }
    }

    private func encodeJPEGWithBundledToolIfAvailable(
        decoded: DecodedImage,
        sourceURL: URL,
        outputURL: URL,
        quality: CompressionQuality,
        operation: OperationKey
    ) throws -> Bool {
        guard let cjpegli = toolRunner.bundledTool(named: "cjpegli") else { return false }
        do {
            try? FileManager.default.removeItem(at: outputURL)
            let qualityValue = quality.level.parameters.jpegQualityPercent
            let subsampling = JPEGSubsamplingPolicy.resolved(
                inputFormat: decoded.format,
                sourceSubsampling: decoded.sourceJPEGSubsampling,
                level: quality.level
            )
            _ = try toolRunner.run(executableURL: cjpegli, arguments: [
                sourceURL.path,
                outputURL.path,
                "--quality=\(qualityValue)",
                "--chroma_subsampling=\(subsampling.rawValue)",
            ], cancellationCheck: { self.isCancelled(operation) })
            return true
        } catch let error as ToolRunnerError {
            if case .cancelled = error { throw error }
            try? FileManager.default.removeItem(at: outputURL)
            return false
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            return false
        }
    }

    private func encodeWebPWithBundledTool(
        sourceURL: URL,
        outputURL: URL,
        quality: CompressionQuality,
        lossless: Bool,
        operation: OperationKey
    ) throws {
        guard let cwebp = toolRunner.bundledTool(named: "cwebp") else {
            throw ToolRunnerError.unavailable("cwebp")
        }
        try? FileManager.default.removeItem(at: outputURL)
        let arguments: [String]
        if lossless {
            arguments = [
                "-quiet",
                "-lossless",
                "-z", "6",
                "-metadata", "icc",
                sourceURL.path,
                "-o", outputURL.path,
            ]
        } else {
            let qualityValue = quality.level.webpQualityPercent
            arguments = [
                "-quiet",
                "-q", "\(qualityValue)",
                "-m", "5",
                "-sharp_yuv",
                "-metadata", "icc",
                sourceURL.path,
                "-o", outputURL.path,
            ]
        }
        do {
            _ = try toolRunner.run(
                executableURL: cwebp,
                arguments: arguments,
                cancellationCheck: { self.isCancelled(operation) }
            )
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    private func fileSize(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw FileLifecycleError.invalidFile(url) }
        return Int64(size)
    }
}

enum JPEGMetadataSanitizer {
    static func sanitize(
        _ url: URL,
        dpiWidth: Double? = nil,
        dpiHeight: Double? = nil
    ) throws {
        let bytes = [UInt8](try Data(contentsOf: url, options: [.mappedIfSafe]))
        guard bytes.count >= 4, bytes[0] == 0xff, bytes[1] == 0xd8 else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidJPEGMarker", fallback: "JPEG 标记无效"))
        }

        let replacementJFIF = makeJFIF(dpiWidth: dpiWidth, dpiHeight: dpiHeight)
        var output = Array(bytes[0..<2])
        if let replacementJFIF { output.append(contentsOf: replacementJFIF) }
        var cursor = 2
        while cursor < bytes.count {
            let markerStart = cursor
            guard bytes[cursor] == 0xff else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidJPEGMarkerBoundary", fallback: "JPEG 标记边界无效"))
            }
            while cursor < bytes.count, bytes[cursor] == 0xff { cursor += 1 }
            guard cursor < bytes.count else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.incompleteJPEGMarker", fallback: "JPEG 标记不完整"))
            }
            let marker = bytes[cursor]
            cursor += 1

            if marker == 0xd9 {
                output.append(contentsOf: bytes[markerStart..<bytes.count])
                cursor = bytes.count
                break
            }
            if marker == 0x01 || (0xd0...0xd7).contains(marker) {
                output.append(contentsOf: bytes[markerStart..<cursor])
                continue
            }

            guard cursor + 1 < bytes.count else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.missingJPEGSegmentLength", fallback: "JPEG 段长度缺失"))
            }
            let length = Int(bytes[cursor]) << 8 | Int(bytes[cursor + 1])
            guard length >= 2, cursor + length <= bytes.count else {
                throw CompressionEngineError.validationFailed(L10n.tr("error.engine.invalidJPEGSegmentLength", fallback: "JPEG 段长度无效"))
            }
            let segmentEnd = cursor + length
            if marker == 0xda {
                output.append(contentsOf: bytes[markerStart..<bytes.count])
                cursor = bytes.count
                break
            }
            let isJFIF = marker == 0xe0
                && hasPrefix("JFIF\0", bytes: bytes, start: cursor + 2, end: segmentEnd)
            if !(isJFIF && replacementJFIF != nil),
               shouldKeep(marker: marker, bytes: bytes, payloadStart: cursor + 2, end: segmentEnd) {
                output.append(contentsOf: bytes[markerStart..<segmentEnd])
            }
            cursor = segmentEnd
        }

        guard cursor == bytes.count else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.incompleteJPEG", fallback: "JPEG 数据不完整"))
        }
        try Data(output).write(to: url, options: .atomic)
    }

    private static func shouldKeep(
        marker: UInt8,
        bytes: [UInt8],
        payloadStart: Int,
        end: Int
    ) -> Bool {
        if marker == 0xfe { return false }
        guard (0xe0...0xef).contains(marker) else { return true }
        switch marker {
        case 0xe0:
            return hasPrefix("JFIF\0", bytes: bytes, start: payloadStart, end: end)
        case 0xe2:
            return hasPrefix("ICC_PROFILE\0", bytes: bytes, start: payloadStart, end: end)
        case 0xee:
            return hasPrefix("Adobe", bytes: bytes, start: payloadStart, end: end)
        default:
            return false
        }
    }

    private static func hasPrefix(
        _ value: String,
        bytes: [UInt8],
        start: Int,
        end: Int
    ) -> Bool {
        let prefix = Array(value.utf8)
        guard start >= 0, start + prefix.count <= end else { return false }
        return Array(bytes[start..<(start + prefix.count)]) == prefix
    }

    private static func makeJFIF(dpiWidth: Double?, dpiHeight: Double?) -> [UInt8]? {
        guard let dpiWidth, let dpiHeight,
              dpiWidth.isFinite, dpiHeight.isFinite,
              dpiWidth >= 1, dpiWidth <= Double(UInt16.max),
              dpiHeight >= 1, dpiHeight <= Double(UInt16.max) else { return nil }
        let x = UInt16(dpiWidth.rounded())
        let y = UInt16(dpiHeight.rounded())
        return [
            0xff, 0xe0, 0x00, 0x10,
            0x4a, 0x46, 0x49, 0x46, 0x00,
            0x01, 0x02,
            0x01,
            UInt8(x >> 8), UInt8(x & 0xff),
            UInt8(y >> 8), UInt8(y & 0xff),
            0x00, 0x00,
        ]
    }
}
