//
//  FontHandle.swift
//  AdaEngine
//
//  Created by v.prusakov on 3/19/23.
//

import AdaRender
import AdaTextShaper
import AtlasFontGenerator
import Foundation
import Synchronization

/// Hold information about font data and atlas.
@safe
final class FontHandle: Hashable, @unchecked Sendable {
    let atlasTexture: Texture2D
    let fontData: OpaquePointer!
    let fontPath: URL?
    private let variationAxes: [FontVariationAxis]
    private let shapingFont = Mutex<ShapingFont?>(nil)
    private let scalarGlyphs = Mutex(GlyphCache<UInt32>())
    private let indexedGlyphs = Mutex(GlyphCache<Int32>())
    private let pairAdvances = Mutex<[UInt16: Double]>([:])

    // Scalar values and font-specific indices have separate namespaces.
    // Keep only a small working set, even for long multilingual documents.
    private struct GlyphCache<Key: Hashable & Sendable>: Sendable {
        private var entries: [Key: Glyph] = [:]

        mutating func value(for key: Key, loading load: () -> Glyph?) -> Glyph? {
            if let glyph = entries[key] {
                return glyph
            }
            guard let glyph = load() else {
                return nil
            }
            if entries.count >= 256 {
                entries.removeAll(keepingCapacity: true)
            }
            entries[key] = glyph
            return glyph
        }
    }

    let metrics: FontMetrics
    let fontName: String
    let geometryScale: Double

    init(
        atlasTexture: Texture2D,
        fontData: OpaquePointer,
        fontPath: URL?,
        variationAxes: [FontVariationAxis] = []
    ) {
        self.atlasTexture = atlasTexture
        unsafe self.fontData = fontData
        self.fontPath = fontPath
        self.variationAxes = variationAxes

        self.metrics = unsafe font_geometry_get_metrics(fontData)
        guard let fontName = unsafe font_geometry_get_name(fontData) else {
            preconditionFailure("Generated font geometry has no name.")
        }
        self.fontName = unsafe String(cString: fontName)
        self.geometryScale = unsafe font_geometry_get_scale(fontData)
    }

    deinit {
        unsafe font_handle_destroy(self.fontData)
    }

    // Fallback atlases can provide glyph geometry without ever opening a shaper.
    func preparedShapingFont() -> ShapingFont? {
        guard let fontPath else {
            return nil
        }
        return shapingFont.withLock { cached in
            if let cached {
                return cached
            }
            let font = ShapingFont(fontPath, variationAxes: variationAxes)
            cached = font
            return font
        }
    }

    func getGlyph(for scalar: UInt32) -> Glyph? {
        scalarGlyphs.withLock { cache in
            cache.value(for: scalar) {
                guard let native = unsafe font_handle_get_glyph_unicode(self.fontData, scalar) else {
                    return nil
                }
                return unsafe Glyph(ref: native)
            }
        }
    }

    func getGlyph(forGlyphIndex glyphIndex: Int32) -> Glyph? {
        indexedGlyphs.withLock { cache in
            cache.value(for: glyphIndex) {
                guard let native = unsafe font_handle_get_glyph_index(self.fontData, glyphIndex) else {
                    return nil
                }
                return unsafe Glyph(ref: native)
            }
        }
    }

    /// Lookahead uses scalar advances, including the pair that crosses a
    /// change of style. Store only unscaled values on the owning font.
    /// The caller has verified that each byte is one printable ASCII scalar.
    func measureASCII(
        _ bytes: String.UTF8View.SubSequence,
        followedBy following: UInt8?,
        scale: Double,
        kern: Double,
        startingAt origin: Double
    ) -> Double? {
        pairAdvances.withLock { advances in
            var position = origin
            var index = bytes.startIndex
            while index < bytes.endIndex {
                let current = bytes[index]
                bytes.formIndex(after: &index)
                let next = index < bytes.endIndex ? bytes[index] : (following ?? 0)
                let key = UInt16(current) << 8 | UInt16(next)
                let value: Double
                if let cached = advances[key] {
                    value = cached
                } else {
                    // A missing glyph can consult another face. Let the normal
                    // scalar path resolve the entire pending segment in that case.
                    guard let glyph = getGlyph(for: UInt32(current)) else {
                        return nil
                    }
                    var advance = glyph.advance
                    if next != 0 {
                        getAdvance(&advance, UInt32(current), UInt32(next))
                    }
                    if advances.count >= 1_024 { advances.removeAll(keepingCapacity: true) }
                    advances[key] = advance
                    value = advance
                }
                // Do not sum first and scale later. Wrap thresholds are exact.
                position += scale * value + kern
            }
            return position
        }
    }

    func getAdvance(_ advance: inout Double, _ currentUnicode: UInt32, _ nextUnicode: UInt32) {
        unsafe font_handle_get_advance(self.fontData, &advance, currentUnicode, nextUnicode)
    }

    var glyphsCount: Int {
        unsafe Int(font_handle_get_glyphs_count(self.fontData))
    }

    // MARK: Hashable

    func hash(into hasher: inout Hasher) {
        hasher.combine(self.fontName)
        hasher.combine(self.geometryScale)
        hasher.combine(self.metrics.underlineThickness)
        hasher.combine(self.metrics.underlineY)
        hasher.combine(self.metrics.emSize)
        hasher.combine(self.metrics.ascenderY)
        hasher.combine(self.metrics.descenderY)
        hasher.combine(self.metrics.lineHeight)
    }

    static func == (lhs: FontHandle, rhs: FontHandle) -> Bool {
        return lhs.fontName == rhs.fontName
            && lhs.geometryScale == rhs.geometryScale
            && lhs.metrics.emSize == rhs.metrics.emSize
            && lhs.metrics.lineHeight == rhs.metrics.lineHeight
            && lhs.metrics.ascenderY == rhs.metrics.ascenderY
            && lhs.metrics.descenderY == rhs.metrics.descenderY
            && lhs.metrics.underlineY == rhs.metrics.underlineY
            && lhs.metrics.underlineThickness == rhs.metrics.underlineThickness
            && lhs.glyphsCount == rhs.glyphsCount
    }
}

extension FontHandle {
    /// Owns one immutable HarfBuzz font. Each caller shapes with its own HarfBuzz buffer.
    @safe
    final class ShapingFont: @unchecked Sendable {
        // A shaping font owns its face and variation axes for its entire life.
        // Entries contain glyph numbers and metrics only, never layout or style.
        let shortRuns = TextShaper.ShortRuns()

        @unsafe let ref: OpaquePointer

        init?(_ fontPath: URL, variationAxes: [FontVariationAxis]) {
            let axes = variationAxes.map { ada_font_variation_axis_t(tag: $0.tag, value: $0.value) }
            let nativeFont = unsafe fontPath.path.withCString { path in
                unsafe axes.withUnsafeBufferPointer { axes in
                    unsafe ada_shaping_font_create(path, axes.baseAddress, Int32(axes.count))
                }
            }
            guard let nativeFont = unsafe nativeFont else {
                return nil
            }
            unsafe self.ref = nativeFont
        }

        deinit {
            unsafe ada_shaping_font_destroy(ref)
        }
    }

    /// The native lookup allocates a wrapper that borrows geometry owned by
    /// the font. Copy its immutable values before releasing that wrapper.
    final class Glyph: Sendable {
        let advance: Double
        let glyphIndex: Int32
        private let atlas: (Double, Double, Double, Double)
        private let plane: (Double, Double, Double, Double)

        init(ref: OpaquePointer) {
            defer { unsafe font_glyph_destroy(ref) }
            advance = unsafe font_glyph_get_advance(ref)
            glyphIndex = unsafe Int32(font_glyph_get_index(ref))
            var left = 0.0, bottom = 0.0, right = 0.0, top = 0.0
            unsafe font_glyph_get_quad_atlas_bounds(ref, &left, &bottom, &right, &top)
            atlas = (left, bottom, right, top)
            unsafe font_glyph_get_quad_plane_bounds(ref, &left, &bottom, &right, &top)
            plane = (left, bottom, right, top)
        }

        func getQuadAtlasBounds(_ l: inout Double, _ b: inout Double, _ r: inout Double, _ t: inout Double) {
            (l, b, r, t) = atlas
        }

        func getQuadPlaneBounds(_ pl: inout Double, _ pb: inout Double, _ pr: inout Double, _ pt: inout Double) {
            (pl, pb, pr, pt) = plane
        }
    }
}
