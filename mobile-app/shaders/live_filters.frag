#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uFilterMode;
uniform float uKernelSize;
uniform float uIntensity;
uniform sampler2D uTexture;

out vec4 fragColor;

float luma(vec3 c) {
    return dot(c, vec3(0.299, 0.587, 0.114));
}

vec3 sampleClamped(vec2 uv) {
    return texture(uTexture, clamp(uv, vec2(0.0), vec2(1.0))).rgb;
}

void main() {
    vec2 pos = FlutterFragCoord().xy;
    vec2 safeSize = max(uSize, vec2(1.0));
    vec2 uv = pos / safeSize;
    vec2 px = 1.0 / safeSize;

    int mode = int(uFilterMode + 0.5);

    // 0: ORIGINAL
    if (mode == 0) {
        fragColor = vec4(sampleClamped(uv), 1.0);
        return;
    }

    // 1: MEDIA (Box Blur N x N)
    if (mode == 1) {
        int r = int(clamp(floor(uKernelSize * 0.5), 1.0, 7.0));
        vec3 acc = vec3(0.0);
        float count = 0.0;
        for (int dy = -7; dy <= 7; dy++) {
            if (dy < -r || dy > r) continue;
            for (int dx = -7; dx <= 7; dx++) {
                if (dx < -r || dx > r) continue;
                acc += sampleClamped(uv + vec2(float(dx), float(dy)) * px);
                count += 1.0;
            }
        }
        fragColor = vec4(clamp(acc / max(count, 1.0), 0.0, 1.0), 1.0);
        return;
    }

    // 2: NITIDEZ (Sharpen 3x3)
    if (mode == 2) {
        vec3 c = sampleClamped(uv);
        vec3 n = sampleClamped(uv + vec2(-px.x, 0.0))
               + sampleClamped(uv + vec2( px.x, 0.0))
               + sampleClamped(uv + vec2(0.0, -px.y))
               + sampleClamped(uv + vec2(0.0,  px.y));
        vec3 outCol = (1.0 + 4.0 * uIntensity) * c - uIntensity * n;
        fragColor = vec4(clamp(outCol, 0.0, 1.0), 1.0);
        return;
    }

    // 3: LAPLACIANO (Bordes 3x3 8-conectado con intensidad)
    if (mode == 3) {
        vec3 center = sampleClamped(uv);
        vec3 sumN = vec3(0.0);
        sumN += sampleClamped(uv + vec2(-px.x, -px.y));
        sumN += sampleClamped(uv + vec2(  0.0, -px.y));
        sumN += sampleClamped(uv + vec2( px.x, -px.y));
        sumN += sampleClamped(uv + vec2(-px.x,   0.0));
        sumN += sampleClamped(uv + vec2( px.x,   0.0));
        sumN += sampleClamped(uv + vec2(-px.x,  px.y));
        sumN += sampleClamped(uv + vec2(  0.0,  px.y));
        sumN += sampleClamped(uv + vec2( px.x,  px.y));
        vec3 outCol = uIntensity * abs(8.0 * center - sumN);
        fragColor = vec4(clamp(outCol, 0.0, 1.0), 1.0);
        return;
    }

    // 4: EXTRA_1 (Neón Cyber: RGB Glitch + Synthwave + Sobel Cian/Magenta)
    if (mode == 4) {
        float shift = max(uKernelSize, 2.0) * px.x;
        float rCh = sampleClamped(uv + vec2(shift, 0.0)).r;
        float gCh = sampleClamped(uv).g;
        float bCh = sampleClamped(uv - vec2(shift, 0.0)).b;

        float scan = (mod(floor(pos.y), 4.0) < 0.5) ? 0.88 : 1.0;
        vec3 baseCol = vec3(rCh * 0.72, gCh * 0.56, bCh * 0.88) * scan;

        float l_tl = luma(sampleClamped(uv + vec2(-px.x, -px.y)));
        float l_tc = luma(sampleClamped(uv + vec2(  0.0, -px.y)));
        float l_tr = luma(sampleClamped(uv + vec2( px.x, -px.y)));
        float l_ml = luma(sampleClamped(uv + vec2(-px.x,   0.0)));
        float l_mr = luma(sampleClamped(uv + vec2( px.x,   0.0)));
        float l_bl = luma(sampleClamped(uv + vec2(-px.x,  px.y)));
        float l_bc = luma(sampleClamped(uv + vec2(  0.0,  px.y)));
        float l_br = luma(sampleClamped(uv + vec2( px.x,  px.y)));

        float gx = (-l_tl + l_tr) + (-2.0 * l_ml + 2.0 * l_mr) + (-l_bl + l_br);
        float gy = (-l_tl - 2.0 * l_tc - l_tr) + (l_bl + 2.0 * l_bc + l_br);
        float edge = min(sqrt(gx * gx + gy * gy), 1.5) * uIntensity;

        float t = 0.5 + 0.5 * sin(atan(gy, gx) + pos.x * 0.01);
        vec3 neonCol = mix(vec3(0.0, 0.961, 1.0), vec3(1.0, 0.157, 0.824), t);
        fragColor = vec4(clamp(baseCol + edge * neonCol, 0.0, 1.0), 1.0);
        return;
    }

    // 5: UPS_IDENTITY (Semitono UPS 45° Azul #002855 sobre Papel Dorado #FBE7B8)
    if (mode == 5) {
        float cell = max(uKernelSize, 6.0);
        float s = 0.70710678;
        vec2 rot = vec2(pos.x * s - pos.y * s, pos.x * s + pos.y * s);
        vec2 cellIdx = floor(rot / cell);
        vec2 cellCenterRot = (cellIdx + 0.5) * cell;
        vec2 cellCenter = vec2(
            cellCenterRot.x * s + cellCenterRot.y * s,
           -cellCenterRot.x * s + cellCenterRot.y * s
        );

        float lum = luma(sampleClamped(cellCenter / safeSize));
        vec2 local = (rot - cellCenterRot) / cell;
        float dist = length(local);
        float radius = sqrt(max(0.0, 1.0 - lum)) * 0.68;
        float aa = max(1.0 / cell, 0.04);
        float inkMask = 1.0 - smoothstep(radius - aa, radius + aa, dist);

        vec3 paper = vec3(0.984, 0.906, 0.722);
        vec3 ink   = vec3(0.0,   0.157, 0.333);
        fragColor = vec4(mix(paper, ink, inkMask), 1.0);
        return;
    }

    // 6: EXTRA_2 (Pixel Art: Mosaico por bloques + cuantización 12 bits)
    if (mode == 6) {
        float cells = max(uKernelSize, 32.0);
        float cellPx = max(safeSize.x, safeSize.y) / cells;
        vec2 snapped = (floor(pos / cellPx) + 0.5) * cellPx;
        vec3 col = sampleClamped(snapped / safeSize);
        col = floor(col * 15.0 + 0.5) / 15.0;
        fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
        return;
    }

    fragColor = vec4(sampleClamped(uv), 1.0);
}
