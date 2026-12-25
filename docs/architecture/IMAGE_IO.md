# ImageIO Architecture

[简体中文](IMAGE_IO_CN.md) · [Architecture index](README.md)

`WIImageIO` is a public, synchronous library that turns ImageIO's Core
Foundation interface into a small typed model. It can be used independently of
`WICompress`.

## Boundary

```text
encoded Data / file URL
          │
          ▼
     ImageReader ──────► ImageDescriptor
          │
          ├── image / thumbnail ──► ImageFrame ──► encode ──► Data
          │
          └── transcode ────────────────────────────────────► Data
```

The public exchange points are stable Swift values:

- `ImageReader` owns one encoded ImageIO source and its inspection result.
- `ImageDescriptor` contains source facts that are available without a full
  pixel decode.
- `ImageFrame` contains a `CGImage`, its display orientation, and private
  metadata provenance used by a later encode.
- Option values describe one decode, thumbnail, transcode, or encode operation.

Raw ImageIO sources, destinations, property dictionaries, and finalize calls
never cross the module boundary.

## Reader and inspection

Creating `ImageReader` from `Data` creates a data-backed source. Creating it
with `contentsOf:` passes the file URL directly to `CGImageSourceCreateWithURL`
instead of first materializing the file as a standalone `Data` value. ImageIO
still controls its own I/O and may read any or all of the file during
inspection, decode, or transcode. A higher layer separately materializes
`Data` if original-data passthrough must return the encoded bytes.

Inspection occurs once during Reader creation. `ImageReader.inspect` is a
short-lived convenience for callers that only need the descriptor.

`ImageDescriptor` separates stored facts from display geometry:

| Fact | Meaning |
| --- | --- |
| `type` / `format` | ImageIO container identity and the library's supported format view. |
| `byteCount` | Encoded source byte count, never a guessed zero. |
| `pixelSize` | Stored pixel width and height before display orientation. |
| `orientation` | EXIF/ImageIO display transform. |
| `orientedPixelSize` | Display width and height after orientation. |
| `frameCount` | Number of encoded frames. Pixel operations require exactly one. |
| `hasAlpha` | ImageIO's alpha fact when available; `nil` means unknown. |
| `metadata` | Modeled metadata categories present in the source. |
| `hasGainMap` | Deprecated. Public readers still check for `kCGImageAuxiliaryDataTypeHDRGainMap` at index zero. |

Color space is intentionally read on demand with `colorSpace()`: resolving it
may decode the image and therefore is not a cheap descriptor fact.

## Decode and thumbnail

`image(options:)` decodes the stored pixels and preserves the descriptor's
display orientation on the returned frame. It does not silently redraw the
pixels.

`thumbnail(options:)` asks ImageIO to downsample while decoding. By default it
also applies the display transform, so the returned frame orientation becomes
`.up`. This is the preferred primitive when the final operation uses the full
source and a smaller pixel size.

Both methods reject multi-frame input before reading frame zero. Animation
requires a different, stateful session model and is not part of 2.0.

## Transcode and encode

Transcode and encode serve different data paths:

```mermaid
flowchart LR
    Source["Encoded source"] -->|"no pixel change"| Transcode["Reader.transcode"]
    Source -->|"decode / transform"| Frame["ImageFrame"]
    Frame --> Encode["Frame.encode"]
    Transcode --> Data["Encoded Data"]
    Encode --> Data
```

`transcode(as:options:)` lets ImageIO write from the encoded source when the
requested type, quality, maximum pixel size, and metadata selection can be
represented without exposing pixels. It is a capability, not a promise that
every option combination is lossless.

`ImageReader.image()` and `thumbnail()` return an `ImageFrame` with the
modeled metadata. Callers can select categories in `ImageFrame.encode(as:options:)`
even after releasing the Reader. A frame created directly from a `CGImage`
carries no source metadata.

The Pipeline decodes only the pixels for rendering. The Reader then pairs the
rendered pixels with the requested metadata in an `ImageFrame`. The underlying
property dictionaries stay inside `WIImageIO`. With `.strip`, the Reader skips
this extra source property read. Initial inspection still classifies metadata
for passthrough and transcode decisions.

`ImageReader.canDecode` and `canEncode` report the current ImageIO runtime's
registered types. Capability belongs to the runtime and destination type, not
to `ImageDescriptor`.

## Metadata and orientation

`ImageMetadataOptions` models Exif, GPS, IPTC, TIFF, and maker notes as an
`OptionSet`. The module filters the underlying dictionaries, removes display
orientation from copied metadata, and writes the frame orientation explicitly.
Maker notes are treated independently even though ImageIO stores them inside
the Exif dictionary.

Only `.preserve` and `.preserve.subtracting(.gps)` allow unmodeled metadata
through source transcoding. The destination determines which fields survive.

When only GPS needs removal and the format, dimensions and quality are unchanged,
JPEG and HEIC use `CGImageDestinationCopyImageSource` with metadata merging and
GPS exclusion. For PNG this can leave coordinates in the `eXIf` chunk. PNG uses
`CGImageDestinationAddImageFromSource` with `NSNull()` for the GPS dictionary
and `kCGImageMetadataShouldExcludeGPS` set to true. This targets standard GPS
fields. Private tags and arbitrary text may still contain location information.

## Scheduling and lifetime

Each encode or transcode creates an independent `EncodedDataOutput`. Its
`CGDataConsumer` appends bytes to Swift `Data` and retains the callback context
until release. The two add operations require `CGImageDestinationFinalize`.
`CGImageDestinationCopyImageSource` completes the destination itself. Only a
successful write returns the collected bytes.

All operations are synchronous. `ImageReader` and `ImageFrame` are scoped
operation values, not global registries or concurrency objects. The caller owns
its actor/executor choice. High-level `WICompressor` async terminals provide
their own scheduling and cancellation around these primitives.

An ImageIO or Core Graphics call already in progress cannot be force-cancelled.
The compression pipeline therefore checks cancellation between operations, not
inside this module.

## Ownership exclusions

`WIImageIO` does not own:

- compression defaults, crop geometry, quality search, or byte targets;
- Core Graphics canvas rendering or color conversion between rendered pixels;
- request scheduling, cancellation, request merging, caches, or global codec
  registries;
- UIKit/AppKit image conversion;
- animated frame sessions.

Those boundaries keep the public chain useful on its own without turning it
into a second compression pipeline.
