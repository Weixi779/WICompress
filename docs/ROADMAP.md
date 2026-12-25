# WICompress Roadmap

This file contains only confirmed follow-up areas after 2.1. It is not a release
contract. Current behavior belongs in the
[architecture documentation](architecture/README.md).

## Animated images

- Explore a separate stateful session for frame timing, disposal, incremental
  decode, and memory-aware caching.
- Define inspection, processing, and encoding contracts before exposing an
  animated API. Static operations must continue rejecting animation instead of
  silently processing frame zero.

## Metadata

- Extend the modeled metadata vocabulary only when fixtures and production use
  cases can define preservation, removal, transcode, and render behavior.
- Evaluate key-level metadata selection for namespaces such as XMP and PNG text
  without exposing raw ImageIO property dictionaries as the primary API.

## Benchmarking

Measure algorithmic changes with the
[target-compression benchmark](../benchmarks/target-compression/README.md)
before exposing new options.
