//
//  EncodedDataOutput.swift
//  WIImageIO
//
//  Created by weixi on 2026/12/25.
//  Copyright © 2024 weixi. Licensed under Apache-2.0.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Collect bytes in Swift Data to avoid copying a mutable buffer when returning the result.
final class EncodedDataOutput {
    private var data = Data()

    private init() {}

    static func write(
        as type: UTType,
        _ body: (CGImageDestination) -> Bool
    ) throws(ImageIOError) -> Data {
        let output = EncodedDataOutput()
        guard
            let consumer = output.makeConsumer(),
            let destination = CGImageDestinationCreateWithDataConsumer(
                consumer,
                type.identifier as CFString,
                1,
                nil
            ),
            body(destination)
        else {
            throw .imageEncodeFailed(type)
        }
        return output.data
    }

    private func makeConsumer() -> CGDataConsumer? {
        var callbacks = CGDataConsumerCallbacks(
            putBytes: { info, bytes, count in
                guard let info else { return 0 }
                let output = Unmanaged<EncodedDataOutput>.fromOpaque(info).takeUnretainedValue()
                output.data.append(bytes.assumingMemoryBound(to: UInt8.self), count: count)
                return count
            },
            releaseConsumer: { info in
                guard let info else { return }
                Unmanaged<EncodedDataOutput>.fromOpaque(info).release()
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
