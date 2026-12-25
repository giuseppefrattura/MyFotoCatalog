//
//  MetalKernelLibrary.swift
//  MyFotoCatalog
//

import Foundation
import Metal

enum MetalKernelLibrary {
    private static let lock = NSLock()
    private static var cachedLibrary: MTLLibrary?
    private static var cachedDeviceID: ObjectIdentifier?
    private static var cachedPipelines: [String: MTLComputePipelineState] = [:]

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct HSLParams {
        float satGlobal;
        float satRed;
        float satOrange;
        float satYellow;
        float satGreen;
        float satAqua;
        float satBlue;
        float satPurple;
        float satMagenta;
        float hueRed;
        float hueOrange;
        float hueYellow;
        float hueGreen;
        float hueAqua;
        float hueBlue;
        float huePurple;
        float hueMagenta;
        float lumRed;
        float lumOrange;
        float lumYellow;
        float lumGreen;
        float lumAqua;
        float lumBlue;
        float lumPurple;
        float lumMagenta;
    };

    struct ColorDevelopParams {
        float whites;
        float blacks;
        float gradeBalance;
        float useCurve;
        float4 shadowsWheel;     // xyz = rgb tint, w = lum
        float4 midtonesWheel;    // xyz = rgb tint, w = lum
        float4 highlightsWheel;  // xyz = rgb tint, w = lum
        float4 pointTarget;      // x = enabled, y = hue, z = sat, w = range
        float4 pointShift;       // x = hueShift, y = satShift, z = lumShift, w = 0
        float4 calibration;      // x = shadowTint, y = redSat, z = greenSat, w = blueSat
        float4 calibrationHue;   // x = redHue, y = greenHue, z = blueHue, w = 0
    };

    static inline float3 rgbToHsv(float3 rgb) {
        float minVal = min(min(rgb.r, rgb.g), rgb.b);
        float maxVal = max(max(rgb.r, rgb.g), rgb.b);
        float delta = maxVal - minVal;
        float h = 0.0;
        float s = 0.0;
        if (delta > 0.0 && maxVal > 0.0) {
            s = clamp(delta / maxVal, 0.0, 1.0);
            if (rgb.r == maxVal) { h = (rgb.g - rgb.b) / delta; }
            else if (rgb.g == maxVal) { h = 2.0 + (rgb.b - rgb.r) / delta; }
            else { h = 4.0 + (rgb.r - rgb.g) / delta; }
            h /= 6.0;
            if (h < 0.0) { h += 1.0; }
        }
        return float3(h, s, maxVal);
    }

    static inline float3 hsvToRgb(float3 hsv) {
        float h = hsv.x;
        float s = hsv.y;
        float v = hsv.z;
        if (s <= 0.0) { return float3(v); }
        float var_h = h * 6.0;
        if (var_h >= 6.0) { var_h = 0.0; }
        float var_i = floor(var_h);
        float f = var_h - var_i;
        float var_1 = v * (1.0 - s);
        float var_2 = v * (1.0 - s * f);
        float var_3 = v * (1.0 - s * (1.0 - f));
        if (var_i == 0.0)      { return float3(v, var_3, var_1); }
        else if (var_i == 1.0) { return float3(var_2, v, var_1); }
        else if (var_i == 2.0) { return float3(var_1, v, var_3); }
        else if (var_i == 3.0) { return float3(var_1, var_2, v); }
        else if (var_i == 4.0) { return float3(var_3, var_1, v); }
        else                   { return float3(v, var_1, var_2); }
    }

    static inline float sampleLUT(constant float *lut, float v) {
        float cl = clamp(v, 0.0, 1.0) * 255.0;
        int i0 = clamp(int(floor(cl)), 0, 255);
        int i1 = min(i0 + 1, 255);
        float frac = cl - float(i0);
        return mix(lut[i0], lut[i1], frac);
    }

    kernel void adjustHSLKernel(texture2d<half, access::read> inTex [[texture(0)]],
                                texture2d<half, access::write> outTex [[texture(1)]],
                                constant HSLParams &p [[buffer(0)]],
                                uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
            return;
        }

        float4 color = float4(inTex.read(gid));
        float3 rgb = color.rgb;
        float maxVal = max(max(rgb.r, rgb.g), rgb.b);
        if (maxVal <= 0.0) {
            outTex.write(half4(color), gid);
            return;
        }

        float3 hsv = rgbToHsv(rgb);
        float h = hsv.x;
        float s = clamp(hsv.y * p.satGlobal, 0.0, 1.0);

        float wRed = max(0.0, 1.0 - fabs(h - 0.0) / 0.08) + max(0.0, 1.0 - fabs(h - 1.0) / 0.08);
        float wOrange = max(0.0, 1.0 - fabs(h - 0.083) / 0.06);
        float wYellow = max(0.0, 1.0 - fabs(h - 0.166) / 0.06);
        float wGreen = max(0.0, 1.0 - fabs(h - 0.333) / 0.12);
        float wAqua = max(0.0, 1.0 - fabs(h - 0.5) / 0.10);
        float wBlue = max(0.0, 1.0 - fabs(h - 0.666) / 0.10);
        float wPurple = max(0.0, 1.0 - fabs(h - 0.777) / 0.08);
        float wMagenta = max(0.0, 1.0 - fabs(h - 0.888) / 0.08);

        float shift = p.satRed * wRed
                    + p.satOrange * wOrange
                    + p.satYellow * wYellow
                    + p.satGreen * wGreen
                    + p.satAqua * wAqua
                    + p.satBlue * wBlue
                    + p.satPurple * wPurple
                    + p.satMagenta * wMagenta;

        float hShift = p.hueRed * wRed
                     + p.hueOrange * wOrange
                     + p.hueYellow * wYellow
                     + p.hueGreen * wGreen
                     + p.hueAqua * wAqua
                     + p.hueBlue * wBlue
                     + p.huePurple * wPurple
                     + p.hueMagenta * wMagenta;

        float lShift = p.lumRed * wRed
                     + p.lumOrange * wOrange
                     + p.lumYellow * wYellow
                     + p.lumGreen * wGreen
                     + p.lumAqua * wAqua
                     + p.lumBlue * wBlue
                     + p.lumPurple * wPurple
                     + p.lumMagenta * wMagenta;

        h = fract(h + hShift * 0.08 + 1.0);
        s = clamp(s * (1.0 + shift), 0.0, 1.0);
        float vOut = max(0.0, hsv.z * (1.0 + lShift * 0.45));
        float3 rgbOut = hsvToRgb(float3(h, s, vOut));
        outTex.write(half4(float4(rgbOut, color.a)), gid);
    }

    kernel void colorDevelopKernel(texture2d<half, access::read> inTex [[texture(0)]],
                                   texture2d<half, access::write> outTex [[texture(1)]],
                                   constant ColorDevelopParams &p [[buffer(0)]],
                                   constant float *lutRGB [[buffer(1)]],
                                   constant float *lutR [[buffer(2)]],
                                   constant float *lutG [[buffer(3)]],
                                   constant float *lutB [[buffer(4)]],
                                   uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
            return;
        }

        float4 color = float4(inTex.read(gid));
        float3 rgb = color.rgb;

        // 1. Whites / Blacks endpoint stretch & 2. Tone Curve LUT in perceptual gamma
        // Applying these in ~sRGB gamma avoids crushing midtones when working in extended linear space.
        if (p.whites != 0.0 || p.blacks != 0.0 || p.useCurve > 0.5) {
            float3 enc = pow(max(rgb, 0.0), float3(1.0 / 2.2));
            if (p.whites != 0.0 || p.blacks != 0.0) {
                float blackPt = -p.blacks * 0.10;
                float whitePt = 1.0 - p.whites * 0.14;
                float span = max(0.08, whitePt - blackPt);
                enc = clamp((enc - blackPt) / span, 0.0, 1.5);
            }
            if (p.useCurve > 0.5) {
                enc.r = sampleLUT(lutR, sampleLUT(lutRGB, enc.r));
                enc.g = sampleLUT(lutG, sampleLUT(lutRGB, enc.g));
                enc.b = sampleLUT(lutB, sampleLUT(lutRGB, enc.b));
            }
            rgb = pow(max(enc, 0.0), float3(2.2));
        }

        // 3. Color Grading 3-way wheels
        float luma = dot(max(rgb, 0.0), float3(0.2126, 0.7152, 0.0722));
        float pivot = clamp(0.5 + p.gradeBalance * 0.25, 0.15, 0.85);
        float wSh = pow(clamp(1.0 - luma / pivot, 0.0, 1.0), 1.5);
        float wHi = pow(clamp((luma - pivot) / max(0.05, 1.0 - pivot), 0.0, 1.0), 1.5);
        float wMid = max(0.0, 1.0 - wSh - wHi);

        rgb += (p.shadowsWheel.xyz * wSh + p.midtonesWheel.xyz * wMid + p.highlightsWheel.xyz * wHi) * 0.25;
        rgb += (p.shadowsWheel.w * wSh + p.midtonesWheel.w * wMid + p.highlightsWheel.w * wHi) * 0.25;

        // 4. Camera Calibration (shadow tint + primary hue/sat)
        if (p.calibration.x != 0.0) {
            rgb.g -= p.calibration.x * wSh * 0.06;
            rgb.r += p.calibration.x * wSh * 0.03;
            rgb.b += p.calibration.x * wSh * 0.03;
        }
        if (p.calibration.y != 0.0 || p.calibration.z != 0.0 || p.calibration.w != 0.0 ||
            p.calibrationHue.x != 0.0 || p.calibrationHue.y != 0.0 || p.calibrationHue.z != 0.0) {
            float3 cal = max(rgb, 0.0);
            float avg = (cal.r + cal.g + cal.b) / 3.0;
            cal.r = avg + (cal.r - avg) * (1.0 + p.calibration.y * 0.5);
            cal.g = avg + (cal.g - avg) * (1.0 + p.calibration.z * 0.5);
            cal.b = avg + (cal.b - avg) * (1.0 + p.calibration.w * 0.5);
            cal.r += cal.g * p.calibrationHue.y * 0.12 - cal.b * p.calibrationHue.z * 0.12;
            cal.g += cal.r * p.calibrationHue.x * 0.12 + cal.b * p.calibrationHue.z * 0.06;
            cal.b -= cal.r * p.calibrationHue.x * 0.06 + cal.g * p.calibrationHue.y * 0.06;
            rgb = max(cal, 0.0);
        }

        // 5. Point Color selective range shift
        if (p.pointTarget.x > 0.5) {
            float maxVal = max(max(rgb.r, rgb.g), rgb.b);
            if (maxVal > 0.0) {
                float3 hsv = rgbToHsv(rgb);
                float dh = fabs(hsv.x - p.pointTarget.y);
                dh = min(dh, 1.0 - dh);
                float ds = fabs(hsv.y - p.pointTarget.z);
                float dist = sqrt(dh * dh + ds * ds * 0.35);
                float w = clamp(1.0 - dist / max(0.03, p.pointTarget.w), 0.0, 1.0);
                w = w * w * (3.0 - 2.0 * w);
                hsv.x = fract(hsv.x + p.pointShift.x * w + 1.0);
                hsv.y = clamp(hsv.y * (1.0 + p.pointShift.y * w), 0.0, 1.0);
                hsv.z = max(0.0, hsv.z * (1.0 + p.pointShift.z * w * 0.5));
                rgb = hsvToRgb(hsv);
            }
        }

        outTex.write(half4(float4(rgb, color.a)), gid);
    }

    // Malvar-He-Cutler linear Bayer RGGB demosaic kernel (Fase 1)
    kernel void bayerDemosaicKernel(texture2d<half, access::read> bayerTex [[texture(0)]],
                                    texture2d<half, access::write> outTex [[texture(1)]],
                                    uint2 gid [[thread_position_in_grid]]) {
        uint w = outTex.get_width();
        uint h = outTex.get_height();
        if (gid.x >= w || gid.y >= h) {
            return;
        }
        int x = int(gid.x);
        int y = int(gid.y);
        auto S = [&](int dx, int dy) -> float {
            uint cx = uint(clamp(x + dx, 0, int(w) - 1));
            uint cy = uint(clamp(y + dy, 0, int(h) - 1));
            return float(bayerTex.read(uint2(cx, cy)).r);
        };

        float c = S(0, 0);
        float n = S(0, -1), s = S(0, 1), e = S(1, 0), w1 = S(-1, 0);
        float ne = S(1, -1), nw = S(-1, -1), se = S(1, 1), sw = S(-1, 1);
        float n2 = S(0, -2), s2 = S(0, 2), e2 = S(2, 0), w2 = S(-2, 0);

        bool evenX = (gid.x & 1u) == 0u;
        bool evenY = (gid.y & 1u) == 0u;
        float r = c, g = c, b = c;

        if (evenX && evenY) { // R
            r = c;
            g = (4.0 * c + 2.0 * (n + s + e + w1) - (n2 + s2 + e2 + w2)) * 0.125;
            b = (6.0 * c + 2.0 * (nw + ne + sw + se) - 1.5 * (n2 + s2 + e2 + w2)) * 0.125;
        } else if (!evenX && evenY) { // Gr
            g = c;
            r = (5.0 * c + 4.0 * (w1 + e) - (nw + ne + sw + se) + 0.5 * (n2 + s2) - (w2 + e2)) * 0.125;
            b = (5.0 * c + 4.0 * (n + s) - (nw + ne + sw + se) + 0.5 * (w2 + e2) - (n2 + s2)) * 0.125;
        } else if (evenX && !evenY) { // Gb
            g = c;
            b = (5.0 * c + 4.0 * (w1 + e) - (nw + ne + sw + se) + 0.5 * (n2 + s2) - (w2 + e2)) * 0.125;
            r = (5.0 * c + 4.0 * (n + s) - (nw + ne + sw + se) + 0.5 * (w2 + e2) - (n2 + s2)) * 0.125;
        } else { // B
            b = c;
            g = (4.0 * c + 2.0 * (n + s + e + w1) - (n2 + s2 + e2 + w2)) * 0.125;
            r = (6.0 * c + 2.0 * (nw + ne + sw + se) - 1.5 * (n2 + s2 + e2 + w2)) * 0.125;
        }
        outTex.write(half4(float4(max(r, 0.0), max(g, 0.0), max(b, 0.0), 1.0)), gid);
    }
    """

    static func pipeline(named functionName: String, for device: MTLDevice) throws -> MTLComputePipelineState {
        lock.lock()
        defer { lock.unlock() }

        let id = ObjectIdentifier(device)
        if cachedDeviceID != id {
            cachedDeviceID = id
            cachedLibrary = nil
            cachedPipelines.removeAll()
        }

        if let existing = cachedPipelines[functionName] {
            return existing
        }

        let library: MTLLibrary
        if let cachedLibrary {
            library = cachedLibrary
        } else {
            let compiled = try device.makeLibrary(source: source, options: nil)
            cachedLibrary = compiled
            library = compiled
        }

        guard let function = library.makeFunction(name: functionName) else {
            throw NSError(
                domain: "MyFotoCatalog.MetalKernelLibrary",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Missing Metal kernel function: \(functionName)"]
            )
        }

        let pipeline = try device.makeComputePipelineState(function: function)
        cachedPipelines[functionName] = pipeline
        return pipeline
    }
}
