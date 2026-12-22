import Foundation

/// Die 16 Rollen der Bildpalette mit ihrem Hellwert. Nur diese Farben dürfen in einem SVG stehen.
public enum IconColor: String, CaseIterable, Sendable {
    case red = "#E8432E", redD = "#B92A22", leaf = "#2E8B4F", leafD = "#1B5E38"
    case yel = "#FFD23F", yelD = "#F0A81E", crust = "#A8581F", crustD = "#6E3413"
    case crumb = "#F9E3B8", egg = "#EFC394", eggD = "#D2935C", white = "#FFFFFF"
    case shade = "#CBDAE8", blue = "#2C62C4", blueD = "#1B4391", plum = "#8E4FA8"
}

public struct IconPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    fileprivate static let zero = IconPoint(x: 0, y: 0)
}

public enum PathCommand: Hashable, Sendable {
    case move(IconPoint)
    case line(IconPoint)
    case quad(IconPoint, control: IconPoint)
    case cubic(IconPoint, control1: IconPoint, control2: IconPoint)
    case close
}

public struct IconShape: Hashable, Sendable {
    public let commands: [PathCommand]
    public let color: IconColor
    public let opacity: Double
}

public struct SVGRejection: Error, Hashable {
    public let reason: String

    public init(reason: String) { self.reason = reason }
}

/// Geprüftes Bild in absoluten Koordinaten einer Fläche von 96 × 96, Formen von hinten nach vorn.
public struct VectorIcon: Hashable, Sendable {
    public let shapes: [IconShape]

    /// Nimmt nur die erlaubte Teilmenge an. Alles andere wird abgewiesen, nie repariert.
    public init(svg: String) throws(SVGRejection) {
        guard svg.utf8.count <= 8_192 else { throw SVGRejection(reason: "größer als 8 KB") }
        // Auf Bytes prüfen, denn der XML-Parser liest Bytes und rät die Kodierung. Die Teilmenge ist reines ASCII,
        // ohne NUL und Byte-Marke bleibt nichts zu raten.
        let bytes = Array(svg.utf8)
        guard bytes.allSatisfy({ (0x20..<0x7F).contains($0) || isSpace($0) }) else {
            throw SVGRejection(reason: "unerlaubtes Zeichen")
        }
        guard bytes.drop(while: isSpace).starts(with: "<svg".utf8) else { throw SVGRejection(reason: "beginnt nicht mit svg") }
        // Hält DOCTYPE, Entities, CDATA, Kommentare und Verarbeitungsanweisungen vom XML-Parser fern.
        let hasMarkup = zip(bytes, bytes.dropFirst()).contains { $0 == UInt8(ascii: "<") && ($1 == UInt8(ascii: "!") || $1 == UInt8(ascii: "?")) }
        guard !hasMarkup, !bytes.contains(UInt8(ascii: "&")) else { throw SVGRejection(reason: "unerlaubtes XML") }
        let reader = SVGReader()
        let parser = XMLParser(data: Data(bytes))
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let isWellFormed = parser.parse()
        if let rejection = reader.rejection { throw rejection }
        guard isWellFormed else { throw SVGRejection(reason: "kein gültiges XML") }
        guard !reader.shapes.isEmpty else { throw SVGRejection(reason: "keine Form") }
        shapes = reader.shapes
    }
}

private let svgNamespace = "http://www.w3.org/2000/svg"
private let maxShapes = 12
private let maxGroupDepth = 4
private let maxPathBytes = 2_048
private let maxAttributeBytes = 256
private let maxTransforms = 8
private let maxPathCommands = 256
private let maxNumber = 1_000.0

private func isSpace(_ byte: UInt8) -> Bool { [0x20, 0x09, 0x0A, 0x0D].contains(byte) }

/// Matrix in SVG-Reihenfolge. `CGAffineTransform` läge in CoreGraphics, dieses Paket nutzt nur Foundation.
private struct Affine {
    var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0

    static func translation(_ x: Double, _ y: Double) -> Affine { Affine(tx: x, ty: y) }

    static func rotation(degrees: Double) -> Affine {
        let (cosine, sine) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
        return Affine(a: cosine, b: sine, c: -sine, d: cosine)
    }

    func map(_ point: IconPoint) -> IconPoint {
        IconPoint(x: a * point.x + c * point.y + tx, y: b * point.x + d * point.y + ty)
    }

    /// Erst diese, dann `outer`.
    func concatenating(_ outer: Affine) -> Affine {
        let origin = outer.map(IconPoint(x: tx, y: ty))
        return Affine(
            a: outer.a * a + outer.c * b, b: outer.b * a + outer.d * b,
            c: outer.a * c + outer.c * d, d: outer.b * c + outer.d * d, tx: origin.x, ty: origin.y)
    }
}

private final class SVGReader: NSObject, XMLParserDelegate {
    private struct Context {
        var transform = Affine()
        var color: IconColor?
    }

    var shapes: [IconShape] = []
    var rejection: SVGRejection?
    /// Ein Eintrag je offenem Element, der letzte gilt für die Kinder.
    private var contexts: [Context] = []
    private var isInsideShape = false

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        do throws(SVGRejection) {
            try open(element, attributes)
        } catch {
            rejection = error
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        isInsideShape = false
        contexts.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        guard text.contains(where: { !$0.isWhitespace }) else { return }
        rejection = SVGRejection(reason: "Text im Bild")
        parser.abortParsing()
    }

    private func open(_ element: String, _ attributes: [String: String]) throws(SVGRejection) {
        guard attributes.allSatisfy({ $1.utf8.count <= ($0 == "d" || $0 == "points" ? maxPathBytes : maxAttributeBytes) }) else {
            throw SVGRejection(reason: "Attribut zu lang")
        }
        guard !isInsideShape else { throw SVGRejection(reason: "Element in einer Form") }
        guard var context = contexts.last else {
            guard element == "svg", attributes["viewBox"] == "0 0 96 96",
                  attributes.allSatisfy({ $0.key == "viewBox" || $0.key == "xmlns" && $0.value == svgNamespace })
            else { throw SVGRejection(reason: "falsches Wurzelelement") }
            contexts.append(Context())
            return
        }

        guard let geometry = geometryAttributes[element] else { throw SVGRejection(reason: "Element nicht erlaubt") }
        // Deckkraft einer Gruppe ließe sich bei überlappenden Formen nicht auf die Formen verteilen.
        let common: Set = element == "g" ? ["fill", "transform"] : ["fill", "transform", "opacity"]
        guard attributes.keys.allSatisfy({ geometry.contains($0) || common.contains($0) }) else {
            throw SVGRejection(reason: "Attribut nicht erlaubt")
        }
        if let fill = attributes["fill"] {
            guard let color = IconColor(rawValue: fill.uppercased()) else { throw SVGRejection(reason: "Farbe nicht in der Palette") }
            context.color = color
        }
        if let text = attributes["transform"] {
            context.transform = try parseTransform(text).concatenating(context.transform)
        }

        if element == "g" {
            guard contexts.count <= maxGroupDepth else { throw SVGRejection(reason: "zu tief verschachtelt") }
        } else {
            guard shapes.count < maxShapes else { throw SVGRejection(reason: "zu viele Formen") }
            // Ohne fill wäre die Form schwarz, und Schwarz gehört nicht zur Palette.
            guard let color = context.color else { throw SVGRejection(reason: "Form ohne Farbe") }
            let opacity = try number(attributes["opacity"]) ?? 1
            guard (0...1).contains(opacity) else { throw SVGRejection(reason: "Deckkraft außerhalb 0 bis 1") }
            let commands = try outline(of: element, attributes)
            guard commands.count <= maxPathCommands else { throw SVGRejection(reason: "Pfad zu lang") }
            shapes.append(IconShape(commands: try commands.map { command throws(SVGRejection) in
                try command.applying(context.transform)
            }, color: color, opacity: opacity))
            isInsideShape = true
        }
        contexts.append(context)
    }
}

private let geometryAttributes: [String: Set<String>] = [
    "g": [], "path": ["d"], "circle": ["cx", "cy", "r"], "ellipse": ["cx", "cy", "rx", "ry"],
    "rect": ["x", "y", "width", "height", "rx", "ry"], "line": ["x1", "y1", "x2", "y2"],
    "polyline": ["points"], "polygon": ["points"],
]

extension PathCommand {
    fileprivate func applying(_ transform: Affine) throws(SVGRejection) -> PathCommand {
        func map(_ point: IconPoint) throws(SVGRejection) -> IconPoint {
            let point = transform.map(point)
            guard point.x.isFinite, point.y.isFinite, abs(point.x) <= maxNumber, abs(point.y) <= maxNumber else { throw SVGRejection(reason: "Koordinate zu groß") }
            return point
        }
        switch self {
        case .move(let end): return .move(try map(end))
        case .line(let end): return .line(try map(end))
        case .quad(let end, let control): return .quad(try map(end), control: try map(control))
        case .cubic(let end, let control1, let control2):
            return .cubic(try map(end), control1: try map(control1), control2: try map(control2))
        case .close: return .close
        }
    }
}

// MARK: - Grundformen

private func outline(of element: String, _ attributes: [String: String]) throws(SVGRejection) -> [PathCommand] {
    func value(_ name: String) throws(SVGRejection) -> Double { try number(attributes[name]) ?? 0 }
    func size(_ name: String) throws(SVGRejection) -> Double {
        guard let size = try number(attributes[name]), size > 0 else { throw SVGRejection(reason: "Maß fehlt oder ist nicht positiv") }
        return size
    }

    switch element {
    case "path":
        return try parsePath(attributes["d"] ?? "")
    case "circle":
        let radius = try size("r")
        return try ellipse(try value("cx"), try value("cy"), radius, radius)
    case "ellipse":
        return try ellipse(try value("cx"), try value("cy"), try size("rx"), try size("ry"))
    case "rect":
        return try rectangle(
            try value("x"), try value("y"), try size("width"), try size("height"),
            rx: try number(attributes["rx"]), ry: try number(attributes["ry"]))
    case "line":
        return [.move(IconPoint(x: try value("x1"), y: try value("y1"))), .line(IconPoint(x: try value("x2"), y: try value("y2")))]
    default:
        var scanner = NumberScanner(attributes["points"] ?? "")
        var points = [try scanner.point()]
        while !scanner.isAtEnd {
            scanner.skipComma()
            points.append(try scanner.point())
        }
        guard points.count >= (element == "polygon" ? 3 : 2) else { throw SVGRejection(reason: "zu wenige Punkte") }
        return [.move(points[0])] + points.dropFirst().map { .line($0) } + (element == "polygon" ? [.close] : [])
    }
}

private func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) throws(SVGRejection) -> [PathCommand] {
    let right = IconPoint(x: cx + rx, y: cy), left = IconPoint(x: cx - rx, y: cy)
    return try [.move(right)]
        + arc(from: right, to: left, rx, ry, rotation: 0, large: false, sweep: true)
        + arc(from: left, to: right, rx, ry, rotation: 0, large: false, sweep: true)
        + [.close]
}

private func rectangle(
    _ x: Double, _ y: Double, _ width: Double, _ height: Double, rx: Double?, ry: Double?
) throws(SVGRejection) -> [PathCommand] {
    // Laut SVG gilt ein fehlender Radius wie der andere, höchstens die halbe Seite.
    let rx = min(rx ?? ry ?? 0, width / 2), ry = min(ry ?? rx, height / 2)
    guard rx >= 0, ry >= 0 else { throw SVGRejection(reason: "negativer Radius") }
    let (right, bottom) = (x + width, y + height)
    func corner(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) throws(SVGRejection) -> [PathCommand] {
        let start = IconPoint(x: x1, y: y1)
        return try [.line(start)] + arc(from: start, to: IconPoint(x: x2, y: y2), rx, ry, rotation: 0, large: false, sweep: true)
    }
    return try [.move(IconPoint(x: x + rx, y: y))]
        + corner(right - rx, y, right, y + ry)
        + corner(right, bottom - ry, right - rx, bottom)
        + corner(x + rx, bottom, x, bottom - ry)
        + corner(x, y + ry, x + rx, y)
        + [.close]
}

private let tiny = 1e-6

/// Bogen in Endpunktform nach SVG 1.1, Anhang F.6, als kubische Kurven zu höchstens 90°.
private func arc(
    from start: IconPoint, to end: IconPoint, _ radiusX: Double, _ radiusY: Double,
    rotation: Double, large: Bool, sweep: Bool
) throws(SVGRejection) -> [PathCommand] {
    if start == end { return [] }
    var (rx, ry) = (abs(radiusX), abs(radiusY))
    // Winzige Werte führten unten zu 0/0; sichtbar ist ein solcher Bogen ohnehin nicht.
    if rx < tiny || ry < tiny || hypot(start.x - end.x, start.y - end.y) < tiny { return [.line(end)] }

    let (cosine, sine) = (cos(rotation * .pi / 180), sin(rotation * .pi / 180))
    let (dx, dy) = ((start.x - end.x) / 2, (start.y - end.y) / 2)
    let x = cosine * dx + sine * dy, y = -sine * dx + cosine * dy
    let excess = x * x / (rx * rx) + y * y / (ry * ry)
    if excess > 1 {
        rx *= excess.squareRoot()
        ry *= excess.squareRoot()
    }
    // Im Einheitskreis: Mittelpunkt liegt senkrecht zur halben Sehne.
    let (ux, uy) = (x / rx, y / ry)
    let square = ux * ux + uy * uy
    let offset = max(0, 1 / square - 1).squareRoot() * (large == sweep ? -1 : 1)
    let (cx, cy) = (offset * uy, -offset * ux)
    let first = atan2(uy - cy, ux - cx)
    var delta = atan2(-uy - cy, -ux - cx) - first
    if sweep, delta <= 0 { delta += 2 * .pi }
    if !sweep, delta >= 0 { delta -= 2 * .pi }

    guard [rx, ry, cx, cy, first, delta].allSatisfy(\.isFinite) else { throw SVGRejection(reason: "Bogen nicht berechenbar") }

    let middle = IconPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
    func point(_ unitX: Double, _ unitY: Double) -> IconPoint {
        let (px, py) = (rx * (unitX + cx), ry * (unitY + cy))
        return IconPoint(x: cosine * px - sine * py + middle.x, y: sine * px + cosine * py + middle.y)
    }
    let count = max(1, Int((abs(delta) / (.pi / 2) - 1e-9).rounded(.up)))
    let step = delta / Double(count)
    let handle = 4 / 3 * tan(step / 4)
    return (0..<count).map { i in
        let a = first + Double(i) * step, b = a + step
        return .cubic(
            i == count - 1 ? end : point(cos(b), sin(b)),
            control1: point(cos(a) - handle * sin(a), sin(a) + handle * cos(a)),
            control2: point(cos(b) + handle * sin(b), sin(b) - handle * cos(b)))
    }
}

// MARK: - Pfad und Transformation

private func parsePath(_ text: String) throws(SVGRejection) -> [PathCommand] {
    var scanner = NumberScanner(text)
    var commands: [PathCommand] = []
    var current = IconPoint.zero, start = IconPoint.zero
    /// Letzter Kontrollpunkt, nur für die gespiegelten Kurzformen S und T.
    var lastCubic: IconPoint?, lastQuad: IconPoint?

    while !scanner.isAtEnd {
        guard let letter = scanner.letter(), commands.isEmpty == false || letter == "M" || letter == "m" else {
            throw SVGRejection(reason: "Pfad beginnt nicht mit M oder enthält Unbekanntes")
        }
        let isRelative = letter.isLowercase
        var kind = letter.uppercased()

        if kind == "Z" {
            commands.append(.close)
            (current, lastCubic, lastQuad) = (start, nil, nil)
            continue
        }
        // Nach Z beginnt ohne neues M ein Teilpfad am alten Anfang.
        if kind != "M", commands.last == .close { commands.append(.move(start)) }

        repeat {
            let origin = isRelative ? current : .zero
            func nextPoint() throws(SVGRejection) -> IconPoint {
                let point = try scanner.point()
                return IconPoint(x: point.x + origin.x, y: point.y + origin.y)
            }
            func nextPointAfterComma() throws(SVGRejection) -> IconPoint {
                scanner.skipComma()
                return try nextPoint()
            }
            func mirrored(_ control: IconPoint?) -> IconPoint {
                control.map { IconPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
            }
            var cubicControl: IconPoint?, quadControl: IconPoint?

            switch kind {
            case "M":
                current = try nextPoint()
                start = current
                commands.append(.move(current))
                kind = "L" // weitere Punktpaare nach M sind Linien
            case "L":
                current = try nextPoint()
                commands.append(.line(current))
            case "H":
                current.x = try scanner.number() + origin.x
                commands.append(.line(current))
            case "V":
                current.y = try scanner.number() + origin.y
                commands.append(.line(current))
            case "C", "S":
                let control1 = kind == "C" ? try nextPoint() : mirrored(lastCubic)
                if kind == "C" { scanner.skipComma() }
                let control2 = try nextPoint()
                current = try nextPointAfterComma()
                commands.append(.cubic(current, control1: control1, control2: control2))
                cubicControl = control2
            case "Q", "T":
                let control = kind == "Q" ? try nextPoint() : mirrored(lastQuad)
                if kind == "Q" { scanner.skipComma() }
                current = try nextPoint()
                commands.append(.quad(current, control: control))
                quadControl = control
            case "A":
                let radii = try scanner.point()
                scanner.skipComma()
                let rotation = try scanner.number()
                scanner.skipComma()
                let large = try scanner.flag()
                scanner.skipComma()
                let sweep = try scanner.flag()
                let end = try nextPointAfterComma()
                commands += try arc(from: current, to: end, radii.x, radii.y, rotation: rotation, large: large, sweep: sweep)
                current = end
            default:
                throw SVGRejection(reason: "unbekannter Pfadbefehl")
            }
            (lastCubic, lastQuad) = (cubicControl, quadControl)
        } while scanner.hasMoreArguments()
    }
    guard commands.count > 1 else { throw SVGRejection(reason: "leerer Pfad") }
    return commands
}

private func parseTransform(_ text: String) throws(SVGRejection) -> Affine {
    var result = Affine()
    var scanner = NumberScanner(text)
    var count = 0
    while !scanner.isAtEnd {
        if count > 0 { scanner.skipComma() }
        count += 1
        guard count <= maxTransforms else { throw SVGRejection(reason: "zu viele Transformationen") }
        let name = scanner.word()
        guard scanner.consume("(") else { throw SVGRejection(reason: "ungültige Transformation") }
        var values = [try scanner.number()]
        while !scanner.consume(")") {
            scanner.skipComma()
            values.append(try scanner.number())
        }
        let next: Affine
        switch (name, values.count) {
        case ("translate", 1), ("translate", 2):
            next = Affine.translation(values[0], values.count == 2 ? values[1] : 0)
        case ("scale", 1), ("scale", 2):
            next = Affine(a: values[0], d: values.last!)
        case ("rotate", 1), ("rotate", 3):
            let (x, y) = values.count == 3 ? (values[1], values[2]) : (0, 0)
            next = Affine.translation(-x, -y)
                .concatenating(Affine.rotation(degrees: values[0]))
                .concatenating(Affine.translation(x, y))
        case ("matrix", 6):
            next = Affine(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
        default:
            throw SVGRejection(reason: "Transformation nicht erlaubt")
        }
        // In SVG wirkt die letzte Transformation der Liste zuerst.
        result = next.concatenating(result)
    }
    return result
}

// MARK: - Zahlen

private func number(_ text: String?) throws(SVGRejection) -> Double? {
    guard let text else { return nil }
    var scanner = NumberScanner(text)
    let value = try scanner.number()
    guard scanner.isAtEnd else { throw SVGRejection(reason: "ungültige Zahl") } // auch „10px“ und „50%“
    return value
}

/// Liest Zahlen nach der SVG-Grammatik. `Double(_:)` allein nähme auch „nan“, „inf“ und Hexadezimalzahlen an.
private struct NumberScanner {
    private let bytes: [UInt8]
    private var position = 0

    init(_ text: String) { bytes = Array(text.utf8) }

    private var next: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func skipSpace() {
        while let next, isSpace(next) { position += 1 }
    }

    private mutating func skip(_ characters: String) -> Bool {
        guard let next, characters.utf8.contains(next) else { return false }
        position += 1
        return true
    }

    var isAtEnd: Bool {
        mutating get {
            skipSpace()
            return next == nil
        }
    }

    mutating func consume(_ character: String) -> Bool {
        skipSpace()
        return skip(character)
    }

    mutating func skipComma() { _ = consume(",") }

    /// Buchstabenfolge, leer bei allem anderen.
    mutating func word() -> String {
        skipSpace()
        let start = position
        while let next, Character(UnicodeScalar(next)).isLetter { position += 1 }
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    /// Nach einem Komma muss eine Zahl folgen, das prüft der nächste Aufruf von `number`.
    mutating func hasMoreArguments() -> Bool {
        skipSpace()
        if skip(",") { return true }
        return next.map { "+-.0123456789".utf8.contains($0) } ?? false
    }

    mutating func letter() -> Character? {
        skipSpace()
        guard let next, next < 0x80 else { return nil }
        position += 1
        let letter = Character(UnicodeScalar(next))
        return letter.isLetter ? letter : nil
    }

    mutating func flag() throws(SVGRejection) -> Bool {
        skipSpace()
        if skip("0") { return false }
        if skip("1") { return true }
        throw SVGRejection(reason: "ungültiger Bogen")
    }

    mutating func point() throws(SVGRejection) -> IconPoint {
        let x = try number()
        skipComma()
        return IconPoint(x: x, y: try number())
    }

    mutating func number() throws(SVGRejection) -> Double {
        skipSpace()
        let start = position
        _ = skip("+-")
        var digits = skipDigits()
        if skip(".") { digits += skipDigits() }
        guard digits > 0 else { throw SVGRejection(reason: "Zahl erwartet") }
        if skip("eE") {
            _ = skip("+-")
            guard skipDigits() > 0 else { throw SVGRejection(reason: "ungültiger Exponent") }
        }
        guard let value = Double(String(decoding: bytes[start..<position], as: UTF8.self)), abs(value) <= maxNumber else {
            throw SVGRejection(reason: "Zahl zu groß")
        }
        return value
    }

    private mutating func skipDigits() -> Int {
        let start = position
        while skip("0123456789") {}
        return position - start
    }
}
