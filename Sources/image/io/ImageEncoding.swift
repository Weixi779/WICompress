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

        return try EncodedDataOutput.write(as: type) { destination in
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            return CGImageDestinationFinalize(destination)
        }
    }
}
