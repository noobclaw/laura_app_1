import Foundation

func bundled<T: Decodable>(_ name: String, in bundle: Bundle = .main) -> T {
    guard let url = bundle.url(forResource:name,withExtension:"json"),
          let data = try? Data(contentsOf:url), let result = try? JSONDecoder().decode(T.self,from:data)
    else { preconditionFailure("Invalid bundled resource \(name)") }
    return result
}
struct Grocery: Codable {
    var name, aisle: String
    var aliases, allergenTags: [String]
    var densityGramsPerUsCup: Int?
}
struct Catalog: Codable {
    let ingredients: [Grocery]
    let unitAliases, factors, fractions: [String:String]
    let aisles: [String]
    static let shared: Catalog = bundled("ingredient_catalog")
    static let index: [String:Grocery] = {
        var map = [String:Grocery]()
        for item in shared.ingredients { for key in item.aliases + [item.name] { map[key] = item } }
        return map
    }()
    static let starters: [Recipe] = bundled("starter_recipes")
}
struct Ingredient {
    var name, unit, dimension, raw, source: String
    var low, high: Rational?
    var factor: Rational
    var scaled = false
    var item: Grocery? { Catalog.index[name] }
    var amount: Rational? { high == nil ? low.map { $0 * factor } : nil }
    var label: String {
        guard let low else { return raw }
        let range = high.map { "–" + $0.description } ?? ""
        return low.description + range + (unit == "each" ? "" : " " + unit)
    }
}
enum IngredientParser {
    static func parse(_ raw: String, metric: Bool = false, scale: Int = 1, source: String = "") -> Ingredient {
        let catalog = Catalog.shared
        let s = Rational.expand(raw.lowercased())
        let m = s.match(#"^((?:\d+\s+)?\d+/\d+|\d*\.?\d+)(?:\s*[-–]\s*(\d*\.?\d+))?\s*"#).first
        let low = m.flatMap { Rational.parse($0[1]) }.map { $0 * Rational(Int64(scale)) }
        let high = m.flatMap { Rational.parse($0[2]) }.map { $0 * Rational(Int64(scale)) }
        var words = String(s.dropFirst(m?[0].count ?? 0)).components(separatedBy:",")[0].replacingOccurrences(of:".",with:"").split(separator:" ").map(String.init)
        var unit = "each"
        if low != nil {
            for k in [2,1] where words.count > k {
                if let alias = catalog.unitAliases[words.prefix(k).joined(separator:" ")] {
                    unit = alias
                    words.removeFirst(k)
                    break
                }
            }
        }
        let adjectives = ["of","medium","large","small","finely","chopped","diced","minced","melted","grated","sliced","hot","washed","scalded","boiling","salted","cold","thin","fresh"]
        while words.count > 1 && adjectives.contains(words[0]) && Catalog.index[words.joined(separator:" ")] == nil { words.removeFirst() }
        let key = words.joined(separator:" ").replacingOccurrences(of:" to taste",with:"").replacingOccurrences(of:"cooked oatmeal",with:"oatmeal")
        let parts = (catalog.factors[unit] ?? unit + " 1").components(separatedBy:" ")
        let factor = metric && unit == "cup" ? Rational(250) : Rational.parse(parts[1])!
        return Ingredient(name:Catalog.index[key]?.name ?? key,unit:unit,dimension:parts[0],raw:raw,source:source,low:low,high:high,factor:factor,scaled:scale != 1)
    }
}
