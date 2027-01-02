/**
 * ArtworkLoader
 * Loads embedded cover art from local audio files.
 */

import Foundation
import AVFoundation
import AppKit

enum ArtworkLoader {
    private static let stored = NSCache<NSString, NSImage>()

    static func load(_ url: URL) async -> NSImage? {
        let key = url.cacheKey as NSString
        if let hit = stored.object(forKey: key) { return hit }
        guard let img = await read(url) else { return nil }
        stored.setObject(img, forKey: key)
        return img
    }

    private static let thumbnails = NSCache<NSString, NSImage>()
    private static let thumbnailPixels = 72

    static func thumbnail(_ url: URL) async -> NSImage? {
        let key = url.cacheKey as NSString
        if let hit = thumbnails.object(forKey: key) { return hit }
        guard let full = await read(url), let small = shrink(full, to: thumbnailPixels) else { return nil }
        thumbnails.setObject(small, forKey: key)
        return small
    }

    private static func shrink(_ image: NSImage, to pixels: Int) -> NSImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: pixels, height: pixels)) }
    }

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]

    static func mime(of data: Data) -> String {
        data.starts(with: pngSignature) ? "image/png" : "image/jpeg"
    }

    static func data(for url: URL) async -> Data? {
        await embedded(in: url)?.data
    }

    private static func read(_ url: URL) async -> NSImage? {
        await embedded(in: url)?.image
    }

    private static func embedded(in url: URL) async -> (data: Data, image: NSImage)? {
        let asset = AVURLAsset(url: url)
        do {
            let metadata = try await asset.load(.commonMetadata)
            let artItems = AVMetadataItem.metadataItems(from: metadata, withKey: AVMetadataKey.commonKeyArtwork, keySpace: .common)
            for item in artItems {
                if let data = try await item.load(.dataValue), let img = NSImage(data: data) {
                    return (data, img)
                }
            }
        } catch {
            return nil
        }
        return nil
    }
}
