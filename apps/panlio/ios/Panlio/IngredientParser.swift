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
    let displayNames: [String:[String:String]]
    let unitNames: [String:[String:String]]
    let dimensions, allergenWords: [String:String]
    let aisles: [String]
    static let shared: Catalog = bundled("ingredient_catalog")
    static let index: [String:Grocery] = {
        var map = [String:Grocery]()
        for item in shared.ingredients { for key in item.aliases + [item.name] { map[key] = item } }
        return map
    }()
    static func canonical(_ input: String, language: String) -> String {
        let entries = shared.displayNames[language] ?? [:]
        let name = input.trim.lowercased()
        if let found = entries.first(where:{ $0.value.lowercased() == name }) { return found.key }
        return index[name]?.name ?? name
    }

    static func stock(_ raw: String, metric: Bool, language: String) -> Ingredient {
        var line = IngredientParser.parse(raw,metric:metric)
        let entries = shared.displayNames[language] ?? [:]
        for (name,display) in entries where line.name.hasSuffix(display.lowercased()) {
            let prefix = String(line.name.dropLast(display.count)).trim
            if ["","de","di","d’"].contains(prefix) { line.name = name; break }
        }
        return line
    }

    static let starters: [Recipe] = bundled("starter_recipes")
}
struct Ingredient {
    var name, unit, dimension, raw, source: String
    var low, high: Rational?
    var factor: Rational
    var scaled = false
    var metric = false
    var pack = ""
    var stockDimension: String { low == nil ? Catalog.shared.dimensions[name] ?? dimension : dimension }
    var item: Grocery? { Catalog.index[name] }
    var amount: Rational? { high == nil ? low.map { $0 * factor } : nil }
    // Checkmarks use the original machine representation, independent of UI language.
    var signatureQuantity: String {
        guard let low else { return raw }
        let range = high.map { "–" + $0.description } ?? ""
        return low.description + range + (dimension == "each" ? "" : " " + unit)
    }
    var label: String {
        guard let low else { return raw }
        let range = high.map { "–" + $0.description } ?? ""
        let forms = Catalog.shared.unitNames["en"]?[unit]?.components(separatedBy:"/") ?? [unit]
        let noun = low <= Rational(1) && high == nil ? forms[0] : (forms.last ?? unit)
        return low.description + range + " " + noun
    }
}
enum IngredientParser {
    static func parse(_ raw: String, metric: Bool = false, scale: Int = 1, source: String = "", denominator: Int = 1) -> Ingredient {
        let catalog = Catalog.shared
        let expanded = Rational.expand(raw.lowercased())
        let spec = #"(?<=\d)\s*\(([\d./ ]+\s*(?:kg|g|oz|lb|ml|l))\)\s*"#
        let pack = expanded.match(spec).first?[1] ?? ""
        let s = expanded.replacingOccurrences(of:spec,with:" ",options:.regularExpression)
        let m = s.match(#"^((?:\d+\s+)?\d+/\d+|\d*\.?\d+)(?:\s*[-–]\s*((?:\d+\s+)?\d+/\d+|\d*\.?\d+))?\s*"#).first
        let low = m.flatMap { Rational.parse($0[1]) }.map { $0 * Rational(Int64(scale), Int64(denominator)) }
        let high = m.flatMap { Rational.parse($0[2]) }.map { $0 * Rational(Int64(scale), Int64(denominator)) }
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
        let adjectives = ["of","extra-virgin","extra","virgin","boneless","skinless","shredded","softened","kosher","unsalted","large","small","finely","chopped","diced","minced","melted","grated","sliced","hot","washed","scalded","boiling","salted","cold","thin","fresh"]
        while words.count > 1 && adjectives.contains(words[0]) && Catalog.index[words.joined(separator:" ")] == nil { words.removeFirst() }
        let key = words.joined(separator:" ").replacingOccurrences(of:" to taste",with:"").replacingOccurrences(of:"cooked oatmeal",with:"oatmeal")
        let parts = (catalog.factors[unit] ?? unit + " 1").components(separatedBy:" ")
        let factor = metric && unit == "cup" ? Rational(250) : Rational.parse(parts[1])!
        return Ingredient(name:Catalog.index[key]?.name ?? key,unit:unit,dimension:parts[0],raw:raw,source:source,low:low,high:high,factor:factor,scaled:scale != denominator,metric:metric,pack:pack)
    }
}
