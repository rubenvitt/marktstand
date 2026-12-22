import MarktstandCore
import Testing

/// Goldene Werte: Der Schlüssel wird abgeglichen, eine Abweichung verlöre Bilder und Kategorien.
@Test(arguments: [
    ("Möhren", "moehren"), ("Mo\u{308}hren", "moehren"), ("MOEHREN", "moehren"),
    ("Süßkartoffel", "suesskartoffel"), ("Crème fraîche", "creme fraiche"),
    ("  Coca-Cola   Zero! ", "coca cola zero"), ("Milch 3,5 %", "milch 3 5"),
    ("", ""), ("🥛", "🥛"), ("🍎 ", "🍎"),
])
func articleKeyGoldenValues(name: String, key: String) {
    #expect(articleKey(for: name) == key)
    #expect(articleKey(for: articleKey(for: name)) == articleKey(for: name))
}
