//
//  ImagePipeline.swift
//  WICompressExecution
//
//  Created by weixi on 2026/7/31.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import CoreGraphics
import Foundation
import WICompressDomain
import WIImageDomain
import WIImageIO
import WIImageRendering

enum PipelineCancellation {
    case disabled
    case task

    func check() throws(CancellationError) {
        guard self == .task, Task.isCancelled else {
            return
        }
        throw CancellationError()
    }
}

package final class ImagePipeline {
    enum Input {
        case data(Data)
        case file(URL)
    }

    let input: Input
    let reader: ImageReader
    let cancellation: PipelineCancellation

    var descriptor: ImageDescriptor {
        reader.descriptor
    }

    var byteCount: Int {
        descriptor.byteCount
    }

    convenience init(
        data: Data,
        cancellation: PipelineCancellation = .disabled
    ) throws(WICompressError) {
        try self.init(
            input: .data(data),
            cancellation: cancellation,
            reader: Self.imageIO { () throws(ImageIOError) in
                try ImageReader(data, inspectGainMap: false)
            }
        )
    }

    convenience init(
        contentsOf url: URL,
        cancellation: PipelineCancellation = .disabled
    ) throws(WICompressError) {
        try self.init(
            input: .file(url),
            cancellation: cancellation,
            reader: Self.imageIO { () throws(ImageIOError) in
                try ImageReader(contentsOf: url, inspectGainMap: false)
            }
        )
    }

    private init(
        input: Input,
        cancellation: PipelineCancellation,
        reader: ImageReader
    ) throws(WICompressError) {
        guard reader.descriptor.frameCount == 1 else {
            throw .animatedSourceUnsupported(
                frameCount: reader.descriptor.frameCount
            )
        }

        self.input = input
        self.cancellation = cancellation
        self.reader = reader
    }

    func checkCancellation() throws(CancellationError) {
        try cancellation.check()
    }

    static func withoutTaskCancellation<Value>(
        _ operation: () throws -> Value
    ) throws(WICompressError) -> Value {
        do {
            return try operation()
        } catch let error as WICompressError {
            throw error
        } catch is CancellationError {
            preconditionFailure("Synchronous ImagePipeline unexpectedly observed task cancellation.")
        } catch {
            preconditionFailure("ImagePipeline produced an unexpected error: \(error)")
        }
    }

    func originalData() throws(WICompressError) -> Data {
        switch input {
        case .data(let data):
            return data
        case .file(let url):
            do {
                return try Data(contentsOf: url)
            } catch {
                throw .fileReadFailed(url)
            }
        }
    }

    func sourceColorSpace() throws(WICompressError) -> WIColorSpace? {
        try Self.imageIO { () throws(ImageIOError) in
            try reader.colorSpace()
        }
    }

    func canKeepOriginalMetadata(_ selection: ImageMetadataOptions) -> Bool {
        descriptor.metadata.isSubset(of: selection)
            && (!descriptor.hasUnmodeledMetadata || selection.preservesUnmodeledMetadata)
            && canKeepSourceOrientation(for: selection)
    }

    private func canKeepSourceOrientation(for selection: ImageMetadataOptions) -> Bool {
        // Stripping the orientation tag requires baking the transform into the pixels.
        selection != .strip || descriptor.orientation == .up
    }

    func originalResult() throws(WICompressError) -> WIResult {
        WIResult(
            data: try originalData(),
            format: descriptor.format,
            pixelSize: descriptor.orientedPixelSize
        )
    }

    func result(
        for data: Data
    ) throws(WICompressError) -> WIResult {
        let outputDescriptor = try Self.imageIO { () throws(ImageIOError) in
            try ImageReader(data, inspectGainMap: false).descriptor
        }

        guard outputDescriptor.frameCount == 1 else {
            throw .animatedSourceUnsupported(
                frameCount: outputDescriptor.frameCount
            )
        }
        guard outputDescriptor.format != .unknown else {
            throw .unsupportedSourceFormat(
                outputDescriptor.type?.identifier
            )
        }

        return WIResult(
            data: data,
            format: outputDescriptor.format,
            pixelSize: outputDescriptor.orientedPixelSize
        )
    }

    func canTranscodeFromSource(
        output: ImageDestination,
        quality: Double?
    ) -> Bool {
        canKeepSourceOrientation(for: output.metadata)
            && reader.canTranscode(
                as: output.destinationType,
                options: ImageTranscodeOptions(compressionQuality: quality, metadata: output.metadata)
            )
    }

    func renderFrame(
        geometry: RenderGeometry,
        output: ImageDestination
    ) throws -> ImageFrame {
        let image = try render(
            geometry: geometry,
            destinationFormat: output.destinationFormat,
            jpegBackground: output.jpegBackground,
            outputColorSpace: output.colorSpace
        )
        try checkCancellation()
        return reader.frame(image, keeping: output.metadata)
    }

    func encodeRendered(
        _ frame: ImageFrame,
        output: ImageDestination,
        quality: Double?
    ) throws(WICompressError) -> Data {
        // The rendered frame already contains only the metadata selected for this request.
        let options = ImageEncodeOptions(compressionQuality: quality, metadata: .preserve)
        return try Self.imageIO { () throws(ImageIOError) in
            try frame.encode(as: output.destinationType, options: options)
        }
    }

    func transcodeSource(
        output: ImageDestination,
        quality: Double?
    ) throws(WICompressError) -> Data {
        let options = ImageTranscodeOptions(
            compressionQuality: quality,
            metadata: output.metadata
        )
        return try Self.imageIO { () throws(ImageIOError) in
            try reader.transcode(
                as: output.destinationType,
                options: options
            )
        }
    }

    private func render(
        geometry: RenderGeometry,
        destinationFormat: ImageFormat,
        jpegBackground: WIJPEGBackground?,
        outputColorSpace: DestinationColorSpace
    ) throws -> CGImage {
        try checkCancellation()

        let sourceImage: CGImage
        let sourceRect: Rect
        let orientation: WIImageOrientation
        let canSubsample = Self.supportsSubsampling(format: descriptor.format, hasAlpha: descriptor.hasAlpha)
        let factor = canSubsample ? geometry.maximumSubsampleFactor : nil
        if
            factor == nil,
            usesFullOrientedSource(geometry),
            let limit = thumbnailMaximumPixelSize(for: geometry)
        {
            sourceImage = try decodedThumbnail(maximumPixelSize: limit)
            sourceRect = Rect(
                x: 0,
                y: 0,
                width: Double(sourceImage.width),
                height: Double(sourceImage.height)
            )
            orientation = .up
        } else {
            sourceImage = try decodedImage(subsampleFactor: factor)
            orientation = descriptor.orientation
            let decodedSize = WIPixelSize(width: sourceImage.width, height: sourceImage.height)
            sourceRect = geometry.sourceRect(
                from: descriptor.orientedPixelSize,
                to: decodedSize.oriented(by: orientation)
            )
        }
        try checkCancellation()

        let request = ImageRenderRequest(
            canvasSize: geometry.canvasSize,
            sourceRect: sourceRect,
            destinationRect: geometry.destinationRect,
            orientation: orientation,
            alphaMode: renderAlphaMode(
                destinationFormat: destinationFormat
            ),
            canvasBackground: geometry.canvasBackground,
            imageBackground: renderJPEGBackground(
                from: jpegBackground
            ),
            colorSpace: renderColorSpace(from: outputColorSpace)
        )
        let image = try Self.rendering { () throws(ImageRenderingError) -> CGImage in
            try ImageRenderer.render(
                sourceImage,
                request: request
            )
        }
        try checkCancellation()
        return image
    }

    private func decodedImage(subsampleFactor: Int?) throws(WICompressError) -> CGImage {
        try Self.imageIO { () throws(ImageIOError) in
            // Let the draw consume subsampled pixels without forcing an eager decode first.
            try reader.decodedImage(
                options: ImageDecodeOptions(cacheImmediately: subsampleFactor == nil),
                subsampleFactor: subsampleFactor
            )
        }
    }

    private func decodedThumbnail(
        maximumPixelSize: Int
    ) throws(WICompressError) -> CGImage {
        let options = ImageThumbnailOptions(
            maximumPixelSize: maximumPixelSize
        )
        return try Self.imageIO { () throws(ImageIOError) in
            try reader.decodedThumbnail(options: options)
        }
    }

    static func supportsSubsampling(format: ImageFormat, hasAlpha: Bool?) -> Bool {
        // Keep the existing sampling of transparent edges and PNG sources.
        hasAlpha != true && (format == .jpeg || format == .heif)
    }

    private func thumbnailMaximumPixelSize(
        for geometry: RenderGeometry
    ) -> Int? {
        let displaySize = descriptor.orientedPixelSize
        let widthScale = geometry.destinationRect.width
            / Double(displaySize.width)
        let heightScale = geometry.destinationRect.height
            / Double(displaySize.height)
        let requiredScale = max(widthScale, heightScale)
        guard requiredScale < 1 else {
            return nil
        }

        let sourceMaximumPixelSize = max(
            displaySize.width,
            displaySize.height
        )
        guard let requiredMaximumPixelSize = Int(
            exactly: (Double(sourceMaximumPixelSize) * requiredScale)
                .rounded(.up)
        ) else {
            return nil
        }
        return min(
            max(requiredMaximumPixelSize, 1),
            sourceMaximumPixelSize
        )
    }

    private func usesFullOrientedSource(
        _ geometry: RenderGeometry
    ) -> Bool {
        let displaySize = descriptor.orientedPixelSize
        return geometry.sourceRect == Rect(
            x: 0,
            y: 0,
            width: Double(displaySize.width),
            height: Double(displaySize.height)
        )
    }

    private static func rendering<Value>(
        _ operation: () throws(ImageRenderingError) -> Value
    ) throws(WICompressError) -> Value {
        do {
            return try operation()
        } catch {
            throw map(error)
        }
    }

    private func renderAlphaMode(
        destinationFormat: ImageFormat
    ) -> ImageAlphaMode {
        destinationFormat == .jpeg ? .opaque : .preserve
    }

    private func renderJPEGBackground(
        from background: WIJPEGBackground?
    ) -> WIColor? {
        switch background {
        case .white:
            return WIColor(red: 1, green: 1, blue: 1)
        case .black:
            return WIColor(red: 0, green: 0, blue: 0)
        case .color(let color):
            return color
        case .disallow, nil:
            return nil
        }
    }

    private func renderColorSpace(
        from colorSpace: DestinationColorSpace
    ) -> ImageRenderColorSpace {
        guard let target = colorSpace.target else {
            return .source
        }

        return .convert(target)
    }

    private static func map(
        _ error: ImageRenderingError
    ) -> WICompressError {
        switch error {
        case .invalidSourceRect,
             .invalidDestinationRect,
             .sourceRectOutOfBounds:
            return .imageRenderingFailed
        case .unsupportedColorSpace:
            return .unsupportedColorSpace
        case .invalidICCProfile:
            return .invalidICCProfile
        case .nonOpaqueBackground:
            return .nonOpaqueJPEGBackground
        case .rowByteOverflow,
             .bitmapByteCountOverflow,
             .colorConversionFailed,
             .contextCreationFailed,
             .imageCreationFailed:
            return .imageRenderingFailed
        }
    }

    private static func imageIO<Value>(
        _ operation: () throws(ImageIOError) -> Value
    ) throws(WICompressError) -> Value {
        do {
            return try operation()
        } catch {
            throw map(error)
        }
    }

    private static func map(
        _ error: ImageIOError
    ) -> WICompressError {
        switch error {
        case .fileReadFailed(let url):
            return .fileReadFailed(url)
        case .invalidImageData:
            return .invalidImageData
        case .imageInfoUnavailable:
            return .imageInfoUnavailable
        case .animatedSourceUnsupported(let frameCount):
            return .animatedSourceUnsupported(frameCount: frameCount)
        case .imageDecodeFailed:
            return .imageDecodeFailed
        case .metadataTranscodeUnsupported(let type),
             .imageEncodeFailed(let type):
            return .imageEncodeFailed(.detected(from: type))
        }
    }
}

struct RenderGeometry: Sendable, Equatable {
    let sourceRect: Rect
    let canvasSize: WIPixelSize
    let destinationRect: Rect
    let canvasBackground: WIColor?

    var maximumSubsampleFactor: Int? {
        // Leave enough source pixels for both axes, even for non-proportional resizing.
        let ratio = min(
            sourceRect.width / destinationRect.width,
            sourceRect.height / destinationRect.height
        )
        return [8, 4, 2].first { Double($0) <= ratio }
    }

    func sourceRect(from displaySize: WIPixelSize, to decodedSize: WIPixelSize) -> Rect {
        guard displaySize != decodedSize else { return sourceRect }

        // ImageIO can round each axis independently or return a larger image.
        let width = Double(displaySize.width)
        let height = Double(displaySize.height)
        let x = sourceRect.x / width * Double(decodedSize.width)
        let y = sourceRect.y / height * Double(decodedSize.height)
        let right = (sourceRect.x + sourceRect.width) / width * Double(decodedSize.width)
        let bottom = (sourceRect.y + sourceRect.height) / height * Double(decodedSize.height)
        return Rect(x: x, y: y, width: right - x, height: bottom - y)
    }
}
