import MetalKit
import SwiftUI

/// Die Wand als Metal-Ansicht hinter dem Inhalt.
struct WandMetall: UIViewRepresentable {
    var szene: WandSzene
    var lage: Wandlage

    func makeCoordinator() -> WandZeichner { WandZeichner() }

    func makeUIView(context: Context) -> MTKView {
        let z = context.coordinator
        let v = MTKView(frame: .zero, device: z.geraet)
        v.colorPixelFormat = .bgra8Unorm
        v.framebufferOnly = true
        v.isOpaque = true
        v.backgroundColor = UIColor(Farbe.wand)
        v.isUserInteractionEnabled = false
        v.preferredFramesPerSecond = 60
        v.enableSetNeedsDisplay = false
        v.isPaused = false
        v.delegate = z
        // Wand und Schrift müssen im selben Bild wechseln, auch beim Blättern
        (v.layer as? CAMetalLayer)?.presentsWithTransaction = true
        z.ansicht = v
        z.lage = lage
        lage.beiAenderung = { [weak z] in z?.sofort() }
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        context.coordinator.setze(szene)
    }
}

/// Zeichnet die Wand: backen, wenn sich die Form ändert; sonst je Bild nur die Lichter.
final class WandZeichner: NSObject, MTKViewDelegate {
    static let maxLichter = 16
    /// Höchste Kantenlänge der gebackenen Wand in Pixeln; längerer Inhalt wird gröber gebacken
    static let maxWandPixel: CGFloat = 8192

    let geraet: MTLDevice?
    weak var ansicht: MTKView?
    var lage: Wandlage?

    private var schlange: MTLCommandQueue?
    private var rohrWeich: MTLRenderPipelineState?
    private var rohrBacken: MTLRenderPipelineState?
    private var rohrBild: MTLRenderPipelineState?
    private var glatt: MTLSamplerState?
    private var texRoh: MTLTexture?
    private var texZw: MTLTexture?
    private var texHoehe: MTLTexture?
    private var texA: MTLTexture?
    private var texB: MTLTexture?

    private struct Backstand: Equatable {
        var breite: Int
        var hoehe: Int
        var wandHoehe: CGFloat
        var dunkel: Bool
        var minuten: Int
        var formen: [WandTeil.Form]
        var orte: [CGRect]
    }
    private var szene: WandSzene?
    private var gebacken: Backstand?
    private var wandDpr: Float = 1

    // Lichter gleiten weich auf ihren Sollwert
    private var ist: [String: Float] = [:]
    private var reiterX: Float?
    private var auftakt: Float = 0
    private var letzte: CFTimeInterval = 0
    private var dt: Float = 0.016
    private var bewegt = false
    private(set) var bilder = 0
    private var gemeldet = false

    private var lp = [Float](repeating: 0, count: WandZeichner.maxLichter * 4)
    private var lc = [Float](repeating: 0, count: WandZeichner.maxLichter * 4)
    private var lr = [Float](repeating: 0, count: WandZeichner.maxLichter * 4)
    private var le = [Float](repeating: 0, count: WandZeichner.maxLichter * 4)
    private var lt = [Float](repeating: 0, count: WandZeichner.maxLichter * 4)
    private var anzahl = 0

    override init() {
        geraet = MTLCreateSystemDefaultDevice()
        super.init()
        guard let geraet, let bib = try? geraet.makeDefaultLibrary(bundle: .main) else {
            WandZeichner.melde("Metal fehlt")
            return
        }
        schlange = geraet.makeCommandQueue()
        func rohr(_ name: String, _ formate: [MTLPixelFormat]) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = bib.makeFunction(name: "wand_ecke")
            d.fragmentFunction = bib.makeFunction(name: name)
            for (i, f) in formate.enumerated() { d.colorAttachments[i].pixelFormat = f }
            do { return try geraet.makeRenderPipelineState(descriptor: d) } catch {
                WandZeichner.melde("Programm \(name): \(error.localizedDescription)")
                return nil
            }
        }
        rohrWeich = rohr("wand_weich", [.r16Float])
        rohrBacken = rohr("wand_backen", [.rgba8Unorm, .rgba8Unorm])
        rohrBild = rohr("wand_bild", [.bgra8Unorm])
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        glatt = geraet.makeSamplerState(descriptor: s)
        NotificationCenter.default.addObserver(self, selector: #selector(wecke), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func wecke() { ansicht?.isPaused = false }

    func setze(_ neu: WandSzene) {
        guard neu != szene else { return }
        szene = neu
        ansicht?.isPaused = false
    }

    /// Blättern: sofort im selben Bild zeichnen wie der Inhalt
    func sofort() {
        guard let v = ansicht else { return }
        if v.isPaused { v.draw() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.isPaused = false
    }

    // ------------------------------------------------------------------ Bild

    func draw(in view: MTKView) {
        guard let geraet, let schlange, let szene, let rohrBild, glatt != nil,
              szene.groesse.width > 0, szene.groesse.height > 0 else { return }
        let W = Int(view.drawableSize.width), H = Int(view.drawableSize.height)
        guard W > 0, H > 0 else { return }
        let dpr = Float(CGFloat(W) / szene.groesse.width)
        let jetzt = CACurrentMediaTime()
        dt = letzte > 0 ? min(Float(jetzt - letzte), 0.1) : 0.016
        letzte = jetzt
        bewegt = false

        guard let puffer = schlange.makeCommandBuffer() else { return }

        // Form geändert? Dann neu backen.
        let wd = min(CGFloat(dpr), WandZeichner.maxWandPixel / max(szene.wandHoehe, 1), WandZeichner.maxWandPixel / max(szene.groesse.width, 1))
        let stand = Backstand(breite: max(1, Int((szene.groesse.width * wd).rounded())),
                              hoehe: max(1, Int((szene.wandHoehe * wd).rounded())),
                              wandHoehe: szene.wandHoehe, dunkel: szene.dunkel, minuten: szene.minuten,
                              formen: szene.stuecke.map { $0.teil.form }, orte: szene.stuecke.map { $0.wand })
        if stand != gebacken {
            if backe(geraet, puffer, szene, stand, Float(wd)) { gebacken = stand; wandDpr = Float(wd) } else { return }
        }
        guard let texA, let texB else { return }

        let rollen = Float(lage?.rollen ?? 0)
        sammleLichter(szene, dpr: dpr, rollen: rollen)
        auftakt = nah(auftakt, 1, 1.6, ruhig: szene.ruhig)

        guard let pass = view.currentRenderPassDescriptor, let flaeche = view.currentDrawable else { return }
        pass.colorAttachments[0].loadAction = .dontCare
        let tl = Tageslicht(minuten: szene.minuten, dunkel: szene.dunkel)
        let sk: Float = szene.dunkel ? 1 : 0.62
        let rollMax = Float(szene.rollMax)
        let schattenOben = rollMax > 0 ? sk * max(0, min(1, rollen / 24)) : 0
        let schattenUnten = rollMax > 0 ? sk * max(0, min(1, (rollMax - rollen) / 24)) : 0
        var werte: [Float] = [
            Float(W), Float(H), dpr, 0.35 + 0.65 * auftakt,
            tl.alb.x, tl.alb.y, tl.alb.z, Float(anzahl),
            Float(szene.oben) * dpr, Float(szene.naht) * dpr, Float(szene.sockel) * dpr, rollen * dpr,
            Float(szene.groesse.width) * dpr, Float(szene.wandHoehe) * dpr, schattenOben, schattenUnten,
        ]
        werte += lp; werte += lc; werte += lr; werte += le; werte += lt
        if let e = puffer.makeRenderCommandEncoder(descriptor: pass) {
            fuelle(e, rohrBild, [texA, texB], werte)
            e.endEncoding()
        }
        // gemeinsam mit dem Inhalt zeigen (presentsWithTransaction)
        puffer.commit()
        puffer.waitUntilScheduled()
        flaeche.present()

        bilder += 1
        if bilder == 3 && !gemeldet { gemeldet = true; WandZeichner.melde("Wand gezeichnet \(W)x\(H), gebacken \(stand.breite)x\(stand.hoehe), Lichter \(anzahl), \(geraet.name), Fragen-ID \(FragenID.stimmt ? "stimmt" : "FALSCH")") }
        if !bewegt && bilder > 3 { view.isPaused = true }
    }

    private func fuelle(_ e: MTLRenderCommandEncoder, _ rohr: MTLRenderPipelineState, _ texturen: [MTLTexture], _ werte: [Float]) {
        e.setRenderPipelineState(rohr)
        for (i, t) in texturen.enumerated() { e.setFragmentTexture(t, index: i) }
        e.setFragmentSamplerState(glatt, index: 0)
        werte.withUnsafeBytes { roh in
            if let basis = roh.baseAddress { e.setFragmentBytes(basis, length: roh.count, index: 0) }
        }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func lauf(_ puffer: MTLCommandBuffer, _ ziele: [MTLTexture], _ rohr: MTLRenderPipelineState, _ texturen: [MTLTexture], _ werte: [Float]) {
        let p = MTLRenderPassDescriptor()
        for (i, z) in ziele.enumerated() {
            p.colorAttachments[i].texture = z
            p.colorAttachments[i].loadAction = .dontCare
            p.colorAttachments[i].storeAction = .store
        }
        guard let e = puffer.makeRenderCommandEncoder(descriptor: p) else { return }
        fuelle(e, rohr, texturen, werte)
        e.endEncoding()
    }

    // ------------------------------------------------------------------ Backen

    private func textur(_ geraet: MTLDevice, _ format: MTLPixelFormat, _ b: Int, _ h: Int, ziel: Bool) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: b, height: h, mipmapped: false)
        d.usage = ziel ? [.renderTarget, .shaderRead] : [.shaderRead]
        d.storageMode = ziel ? .private : .shared
        return geraet.makeTexture(descriptor: d)
    }

    /// Höhenbild zeichnen, weichzeichnen, dann Putz, Tageslicht und Schlagschatten einbacken.
    private func backe(_ geraet: MTLDevice, _ puffer: MTLCommandBuffer, _ szene: WandSzene, _ stand: Backstand, _ wd: Float) -> Bool {
        guard let rohrWeich, let rohrBacken else { return false }
        let hq = min(wd, 2.5)       // das Höhenbild genügt in halber Schärfe, es wird ohnehin weichgezeichnet
        let bl = max(1, Int((Float(szene.groesse.width) * hq).rounded()))
        let hl = max(1, Int((Float(szene.wandHoehe) * hq).rounded()))
        if texRoh?.width != bl || texRoh?.height != hl {
            texRoh = textur(geraet, .r8Unorm, bl, hl, ziel: false)
            texZw = textur(geraet, .r16Float, bl, hl, ziel: true)
            texHoehe = textur(geraet, .r16Float, bl, hl, ziel: true)
        }
        if texA?.width != stand.breite || texA?.height != stand.hoehe {
            texA = textur(geraet, .rgba8Unorm, stand.breite, stand.hoehe, ziel: true)
            texB = textur(geraet, .rgba8Unorm, stand.breite, stand.hoehe, ziel: true)
        }
        guard let texRoh, let texZw, let texHoehe, let texA, let texB,
              let ctx = Hoehenbild.zeichne(groesse: CGSize(width: szene.groesse.width, height: szene.wandHoehe), breite: bl, hoehe: hl, stuecke: szene.stuecke),
              let daten = ctx.data else { return false }
        texRoh.replace(region: MTLRegionMake2D(0, 0, bl, hl), mipmapLevel: 0, withBytes: daten, bytesPerRow: ctx.bytesPerRow)

        let w = 0.62 * hq
        lauf(puffer, [texZw], rohrWeich, [texRoh], [Float(bl), Float(hl), w / Float(bl), 0, 1, 0, 0, 0])
        lauf(puffer, [texHoehe], rohrWeich, [texZw], [Float(bl), Float(hl), 0, w / Float(hl), 0, 0, 0, 0])

        let tl = Tageslicht(minuten: szene.minuten, dunkel: szene.dunkel)
        lauf(puffer, [texA, texB], rohrBacken, [texHoehe], [
            Float(stand.breite), Float(stand.hoehe), wd, tl.hoch,
            tl.alb.x, tl.alb.y, tl.alb.z, tl.tiefD,
            tl.amb.x, tl.amb.y, tl.amb.z, 0,
            tl.key.x, tl.key.y, tl.key.z, 0,
            tl.richtung.x, tl.richtung.y, tl.richtung.z, 0,
        ])
        return true
    }

    // ------------------------------------------------------------------ Lichter

    private func nah(_ i: Float, _ soll: Float, _ tempo: Float, ruhig: Bool) -> Float {
        if ruhig { return soll }
        let n = i + (soll - i) * (1 - exp(-dt * tempo))
        if abs(n - soll) < 0.002 { return soll }
        bewegt = true
        return n
    }

    private var ruhig = false
    private var pixel: Float = 1
    private var gleiten: Float = 0

    /// Ein Licht anmelden. Ort und Nische in Bildschirmpunkten.
    @discardableResult
    private func licht(_ schluessel: String, _ x: Float, _ y: Float, _ z: Float, _ c: SIMD3<Float>, _ soll: Float, _ weite: Float,
                       nische: SIMD4<Float>? = nil, glut: SIMD4<Float> = .zero, tempo: Float = 6, lampenradius: Float? = nil, eckradius: Float? = nil, gleitet: Bool) -> Float {
        let v = nah(ist[schluessel] ?? 0, soll, tempo, ruhig: ruhig)
        ist[schluessel] = v
        guard v >= 0.003, anzahl < WandZeichner.maxLichter else { return v }
        let n = anzahl * 4, dy = gleitet ? gleiten : 0
        lp[n] = x * pixel; lp[n + 1] = (y - dy) * pixel; lp[n + 2] = z * pixel; lp[n + 3] = weite
        lc[n] = c.x * v; lc[n + 1] = c.y * v; lc[n + 2] = c.z * v; lc[n + 3] = gleitet ? 1 : 0
        if let r = nische {
            lr[n] = r.x * pixel; lr[n + 1] = (r.y - dy) * pixel; lr[n + 2] = r.z * pixel; lr[n + 3] = r.w * pixel
            le[n] = glut.x; le[n + 1] = glut.y; le[n + 2] = glut.z; le[n + 3] = glut.w
        } else {
            lr[n] = 0; lr[n + 1] = 0; lr[n + 2] = 0; lr[n + 3] = 0
            le[n] = 0; le[n + 1] = 0; le[n + 2] = 0; le[n + 3] = 0
        }
        lt[n] = lampenradius == nil ? 0 : 1; lt[n + 1] = (lampenradius ?? eckradius ?? 0) * pixel; lt[n + 2] = 0; lt[n + 3] = 0
        anzahl += 1
        return v
    }

    /// Im Entwurf: lichter() und der Lichtteil von bild()
    private func sammleLichter(_ szene: WandSzene, dpr: Float, rollen: Float) {
        anzahl = 0
        ruhig = szene.ruhig
        pixel = dpr
        gleiten = rollen
        let dunkel = szene.dunkel
        let F = Lichtfarben(dunkel: dunkel)

        for s in szene.stuecke {
            guard let l = s.teil.licht else { continue }
            let r = s.schirm
            let cx = Float(r.midX), cy = Float(r.midY), hw = Float(r.width / 2), hh = Float(r.height / 2)
            let kasten = SIMD4<Float>(cx, cy, hw, hh)
            switch l {
            case .streif(let st):
                let fahrt = st.auftakt ? (1 - auftakt) * -260 : 0
                licht(st.schluessel, cx + hw * st.seite + fahrt, cy + hh + st.unten, st.z, F.weiss, dunkel ? st.dunkel : st.hell, st.weite, gleitet: s.gleitet)

            case .lampe(let id, let f, let hell, let an, let radius):
                // Die Lampe glüht von Rot zur Zielfarbe auf. Sie leuchtet aus ihrer Nische; wie stark, folgt der Helligkeit.
                let voll: Float = 0.25 + 0.75 * hell
                let w = min(1, (ist["l" + id] ?? 0) / voll)
                let glut: Float = an ? max(0, 1 - w * 1.25) : 0
                var c = SIMD3<Float>(f.x + (1 - f.x) * glut, f.y * (1 - glut * 0.55), f.z * (1 - glut * 0.85))
                c = c / max(c.x, c.y, c.z, 0.01)
                licht("l" + id, cx, cy, 0, .zero, an ? voll : 0, 60, nische: kasten,
                      glut: SIMD4<Float>(c.x, c.y, c.z, min(1, w * 1.6) * (0.12 + 0.88 * hell)), tempo: an ? 7 : 9, lampenradius: radius, gleitet: s.gleitet)

            case .balken(let id, let anteil, let ruft, let an):
                let c = ruft ? F.ruf : F.blau
                let links = Float(r.minX), breite = max(hh * 2, Float(r.width) * anteil)
                let v = ist["b" + id] ?? 0
                let e = dunkel ? SIMD3<Float>(c.x * 1.05, c.y * 1.05, c.z * 1.1) : c * 0.95
                licht("b" + id, links + breite, cy, 9, dunkel ? c : c * 0.5, an ? (dunkel ? 0.95 : 0.5) : 0, 34,
                      nische: SIMD4<Float>(links + breite / 2, cy, breite / 2, hh), glut: SIMD4<Float>(e.x, e.y, e.z, min(1, v * 2.4)), gleitet: s.gleitet)

            case .gewaehlt(let id, let an, let radius):
                let e = F.weiss * (dunkel ? 0.5 : 1)
                licht("g" + id, cx, cy, 12, F.weiss, an ? (dunkel ? 0.3 : 0.12) : 0, 30, nische: kasten,
                      glut: SIMD4<Float>(e.x, e.y, e.z, dunkel ? 0.5 : 0.85), tempo: 8, eckradius: radius, gleitet: s.gleitet)

            case .reiter:
                let x = reiterX.map { nah($0, cx, 12, ruhig: ruhig) } ?? cx
                reiterX = x
                let e = F.weiss * (dunkel ? 0.46 : 1)
                licht("tab", x, cy, 22, F.weiss, dunkel ? 0.34 : 0.1, 40, nische: SIMD4<Float>(x, cy, hw, hh),
                      glut: SIMD4<Float>(e.x, e.y, e.z, dunkel ? 0.55 : 0.9), tempo: 9, gleitet: s.gleitet)

            case .sprechtaste(let pegel, let hoert):
                licht("mik", cx, cy, 14 + 10 * pegel, F.ruf * (dunkel ? 1 : 0.8), (dunkel ? 1.05 : 0.5) * (1 + (hoert ? 0.4 : 0) + pegel * 1.6),
                      40 + (hoert ? 40 : 0) + 110 * pegel, nische: kasten,
                      glut: dunkel ? SIMD4<Float>(0.98, 0.42, 0.24, 1) : SIMD4<Float>(0.82, 0.27, 0.1, 1), tempo: 16, gleitet: s.gleitet)

            case .ruf(let id):
                licht("ja" + id, cx, cy - 4, 14, dunkel ? F.ruf : F.ruf * 0.3, dunkel ? 0.7 : 0.4, 40, nische: kasten,
                      glut: dunkel ? SIMD4<Float>(0.92, 0.4, 0.22, 1) : SIMD4<Float>(0.8, 0.27, 0.1, 1), tempo: 8, gleitet: s.gleitet)
            }
        }
    }

    // ------------------------------------------------------------------ Prüfhilfe

    /// Schreibt im Prüfbau eine Zeile in die App-Ablage, damit der Bildlauf sieht, ob die Wand wirklich gezeichnet wurde.
    static func melde(_ text: String) {
        #if DEBUG
        if let ordner = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? (text + "\n").write(to: ordner.appendingPathComponent("wandstatus.txt"), atomically: true, encoding: .utf8)
        }
        #endif
    }
}
