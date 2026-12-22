import Foundation
import MarktstandCore
import Testing

private func svg(_ body: String) -> String {
    #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96">\#(body)</svg>"#
}

private func path(_ d: String, _ attributes: String = "") -> String {
    svg(##"<path d="\##(d)" fill="#E8432E" \##(attributes)/>"##)
}

private func commands(_ text: String) throws -> [PathCommand] {
    try VectorIcon(svg: text).shapes[0].commands
}

private func p(_ x: Double, _ y: Double) -> IconPoint { IconPoint(x: x, y: y) }

/// Punkte entlang aller Abschnitte.
private func samples(_ commands: [PathCommand]) -> [IconPoint] {
    var current = p(0, 0)
    var points: [IconPoint] = []
    for command in commands {
        switch command {
        case .move(let end), .line(let end), .quad(let end, _):
            current = end
            points.append(end)
        case .cubic(let end, let c1, let c2):
            for i in 1...20 {
                let t = Double(i) / 20, s = 1 - t
                func mix(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    s * s * s * a + 3 * s * s * t * b + 3 * s * t * t * c + t * t * t * d
                }
                points.append(p(mix(current.x, c1.x, c2.x, end.x), mix(current.y, c1.y, c2.y, end.y)))
            }
            current = end
        case .close: break
        }
    }
    return points
}

private func isClose(_ a: IconPoint, _ b: IconPoint, _ tolerance: Double = 0.001) -> Bool {
    hypot(a.x - b.x, a.y - b.y) < tolerance
}

private func seedFiles() throws -> [URL] {
    let directory = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs/icons-seed")
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "svg" }
        .sorted { $0.path < $1.path }
}

/// Alle Punkte samt Kontrollpunkten.
private func allPoints(_ icon: VectorIcon) -> [IconPoint] {
    icon.shapes.flatMap(\.commands).flatMap { command -> [IconPoint] in
        switch command {
        case .move(let end), .line(let end): [end]
        case .quad(let end, let control): [end, control]
        case .cubic(let end, let control1, let control2): [end, control1, control2]
        case .close: []
        }
    }
}

struct VectorIconTests {
    @Test func allSeedIconsPass() throws {
        let files = try seedFiles()
        #expect(files.count >= 27)
        for file in files {
            #expect(throws: Never.self, "\(file.lastPathComponent)") {
                let icon = try VectorIcon(svg: String(contentsOf: file, encoding: .utf8))
                let points = icon.shapes.flatMap { samples($0.commands) }
                #expect(points.allSatisfy { (-1...97).contains($0.x) && (-1...97).contains($0.y) }, "\(file.lastPathComponent)")
            }
        }
    }

    @Test func pathCommandsBecomeAbsolute() throws {
        #expect(try commands(path("m1 2 3 4h5v-6l.5.5-1-2z")) == [
            .move(p(1, 2)), .line(p(4, 6)), .line(p(9, 6)), .line(p(9, 0)), .line(p(9.5, 0.5)), .line(p(8.5, -1.5)), .close,
        ])
        #expect(try commands(path("M0,0C1 2,3 4,5 6S9 10 11 12s1 1 2 2")) == [
            .move(p(0, 0)), .cubic(p(5, 6), control1: p(1, 2), control2: p(3, 4)),
            .cubic(p(11, 12), control1: p(7, 8), control2: p(9, 10)),
            .cubic(p(13, 14), control1: p(13, 14), control2: p(12, 13)),
        ])
        #expect(try commands(path("M0 0Q1 2 3 4T7 8t1 1L0 0T4 4")) == [
            .move(p(0, 0)), .quad(p(3, 4), control: p(1, 2)), .quad(p(7, 8), control: p(5, 6)),
            .quad(p(8, 9), control: p(9, 10)), .line(p(0, 0)), .quad(p(4, 4), control: p(0, 0)),
        ])
        #expect(try commands(path("M1 1L5 1Zl2 2M1e1 1E-1L+3 3")) == [
            .move(p(1, 1)), .line(p(5, 1)), .close, .move(p(1, 1)), .line(p(3, 3)), .move(p(10, 0.1)), .line(p(3, 3)),
        ])
    }

    /// Halbkreis um (50, 50): Drehsinn entscheidet über oben oder unten.
    @Test(arguments: [("A40 40 0 0 1 90 50", 10.0), ("a40 40 0 0080 0", 90), ("A1 1 0 0 1 90 50", 10)])
    func semicircles(arc: String, extremeY: Double) throws {
        let points = samples(try commands(path("M10 50" + arc)))
        #expect(points.allSatisfy { abs(hypot($0.x - 50, $0.y - 50) - 40) < 0.02 })
        #expect(points.contains { isClose($0, p(50, extremeY)) })
        #expect(points.last == p(90, 50))
    }

    /// Viertelbogen von (50, 10) nach (90, 50): vier Lösungen aus zwei Kreisen.
    @Test(arguments: [
        ("0 1", 50.0, 50.0, 1), ("1 0", 50, 50, 3), ("0 0", 90, 10, 1), ("1 1", 90, 10, 3),
    ])
    func arcFlags(flags: String, cx: Double, cy: Double, quarters: Int) throws {
        let result = try commands(path("M50 10A40 40 0 \(flags) 90 50"))
        #expect(result.count == quarters + 1)
        #expect(samples(result).allSatisfy { abs(hypot($0.x - cx, $0.y - cy) - 40) < 0.02 })
    }

    @Test func rotatedAndDegenerateArcs() throws {
        // Ellipse 40 × 20 um (48, 48), um 90° gedreht: Sie reicht 40 nach oben und unten.
        let points = samples(try commands(path("M48 8A40 20 90 0 1 48 88")))
        #expect(points.allSatisfy { abs(pow(($0.x - 48) / 20, 2) + pow(($0.y - 48) / 40, 2) - 1) < 0.002 })
        #expect(points.contains { isClose($0, p(68, 48)) })
        #expect(try commands(path("M1 1A0 5 0 0 1 9 9")) == [.move(p(1, 1)), .line(p(9, 9))])
        #expect(try commands(path("M1 1A5 5 0 0 1 1 1L2 2")) == [.move(p(1, 1)), .line(p(2, 2))])
        // Aus broetchen.svg: Der Schnitt muss auf der Ellipse der Ware liegen.
        let cut = samples(try commands(path("M89.4 28.6A31 20 0 0 1 50.4 56.5")))
        #expect(cut.allSatisfy { abs(pow(($0.x - 62) / 31, 2) + pow(($0.y - 38) / 20, 2) - 1) < 0.02 })
    }

    @Test func basicShapes() throws {
        let circle = samples(try commands(svg(##"<circle cx="48" cy="40" r="10" fill="#ffffff"/>"##)))
        #expect(circle.allSatisfy { abs(hypot($0.x - 48, $0.y - 40) - 10) < 0.01 })
        for extreme in [p(58, 40), p(48, 50), p(38, 40), p(48, 30)] { #expect(circle.contains { isClose($0, extreme) }) }

        let plain = try commands(svg(##"<rect x="1" y="2" width="10" height="20" fill="#FFFFFF"/>"##))
        #expect(Set(samples(plain)) == [p(1, 2), p(11, 2), p(11, 22), p(1, 22)])
        // rx allein gilt auch für ry und wird auf die halbe Seite begrenzt.
        let round = samples(try commands(svg(##"<rect width="20" height="10" rx="8" fill="#FFFFFF"/>"##)))
        #expect(round.contains { isClose($0, p(8, 0)) } && round.contains { isClose($0, p(0, 5)) })

        #expect(try commands(svg(##"<polygon points="1,2 3,4,5 6" fill="#FFFFFF"/>"##))
            == [.move(p(1, 2)), .line(p(3, 4)), .line(p(5, 6)), .close])
        #expect(try commands(svg(##"<polyline points="1-2 3 4" fill="#FFFFFF"/>"##)) == [.move(p(1, -2)), .line(p(3, 4))])
        #expect(try commands(svg(##"<line x2="5" y2="6" fill="#FFFFFF"/>"##)) == [.move(p(0, 0)), .line(p(5, 6))])
    }

    @Test func transformsNestFromOutsideIn() throws {
        let nested = svg(##"<g transform="translate(10 20) scale(2)" fill="#1B4391"><path d="M1 1L2 3" transform="translate(1)" opacity=".5"/></g>"##)
        let shape = try VectorIcon(svg: nested).shapes[0]
        #expect(shape.commands == [.move(p(14, 22)), .line(p(16, 26))])
        #expect(shape.color == .blueD)
        #expect(shape.opacity == 0.5)
        guard case .move(let rotated) = try commands(path("M20 10L0 0", #"transform="rotate(90 10 10)""#))[0] else { return }
        #expect(isClose(rotated, p(10, 20)))
        #expect(try commands(path("M1 2L0 0", #"transform="matrix(1,0,0,-1,5,6)""#))[0] == .move(p(6, 4)))
    }

    @Test func groupColorEndsWithGroup() {
        #expect(throws: SVGRejection.self) {
            try VectorIcon(svg: svg(##"<g fill="#FFFFFF"><circle r="1"/></g><circle r="1"/>"##))
        }
    }

    @Test(arguments: [
        "", " ", "hallo", "<svg", "<svg/>", svg(""), svg("<g></g>"), "\u{0}" + path("M0 0L1 1"),
        path("M0 0L1 1") + path("M0 0L1 1"), path("M0 0L1 1").replacing("</svg>", with: ""),
        path("M0 0L1 1").replacing("0 0 96 96", with: "0 0 100 100"), path("M0 0L1 1").replacing("viewBox", with: "viewbox"),
        path("M0 0L1 1").replacing("2000/svg", with: "1999/xhtml"),
        path("M0 0L1 1").replacing("<svg", with: #"<svg onload="alert(1)""#),
        path("M0 0L1 1").replacing("<svg", with: #"<svg xmlns:xlink="http://www.w3.org/1999/xlink""#),
        #"<?xml version="1.0"?>"# + path("M0 0L1 1"), "<!DOCTYPE svg>" + path("M0 0L1 1"),
        #"<!DOCTYPE svg [<!ENTITY a "aaaa"><!ENTITY b "&a;&a;">]>"# + svg("&b;"),
        #"<!DOCTYPE svg [<!ENTITY x SYSTEM "file:///etc/passwd">]>"# + svg("&x;"),
        svg("<!-- x -->"), svg("<![CDATA[x]]>"), path("M0 0L1 1&#x20;"),
    ])
    func rejectsBrokenDocuments(text: String) {
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: text) }
    }

    @Test(arguments: [
        "<script>alert(1)</script>", "<style>*{fill:red}</style>", "<text>Milch</text>", "Text",
        ##"<image href="https://example.com/x.png"/>"##, ##"<use href="#a"/>"##, "<foreignObject/>", "<defs/>", "<svg/>",
        "<animate/>", "<linearGradient/>", "<a/>", ##"<svg:path d="M0 0L1 1" fill="#FFFFFF"/>"##, ##"<PATH d="M0 0L1 1" fill="#FFFFFF"/>"##,
        ##"<circle r="1" fill="#FFFFFF"><circle r="1" fill="#FFFFFF"/></circle>"##,
        ##"<circle r="1"/>"##, ##"<circle r="1" fill="none"/>"##, ##"<circle r="1" fill="red"/>"##, ##"<circle r="1" fill="#FFF"/>"##,
        ##"<circle r="1" fill="#FA5A42"/>"##, ##"<circle r="1" fill="#000000"/>"##, ##"<circle r="1" fill="url(#g)"/>"##,
        ##"<circle r="1" fill="url(https://example.com)"/>"##, ##"<circle r="1" fill=" #FFFFFF"/>"##,
        ##"<circle fill="#FFFFFF"/>"##, ##"<circle r="0" fill="#FFFFFF"/>"##, ##"<circle r="-1" fill="#FFFFFF"/>"##,
        ##"<circle r="nan" fill="#FFFFFF"/>"##, ##"<circle r="inf" fill="#FFFFFF"/>"##, ##"<circle r="0x10" fill="#FFFFFF"/>"##,
        ##"<circle r="10px" fill="#FFFFFF"/>"##, ##"<circle r="50%" fill="#FFFFFF"/>"##, ##"<circle r="1e999" fill="#FFFFFF"/>"##,
        ##"<circle r="1001" fill="#FFFFFF"/>"##, ##"<circle r="" fill="#FFFFFF"/>"##, ##"<circle r="1" r="2" fill="#FFFFFF"/>"##,
        ##"<circle r="1" x="2" fill="#FFFFFF"/>"##, ##"<g opacity=".5"><circle r="1" fill="#FFFFFF"/></g>"##,
        ##"<rect width="5" fill="#FFFFFF"/>"##, ##"<rect width="5" height="5" rx="-1" fill="#FFFFFF"/>"##,
        ##"<rect width="5" height="5" ry="-1" fill="#FFFFFF"/>"##,
        ##"<polygon points="1 2 3 4" fill="#FFFFFF"/>"##, ##"<polygon points="1 2 3 4 5" fill="#FFFFFF"/>"##,
        ##"<polygon points="" fill="#FFFFFF"/>"##, ##"<polyline points="1 2 3 4," fill="#FFFFFF"/>"##, ##"<polyline fill="#FFFFFF"/>"##,
        ##"<path fill="#FFFFFF"/>"##,
    ])
    func rejectsForbiddenContent(body: String) {
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: svg(body)) }
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: svg(##"<circle r="1" fill="#FFFFFF"/>"## + body)) }
    }

    @Test(arguments: [
        #"onclick="x()""#, #"style="fill:red""#, #"href="x""#, #"xlink:href="x""#, #"stroke="red""#, #"class="a""#, #"id="a""#,
        #"filter="url(#f)""#, #"clip-path="url(#c)""#, #"fill-rule="evenodd""#, #"xmlns="http://www.w3.org/2000/svg""#,
        #"opacity="2""#, #"opacity="-1""#, #"opacity="nan""#, #"opacity="""#,
        #"transform="rotate()""#, #"transform="rotate(1 2)""#, #"transform="skewX(10)""#, #"transform="scale(1000) scale(1000)""#,
        #"transform="translate(1) x""#, #"transform="translate(1,)""#, #"transform="translate(1""#, #"transform="url(#a)""#,
        #"transform="matrix(1 2 3)""#, #"transform="translate(inf)""#,
    ])
    func rejectsForbiddenAttributes(attribute: String) {
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: path("M1 1L2 2", attribute)) }
    }

    @Test(arguments: [
        "", " ", "M", "M1", "M1 1", "L1 1", "Z", "1 1", "M1 1L", "M1 1L2", "M1 1L2 2,", "M1 1,L2 2", "M,1 1L2 2", "M1,,1L2 2", "M1 1X2 2",
        "M1 1L nan 2", "M1 1L1e 2", "M1 1L1001 2", "M1 1L--1 2", "M1 1L. 2", "M1 1A5 5 0 2 1 9 9", "M1 1A5 5 0 1 9 9", "M1 1Z5", "M1 1Lä",
        "M900 0l900 0", "M1 1L2 2;", "M1 1L2 2 url(#a)",
    ])
    func rejectsBrokenPaths(d: String) {
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: path(d)) }
    }

    @Test func enforcesLimits() throws {
        let circle = ##"<circle r="1" fill="#FFFFFF"/>"##
        func nested(_ depth: Int) -> String {
            svg(String(repeating: "<g>", count: depth) + circle + String(repeating: "</g>", count: depth))
        }
        #expect(try VectorIcon(svg: svg(String(repeating: circle, count: 12))).shapes.count == 12)
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: svg(String(repeating: circle, count: 13))) }
        #expect(try VectorIcon(svg: nested(4)).shapes.count == 1)
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: nested(5)) }
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: svg(circle + String(repeating: " ", count: 8_192))) }
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: path("M1 1" + String(repeating: "L1 1", count: 600))) }
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: path("M1 1" + String(repeating: "h1", count: 256))) }
    }

    /// Diese Werte ergaben 0/0 und ließen die Umwandlung in eine Ganzzahl abstürzen.
    @Test(arguments: [
        "A1e-300 1e-300 0 0 1 9 9", "A1e-300 5 0 1 0 9 9", "A5 1e-200 30 0 1 1 9", "A5 5 0 0 1 1 1.0000000001",
        "A1e-300 1e-300 0 0 1 1 1e-300", "A1000 1e-6 45 1 1 -1000 1000", "A1e-5 1000 1 1 0 999 -999",
    ])
    func extremeArcsNeverTrap(arc: String) {
        for start in ["M1 1", "M0 0", "M1e-300 0"] {
            guard let icon = try? VectorIcon(svg: path(start + arc)) else { continue }
            #expect(allPoints(icon).allSatisfy { abs($0.x) <= 1_000 && abs($0.y) <= 1_000 })
        }
    }

    /// Der XML-Parser rät die Kodierung aus den Bytes, die Prüfung davor muss dieselben Bytes sehen.
    @Test func rejectsConfusingEncodings() {
        let good = path("M0 0L1 1")
        let doctype = "<!DOCTYPE svg [<!ENTITY x \"y\">]>" + good
        let wide = String(decoding: doctype.utf8.flatMap { [$0, 0] }, as: UTF8.self)
        for text in [
            wide, "\u{FEFF}" + good, good + "\u{0}", "\u{1}" + good, good + "\u{7F}", good + "\u{85}",
            "<!\u{301}DOCTYPE svg>" + good, good.replacing("><path", with: "><!\u{301}-- --><path"),
            good.replacing("><path", with: ">&\u{301}amp;<path"), "x" + good, "\u{A0}" + good,
        ] {
            #expect(throws: SVGRejection.self) { try VectorIcon(svg: text) }
        }
        #expect(throws: Never.self) { try VectorIcon(svg: "\r\n\t " + good + "\n") }
    }

    @Test func limitsTransformsAndAttributes() throws {
        #expect(try commands(path("M1 2L3 4", #"transform=" translate(1) , scale( 2 , 3 ) translate(1 1)""#))[0] == .move(p(5, 9)))
        #expect(throws: Never.self) { try VectorIcon(svg: path("M1 1L2 2", "transform=\"" + String(repeating: "scale(1)", count: 8) + "\"")) }
        let spaces = String(repeating: " ", count: 7_000)
        for transform in [String(repeating: "scale(1)", count: 9), "translate(1)" + spaces + "x", spaces, "t ranslate(1)", "translate(1),", "(1)"] {
            let text = path("M1 1L2 2", "transform=\"\(transform)\"")
            #expect(throws: SVGRejection.self) { try VectorIcon(svg: text) }
            #expect(fastest(text) < .milliseconds(50))
        }
        #expect(throws: SVGRejection.self) { try VectorIcon(svg: path("M1 1L2 2", "opacity=\"0." + String(repeating: "5", count: 300) + "\"")) }
    }

    /// Verändert die Startbilder und füttert Zufallsbytes: nie Absturz, nie unmögliche Punkte, nie langsam.
    @Test func fuzzedInputIsSafeAndFast() throws {
        let seeds = try seedFiles().map { Array(try String(contentsOf: $0, encoding: .utf8).utf8) }
        let tokens = [
            "1e-300", "-1e300", "1e999", "0", "-", ".", "nan", "A", "a1e-9 5 0 01", "Z", "m", "S", "t", "\"", "<", ">", "/>", "<g>", "</g>",
            "<!", "&", "\0", " ", ",", "scale(1e-300)", "rotate(1e3)", "matrix(0 0 0 0 0 0)", "\u{301}",
        ].map { Array($0.utf8) }
        var state: UInt64 = 7
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % bound
        }
        var accepted = 0
        for run in 0..<6_000 {
            var bytes: [UInt8]
            if run % 10 == 0 {
                bytes = (0..<next(400)).map { _ in UInt8(next(256)) }
                if run % 20 == 0 { bytes = Array("<svg viewBox=\"0 0 96 96\">".utf8) + bytes }
            } else {
                bytes = seeds[next(seeds.count)]
                for _ in 0...next(4) {
                    let i = next(bytes.count)
                    switch next(4) {
                    case 0: bytes[i] = UInt8(next(256))
                    case 1: bytes.removeSubrange(i..<min(bytes.count, i + 1 + next(5)))
                    case 2: bytes.insert(contentsOf: tokens[next(tokens.count)], at: i)
                    default: bytes.replaceSubrange(i..<min(bytes.count, i + 1), with: tokens[next(tokens.count)])
                    }
                }
            }
            let text = String(decoding: bytes, as: UTF8.self)
            var icon: VectorIcon?
            let elapsed = ContinuousClock().measure { icon = try? VectorIcon(svg: text) }
            // Andere Tests laufen gleichzeitig: Einen Ausreißer erst nach Wiederholung werten.
            if elapsed >= .milliseconds(50) { #expect(fastest(text) < .milliseconds(50), "Lauf \(run)") }
            guard let icon else { continue }
            accepted += 1
            #expect(allPoints(icon).allSatisfy { abs($0.x) <= 1_000 && abs($0.y) <= 1_000 }, "Lauf \(run)")
        }
        #expect(accepted > 100, "Der Test muss auch gültige Varianten erreichen")
    }
}

private func fastest(_ text: String) -> Duration {
    (0..<3).map { _ in ContinuousClock().measure { _ = try? VectorIcon(svg: text) } }.min()!
}
