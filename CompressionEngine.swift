import Accelerate
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import zlib

enum SharedCIContext {
    static let standard = CIContext(options: [.cacheIntermediates: false])
    static let rawGainMap = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull(),
        .cacheIntermediates: false,
    ])
}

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

    static func effectiveColorSpace(for image: CGImage) -> CGColorSpace? {
        guard let space = image.colorSpace else { return nil }
        return space.model == .indexed ? space.baseColorSpace : space
    }

    static func isStandardSRGB(image: CGImage, iccProfile: Data? = nil) -> Bool {
        let space = effectiveColorSpace(for: image)
        if space?.name == CGColorSpace.sRGB {
            return true
        }
        let resolvedICC = iccProfile ?? (space?.copyICCData() as Data?)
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
        let sourceSpace = DecodedImage.effectiveColorSpace(for: decoded.image)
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
            iccProfile: DecodedImage.effectiveColorSpace(for: resizedImage)?.copyICCData() as Data? ?? decoded.iccProfile,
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
        let space = DecodedImage.effectiveColorSpace(for: image)
        guard let iccData = space?.copyICCData() as Data?, !iccData.isEmpty else {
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
              data.prefix(signature.count).elementsEqual(signature) else { return false }

        var offset = signature.count
        while offset + 12 <= data.count {
            let length = (UInt64(data[offset]) << 24)
                | (UInt64(data[offset + 1]) << 16)
                | (UInt64(data[offset + 2]) << 8)
                | UInt64(data[offset + 3])
            let chunkSize = Int64(length) + 12
            guard chunkSize <= Int64(data.count - offset) else { return false }
            let b0 = data[offset + 4]
            let b1 = data[offset + 5]
            let b2 = data[offset + 6]
            let b3 = data[offset + 7]
            if (b0 == 0x69 && b1 == 0x43 && b2 == 0x43 && b3 == 0x50) // iCCP
                || (b0 == 0x63 && b1 == 0x49 && b2 == 0x43 && b3 == 0x50) { // cICP
                return true
            }
            if b0 == 0x49 && b1 == 0x44 && b2 == 0x41 && b3 == 0x54 { // IDAT
                return false
            }
            offset += Int(chunkSize)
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
    private static let colorGamutChunkTypes: Set<String> = ["iCCP", "cICP", "sRGB", "gAMA", "cHRM"]

    static func writeStrippingColorGamutChunks(
        from sourceURL: URL,
        to destinationURL: URL
    ) throws {
        let source = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let sourceChunks = try chunks(in: source)
        var stripped = Data(capacity: source.count)
        stripped.append(signature)
        for chunk in sourceChunks where !colorGamutChunkTypes.contains(chunk.type) {
            stripped.append(source[chunk.range])
        }
        try stripped.write(to: destinationURL, options: .atomic)
    }

    static func containsPhysicalDimensionsChunk(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count >= signature.count,
              data.prefix(signature.count) == signature else {
            return false
        }
        var offset = signature.count
        while offset + 12 <= data.count {
            let length = (UInt64(data[offset]) << 24)
                | (UInt64(data[offset + 1]) << 16)
                | (UInt64(data[offset + 2]) << 8)
                | UInt64(data[offset + 3])
            let chunkSize = Int64(length) + 12
            guard chunkSize <= Int64(data.count - offset) else { return false }
            let b0 = data[offset + 4]
            let b1 = data[offset + 5]
            let b2 = data[offset + 6]
            let b3 = data[offset + 7]
            if b0 == 0x70 && b1 == 0x48 && b2 == 0x59 && b3 == 0x73 { // pHYs
                return true
            }
            if b0 == 0x49 && b1 == 0x44 && b2 == 0x41 && b3 == 0x54 { // IDAT
                return false
            }
            offset += Int(chunkSize)
        }
        return false
    }

    static func restore(
        from sourceURL: URL,
        to outputURL: URL,
        preserveICCP: Bool = true
    ) throws {
        let source = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let output = try Data(contentsOf: outputURL, options: .mappedIfSafe)
        let sourceChunks = try chunks(in: source)
        let typesToRestore: Set<String> = preserveICCP ? ["iCCP", "cICP", "pHYs"] : ["pHYs"]
        let renderingChunks = sourceChunks.filter { typesToRestore.contains($0.type) }
        guard !renderingChunks.isEmpty else { return }

        let restoringColorProfile = preserveICCP
            && renderingChunks.contains { $0.type == "iCCP" || $0.type == "cICP" }
        var typesToStrip = Set(renderingChunks.map(\.type))
        if restoringColorProfile {
            typesToStrip.formUnion(colorGamutChunkTypes)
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
    static func decode(
        _ url: URL,
        checkTransparency: Bool = true,
        checkPNGAnimation: Bool = true
    ) throws -> DecodedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CompressionEngineError.decodeFailed
        }
        return try decode(
            source: source,
            url: url,
            properties: nil,
            checkTransparency: checkTransparency,
            checkPNGAnimation: checkPNGAnimation
        )
    }

    static func decode(
        source: CGImageSource,
        url: URL,
        properties preloadedProperties: [CFString: Any]?,
        checkTransparency: Bool = true,
        checkPNGAnimation: Bool = true
    ) throws -> DecodedImage {
        let imageCount = CGImageSourceGetCount(source)
        guard imageCount > 0 else {
            throw CompressionEngineError.decodeFailed
        }
        let type = CGImageSourceGetType(source) as String?
        let format: LitheImageFormat
        switch type {
        case UTType.png.identifier:
            if imageCount > 1 || (checkPNGAnimation && PNGAnimationDetector.containsAnimationControl(at: url)) {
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

        let properties = preloadedProperties
            ?? (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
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
        let hasTransparency = checkTransparency
            && format.supportsTransparency
            && containsTransparentPixel(normalized)
        let hasHDRGainMap = format.supportsHDRGainMap && Self.hasHDRGainMap(in: source)
        let hasEmbeddedICCProfile = EmbeddedICCProfileDetector.containsProfile(
            at: url,
            format: format,
            properties: properties,
            image: normalized
        )
        let iccProfile = DecodedImage.effectiveColorSpace(for: normalized)?.copyICCData() as Data?
        return DecodedImage(
            image: normalized,
            format: format,
            hasTransparency: hasTransparency,
            sourceOrientation: orientationValue,
            dpiWidth: dpiWidth,
            dpiHeight: dpiHeight,
            iccProfile: iccProfile,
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
        let targetColorSpace: CGColorSpace = {
            if let space = DecodedImage.effectiveColorSpace(for: image),
               space.model == .rgb,
               space.supportsOutput,
               let icc = space.copyICCData() as Data?, !icc.isEmpty {
                return space
            }
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }()
        return SharedCIContext.standard.createCGImage(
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

        if let fastResult = containsTransparentPixelFast32bpp(image, width: width, height: height) {
            return fastResult
        }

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

    private static func containsTransparentPixelFast32bpp(
        _ image: CGImage,
        width: Int,
        height: Int
    ) -> Bool? {
        guard image.bitsPerComponent == 8,
              image.bitsPerPixel == 32,
              !image.bitmapInfo.contains(.floatComponents),
              image.colorSpace?.model != .indexed else {
            return nil
        }
        let byteOrder = image.bitmapInfo.intersection(.byteOrderMask)
        let isLittleEndian: Bool
        switch byteOrder {
        case .byteOrder32Little:
            isLittleEndian = true
        case .byteOrder32Big, CGBitmapInfo(rawValue: 0):
            isLittleEndian = false
        default:
            return nil
        }
        let alphaOffset: Int
        switch image.alphaInfo {
        case .first, .premultipliedFirst:
            alphaOffset = isLittleEndian ? 3 : 0
        case .last, .premultipliedLast:
            alphaOffset = isLittleEndian ? 0 : 3
        default:
            return nil
        }

        let bytesPerRow = image.bytesPerRow
        let rowByteLength = width * 4
        guard bytesPerRow >= rowByteLength,
              let cfData = image.dataProvider?.data,
              let base = CFDataGetBytePtr(cfData) else {
            return nil
        }
        let requiredBytes = bytesPerRow * (height - 1) + rowByteLength
        guard CFDataGetLength(cfData) >= requiredBytes else {
            return nil
        }

        let pairMask: UInt64 = alphaOffset == 3
            ? 0xFF00_0000_FF00_0000
            : 0x0000_00FF_0000_00FF
        let pairCount = width / 2
        let hasTrailingOddPixel = (width & 1) != 0
        let trailingOffset = (width - 1) * 4 + alphaOffset

        for row in 0 ..< height {
            let rowPtr = base.advanced(by: row * bytesPerRow)
            let rawRowPtr = UnsafeRawPointer(rowPtr)
            var byteOffset = 0
            for _ in 0 ..< pairCount {
                let word = rawRowPtr.loadUnaligned(fromByteOffset: byteOffset, as: UInt64.self)
                if (word & pairMask) != pairMask {
                    return true
                }
                byteOffset += 8
            }
            if hasTrailingOddPixel, rowPtr[trailingOffset] < 255 {
                return true
            }
        }
        return false
    }
}

enum PNGAnimationDetector {
    private static let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    static func containsAnimationControl(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              data.count >= 20,
              data.prefix(8).elementsEqual(signature) else { return false }
        var offset = 8
        while offset <= data.count - 12 {
            let length = (UInt64(data[offset]) << 24)
                | (UInt64(data[offset + 1]) << 16)
                | (UInt64(data[offset + 2]) << 8)
                | UInt64(data[offset + 3])
            let b0 = data[offset + 4]
            let b1 = data[offset + 5]
            let b2 = data[offset + 6]
            let b3 = data[offset + 7]
            if b0 == 0x61 && b1 == 0x63 && b2 == 0x54 && b3 == 0x4C { // acTL
                return true
            }
            if b0 == 0x49 && b1 == 0x44 && b2 == 0x41 && b3 == 0x54 { // IDAT
                return false
            }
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
        verifyGainMap: Bool = true,
        to outputURL: URL
    ) throws {
        guard format.supportsHDRGainMap else {
            throw CompressionEngineError.encodeFailed(format)
        }
        try? FileManager.default.removeItem(at: outputURL)

        if encodeHDRPrimary(
            decoded,
            sourceURL: sourceURL,
            format: format,
            quality: quality,
            isResized: isResized,
            rawPixelSize: rawPixelSize,
            verifyGainMap: verifyGainMap,
            to: outputURL
        ) {
            return
        }

        try encodeHDRSynthesizedFallback(
            decoded,
            sourceURL: sourceURL,
            format: format,
            quality: quality,
            to: outputURL
        )
    }

    static func encodeHDRPrimary(
        _ decoded: DecodedImage,
        sourceURL: URL,
        format: LitheImageFormat,
        quality: Double,
        isResized: Bool,
        rawPixelSize: ImagePixelSize,
        verifyGainMap: Bool,
        to outputURL: URL
    ) -> Bool {
        let targetWidth = decoded.image.width
        let targetHeight = decoded.image.height

        // Primary path: encode main image via CGImageDestination (honors quality cleanly without
        // CIContext.heifRepresentation's 2-3x gain-map bitrate inflation) and preserve the
        // auxiliary gain map (ISO 21496-1 or Apple HDRGainMap + MakerApple headroom keys 33/48).
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let typeIdentifier = utTypeIdentifier(for: format) else {
            return false
        }
        let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let sourceAux: (type: CFString, dict: CFDictionary)? = {
            if #available(macOS 15, *),
               let isoDict = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                   source,
                   0,
                   kCGImageAuxiliaryDataTypeISOGainMap
               ) {
                return (kCGImageAuxiliaryDataTypeISOGainMap, isoDict)
            }
            if let hdrDict = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source,
                0,
                kCGImageAuxiliaryDataTypeHDRGainMap
            ) {
                return (kCGImageAuxiliaryDataTypeHDRGainMap, hdrDict)
            }
            return nil
        }()
        guard let sourceAux else { return false }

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
           let destination = CGImageDestinationCreateWithURL(
               outputURL as CFURL,
               typeIdentifier as CFString,
               1,
               nil
           ) {
            CGImageDestinationAddImage(destination, decoded.image, destinationProperties as CFDictionary)
            CGImageDestinationAddAuxiliaryDataInfo(destination, sourceAux.type, sourceAux.dict)
            if CGImageDestinationFinalize(destination),
               (!verifyGainMap || ImageDecoder.hasHDRGainMap(at: outputURL)) {
                return true
            }
        }

        guard let originalAux = sourceAux.dict as? [CFString: Any],
              var gainMapCI = CIImage(
                  contentsOf: sourceURL,
                  options: [
                      .auxiliaryHDRGainMap: true,
                      .applyOrientationProperty: true,
                      .colorSpace: NSNull(),
                  ]
              ),
              gainMapCI.extent.width > 0,
              gainMapCI.extent.height > 0 else {
            return false
        }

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
            SharedCIContext.rawGainMap.render(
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
            SharedCIContext.rawGainMap.render(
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
                sourceAux.type,
                newAux as CFDictionary
            )
            if CGImageDestinationFinalize(destination),
               (!verifyGainMap || ImageDecoder.hasHDRGainMap(at: outputURL)) {
                return true
            }
        }
        return false
    }

    static func encodeHDRSynthesizedFallback(
        _ decoded: DecodedImage,
        sourceURL: URL,
        format: LitheImageFormat,
        quality: Double,
        to outputURL: URL
    ) throws {
        guard format.supportsHDRGainMap else {
            throw CompressionEngineError.encodeFailed(format)
        }
        try? FileManager.default.removeItem(at: outputURL)

        let outputColorSpace: CGColorSpace = {
            if let space = DecodedImage.effectiveColorSpace(for: decoded.image),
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
                encodedData = SharedCIContext.standard.jpegRepresentation(
                    of: sdrCI,
                    colorSpace: outputColorSpace,
                    options: options
                )
            case .heic:
                encodedData = SharedCIContext.standard.heifRepresentation(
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
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }
        do {
            let handle = try FileHandle(forWritingTo: outputURL)
            defer { try? handle.close() }
            try handle.write(contentsOf: Data("P6\n\(width) \(height)\n255\n".utf8))

            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
                CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
            ).rawValue
            let stripHeight = min(height, 256)
            let rgbaRowBytes = width * 4
            let rgbRowBytes = width * 3
            var rgbaStrip = [UInt8](repeating: 0, count: rgbaRowBytes * stripHeight)
            var rgbStrip = [UInt8](repeating: 0, count: rgbRowBytes * stripHeight)

            var startRow = 0
            while startRow < height {
                let rows = min(stripHeight, height - startRow)
                let drawn = rgbaStrip.withUnsafeMutableBytes { buffer -> Bool in
                    guard let context = CGContext(
                        data: buffer.baseAddress,
                        width: width,
                        height: rows,
                        bitsPerComponent: 8,
                        bytesPerRow: rgbaRowBytes,
                        space: space,
                        bitmapInfo: bitmapInfo
                    ) else { return false }
                    let drawY = -CGFloat(height - (startRow + rows))
                    context.draw(
                        decoded.image,
                        in: CGRect(x: 0, y: drawY, width: CGFloat(width), height: CGFloat(height))
                    )
                    return true
                }
                guard drawn else {
                    throw CompressionEngineError.encodeFailed(.jpeg)
                }
                let converted: vImage_Error = rgbaStrip.withUnsafeMutableBytes { srcRaw in
                    rgbStrip.withUnsafeMutableBytes { dstRaw in
                        var srcBuf = vImage_Buffer(
                            data: srcRaw.baseAddress,
                            height: vImagePixelCount(rows),
                            width: vImagePixelCount(width),
                            rowBytes: rgbaRowBytes
                        )
                        var dstBuf = vImage_Buffer(
                            data: dstRaw.baseAddress,
                            height: vImagePixelCount(rows),
                            width: vImagePixelCount(width),
                            rowBytes: rgbRowBytes
                        )
                        return vImageConvert_RGBA8888toRGB888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                    }
                }
                guard converted == kvImageNoError else {
                    throw CompressionEngineError.encodeFailed(.jpeg)
                }
                try handle.write(contentsOf: rgbStrip[0 ..< (rows * rgbRowBytes)])
                startRow += rows
            }
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    static func encodeStoreOnlyPNG(_ decoded: DecodedImage, to outputURL: URL) throws {
        try? FileManager.default.removeItem(at: outputURL)
        let image = decoded.image
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else {
            throw CompressionEngineError.encodeFailed(.png)
        }
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            throw CompressionEngineError.encodeFailed(.png)
        }

        let hasAlpha = decoded.hasTransparency
        let bytesPerPixel = hasAlpha ? 4 : 3
        let colorType: UInt8 = hasAlpha ? 6 : 2

        enum DirectPixelLayout {
            case rgb24
            case rgba32Straight
            case argb32Straight
            case bgra32Straight
            case abgr32Straight
            case rgba32Premul
            case argb32Premul
            case bgra32Premul
            case abgr32Premul
            case rgbx32Opaque
            case xrgb32Opaque
            case bgrx32Opaque
            case xbgr32Opaque
        }

        let directLayout: (layout: DirectPixelLayout, data: CFData, bytesPerRow: Int)? = {
            guard image.bitsPerComponent == 8,
                  !image.bitmapInfo.contains(.floatComponents),
                  image.colorSpace?.model == .rgb,
                  let cfData = image.dataProvider?.data else {
                return nil
            }
            let byteOrder = image.bitmapInfo.intersection(.byteOrderMask)
            let isLittle = byteOrder == .byteOrder32Little
            let isBigOrDefault = byteOrder == .byteOrder32Big || byteOrder == CGBitmapInfo(rawValue: 0)
            let rowBytes = image.bytesPerRow
            if !hasAlpha,
               image.bitsPerPixel == 24,
               image.alphaInfo == .none,
               isBigOrDefault,
               rowBytes >= width * 3,
               CFDataGetLength(cfData) >= rowBytes * (height - 1) + width * 3 {
                return (.rgb24, cfData, rowBytes)
            }
            guard image.bitsPerPixel == 32,
                  (isBigOrDefault || isLittle),
                  rowBytes >= width * 4,
                  CFDataGetLength(cfData) >= rowBytes * (height - 1) + width * 4 else {
                return nil
            }
            if hasAlpha {
                switch (image.alphaInfo, isLittle) {
                case (.last, false): return (.rgba32Straight, cfData, rowBytes)
                case (.first, false): return (.argb32Straight, cfData, rowBytes)
                case (.first, true): return (.bgra32Straight, cfData, rowBytes)
                case (.last, true): return (.abgr32Straight, cfData, rowBytes)
                case (.premultipliedLast, false): return (.rgba32Premul, cfData, rowBytes)
                case (.premultipliedFirst, false): return (.argb32Premul, cfData, rowBytes)
                case (.premultipliedFirst, true): return (.bgra32Premul, cfData, rowBytes)
                case (.premultipliedLast, true): return (.abgr32Premul, cfData, rowBytes)
                default: return nil
                }
            } else {
                switch (image.alphaInfo, isLittle) {
                case (.noneSkipLast, false), (.last, false), (.premultipliedLast, false):
                    return (.rgbx32Opaque, cfData, rowBytes)
                case (.noneSkipFirst, false), (.first, false), (.premultipliedFirst, false):
                    return (.xrgb32Opaque, cfData, rowBytes)
                case (.noneSkipFirst, true), (.first, true), (.premultipliedFirst, true):
                    return (.bgrx32Opaque, cfData, rowBytes)
                case (.noneSkipLast, true), (.last, true), (.premultipliedLast, true):
                    return (.xbgr32Opaque, cfData, rowBytes)
                default:
                    return nil
                }
            }
        }()

        let fallbackColorSpace: CGColorSpace = {
            if let space = DecodedImage.effectiveColorSpace(for: image),
               space.model == .rgb,
               space.supportsOutput {
                return space
            }
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }()

        let iccToEmbed: Data? = {
            if directLayout != nil {
                guard !decoded.isStandardSRGB || decoded.hasEmbeddedICCProfile else { return nil }
                let data = decoded.iccProfile
                    ?? (DecodedImage.effectiveColorSpace(for: image)?.copyICCData() as Data?)
                return data?.isEmpty == false ? data : nil
            } else {
                let isFallbackSRGB = fallbackColorSpace.name == CGColorSpace.sRGB
                guard !isFallbackSRGB || decoded.hasEmbeddedICCProfile else { return nil }
                let data = fallbackColorSpace.copyICCData() as Data?
                return data?.isEmpty == false ? data : nil
            }
        }()

        do {
            let handle = try FileHandle(forWritingTo: outputURL)
            defer { try? handle.close() }

            var writer = StreamingStorePNGWriter(
                handle: handle,
                totalRawBytes: Int64(height) * Int64(1 + width * bytesPerPixel)
            )
            try writer.writeHeader(
                width: width,
                height: height,
                colorType: colorType,
                iccProfile: iccToEmbed,
                dpiWidth: decoded.dpiWidth,
                dpiHeight: decoded.dpiHeight
            )

            let stripHeight = min(height, 64)
            let outRowBytes = width * bytesPerPixel

            if let direct = directLayout {
                guard let base = CFDataGetBytePtr(direct.data) else {
                    throw CompressionEngineError.encodeFailed(.png)
                }
                let srcRowBytes = direct.bytesPerRow
                var scratchRGBA = [UInt8]()
                var outStrip = [UInt8]()

                switch direct.layout {
                case .rgb24, .rgba32Straight:
                    for row in 0 ..< height {
                        try writer.feedScanline(
                            pixels: base.advanced(by: row * srcRowBytes),
                            byteCount: outRowBytes
                        )
                    }

                case .argb32Straight, .bgra32Straight, .abgr32Straight,
                     .rgba32Premul, .argb32Premul, .bgra32Premul, .abgr32Premul:
                    outStrip = [UInt8](repeating: 0, count: outRowBytes * stripHeight)
                    let needsPermute = direct.layout != .rgba32Premul
                    let needsUnpremultiply: Bool = switch direct.layout {
                    case .rgba32Premul, .argb32Premul, .bgra32Premul, .abgr32Premul: true
                    default: false
                    }
                    if needsPermute && needsUnpremultiply {
                        scratchRGBA = [UInt8](repeating: 0, count: outRowBytes * stripHeight)
                    }
                    let permuteMap: [UInt8] = switch direct.layout {
                    case .argb32Straight, .argb32Premul: [1, 2, 3, 0]
                    case .bgra32Straight, .bgra32Premul: [2, 1, 0, 3]
                    case .abgr32Straight, .abgr32Premul: [3, 2, 1, 0]
                    default: [0, 1, 2, 3]
                    }

                    var startRow = 0
                    while startRow < height {
                        let rows = min(stripHeight, height - startRow)
                        let srcPtr = UnsafeMutableRawPointer(mutating: base.advanced(by: startRow * srcRowBytes))
                        var srcBuf = vImage_Buffer(
                            data: srcPtr,
                            height: vImagePixelCount(rows),
                            width: vImagePixelCount(width),
                            rowBytes: srcRowBytes
                        )
                        let status: vImage_Error = outStrip.withUnsafeMutableBytes { outRaw in
                            var dstBuf = vImage_Buffer(
                                data: outRaw.baseAddress,
                                height: vImagePixelCount(rows),
                                width: vImagePixelCount(width),
                                rowBytes: outRowBytes
                            )
                            if needsPermute && needsUnpremultiply {
                                return scratchRGBA.withUnsafeMutableBytes { midRaw in
                                    var midBuf = vImage_Buffer(
                                        data: midRaw.baseAddress,
                                        height: vImagePixelCount(rows),
                                        width: vImagePixelCount(width),
                                        rowBytes: outRowBytes
                                    )
                                    let pErr = vImagePermuteChannels_ARGB8888(
                                        &srcBuf,
                                        &midBuf,
                                        permuteMap,
                                        vImage_Flags(kvImageNoFlags)
                                    )
                                    guard pErr == kvImageNoError else { return pErr }
                                    return vImageUnpremultiplyData_RGBA8888(
                                        &midBuf,
                                        &dstBuf,
                                        vImage_Flags(kvImageNoFlags)
                                    )
                                }
                            } else if needsPermute {
                                return vImagePermuteChannels_ARGB8888(
                                    &srcBuf,
                                    &dstBuf,
                                    permuteMap,
                                    vImage_Flags(kvImageNoFlags)
                                )
                            } else {
                                return vImageUnpremultiplyData_RGBA8888(
                                    &srcBuf,
                                    &dstBuf,
                                    vImage_Flags(kvImageNoFlags)
                                )
                            }
                        }
                        guard status == kvImageNoError else {
                            throw CompressionEngineError.encodeFailed(.png)
                        }
                        try outStrip.withUnsafeBufferPointer { outBuf in
                            guard let outBase = outBuf.baseAddress else { return }
                            for r in 0 ..< rows {
                                try writer.feedScanline(
                                    pixels: outBase.advanced(by: r * outRowBytes),
                                    byteCount: outRowBytes
                                )
                            }
                        }
                        startRow += rows
                    }

                case .rgbx32Opaque, .xrgb32Opaque, .bgrx32Opaque, .xbgr32Opaque:
                    outStrip = [UInt8](repeating: 0, count: outRowBytes * stripHeight)
                    if direct.layout == .xbgr32Opaque {
                        scratchRGBA = [UInt8](repeating: 0, count: width * 4 * stripHeight)
                    }
                    var startRow = 0
                    while startRow < height {
                        let rows = min(stripHeight, height - startRow)
                        let srcPtr = UnsafeMutableRawPointer(mutating: base.advanced(by: startRow * srcRowBytes))
                        var srcBuf = vImage_Buffer(
                            data: srcPtr,
                            height: vImagePixelCount(rows),
                            width: vImagePixelCount(width),
                            rowBytes: srcRowBytes
                        )
                        let status: vImage_Error = outStrip.withUnsafeMutableBytes { outRaw in
                            var dstBuf = vImage_Buffer(
                                data: outRaw.baseAddress,
                                height: vImagePixelCount(rows),
                                width: vImagePixelCount(width),
                                rowBytes: outRowBytes
                            )
                            switch direct.layout {
                            case .rgbx32Opaque:
                                return vImageConvert_RGBA8888toRGB888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            case .xrgb32Opaque:
                                return vImageConvert_ARGB8888toRGB888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            case .bgrx32Opaque:
                                return vImageConvert_BGRA8888toRGB888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            case .xbgr32Opaque:
                                return scratchRGBA.withUnsafeMutableBytes { midRaw in
                                    var midBuf = vImage_Buffer(
                                        data: midRaw.baseAddress,
                                        height: vImagePixelCount(rows),
                                        width: vImagePixelCount(width),
                                        rowBytes: width * 4
                                    )
                                    let pErr = vImagePermuteChannels_ARGB8888(
                                        &srcBuf,
                                        &midBuf,
                                        [3, 2, 1, 0],
                                        vImage_Flags(kvImageNoFlags)
                                    )
                                    guard pErr == kvImageNoError else { return pErr }
                                    return vImageConvert_RGBA8888toRGB888(&midBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                                }
                            default:
                                return kvImageInvalidParameter
                            }
                        }
                        guard status == kvImageNoError else {
                            throw CompressionEngineError.encodeFailed(.png)
                        }
                        try outStrip.withUnsafeBufferPointer { outBuf in
                            guard let outBase = outBuf.baseAddress else { return }
                            for r in 0 ..< rows {
                                try writer.feedScanline(
                                    pixels: outBase.advanced(by: r * outRowBytes),
                                    byteCount: outRowBytes
                                )
                            }
                        }
                        startRow += rows
                    }
                }
            } else {
                let rgbaRowBytes = width * 4
                let alphaInfo: CGImageAlphaInfo = hasAlpha ? .premultipliedLast : .noneSkipLast
                let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
                    CGBitmapInfo(rawValue: alphaInfo.rawValue)
                ).rawValue
                var rgbaStrip = [UInt8](repeating: 0, count: rgbaRowBytes * stripHeight)
                var outStrip = [UInt8](repeating: 0, count: outRowBytes * stripHeight)

                var startRow = 0
                while startRow < height {
                    let rows = min(stripHeight, height - startRow)
                    let drawn = rgbaStrip.withUnsafeMutableBytes { buffer -> Bool in
                        guard let context = CGContext(
                            data: buffer.baseAddress,
                            width: width,
                            height: rows,
                            bitsPerComponent: 8,
                            bytesPerRow: rgbaRowBytes,
                            space: fallbackColorSpace,
                            bitmapInfo: bitmapInfo
                        ) else { return false }
                        if hasAlpha {
                            context.clear(CGRect(x: 0, y: 0, width: width, height: rows))
                        }
                        let drawY = -CGFloat(height - (startRow + rows))
                        context.draw(
                            image,
                            in: CGRect(x: 0, y: drawY, width: CGFloat(width), height: CGFloat(height))
                        )
                        return true
                    }
                    guard drawn else {
                        throw CompressionEngineError.encodeFailed(.png)
                    }
                    let status: vImage_Error = rgbaStrip.withUnsafeMutableBytes { srcRaw in
                        outStrip.withUnsafeMutableBytes { dstRaw in
                            var srcBuf = vImage_Buffer(
                                data: srcRaw.baseAddress,
                                height: vImagePixelCount(rows),
                                width: vImagePixelCount(width),
                                rowBytes: rgbaRowBytes
                            )
                            var dstBuf = vImage_Buffer(
                                data: dstRaw.baseAddress,
                                height: vImagePixelCount(rows),
                                width: vImagePixelCount(width),
                                rowBytes: outRowBytes
                            )
                            if hasAlpha {
                                return vImageUnpremultiplyData_RGBA8888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            } else {
                                return vImageConvert_RGBA8888toRGB888(&srcBuf, &dstBuf, vImage_Flags(kvImageNoFlags))
                            }
                        }
                    }
                    guard status == kvImageNoError else {
                        throw CompressionEngineError.encodeFailed(.png)
                    }
                    try outStrip.withUnsafeBufferPointer { outBuf in
                        guard let outBase = outBuf.baseAddress else { return }
                        for r in 0 ..< rows {
                            try writer.feedScanline(
                                pixels: outBase.advanced(by: r * outRowBytes),
                                byteCount: outRowBytes
                            )
                        }
                    }
                    startRow += rows
                }
            }

            try writer.finish()
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }
}

private struct StreamingStorePNGWriter {
    private static let pngSignature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
    private static let maxStoredBlockSize = 65_535

    private let handle: FileHandle
    private var bytesRemaining: Int64
    private var blockBuffer: [UInt8]
    private var blockLength = 0
    private var chunkBuffer: [UInt8]
    private var isFirstIDAT = true
    private var adler: uLong = adler32(0, nil, 0)

    init(handle: FileHandle, totalRawBytes: Int64) {
        self.handle = handle
        self.bytesRemaining = totalRawBytes
        self.blockBuffer = [UInt8](repeating: 0, count: Self.maxStoredBlockSize)
        self.chunkBuffer = [UInt8](repeating: 0, count: 4 + 4 + 2 + 5 + Self.maxStoredBlockSize + 4 + 4)
    }

    mutating func writeHeader(
        width: Int,
        height: Int,
        colorType: UInt8,
        iccProfile: Data?,
        dpiWidth: Double?,
        dpiHeight: Double?
    ) throws {
        try handle.write(contentsOf: Self.pngSignature)

        var ihdr = [UInt8](repeating: 0, count: 13)
        Self.writeBE32(UInt32(width), into: &ihdr, at: 0)
        Self.writeBE32(UInt32(height), into: &ihdr, at: 4)
        ihdr[8] = 8          // bit depth
        ihdr[9] = colorType  // 2 = RGB, 6 = RGBA
        ihdr[10] = 0         // deflate compression
        ihdr[11] = 0         // adaptive filter
        ihdr[12] = 0         // no interlace
        try writeChunk(type: (0x49, 0x48, 0x44, 0x52), payload: ihdr) // IHDR

        if let iccProfile, !iccProfile.isEmpty, let compressedICC = Self.zlibCompress(iccProfile) {
            var payload = [UInt8]()
            payload.reserveCapacity(13 + compressedICC.count)
            payload.append(contentsOf: "ICC Profile".utf8)
            payload.append(0) // null terminator
            payload.append(0) // compression method = deflate
            payload.append(contentsOf: compressedICC)
            try writeChunk(type: (0x69, 0x43, 0x43, 0x50), payload: payload) // iCCP
        }

        if let resolvedDPIWidth = dpiWidth ?? dpiHeight,
           let resolvedDPIHeight = dpiHeight ?? dpiWidth,
           resolvedDPIWidth.isFinite, resolvedDPIHeight.isFinite,
           resolvedDPIWidth > 0, resolvedDPIHeight > 0 {
            let ppuX = UInt32(min(Double(UInt32.max), max(1.0, (resolvedDPIWidth / 0.0254).rounded())))
            let ppuY = UInt32(min(Double(UInt32.max), max(1.0, (resolvedDPIHeight / 0.0254).rounded())))
            var phys = [UInt8](repeating: 0, count: 9)
            Self.writeBE32(ppuX, into: &phys, at: 0)
            Self.writeBE32(ppuY, into: &phys, at: 4)
            phys[8] = 1 // meter
            try writeChunk(type: (0x70, 0x48, 0x59, 0x73), payload: phys) // pHYs
        }
    }

    mutating func feedScanline(pixels: UnsafePointer<UInt8>, byteCount: Int) throws {
        var filterByte: UInt8 = 0
        try feedBytes(&filterByte, count: 1)
        try feedBytes(pixels, count: byteCount)
    }

    mutating func finish() throws {
        if blockLength > 0 || isFirstIDAT {
            try flushIDATBlock(isFinal: true)
        }
        try writeChunk(type: (0x49, 0x45, 0x4E, 0x44), payload: []) // IEND
    }

    private mutating func feedBytes(_ source: UnsafePointer<UInt8>, count: Int) throws {
        var offset = 0
        while offset < count {
            let available = Self.maxStoredBlockSize - blockLength
            let toCopy = min(available, count - offset)
            blockBuffer.withUnsafeMutableBufferPointer { dst in
                guard let dstBase = dst.baseAddress else { return }
                memcpy(dstBase.advanced(by: blockLength), source.advanced(by: offset), toCopy)
            }
            blockLength += toCopy
            offset += toCopy
            bytesRemaining -= Int64(toCopy)
            if blockLength == Self.maxStoredBlockSize || bytesRemaining == 0 {
                try flushIDATBlock(isFinal: bytesRemaining == 0)
            }
        }
    }

    private mutating func flushIDATBlock(isFinal: Bool) throws {
        if blockLength > 0 {
            adler = blockBuffer.withUnsafeBufferPointer { buf in
                adler32(adler, buf.baseAddress, uInt(blockLength))
            }
        }

        chunkBuffer[4] = 0x49 // 'I'
        chunkBuffer[5] = 0x44 // 'D'
        chunkBuffer[6] = 0x41 // 'A'
        chunkBuffer[7] = 0x54 // 'T'

        var cursor = 8
        if isFirstIDAT {
            chunkBuffer[cursor] = 0x78
            chunkBuffer[cursor + 1] = 0x01
            cursor += 2
            isFirstIDAT = false
        }

        let len = UInt16(blockLength)
        let nlen = ~len
        chunkBuffer[cursor] = isFinal ? 0x01 : 0x00
        chunkBuffer[cursor + 1] = UInt8(len & 0xFF)
        chunkBuffer[cursor + 2] = UInt8(len >> 8)
        chunkBuffer[cursor + 3] = UInt8(nlen & 0xFF)
        chunkBuffer[cursor + 4] = UInt8(nlen >> 8)
        cursor += 5

        if blockLength > 0 {
            chunkBuffer.withUnsafeMutableBufferPointer { dst in
                blockBuffer.withUnsafeBufferPointer { src in
                    guard let dstBase = dst.baseAddress, let srcBase = src.baseAddress else { return }
                    memcpy(dstBase.advanced(by: cursor), srcBase, blockLength)
                }
            }
            cursor += blockLength
        }

        if isFinal {
            Self.writeBE32(UInt32(adler & 0xFFFF_FFFF), into: &chunkBuffer, at: cursor)
            cursor += 4
        }

        let payloadLength = cursor - 8
        Self.writeBE32(UInt32(payloadLength), into: &chunkBuffer, at: 0)
        let crc: uLong = chunkBuffer.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return 0 }
            return crc32(0, base.advanced(by: 4), uInt(4 + payloadLength))
        }
        Self.writeBE32(UInt32(crc & 0xFFFF_FFFF), into: &chunkBuffer, at: cursor)
        cursor += 4

        try handle.write(contentsOf: chunkBuffer[0 ..< cursor])
        blockLength = 0
    }

    private func writeChunk(type: (UInt8, UInt8, UInt8, UInt8), payload: [UInt8]) throws {
        var bytes = [UInt8](repeating: 0, count: 12 + payload.count)
        Self.writeBE32(UInt32(payload.count), into: &bytes, at: 0)
        bytes[4] = type.0
        bytes[5] = type.1
        bytes[6] = type.2
        bytes[7] = type.3
        if !payload.isEmpty {
            bytes.replaceSubrange(8 ..< (8 + payload.count), with: payload)
        }
        let crc: uLong = bytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return 0 }
            return crc32(0, base.advanced(by: 4), uInt(4 + payload.count))
        }
        Self.writeBE32(UInt32(crc & 0xFFFF_FFFF), into: &bytes, at: 8 + payload.count)
        try handle.write(contentsOf: bytes)
    }

    private static func writeBE32(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        buffer[offset] = UInt8((value >> 24) & 0xFF)
        buffer[offset + 1] = UInt8((value >> 16) & 0xFF)
        buffer[offset + 2] = UInt8((value >> 8) & 0xFF)
        buffer[offset + 3] = UInt8(value & 0xFF)
    }

    private static func zlibCompress(_ data: Data) -> [UInt8]? {
        var destLen = compressBound(uLong(data.count))
        var dest = [UInt8](repeating: 0, count: Int(destLen))
        let status: Int32 = data.withUnsafeBytes { srcRaw in
            guard let srcBase = srcRaw.bindMemory(to: Bytef.self).baseAddress else {
                return Z_DATA_ERROR
            }
            return compress2(&dest, &destLen, srcBase, uLong(data.count), Z_DEFAULT_COMPRESSION)
        }
        guard status == Z_OK else { return nil }
        if Int(destLen) < dest.count {
            dest.removeSubrange(Int(destLen) ..< dest.count)
        }
        return dest
    }
}

enum StructuralSimilarity {
    struct Reference: Sendable {
        let sourceWidth: Int
        let sourceHeight: Int
        let width: Int
        let height: Int
        let bytes: [UInt8]
        let hasTransparency: Bool
    }

    static func makeReference(for image: CGImage) -> Reference? {
        guard image.width > 0, image.height > 0 else { return nil }
        let target = comparisonSize(width: image.width, height: image.height)
        guard let rendered = rgba(image, width: target.width, height: target.height) else {
            return nil
        }
        return Reference(
            sourceWidth: image.width,
            sourceHeight: image.height,
            width: target.width,
            height: target.height,
            bytes: rendered.bytes,
            hasTransparency: rendered.hasTransparency
        )
    }

    /// Standard block SSIM applied to color-managed RGB channels. Alpha is
    /// included when either rendered image contains transparency so a color
    /// shift or changed transparency cannot hide behind an identical luma.
    static func score(reference: CGImage, candidate: CGImage) -> Double {
        guard let precomputed = makeReference(for: reference) else { return 0 }
        return score(reference: precomputed, candidate: candidate)
    }

    static func score(reference: Reference, candidate: CGImage) -> Double {
        guard reference.sourceWidth == candidate.width,
              reference.sourceHeight == candidate.height,
              candidate.width > 0,
              candidate.height > 0 else { return 0 }

        guard let right = rgba(candidate, width: reference.width, height: reference.height) else {
            return 0
        }

        let includeAlpha = reference.hasTransparency || right.hasTransparency
        return combinedChannelScore(
            reference.bytes,
            right.bytes,
            includeAlpha: includeAlpha,
            width: reference.width,
            height: reference.height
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
        let drawable = (image.width != width || image.height != height)
            ? decodedJPEGImageForExactDownscale(image) ?? image
            : image
        context.draw(drawable, in: CGRect(x: 0, y: 0, width: width, height: height))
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

    /// ImageIO-backed JPEG `CGImage`s take a subsampled DCT decode shortcut when
    /// `CGContext.draw` scales them down past 2x (e.g. > 2048px -> 1024px),
    /// yielding inconsistent sampling between Baseline and Progressive JPEGs
    /// (and against non-JPEG formats). Re-wrapping the decoded pixel buffer in a
    /// plain `CGDataProvider` bypasses that shortcut while preserving color space
    /// and alpha semantics identically.
    private static func decodedJPEGImageForExactDownscale(_ image: CGImage) -> CGImage? {
        guard (image.utType as String?) == UTType.jpeg.identifier,
              let colorSpace = image.colorSpace,
              let data = image.dataProvider?.data,
              let provider = CGDataProvider(data: data) else {
            return nil
        }
        return CGImage(
            width: image.width,
            height: image.height,
            bitsPerComponent: image.bitsPerComponent,
            bitsPerPixel: image.bitsPerPixel,
            bytesPerRow: image.bytesPerRow,
            space: colorSpace,
            bitmapInfo: image.bitmapInfo,
            provider: provider,
            decode: image.decode,
            shouldInterpolate: image.shouldInterpolate,
            intent: image.renderingIntent
        )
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
    let outerConcurrency: Int
    private let activeOperationLock = NSLock()
    private var activeOperation: OperationKey?
    private var cancelledOperations: Set<OperationKey> = []
    private var allOperationsCancelled = false

    init(
        toolRunner: ToolRunner = ToolRunner(),
        outerConcurrency: Int = 1
    ) {
        self.toolRunner = toolRunner
        self.outerConcurrency = max(1, outerConcurrency)
    }

    func compress(
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        preset: QualityPreset,
        resize: ResizeOption? = nil,
        preferences: CompressionPreferences = .default,
        preserveHDR: Bool? = nil,
        predecoded: DecodedImage? = nil,
        fileStore: SessionFileStore
    ) throws -> CompressionResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        fileStore.pinNormalizedInput(itemID: itemID)
        defer { fileStore.unpinNormalizedInput(itemID: itemID) }
        try throwIfCancelled(operation)
        let rawDecoded = try predecoded ?? ImageDecoder.decode(snapshotURL)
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

        let ssimReference = StructuralSimilarity.makeReference(for: decoded.image)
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
                            ssimReference: ssimReference,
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
                            ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
                    rawPixelSize: originalPixelSize,
                    sourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    toolInputURL: toolInputURL,
                    originalBytes: originalBytes,
                    preset: preset,
                    isResized: isResized,
                    innerParallelism: 1,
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
                let innerParallelism = 1 + (shouldTryJPEG ? 1 : 0) + (shouldAutoWebP ? 1 : 0)
                let group = DispatchGroup()
                let queue = DispatchQueue.global(qos: .userInitiated)

                group.enter()
                queue.async {
                    defer { group.leave() }
                    pngBox.store(Result {
                        try self.makePNGCandidateBranch(
                            decoded: decoded,
                            ssimReference: ssimReference,
                            rawPixelSize: originalPixelSize,
                            sourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            quality: quality,
                            toolInputURL: toolInputURL,
                            originalBytes: originalBytes,
                            preset: preset,
                            isResized: isResized,
                            innerParallelism: innerParallelism,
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
                                ssimReference: ssimReference,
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
                                ssimReference: ssimReference,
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
                ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
                            ssimReference: ssimReference,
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
                            ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
                        ssimReference: ssimReference,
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
        predecoded: DecodedImage? = nil,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        fileStore.pinNormalizedInput(itemID: itemID)
        defer { fileStore.unpinNormalizedInput(itemID: itemID) }
        try throwIfCancelled(operation)
        let rawDecoded = try predecoded ?? ImageDecoder.decode(snapshotURL)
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
        let ssimReference = StructuralSimilarity.makeReference(for: decoded.image)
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
                ssimReference: ssimReference,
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
            ssimReference: ssimReference,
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
        targetMaximumColors: [Int]? = nil,
        predecoded: DecodedImage? = nil,
        fileStore: SessionFileStore
    ) throws -> [CompressionCandidate] {
        let operation = OperationKey(itemID: itemID, generation: generation)
        beginOperation(operation)
        defer { endOperation(operation) }
        fileStore.pinNormalizedInput(itemID: itemID)
        defer { fileStore.unpinNormalizedInput(itemID: itemID) }
        try throwIfCancelled(operation)

        let rawDecoded = try predecoded ?? ImageDecoder.decode(snapshotURL)
        guard rawDecoded.format == .png || !existingCandidates.isEmpty else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.palettePNGOnly", fallback: "只有 PNG 可以准备调色板候选"))
        }
        let targetPixelSize = resize?.targetSize(for: rawDecoded.pixelSize)
        let isResized = targetPixelSize != nil
        let decoded = try targetPixelSize.map { try ImageResizer.resize(rawDecoded, to: $0) } ?? rawDecoded
        let existingMaximumColors = Set(existingCandidates.compactMap(\.pngPaletteMaximumColors))
        let preparationOrder = targetMaximumColors
            ?? (PNGPaletteCandidatePolicy.additionalPreparationOrder
                + [PNGPaletteCandidatePolicy.initialMaximumColors])
        let missingMaximumColors = preparationOrder.filter { !existingMaximumColors.contains($0) }
        guard !missingMaximumColors.isEmpty else { return [] }

        let ssimReference = StructuralSimilarity.makeReference(for: decoded.image)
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

        let candidateQuality = existingCandidates.first?.quality ?? .default
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []

        if missingMaximumColors.count == 1, let maximumColors = missingMaximumColors.first {
            try throwIfCancelled(operation)
            do {
                candidates.append(try makePNGPaletteCandidate(
                    decoded: decoded,
                    ssimReference: ssimReference,
                    normalizedInput: normalizedInput,
                    metadataSourceURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    maximumColors: maximumColors,
                    quality: candidateQuality,
                    innerParallelism: 1,
                    operation: operation,
                    fileStore: fileStore
                ))
            } catch {
                try propagateCancellation(error)
                failures.append(L10n.fmt("error.engine.paletteProbeFailed", fallback: "%lld 色探测：%@", maximumColors, error.localizedDescription))
            }
        } else {
            let slotLock = NSLock()
            var slotResults = Array<Result<CompressionCandidate, Error>?>(
                repeating: nil,
                count: missingMaximumColors.count
            )
            let innerParallelism = missingMaximumColors.count
            let group = DispatchGroup()
            let queue = DispatchQueue.global(qos: .userInitiated)
            for (index, maximumColors) in missingMaximumColors.enumerated() {
                group.enter()
                queue.async {
                    defer { group.leave() }
                    let outcome = Result<CompressionCandidate, Error> {
                        try self.throwIfCancelled(operation)
                        return try self.makePNGPaletteCandidate(
                            decoded: decoded,
                            ssimReference: ssimReference,
                            normalizedInput: normalizedInput,
                            metadataSourceURL: snapshotURL,
                            itemID: itemID,
                            generation: generation,
                            maximumColors: maximumColors,
                            quality: candidateQuality,
                            innerParallelism: innerParallelism,
                            operation: operation,
                            fileStore: fileStore
                        )
                    }
                    slotLock.lock()
                    slotResults[index] = outcome
                    slotLock.unlock()
                }
            }
            group.wait()

            for (index, outcome) in slotResults.enumerated() {
                guard let outcome else { continue }
                switch outcome {
                case let .success(candidate):
                    candidates.append(candidate)
                case let .failure(error):
                    try propagateCancellation(error)
                    let maximumColors = missingMaximumColors[index]
                    failures.append(L10n.fmt("error.engine.paletteProbeFailed", fallback: "%lld 色探测：%@", maximumColors, error.localizedDescription))
                }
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
        ssimReference: StructuralSimilarity.Reference?,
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
                ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        toolInputURL: URL?,
        originalBytes: Int64,
        preset: QualityPreset,
        isResized: Bool,
        innerParallelism: Int = 1,
        fileStore: SessionFileStore
    ) throws -> CandidateBranchResult {
        let operation = OperationKey(itemID: itemID, generation: generation)
        var candidates: [CompressionCandidate] = []
        var failures: [String] = []
        do {
            candidates.append(try makeCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
                rawPixelSize: rawPixelSize,
                sourceURL: sourceURL,
                itemID: itemID,
                generation: generation,
                format: .png,
                quality: quality,
                toolInputURL: toolInputURL,
                isResized: isResized,
                preserveHDR: false,
                innerParallelism: innerParallelism,
                variant: "lossy",
                fileStore: fileStore
            ))
        } catch {
            try propagateCancellation(error)
            failures.append("PNG：\(error.localizedDescription)")
        }
        try throwIfCancelled(operation)
        let alreadyUsedLosslessFallback = candidates.first?.backend == .imageIO
        let needsLosslessFallback = !alreadyUsedLosslessFallback && (candidates.first.map { candidate in
            isResized
                ? candidate.ssim < preset.minimumSSIM
                : !isAcceptable(candidate, originalBytes: originalBytes, preset: preset)
        } ?? true)
        if needsLosslessFallback {
            do {
                candidates.append(try makeLosslessPNGCandidate(
                    decoded: decoded,
                    ssimReference: ssimReference,
                    metadataSourceURL: sourceURL,
                    itemID: itemID,
                    generation: generation,
                    quality: quality,
                    isResized: isResized,
                    innerParallelism: innerParallelism,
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
        ssimReference: StructuralSimilarity.Reference?,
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
                ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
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
                ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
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
                    ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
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
            ssimReference: ssimReference,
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
                    ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
        rawPixelSize: ImagePixelSize,
        sourceURL: URL,
        itemID: UUID,
        generation: Int,
        format: LitheImageFormat,
        quality: CompressionQuality,
        toolInputURL: URL?,
        isResized: Bool,
        preserveHDR: Bool,
        innerParallelism: Int = 1,
        variant: String? = nil,
        fileStore: SessionFileStore
    ) throws -> CompressionCandidate {
        let operation = OperationKey(itemID: itemID, generation: generation)
        try throwIfCancelled(operation)

        if format == .tiff {
            let tiffBranch = try makeTIFFCandidateBranch(
                decoded: decoded,
                ssimReference: ssimReference,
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
                ssimReference: ssimReference,
                outputURL: outputURL,
                format: .webp,
                quality: quality,
                backend: .cwebp,
                preserveHDR: preserveHDR
            )
        }

        if decoded.hasHDRGainMap, preserveHDR, format.supportsHDRGainMap {
            let hdrQuality = quality.level.imageIOQuality(for: format)
            try? FileManager.default.removeItem(at: outputURL)
            let primaryWrote = ImageEncoder.encodeHDRPrimary(
                decoded,
                sourceURL: sourceURL,
                format: format,
                quality: hdrQuality,
                isResized: isResized,
                rawPixelSize: rawPixelSize,
                verifyGainMap: false,
                to: outputURL
            )
            try throwIfCancelled(operation)
            if primaryWrote {
                do {
                    return try validatedCandidate(
                        decoded: decoded,
                        ssimReference: ssimReference,
                        outputURL: outputURL,
                        format: format,
                        quality: quality,
                        backend: .imageIO,
                        preserveHDR: true
                    )
                } catch {
                    try propagateCancellation(error)
                }
            }
            try ImageEncoder.encodeHDRSynthesizedFallback(
                decoded,
                sourceURL: sourceURL,
                format: format,
                quality: hdrQuality,
                to: outputURL
            )
            try throwIfCancelled(operation)
            return try validatedCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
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
                ssimReference: ssimReference,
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
                        innerParallelism: innerParallelism,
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
                isResized: isResized,
                innerParallelism: innerParallelism,
                outputURL: outputURL,
                operation: operation
            )
        }
        try throwIfCancelled(operation)

        do {
            return try validatedCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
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
                isResized: isResized,
                innerParallelism: innerParallelism,
                outputURL: outputURL,
                operation: operation
            )
            return try validatedCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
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
            ssimReference: ssimReference,
            outputURL: outputURL,
            format: .webp,
            quality: quality,
            backend: .cwebp,
            preserveHDR: preserveHDR
        )
    }

    private func makePNGPaletteCandidate(
        decoded: DecodedImage,
        ssimReference: StructuralSimilarity.Reference?,
        normalizedInput: URL,
        metadataSourceURL: URL,
        itemID: UUID,
        generation: Int,
        maximumColors: Int,
        quality: CompressionQuality,
        innerParallelism: Int = 1,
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
            innerParallelism: innerParallelism,
            operation: operation
        )
        guard encoded else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.engine.pngToolsFailed", fallback: "pngquant 或 OxiPNG 编码失败"))
        }
        return try validatedCandidate(
            decoded: decoded,
            ssimReference: ssimReference,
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
        ssimReference: StructuralSimilarity.Reference?,
        outputURL: URL,
        format: LitheImageFormat,
        quality: CompressionQuality,
        backend: CompressionBackend,
        pngPaletteMaximumColors: Int? = nil,
        preserveHDR: Bool = false
    ) throws -> CompressionCandidate {
        let candidateDecoded = try ImageDecoder.decode(
            outputURL,
            checkTransparency: decoded.hasTransparency && format.supportsTransparency,
            checkPNGAnimation: false
        )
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
        let score: Double
        if let ssimReference {
            score = StructuralSimilarity.score(
                reference: ssimReference,
                candidate: candidateDecoded.image
            )
        } else {
            score = StructuralSimilarity.score(
                reference: decoded.image,
                candidate: candidateDecoded.image
            )
        }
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
                fileStore.recordNormalizedInput(at: pngInputURL, itemID: itemID)
                return pngInputURL
            }

            if canUseFastPPMInput(
                decoded: decoded,
                candidateFormats: candidateFormats,
                fileStore: fileStore
            ) {
                let ppmInputURL = try fileStore.normalizedPPMInputURL(itemID: itemID)
                if isReusableNormalizedPPMInput(ppmInputURL, decoded: decoded) {
                    fileStore.recordNormalizedInput(at: ppmInputURL, itemID: itemID)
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
                fileStore.recordNormalizedInput(at: ppmInputURL, itemID: itemID)
                return ppmInputURL
            }

            try? FileManager.default.removeItem(at: pngInputURL)

            let temporaryURL = try fileStore.temporaryNormalizedInputURL(itemID: itemID)
            defer { try? FileManager.default.removeItem(at: temporaryURL) }
            let storeOnlyBytes = Int64(decoded.image.width) * Int64(decoded.image.height)
                * Int64(decoded.hasTransparency ? 4 : 3)
                + Int64(decoded.image.height)
                + 32 * 1_024 * 1_024
            var wroteStoreOnly = false
            if fileStore.hasAvailableTemporaryCapacity(bytes: storeOnlyBytes) {
                do {
                    try ImageEncoder.encodeStoreOnlyPNG(decoded, to: temporaryURL)
                    wroteStoreOnly = true
                } catch {
                    try? FileManager.default.removeItem(at: temporaryURL)
                }
            }
            if !wroteStoreOnly {
                try ImageEncoder.encode(
                    decoded,
                    format: .png,
                    quality: 1,
                    to: temporaryURL
                )
            }
            try throwIfCancelled(operation)
            do {
                try FileManager.default.moveItem(at: temporaryURL, to: pngInputURL)
            } catch {
                guard isReusableNormalizedInput(pngInputURL, decoded: decoded) else { throw error }
            }
            fileStore.recordNormalizedInput(at: pngInputURL, itemID: itemID)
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

    private func oxiPNGArguments(
        level: Int,
        deinterlace: Bool = false,
        innerParallelism: Int = 1,
        outputPath: String
    ) -> [String] {
        var args = ["-o", "\(level)", "-a"]
        if deinterlace {
            args.append(contentsOf: ["-i", "0"])
        }
        if let threads = OxiPNGPolicy.threadCount(
            outerConcurrency: outerConcurrency,
            innerParallelism: innerParallelism
        ) {
            args.append(contentsOf: ["-t", "\(threads)"])
        }
        args.append(contentsOf: ["--strip", "safe", outputPath])
        return args
    }

    private func encodeImageIOFallback(
        decoded: DecodedImage,
        metadataSourceURL: URL,
        format: LitheImageFormat,
        quality: CompressionQuality,
        isResized: Bool = false,
        innerParallelism: Int = 1,
        allowDirectCopyOxiPNG: Bool = true,
        outputURL: URL,
        operation: OperationKey
    ) throws {
        if format == .png,
           allowDirectCopyOxiPNG,
           !isResized,
           decoded.sourceOrientation == 1,
           decoded.format == .png,
           let oxipng = toolRunner.bundledTool(named: "oxipng") {
            let dpiSafeForDirectCopy = (decoded.dpiWidth == nil && decoded.dpiHeight == nil)
                || PNGRenderingMetadataRestorer.containsPhysicalDimensionsChunk(at: metadataSourceURL)
            if dpiSafeForDirectCopy {
                let level = OxiPNGPolicy.losslessFallbackLevel(
                    pixelCount: decoded.image.width * decoded.image.height
                )
                do {
                    try? FileManager.default.removeItem(at: outputURL)
                    try FileManager.default.copyItem(at: metadataSourceURL, to: outputURL)
                    _ = try toolRunner.run(
                        executableURL: oxipng,
                        arguments: oxiPNGArguments(
                            level: level,
                            deinterlace: true,
                            innerParallelism: innerParallelism,
                            outputPath: outputURL.path
                        ),
                        cancellationCheck: { self.isCancelled(operation) }
                    )
                    if decoded.hasEmbeddedICCProfile,
                       !decoded.isStandardSRGB,
                       !EmbeddedICCProfileDetector.containsProfile(at: outputURL, format: .png) {
                        try PNGRenderingMetadataRestorer.restore(
                            from: metadataSourceURL,
                            to: outputURL,
                            preserveICCP: true
                        )
                    }
                    return
                } catch let error as ToolRunnerError {
                    if case .cancelled = error { throw error }
                    try? FileManager.default.removeItem(at: outputURL)
                } catch {
                    try? FileManager.default.removeItem(at: outputURL)
                }
            }
        }

        try ImageEncoder.encode(
            decoded,
            format: format,
            quality: quality.level.parameters.jpegQuality,
            to: outputURL
        )
        if format == .png,
           let oxipng = toolRunner.bundledTool(named: "oxipng") {
            let level = OxiPNGPolicy.losslessFallbackLevel(
                pixelCount: decoded.image.width * decoded.image.height
            )
            do {
                _ = try toolRunner.run(
                    executableURL: oxipng,
                    arguments: oxiPNGArguments(
                        level: level,
                        innerParallelism: innerParallelism,
                        outputPath: outputURL.path
                    ),
                    cancellationCheck: { self.isCancelled(operation) }
                )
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
        ssimReference: StructuralSimilarity.Reference?,
        metadataSourceURL: URL,
        itemID: UUID,
        generation: Int,
        quality: CompressionQuality,
        isResized: Bool,
        innerParallelism: Int = 1,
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
            isResized: isResized,
            innerParallelism: innerParallelism,
            allowDirectCopyOxiPNG: true,
            outputURL: outputURL,
            operation: operation
        )
        do {
            return try validatedCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
                outputURL: outputURL,
                format: .png,
                quality: quality,
                backend: .imageIO
            )
        } catch {
            try propagateCancellation(error)
            guard !isResized, decoded.sourceOrientation == 1, decoded.format == .png else {
                throw error
            }
            try encodeImageIOFallback(
                decoded: decoded,
                metadataSourceURL: metadataSourceURL,
                format: .png,
                quality: quality,
                isResized: isResized,
                innerParallelism: innerParallelism,
                allowDirectCopyOxiPNG: false,
                outputURL: outputURL,
                operation: operation
            )
            return try validatedCandidate(
                decoded: decoded,
                ssimReference: ssimReference,
                outputURL: outputURL,
                format: .png,
                quality: quality,
                backend: .imageIO
            )
        }
    }

    private func makeLosslessJPEGCandidate(
        decoded: DecodedImage,
        ssimReference: StructuralSimilarity.Reference?,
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
            ssimReference: ssimReference,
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
        innerParallelism: Int = 1,
        operation: OperationKey
    ) throws -> Bool {
        guard let pngquant = toolRunner.bundledTool(named: "pngquant") else { return false }
        var temporaryStrippedInput: URL?
        defer {
            if let temporaryStrippedInput {
                try? FileManager.default.removeItem(at: temporaryStrippedInput)
            }
        }
        do {
            let pngquantInputURL: URL
            if preserveICCP {
                let strippedURL = outputURL
                    .deletingLastPathComponent()
                    .appendingPathComponent(".pngquant-src-\(UUID().uuidString).png")
                try PNGRenderingMetadataRestorer.writeStrippingColorGamutChunks(
                    from: sourceURL,
                    to: strippedURL
                )
                temporaryStrippedInput = strippedURL
                pngquantInputURL = strippedURL
            } else {
                pngquantInputURL = sourceURL
            }

            _ = try toolRunner.run(executableURL: pngquant, arguments: [
                "--force",
                "--speed", "3",
                "--quality", "0-100",
                "\(maximumColors)",
                "--output", outputURL.path,
                pngquantInputURL.path,
            ], cancellationCheck: { self.isCancelled(operation) })
            if let oxipng = toolRunner.bundledTool(named: "oxipng") {
                _ = try toolRunner.run(
                    executableURL: oxipng,
                    arguments: oxiPNGArguments(
                        level: OxiPNGPolicy.postQuantizationLevel(),
                        innerParallelism: innerParallelism,
                        outputPath: outputURL.path
                    ),
                    cancellationCheck: { self.isCancelled(operation) }
                )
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
