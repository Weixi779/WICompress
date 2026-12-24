//
//  ImageMetadata.swift
//  WIImageIO
//
//  Created by weixi on 2026/8/1.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import Foundation
import ImageIO
import WIImageDomain

struct ImageMetadata {
    let options: ImageMetadataOptions
    private let properties: [CFString: Any]

    init(
        _ source: [CFString: Any],
        keeping selection: ImageMetadataOptions = .preserve
    ) {
        var options: ImageMetadataOptions = []
        var properties: [CFString: Any] = [:]

        func copy(_ key: CFString, as category: ImageMetadataOptions, excluding field: CFString? = nil) {
            guard
                selection.contains(category),
                var dictionary = source[key] as? [AnyHashable: Any]
            else {
                return
            }
            if let field {
                dictionary.removeValue(forKey: field)
            }
            guard !dictionary.isEmpty else { return }
            properties[key] = dictionary
            options.insert(category)
        }

        // MakerNote lives inside Exif but is selected independently of other Exif fields.
        if
            !selection.isDisjoint(with: [.exif, .makerNotes]),
            var exif = source[kCGImagePropertyExifDictionary] as? [AnyHashable: Any]
        {
            let note = exif.removeValue(forKey: kCGImagePropertyExifMakerNote)
            if !selection.contains(.exif) {
                exif = [:]
            } else if !exif.isEmpty {
                options.insert(.exif)
            }
            if selection.contains(.makerNotes), let note {
                exif[kCGImagePropertyExifMakerNote] = note
                options.insert(.makerNotes)
            }
            if !exif.isEmpty {
                properties[kCGImagePropertyExifDictionary] = exif
            }
        }

        copy(kCGImagePropertyExifAuxDictionary, as: .exif)
        copy(kCGImagePropertyGPSDictionary, as: .gps)
        copy(kCGImagePropertyIPTCDictionary, as: .iptc, excluding: kCGImagePropertyIPTCImageOrientation)
        copy(kCGImagePropertyTIFFDictionary, as: .tiff, excluding: kCGImagePropertyTIFFOrientation)

        if selection.contains(.makerNotes) {
            copy(kCGImagePropertyMakerAppleDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerCanonDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerNikonDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerMinoltaDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerFujiDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerOlympusDictionary, as: .makerNotes)
            copy(kCGImagePropertyMakerPentaxDictionary, as: .makerNotes)
        }

        self.options = options
        self.properties = properties
    }

    func properties(keeping selection: ImageMetadataOptions) -> [CFString: Any] {
        guard !selection.isEmpty else { return [:] }
        if options.isSubset(of: selection) {
            return properties
        }
        return ImageMetadata(properties, keeping: selection).properties
    }
}

extension ImageReader {
    static func hasUnmodeledMetadata(
        in source: CGImageSource,
        properties: [CFString: Any]
    ) -> Bool {
        if properties.dictionaryExists(for: kCGImageProperty8BIMDictionary)
            || hasPNGTextMetadata(in: properties)
        {
            return true
        }

        guard
            let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
            let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag]
        else {
            return false
        }

        return tags.contains { tag in
            guard let namespace = CGImageMetadataTagCopyNamespace(tag) as String? else {
                return false
            }
            return !recognizedMetadataNamespaces.contains(namespace)
        }
    }

    static func hasGainMap(in source: CGImageSource) -> Bool {
        if #available(iOS 14.1, macOS 11.0, *) {
            return CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source,
                0,
                kCGImageAuxiliaryDataTypeHDRGainMap
            ) != nil
        }
        return false
    }

    private static func hasPNGTextMetadata(
        in properties: [CFString: Any]
    ) -> Bool {
        guard
            let png = properties[kCGImagePropertyPNGDictionary]
                as? [AnyHashable: Any]
        else {
            return false
        }

        let textKeys: [CFString] = [
            kCGImagePropertyPNGAuthor,
            kCGImagePropertyPNGComment,
            kCGImagePropertyPNGCopyright,
            kCGImagePropertyPNGCreationTime,
            kCGImagePropertyPNGDescription,
            kCGImagePropertyPNGDisclaimer,
            kCGImagePropertyPNGModificationTime,
            kCGImagePropertyPNGSoftware,
            kCGImagePropertyPNGSource,
            kCGImagePropertyPNGTitle,
            kCGImagePropertyPNGWarning,
        ]
        return textKeys.contains { png[$0] != nil }
    }

    // ImageIO synthesizes technical tags in its private namespace from ordinary
    // image properties, so their presence does not imply independent metadata.
    private static let recognizedMetadataNamespaces: Set<String> = [
        kCGImageMetadataNamespaceExif as String,
        kCGImageMetadataNamespaceExifAux as String,
        kCGImageMetadataNamespaceExifEX as String,
        kCGImageMetadataNamespaceIPTCCore as String,
        kCGImageMetadataNamespaceIPTCExtension as String,
        kCGImageMetadataNamespaceTIFF as String,
        "http://ns.apple.com/ImageIO/1.0/",
    ]
}

extension Dictionary where Key == CFString, Value == Any {
    fileprivate func dictionaryExists(for key: CFString) -> Bool {
        guard let dictionary = self[key] as? [AnyHashable: Any] else {
            return false
        }
        return !dictionary.isEmpty
    }
}
