//
//  ImageFrame.swift
//  WIImageIO
//
//  Created by weixi on 2026/8/1.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import CoreGraphics
import WIImageDomain

/// Decoded pixels with explicit orientation and optional source metadata provenance.
public struct ImageFrame {
    public let image: CGImage
    public let orientation: WIImageOrientation

    let metadata: ImageMetadata?

    public var pixelSize: WIPixelSize {
        WIPixelSize(width: image.width, height: image.height)
    }

    /// Wraps caller-owned pixels without source metadata provenance.
    public init(
        image: CGImage,
        orientation: WIImageOrientation = .up
    ) {
        self.image = image
        self.orientation = orientation
        self.metadata = nil
    }

    init(
        image: CGImage,
        orientation: WIImageOrientation,
        metadata: ImageMetadata?
    ) {
        self.image = image
        self.orientation = orientation
        self.metadata = metadata
    }
}

extension ImageReader {
    package func frame(
        _ image: CGImage,
        orientation: WIImageOrientation = .up,
        keeping selection: ImageMetadataOptions
    ) -> ImageFrame {
        guard
            !selection.isEmpty,
            let properties = source.inspectionProperties(at: 0)
        else {
            return ImageFrame(image: image, orientation: orientation)
        }
        return ImageFrame(
            image: image,
            orientation: orientation,
            metadata: ImageMetadata(properties, keeping: selection)
        )
    }
}
