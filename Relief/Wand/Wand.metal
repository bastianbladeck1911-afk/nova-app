// Die Putzwand. Übertragen aus dem Entwurf „Relief“ (runde4/relief.html, WebGL) nach Metal.
// Drei Schritte: Höhenbild weichzeichnen · backen (Putzkorn, Normalen, Tageslicht mit Schlagschatten) · je Bild die Lichter.
// Alle Koordinaten: Ursprung oben links, y nach unten, in Pixeln.
#include <metal_stdlib>
using namespace metal;

#define HS 9.0
#define MAXL 16

struct Ecke { float4 position [[position]]; };

vertex Ecke wand_ecke(uint nr [[vertex_id]]) {
    Ecke aus;
    float2 p = float2(nr == 1 ? 3.0 : -1.0, nr == 2 ? 3.0 : -1.0);
    aus.position = float4(p, 0.0, 1.0);
    return aus;
}

static float hsh(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float kasten(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

static float rau(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hsh(i), hsh(i + float2(1.0, 0.0)), f.x),
               mix(hsh(i + float2(0.0, 1.0)), hsh(i + float2(1.0, 1.0)), f.x), f.y);
}

// wie smoothstep, aber auch mit a > b eindeutig
static float stufe(float a, float b, float x) {
    float t = clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

// ---------------------------------------------------------------- Weichzeichnen
struct WeichU {
    float4 masse;   // Zielgröße x, y · Schritt x, y (in Texturanteilen)
    float4 art;     // x: 1 = Rohbild (0…1) nach −1…1 umrechnen
};

fragment float4 wand_weich(Ecke ein [[stage_in]],
                           texture2d<float> bild [[texture(0)]],
                           sampler glatt [[sampler(0)]],
                           constant WeichU &u [[buffer(0)]]) {
    float2 uv = ein.position.xy / u.masse.xy;
    float2 d = u.masse.zw;
    float s = bild.sample(glatt, uv, level(0.0)).r * 0.227;
    s += (bild.sample(glatt, uv + d * 1.385, level(0.0)).r + bild.sample(glatt, uv - d * 1.385, level(0.0)).r) * 0.316;
    s += (bild.sample(glatt, uv + d * 3.231, level(0.0)).r + bild.sample(glatt, uv - d * 3.231, level(0.0)).r) * 0.0703;
    return float4(mix(s, s * 2.0 - 1.0, u.art.x), 0.0, 0.0, 1.0);
}

// ---------------------------------------------------------------- Backen
struct BackU {
    float4 masse;    // Größe x, y · Pixel je Punkt · „hoch“ (Aufhellung/Abdunklung erhabener Flächen)
    float4 alb;      // Putzfarbe rgb · Abdunklung in der Tiefe
    float4 amb;      // Umgebungslicht rgb
    float4 keyCol;   // Tageslicht rgb
    float4 keyDir;   // Richtung des Tageslichts xyz
};

struct Gebacken {
    float4 a [[color(0)]];   // beleuchtete Wand, als Wurzel der halben Helligkeit (8 Bit reichen so ohne Streifen)
    float4 b [[color(1)]];   // Normale xy · Höhe · halbe Putzhelligkeit, jeweils auf 0…1 gelegt
};

static float hoeheRoh(texture2d<float> h, sampler glatt, float2 p, float2 res, float dpr) {
    return h.sample(glatt, p / res, level(0.0)).r * HS * dpr;
}

fragment Gebacken wand_backen(Ecke ein [[stage_in]],
                              texture2d<float> h [[texture(0)]],
                              sampler glatt [[sampler(0)]],
                              constant BackU &u [[buffer(0)]]) {
    float2 p = ein.position.xy;
    float2 res = u.masse.xy;
    float dpr = u.masse.z;
    float hoch = u.masse.w;
    float z = hoeheRoh(h, glatt, p, res, dpr);
    float hx = hoeheRoh(h, glatt, p + float2(1.0, 0.0), res, dpr) - hoeheRoh(h, glatt, p - float2(1.0, 0.0), res, dpr);
    float hy = hoeheRoh(h, glatt, p + float2(0.0, 1.0), res, dpr) - hoeheRoh(h, glatt, p - float2(0.0, 1.0), res, dpr);
    float2 q = p / dpr;
    float k1 = rau(q * 1.7), k2 = rau(q * 0.42 + 7.0), k3 = rau(q * 0.09 + 3.0);
    float2 kn = float2(rau(q * 1.7 + 11.0) - 0.5, k1 - 0.5) * 0.22 + float2(rau(q * 0.42 + 19.0) - 0.5, k2 - 0.5) * 0.12;
    float3 n = normalize(float3(-hx * 0.8 - kn.x, -hy * 0.8 - kn.y, 1.0));
    float v = (0.95 + 0.06 * k3 + 0.04 * k2) * (1.0 + hoch * stufe(0.25, 0.9, z / (HS * dpr)));
    float3 alb = u.alb.rgb * v;
    float3 col = alb * u.amb.rgb * (1.0 - u.alb.a * stufe(0.0, -HS * dpr * 0.8, z));
    float3 L = u.keyDir.xyz;
    float top = HS * dpr + 0.5;
    float t = min((top - z) / L.z, 26.0 * dpr);
    float occ = 0.0;
    float j = hsh(p * 0.731 + 3.0);
    for (int i = 0; i < 10; i++) {
        float f = (float(i) + 0.25 + j * 0.75) / 10.0;
        occ = max(occ, (hoeheRoh(h, glatt, p + L.xy * t * f, res, dpr) - (z + L.z * t * f)) * (1.0 - f * 0.5));
    }
    col += alb * u.keyCol.rgb * max(dot(n, L), 0.0) * (1.0 - stufe(0.0, 2.2 * dpr, occ));
    Gebacken aus;
    aus.a = float4(sqrt(col * 0.5), 1.0);
    aus.b = float4(n.xy * 0.5 + 0.5, z / (HS * dpr) * 0.5 + 0.5, v * 0.5);
    return aus;
}

// ---------------------------------------------------------------- Jedes Bild: Lichter
// Die gebackene Wand ist höher als der Bildschirm: oben der Sturz (steht fest), dann der Inhalt (gleitet beim Blättern),
// dann eine Lücke, dann der Sockel mit der Leiste (steht fest).
struct BildU {
    float4 masse;       // Bildgröße x, y (Pixel) · Pixel je Punkt · Gesamthelligkeit
    float4 alb;         // Putzfarbe rgb · Anzahl Lichter
    float4 zonen;       // Sturz-Unterkante · Sockel-Oberkante · Beginn des Sockels in der Wand · Blätterstand (alles Pixel)
    float4 wand;        // Größe der gebackenen Wand x, y (in Bildpixeln) · Schatten unter dem Sturz · Schatten über dem Sockel
    float4 lp[MAXL];    // Ort xyz (Pixel) · Reichweite (Punkte)
    float4 lc[MAXL];    // Lichtfarbe rgb · 1 = Licht gehört zum Inhalt und gleitet mit
    float4 lr[MAXL];    // Nische: Mitte x, y · halbe Breite, halbe Höhe (Pixel); z = 0 heißt: kein Glimmen
    float4 le[MAXL];    // Glimmfarbe rgb · Deckung
    float4 lt[MAXL];    // x: 1 = Lampe (leuchtet aus der Nische) · y: Eckenradius der Nische (Pixel)
};

static float2 wandOrt(float2 p, float4 zonen, float2 wand, float dpr) {
    float y = p.y;
    if (p.y >= zonen.y) { y = p.y - zonen.y + zonen.z; }
    else if (p.y >= zonen.x) {
        y = p.y + zonen.w;
        if (y < zonen.x) {
            // Über den Anfang hinaus gezogen: dort gibt es keine Wand. Glatten Putz aus der Lücke vor dem Sockel
            // gespiegelt wiederholen, statt eine Randzeile in Streifen zu ziehen.
            float band = 90.0 * dpr;
            float t = fmod(zonen.x - y, 2.0 * band);
            y = zonen.z - 40.0 * dpr - (t > band ? 2.0 * band - t : t);
        }
        y = min(y, zonen.z - 2.0);
    }
    return float2(p.x, y) / wand;
}

fragment float4 wand_bild(Ecke ein [[stage_in]],
                          texture2d<float> tA [[texture(0)]],
                          texture2d<float> tB [[texture(1)]],
                          sampler glatt [[sampler(0)]],
                          constant BildU &u [[buffer(0)]]) {
    float2 p = ein.position.xy;
    float dpr = u.masse.z;
    float oben = u.zonen.x, naht = u.zonen.y;
    float2 uv = wandOrt(p, u.zonen, u.wand.xy, dpr);
    float4 a = tA.sample(glatt, uv, level(0.0));
    float4 b = tB.sample(glatt, uv, level(0.0));
    // Unter dem Sturz taucht die Wand weich weg, statt hart abgeschnitten zu werden: Übergang in glatten Putz
    float saum = 22.0 * dpr;
    if (u.wand.z > 0.0 && p.y >= oben && p.y < oben + saum) {
        float t = (1.0 - stufe(0.0, saum, p.y - oben)) * min(1.0, u.wand.z * 2.5);
        float2 glattOrt = float2(p.x, max(1.0, oben - 2.0 * dpr - (p.y - oben) * 0.5)) / u.wand.xy;
        a = mix(a, tA.sample(glatt, glattOrt, level(0.0)), t);
        b = mix(b, tB.sample(glatt, glattOrt, level(0.0)), t);
    }
    float3 col = a.rgb * a.rgb * 2.0;
    bool nacht = u.alb.r < 0.6;

    // die Wand gleitet hinter Sturz und Sockel: deren Schatten
    if (p.y >= oben && p.y < naht) {
        col *= 1.0 - 0.42 * u.wand.z * exp(-(p.y - oben) / (6.0 * dpr)) - 0.5 * u.wand.w * exp(-(naht - p.y) / (8.0 * dpr));
    } else if (p.y >= naht) {
        col *= 1.0 + 0.14 * u.wand.w * exp(-(p.y - naht) / (1.2 * dpr));
    }

    float3 n;
    n.xy = b.xy * 2.0 - 1.0;
    n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.02));
    float hoehe = b.z * 2.0 - 1.0;
    float z = hoehe * HS * dpr;
    float tief = stufe(-0.12, -0.45, hoehe);
    float putz = b.a * 2.0;
    float3 alb = u.alb.rgb * putz;
    float3 P = float3(p, z);
    int anzahl = min(int(u.alb.a + 0.5), MAXL);

    for (int i = 0; i < anzahl; i++) {
        float3 Q = P;
        if (u.lc[i].a > 0.5) {
            if (p.y >= naht) { continue; }
            if (p.y < oben) { Q.y -= u.zonen.w; }
        }
        float3 d = u.lp[i].xyz - Q;
        float qq = dot(d, d);
        float R = u.lp[i].w * dpr;
        float att = (R * R / (R * R + qq) - 0.1) * 1.11;
        if (att > 0.0) {
            float di = dot(n, d) * rsqrt(qq) * att;
            if (di > 0.004) {
                float sch = 1.0;
                if (qq < R * R * 1.7 && z < HS * dpr * 0.6) {
                    float l2 = max(length(d.xy), 0.5);
                    float2 r2 = d.xy / l2;
                    float j = hsh(p * 0.731 + 3.0);
                    float st = d.z / l2;
                    float d1 = (2.5 + 3.5 * j) * dpr;
                    float d2 = (7.0 + 6.0 * j) * dpr;
                    float h1 = (tB.sample(glatt, wandOrt(p + r2 * d1, u.zonen, u.wand.xy, dpr), level(0.0)).z * 2.0 - 1.0) * HS * dpr;
                    float h2 = (tB.sample(glatt, wandOrt(p + r2 * d2, u.zonen, u.wand.xy, dpr), level(0.0)).z * 2.0 - 1.0) * HS * dpr;
                    sch = 1.0 - stufe(0.0, 2.4 * dpr, max(h1 - (z + st * d1), (h2 - (z + st * d2)) * 0.8));
                }
                col += alb * u.lc[i].rgb * (di * sch);
            }
        }
        float4 r = u.lr[i];
        if (r.z > 0.0 && u.lt[i].x > 0.5) {
            // Lampe: das Licht sitzt in der Nische. Der Boden leuchtet (Putzkorn bleibt sichtbar), die Wände der Nische
            // fangen das Licht, ringsum liegt ein schmaler Schein auf dem Putz. Alles folgt der Helligkeit.
            float2 a2 = abs(p - r.xy) - r.zw;
            if (max(a2.x, a2.y) < 36.0 * dpr) {
                float rad = min(u.lt[i].y, min(r.z, r.w));
                float s = kasten(p - r.xy, r.zw, rad);
                float4 e = u.le[i];
                float k = e.a;
                float mitte = clamp(-s / max(min(r.z, r.w), 1.0), 0.0, 1.0);
                float innen = stufe(1.5 * dpr, -3.5 * dpr, s) * tief;
                float3 boden = nacht
                    ? alb * e.rgb * (0.5 + 2.4 * k) * (0.72 + 0.45 * mitte) + e.rgb * (0.22 * k)
                    : alb * mix(float3(1.0), e.rgb, 0.72) * (0.74 + 0.42 * k) * (0.9 + 0.16 * mitte) + e.rgb * (0.05 * k);
                col = mix(col, boden, innen * (0.3 + 0.7 * k));
                float kante = stufe(0.12, 0.55, length(n.xy)) * stufe(7.0 * dpr, 0.0, abs(s + 1.0 * dpr));
                col += e.rgb * kante * k * (nacht ? 0.55 : 0.3);
                if (s > 0.0) {
                    float hof = exp(-s / ((5.0 + 9.0 * k) * dpr)) * k * (1.0 - tief);
                    col = nacht ? col + alb * e.rgb * hof * 0.9 : mix(col, col * mix(float3(1.0), e.rgb, 0.7) * 1.06, hof * 0.55);
                }
            }
        } else if (r.z > 0.0 && tief > 0.0) {
            float2 a2 = abs(p - r.xy) - r.zw;
            if (max(a2.x, a2.y) < 2.0 * dpr) {
                float ecke = u.lt[i].y > 0.0 ? min(u.lt[i].y, min(r.z, r.w)) : min(r.z, r.w);   // ohne Angabe: Pille
                float s = kasten(p - r.xy, r.zw, ecke);
                float4 e = u.le[i];
                float innen = stufe(1.5 * dpr, -3.5 * dpr, s) * e.a * tief;
                col = mix(col, e.rgb * (0.9 + 0.12 * putz) * (0.86 + 0.14 * n.z) + col * 0.18, innen);
            }
        }
    }
    col = max(col, 0.0);
    col *= u.masse.w;

    // helle Lichter weich begrenzen statt ausfressen
    float m = max(col.r, max(col.g, col.b));
    if (m > 0.78) {
        float3 x = max(col - 0.78, 0.0);
        float3 k = min(col, 0.78) + 0.22 * (1.0 - exp(-x * 3.4));
        col = mix(k, col * ((0.78 + 0.22 * (1.0 - exp(-(m - 0.78) * 3.4))) / m), 0.6);
    }
    col += (hsh(p + 0.5) - 0.5) / 255.0;
    return float4(col, 1.0);
}
