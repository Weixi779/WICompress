//
//  ImageEncoding.swift
//  WIImageIO
//
//  Created by weixi on 2026/8/2.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WIImageDomain

/// Pixel encoding quality and metadata behavior.
public struct ImageEncodeOptions: Hashable, Sendable {
    public let compressionQuality: Double?
    public let metadata: ImageMetadataOptions

    public init(
        compressionQuality: Double? = nil,
        metadata: ImageMetadataOptions = .strip
    ) {
        self.compressionQuality = Self.normalizedQuality(compressionQuality)
        self.metadata = metadata
    }

    private static func normalizedQuality(_ quality: Double?) -> Double? {
        guard let quality, quality.isFinite else {
            return nil
        }
        return min(max(quality, 0), 1)
    }
}

extension ImageReader {
    /// Whether the current ImageIO runtime can encode the supplied type.
    public static func canEncode(_ type: UTType) -> Bool {
        writableTypes.contains(type)
    }

    private static let writableTypes: Set<UTType> = {
        guard let identifiers = CGImageDestinationCopyTypeIdentifiers() as? [String] else {
            return []
        }
        return Set(identifiers.compactMap(UTType.init))
    }()
}

extension ImageFrame {
    /// Encodes the frame while retaining selected source metadata when available.
    public func encode(
        as type: UTType,
        options: ImageEncodeOptions = .init()
    ) throws(ImageIOError) -> Data {
        var properties = metadata?.properties(keeping: options.metadata) ?? [:]
        if let compressionQuality = options.compressionQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = compressionQuality
        }
        properties[kCGImagePropertyOrientation] = orientation.rawValue

        return try encodedData(as: type, properties: properties)
    }

    private func encodedData(
        as type: UTType,
        properties: [CFString: Any]
    ) throws(ImageIOError) -> Data {
        if type == .png {
            // Avoid bridging a potentially large mutable PNG buffer into a second Data.
            let output = PNGOutput()
            guard
                let consumer = output.makeConsumer(),
                let destination = CGImageDestinationCreateWithDataConsumer(
                    consumer,
                    type.identifier as CFString,
                    1,
                    nil
                )
            else {
                throw .imageEncodeFailed(type)
            }
            try write(to: destination, as: type, properties: properties)
            return output.data
        }

        let output = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                output,
                type.identifier as CFString,
                1,
                nil
            )
        else {
            throw .imageEncodeFailed(type)
        }
        try write(to: destination, as: type, properties: properties)
        return output as Data
    }

    private func write(
        to destination: CGImageDestination,
        as type: UTType,
        properties: [CFString: Any]
    ) throws(ImageIOError) {
        destination.addFrame(image, properties: properties)
        guard destination.finalizeFrame() else {
            throw .imageEncodeFailed(type)
        }
    }
}

private final class PNGOutput {
    private(set) var data = Data()

    func makeConsumer() -> CGDataConsumer? {
        var callbacks = CGDataConsumerCallbacks(
            putBytes: { info, bytes, count in
                guard let info else { return 0 }
                let output = Unmanaged<PNGOutput>.fromOpaque(info).takeUnretainedValue()
                output.data.append(bytes.assumingMemoryBound(to: UInt8.self), count: count)
                return count
            },
            releaseConsumer: { info in
                guard let info else { return }
                Unmanaged<PNGOutput>.fromOpaque(info).release()
            }
        )

        // The consumer owns the callback context only after successful creation.
        let context = Unmanaged.passRetained(self)
        guard let consumer = CGDataConsumer(info: context.toOpaque(), cbks: &callbacks) else {
            context.release()
            return nil
        }
        return consumer
    }
}

private extension CGImageDestination {
    func addFrame(
        _ image: CGImage,
        properties: [CFString: Any]
    ) {
        CGImageDestinationAddImage(
            self,
            image,
            properties as CFDictionary
        )
    }

    func finalizeFrame() -> Bool {
        CGImageDestinationFinalize(self)
    }
}
