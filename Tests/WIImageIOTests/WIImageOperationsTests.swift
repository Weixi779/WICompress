//
//  WIImageOperationsTests.swift
//  WIImageIOTests
//
//  Created by weixi on 2026/7/29.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WIImageIO

extension Tag {
    @Tag static var imageIOCore: Self
}

@Suite("WIImageIO Operations", .tags(.imageIOCore))
struct WIImageOperationsTests {
    @Test("Data inspection exposes typed, orientation-aware facts")
    func dataDescriptor() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6,
            hasGPS: true,
            hasTIFFOrientation: true
        )
        let descriptor = try ImageReader.inspect(data)

        #expect(descriptor.byteCount == data.count)
        #expect(descriptor.type == .jpeg)
        #expect(descriptor.format == .jpeg)
        #expect(descriptor.pixelSize.width == 40)
        #expect(descriptor.pixelSize.height == 20)
        #expect(
            descriptor.pixelSize.width * descriptor.pixelSize.height == 800
        )
        #expect(descriptor.orientedPixelSize.width == 20)
        #expect(descriptor.orientedPixelSize.height == 40)
        #expect(descriptor.orientation == .right)
        #expect(descriptor.frameCount == 1)
        #expect(descriptor.hasAlpha != true)
        #expect(descriptor.metadata.contains(.gps))
        #expect(ImageReader.canDecode(.jpeg))
        #expect(ImageReader.canEncode(.jpeg))
    }

    @Test("File inspection preserves the encoded byte count")
    func fileDescriptor() throws {
        let data = try Self.encodedImage(
            width: 12,
            height: 8,
            typeIdentifier: UTType.png.identifier
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("png")
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }

        let descriptor = try ImageReader.inspect(contentsOf: url)

        #expect(descriptor.byteCount == data.count)
        #expect(descriptor.format == .png)
        #expect(descriptor.pixelSize.width == 12)
        #expect(descriptor.pixelSize.height == 8)
    }

    @Test("Transparent PNG reports alpha")
    func transparentPNGReportsAlpha() throws {
        let data = try Self.encodedImage(
            width: 4,
            height: 4,
            typeIdentifier: UTType.png.identifier,
            alpha: 96
        )

        let descriptor = try ImageReader.inspect(data)

        #expect(descriptor.hasAlpha == true)
    }

    @Test("Inspection reports every frame without imposing a product policy")
    func multiFrameDescriptor() throws {
        let data = try Self.encodedImage(
            width: 4,
            height: 4,
            typeIdentifier: UTType.gif.identifier,
            frameCount: 2
        )

        let reader = try ImageReader(data)
        let descriptor = reader.descriptor

        #expect(descriptor.frameCount == 2)
        #expect(descriptor.format == .unknown)
        #expect(!reader.canTranscode(as: .png))
        #expect(throws: ImageIOError.animatedSourceUnsupported(frameCount: 2)) {
            try ImageReader(data).image()
        }
        #expect(throws: ImageIOError.animatedSourceUnsupported(frameCount: 2)) {
            try ImageReader(data).thumbnail()
        }
        #expect(throws: ImageIOError.animatedSourceUnsupported(frameCount: 2)) {
            try ImageReader(data).transcode(as: .png)
        }
    }

    @Test("Data and file inputs have equivalent decode and transcode semantics")
    func dataAndFileParity() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6,
            hasGPS: true,
            hasTIFFOrientation: true
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("jpg")
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }

        let dataReader = try ImageReader(data)
        let fileReader = try ImageReader(contentsOf: url)
        let dataDescriptor = dataReader.descriptor
        let fileDescriptor = fileReader.descriptor
        let dataImage = try dataReader.image().image
        let fileImage = try fileReader.image().image
        let thumbnailOptions = ImageThumbnailOptions(maximumPixelSize: 10)
        let dataThumbnail = try dataReader.thumbnail(
            options: thumbnailOptions
        ).image
        let fileThumbnail = try fileReader.thumbnail(
            options: thumbnailOptions
        ).image
        let dataTranscode = try ImageReader.inspect(
            dataReader.transcode(as: .jpeg)
        )
        let fileTranscode = try ImageReader.inspect(
            fileReader.transcode(as: .jpeg)
        )

        #expect(dataDescriptor == fileDescriptor)
        #expect(dataImage.width == fileImage.width)
        #expect(dataImage.height == fileImage.height)
        #expect(dataThumbnail.width == fileThumbnail.width)
        #expect(dataThumbnail.height == fileThumbnail.height)
        #expect(dataTranscode.format == fileTranscode.format)
        #expect(dataTranscode.pixelSize == fileTranscode.pixelSize)
        #expect(dataTranscode.orientedPixelSize == fileTranscode.orientedPixelSize)
        #expect(dataTranscode.orientation == fileTranscode.orientation)
        #expect(dataTranscode.metadata == fileTranscode.metadata)
    }

    @Test("Image decode returns source pixel dimensions")
    func imageDecode() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier
        )

        let decodedFrame = try ImageReader(data).image(
            options: ImageDecodeOptions(cacheImmediately: false)
        )

        #expect(decodedFrame.image.width == 40)
        #expect(decodedFrame.image.height == 20)
        #expect(decodedFrame.orientation == .up)
    }

    @Test("Thumbnail applies orientation and respects the maximum pixel size")
    func orientedThumbnail() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6
        )

        let result = try ImageReader(data).thumbnail(
            options: ImageThumbnailOptions(maximumPixelSize: 10)
        )

        #expect(result.image.width == 5)
        #expect(result.image.height == 10)
        #expect(result.orientation == .up)
    }

    @Test("Transcode preserves metadata and orientation coupling")
    func transcodedMetadata() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6,
            hasGPS: true
        )

        let transcodedData = try ImageReader(data).transcode(as: .jpeg)
        let properties = try Self.properties(in: transcodedData)

        #expect(properties.intValue(for: kCGImagePropertyOrientation) == 6)
        #expect(properties[kCGImagePropertyGPSDictionary] != nil)
    }

    @Test(
        "Source copies remove GPS and remain readable after releasing the reader",
        arguments: [UTType.jpeg, .heic]
    )
    func transcodeExcludingGPS(type: UTType) throws {
        let data = try Self.encodedImage(
            width: 384,
            height: 256,
            typeIdentifier: type.identifier,
            orientation: 6,
            hasGPS: true
        )
        let metadata = ImageMetadataOptions.preserve.subtracting(.gps)

        let original = try ImageReader.inspect(data)
        try #require(original.metadata.contains(.gps))

        let transcodedData = try autoreleasepool {
            try ImageReader(data).transcode(as: type, options: ImageTranscodeOptions(metadata: metadata))
        }
        let copy = try ImageReader(transcodedData)
        #expect(copy.descriptor.type == type)
        #expect(try copy.image().pixelSize == original.pixelSize)
        let properties = try Self.properties(in: transcodedData)

        #expect(properties.intValue(for: kCGImagePropertyOrientation) == 6)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)

        let incompatibleOptions = ImageTranscodeOptions(
            maximumPixelSize: 10,
            metadata: metadata
        )
        let reader = try ImageReader(data)
        #expect(!reader.canTranscode(as: type, options: incompatibleOptions))
        #expect(throws: ImageIOError.metadataTranscodeUnsupported(type)) {
            try reader.transcode(as: type, options: incompatibleOptions)
        }
    }

    @Test("Inspection distinguishes metadata outside the public categories")
    func unmodeledMetadataInspection() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.png.identifier,
            pngAuthor: "WICompress"
        )
        let reader = try ImageReader(data)
        let descriptor = reader.descriptor

        #expect(descriptor.hasUnmodeledMetadata)
        #expect(!reader.canTranscode(
            as: .png,
            options: ImageTranscodeOptions(metadata: .strip)
        ))
        #expect(reader.canTranscode(
            as: .png,
            options: ImageTranscodeOptions(metadata: .preserve)
        ))
    }

    @Test("Pixel encode strips metadata or preserves selected source metadata")
    func pixelEncodeMetadata() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6,
            hasGPS: true,
            hasTIFFOrientation: true
        )
        let decodedFrame = try ImageReader(data).thumbnail()

        let strippedData = try decodedFrame.encode(as: .jpeg)
        let preservedData = try decodedFrame.encode(
            as: .jpeg,
            options: ImageEncodeOptions(metadata: .preserve)
        )
        let strippedProperties = try Self.properties(in: strippedData)
        let preservedProperties = try Self.properties(in: preservedData)

        #expect(strippedProperties[kCGImagePropertyGPSDictionary] == nil)
        #expect(preservedProperties[kCGImagePropertyGPSDictionary] != nil)
        #expect(preservedProperties.intValue(for: kCGImagePropertyOrientation) == 1)
        let tiff = preservedProperties[
            kCGImagePropertyTIFFDictionary
        ] as? [CFString: Any]
        #expect(tiff?.intValue(for: kCGImagePropertyTIFFOrientation) != 6)
    }

    @Test("PNG output keeps the frame pixels, orientation and selected metadata after encoding")
    func pngFrameOutput() throws {
        let input = try Self.encodedImage(
            width: 64,
            height: 20,
            typeIdentifier: UTType.png.identifier,
            orientation: 6,
            hasGPS: true,
            alpha: 240
        )
        let frame = try ImageReader(input).image()
        let preserved = try autoreleasepool {
            try frame.encode(as: .png, options: ImageEncodeOptions(metadata: .preserve))
        }
        let stripped = try frame.encode(as: .png)

        let inputPixels = try #require(frame.image.dataProvider?.data) as Data
        for data in [preserved, stripped] {
            let reader = try ImageReader(data)
            #expect(reader.descriptor.type == .png)
            #expect(reader.descriptor.hasAlpha == true)
            #expect(reader.descriptor.orientation == .right)
            let image = try reader.image().image
            let pixels = try #require(image.dataProvider?.data) as Data
            #expect(pixels == inputPixels)
        }
        #expect(try Self.properties(in: preserved)[kCGImagePropertyGPSDictionary] != nil)
        #expect(try Self.properties(in: stripped)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test("Decoded frames snapshot metadata without retaining their reader")
    func frameMetadataLifetime() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6,
            hasGPS: true
        )

        weak var releasedReader: ImageReader?
        let frame: ImageFrame
        do {
            let reader = try ImageReader(data)
            releasedReader = reader
            frame = try reader.thumbnail()
        }

        #expect(releasedReader == nil)

        let encoded = try frame.encode(
            as: .jpeg,
            options: ImageEncodeOptions(metadata: .preserve)
        )
        let properties = try Self.properties(in: encoded)
        #expect(properties[kCGImagePropertyGPSDictionary] != nil)
        #expect(properties.intValue(for: kCGImagePropertyOrientation) == 1)
    }

    @Test("Decoded frame keeps orientation through chained encode")
    func decodedFrameOrientationRoundTrip() throws {
        let data = try Self.encodedImage(
            width: 40,
            height: 20,
            typeIdentifier: UTType.jpeg.identifier,
            orientation: 6
        )

        let frame = try ImageReader(data).image()
        let output = try frame.encode(as: .jpeg)
        let properties = try Self.properties(in: output)

        #expect(frame.orientation == .right)
        #expect(frame.pixelSize == WIPixelSize(width: 40, height: 20))
        #expect(properties.intValue(for: kCGImagePropertyOrientation) == 6)
    }

    @Test("Exif and MakerNote remain independent metadata categories")
    func exifAndMakerNoteSelection() {
        let makerNote = Data([0x41, 0x70, 0x70, 0x6C, 0x65])
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifExposureTime: 1.0 / 60.0,
                kCGImagePropertyExifMakerNote: makerNote
            ],
            kCGImagePropertyMakerAppleDictionary: [
                "17": 1
            ]
        ]

        let metadata = ImageMetadata(properties)
        let exifOnly = metadata.properties(keeping: .exif)
        let makerNotesOnly = metadata.properties(keeping: .makerNotes)
        let exifOnlyDictionary = exifOnly[
            kCGImagePropertyExifDictionary
        ] as? [AnyHashable: Any]
        let makerNotesOnlyDictionary = makerNotesOnly[
            kCGImagePropertyExifDictionary
        ] as? [AnyHashable: Any]

        #expect(metadata.options.contains(.exif))
        #expect(metadata.options.contains(.makerNotes))
        #expect(
            exifOnlyDictionary?[kCGImagePropertyExifExposureTime] != nil
        )
        #expect(
            exifOnlyDictionary?[kCGImagePropertyExifMakerNote] == nil
        )
        #expect(
            exifOnly[kCGImagePropertyMakerAppleDictionary] == nil
        )
        #expect(
            makerNotesOnlyDictionary?[kCGImagePropertyExifExposureTime] == nil
        )
        #expect(
            makerNotesOnlyDictionary?[kCGImagePropertyExifMakerNote] as? Data
                == makerNote
        )
        #expect(
            makerNotesOnly[kCGImagePropertyMakerAppleDictionary] != nil
        )
    }

    @Test("Inspection ignores metadata fields excluded from output")
    func metadataInspectionUsesFilteredProjection() {
        let makerNote = Data([0x41, 0x70, 0x70, 0x6C, 0x65])
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifMakerNote: makerNote
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFOrientation: 6
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCImageOrientation: "L"
            ]
        ]

        let options = ImageMetadata(properties).options

        #expect(options == .makerNotes)
    }

    @Test(
        "Selecting metadata before and after creating a frame gives the same fields",
        arguments: UInt(0)...ImageMetadataOptions.all.rawValue
    )
    func metadataSelection(_ rawValue: UInt) {
        let selection = ImageMetadataOptions(rawValue: rawValue)
        let source: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifExposureTime: 0.05,
                kCGImagePropertyExifMakerNote: Data([1, 2])
            ],
            kCGImagePropertyExifAuxDictionary: ["LensID": 1],
            kCGImagePropertyMakerAppleDictionary: ["17": 1],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 35.0],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFOrientation: 6,
                kCGImagePropertyTIFFModel: "Test"
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCImageOrientation: "L",
                kCGImagePropertyIPTCObjectName: "Test"
            ]
        ]

        let metadata = ImageMetadata(source, keeping: selection)
        let fields = metadata.properties(keeping: .preserve)
        let filtered = ImageMetadata(source).properties(keeping: selection)
        #expect(metadata.options == selection)
        #expect(NSDictionary(dictionary: fields).isEqual(to: filtered))

        let exif = fields[kCGImagePropertyExifDictionary] as? [AnyHashable: Any]
        let tiff = fields[kCGImagePropertyTIFFDictionary] as? [AnyHashable: Any]
        let iptc = fields[kCGImagePropertyIPTCDictionary] as? [AnyHashable: Any]
        #expect((exif?[kCGImagePropertyExifExposureTime] != nil) == selection.contains(.exif))
        #expect((exif?[kCGImagePropertyExifMakerNote] != nil) == selection.contains(.makerNotes))
        #expect((fields[kCGImagePropertyExifAuxDictionary] != nil) == selection.contains(.exif))
        #expect((fields[kCGImagePropertyMakerAppleDictionary] != nil) == selection.contains(.makerNotes))
        #expect((fields[kCGImagePropertyGPSDictionary] != nil) == selection.contains(.gps))
        #expect((tiff?[kCGImagePropertyTIFFModel] != nil) == selection.contains(.tiff))
        #expect((iptc?[kCGImagePropertyIPTCObjectName] != nil) == selection.contains(.iptc))
        #expect(tiff?[kCGImagePropertyTIFFOrientation] == nil)
        #expect(iptc?[kCGImagePropertyIPTCImageOrientation] == nil)
    }

    @Test("Unsupported destinations fail before encoding")
    func unsupportedDestination() throws {
        let data = try Self.encodedImage(
            width: 4,
            height: 4,
            typeIdentifier: UTType.png.identifier
        )
        let type = UTType(exportedAs: "com.wicompress.unsupported")

        #expect(throws: ImageIOError.imageEncodeFailed(type)) {
            try ImageReader(data).transcode(as: type)
        }
        let frame = try ImageReader(data).image()
        #expect(throws: ImageIOError.imageEncodeFailed(type)) {
            try frame.encode(as: type)
        }
    }

    @Test("Invalid encoded bytes fail explicitly")
    func invalidDataFails() {
        #expect(throws: ImageIOError.invalidImageData) {
            try ImageReader.inspect(Data([0x00, 0x01, 0x02]))
        }
    }

    @Test("Missing file reports a typed read error")
    func missingFileFails() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("png")

        #expect(throws: ImageIOError.fileReadFailed(url)) {
            try ImageReader.inspect(contentsOf: url)
        }
    }

    private static func encodedImage(
        width: Int,
        height: Int,
        typeIdentifier: String,
        orientation: Int = 1,
        hasGPS: Bool = false,
        hasTIFFOrientation: Bool = false,
        pngAuthor: String? = nil,
        alpha: UInt8 = 255,
        frameCount: Int = 1
    ) throws -> Data {
        let image = try #require(bitmap(width: width, height: height, alpha: alpha))
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(
                data,
                typeIdentifier as CFString,
                frameCount,
                nil
            )
        )

        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation
        ]
        if hasGPS {
            properties[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLatitude: 31.2,
                kCGImagePropertyGPSLongitudeRef: "E",
                kCGImagePropertyGPSLongitude: 121.5
            ]
        }
        if hasTIFFOrientation {
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFOrientation: orientation
            ]
        }
        if let pngAuthor {
            properties[kCGImagePropertyPNGDictionary] = [
                kCGImagePropertyPNGAuthor: pngAuthor
            ]
        }

        for _ in 0..<frameCount {
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private static func properties(in data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
    }

    private static func bitmap(width: Int, height: Int, alpha: UInt8) -> CGImage? {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = 40
            pixels[index + 1] = 120
            pixels[index + 2] = 220
            pixels[index + 3] = alpha
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return nil
        }

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

private extension Dictionary where Key == CFString, Value == Any {
    func intValue(for key: CFString) -> Int? {
        if let value = self[key] as? Int {
            return value
        }

        return (self[key] as? NSNumber)?.intValue
    }
}
