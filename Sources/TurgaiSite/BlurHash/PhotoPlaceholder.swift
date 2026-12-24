import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The generator handles opaque photos one at a time. ImageIO downsamples
/// before we request pixels, and only the small PNG leaves the autorelease pool.
struct PhotoPlaceholder {
    let width: Int
    let height: Int
    let png: String

    static func make(from url: URL) throws -> Self {
        try autoreleasepool {
            let failure = CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 64,
                kCGImageSourceShouldCache: false,
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = metadata[kCGImagePropertyPixelWidth] as? Int,
                  let h = metadata[kCGImagePropertyPixelHeight] as? Int,
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw failure }
            let rotated = (metadata[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let width = rotated ? h : w
            let height = rotated ? w : h
            let hash = try bitmap(width: thumbnail.width, height: thumbnail.height) { context, pixels in
                context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: thumbnail.width, height: thumbnail.height))
                return BlurHash(rgba: pixels.span, width: thumbnail.width, height: thumbnail.height)
            }
            let longest = max(width, height)
            let x = max(1, (width * 12 + longest / 2) / longest)
            let y = max(1, (height * 12 + longest / 2) / longest)
            let png = try bitmap(width: x, height: y) { context, pixels in
                hash.draw(into: &pixels, width: x, height: y)
                let data = NSMutableData()
                guard let image = context.makeImage(),
                      let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
                else { throw failure }
                CGImageDestinationAddImage(writer, image, nil)
                guard CGImageDestinationFinalize(writer) else { throw failure }
                return data.base64EncodedString()
            }
            return Self(width: width, height: height, png: png)
        }
    }

    /// Core Graphics owns the allocation. Its bytes are borrowed only during the call.
    private static func bitmap<T>(
        width: Int, height: Int, _ body: (CGContext, inout MutableSpan<UInt8>) throws -> T
    ) throws -> T {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = context.data
        else { throw CocoaError(.coderInvalidValue) }
        let buffer = UnsafeMutableRawBufferPointer(start: data, count: context.bytesPerRow * height).bindMemory(to: UInt8.self)
        var pixels = buffer.mutableSpan
        return try body(context, &pixels)
    }
}
