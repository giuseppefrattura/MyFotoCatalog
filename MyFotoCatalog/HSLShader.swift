//
//  HSLShader.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage

class HSLShader {
    static let shared = HSLShader()
    
    let kernel: CIColorKernel?
    
    private init() {
        let source = """
        kernel vec4 adjustHSL(sampler image, 
                              float satGlobal,
                              float satRed, float satOrange, float satYellow, float satGreen,
                              float satAqua, float satBlue, float satPurple, float satMagenta) {
            vec4 color = sample(image, samplerCoord(image));
            vec3 rgb = color.rgb;
            
            // Convert RGB to HSV
            float r = rgb.r;
            float g = rgb.g;
            float b = rgb.b;
            
            float minVal = min(min(r, g), b);
            float maxVal = max(max(r, g), b);
            float delta = maxVal - minVal;
            
            float h = 0.0;
            float s = 0.0;
            float v = maxVal;
            
            if (delta > 0.0) {
                s = delta / maxVal;
                if (r == maxVal) {
                    h = (g - b) / delta;
                } else if (g == maxVal) {
                    h = 2.0 + (b - r) / delta;
                } else {
                    h = 4.0 + (r - g) / delta;
                }
                h /= 6.0;
                if (h < 0.0) {
                    h += 1.0;
                }
            }
            
            // Apply global saturation
            s = clamp(s * satGlobal, 0.0, 1.0);
            
            // Calculate weights for each color band based on hue (0.0 to 1.0)
            float wRed = max(0.0, 1.0 - abs(h - 0.0) / 0.08) + max(0.0, 1.0 - abs(h - 1.0) / 0.08);
            float wOrange = max(0.0, 1.0 - abs(h - 0.083) / 0.06);
            float wYellow = max(0.0, 1.0 - abs(h - 0.166) / 0.06);
            float wGreen = max(0.0, 1.0 - abs(h - 0.333) / 0.12);
            float wAqua = max(0.0, 1.0 - abs(h - 0.5) / 0.10);
            float wBlue = max(0.0, 1.0 - abs(h - 0.666) / 0.10);
            float wPurple = max(0.0, 1.0 - abs(h - 0.777) / 0.08);
            float wMagenta = max(0.0, 1.0 - abs(h - 0.888) / 0.08);
            
            float shift = satRed * wRed 
                        + satOrange * wOrange 
                        + satYellow * wYellow 
                        + satGreen * wGreen 
                        + satAqua * wAqua 
                        + satBlue * wBlue 
                        + satPurple * wPurple 
                        + satMagenta * wMagenta;
                        
            s = clamp(s * (1.0 + shift), 0.0, 1.0);
            
            // Convert HSV back to RGB
            vec3 rgbOut = vec3(0.0);
            if (s == 0.0) {
                rgbOut = vec3(v);
            } else {
                float var_h = h * 6.0;
                if (var_h >= 6.0) var_h = 0.0;
                float var_i = floor(var_h);
                float var_1 = v * (1.0 - s);
                float var_2 = v * (1.0 - s * (var_h - var_i));
                float var_3 = v * (1.0 - s * (1.0 - (var_h - var_i)));
                
                if (var_i == 0.0)      { rgbOut = vec3(v, var_3, var_1); }
                else if (var_i == 1.0) { rgbOut = vec3(var_2, v, var_1); }
                else if (var_i == 2.0) { rgbOut = vec3(var_1, v, var_3); }
                else if (var_i == 3.0) { rgbOut = vec3(var_1, var_2, v); }
                else if (var_i == 4.0) { rgbOut = vec3(var_3, var_1, v); }
                else                   { rgbOut = vec3(v, var_1, var_2); }
            }
            
            return vec4(rgbOut, color.a);
        }
        """
        self.kernel = CIColorKernel(source: source)
    }
    
    func applyHSL(to inputImage: CIImage, settings: AdjustmentSettings) -> CIImage? {
        guard let kernel = kernel else {
            return inputImage
        }
        
        let arguments: [Any] = [
            inputImage,
            settings.saturationGlobal,
            settings.satRed,
            settings.satOrange,
            settings.satYellow,
            settings.satGreen,
            settings.satAqua,
            settings.satBlue,
            settings.satPurple,
            settings.satMagenta
        ]
        
        return kernel.apply(extent: inputImage.extent, arguments: arguments)
    }
}
