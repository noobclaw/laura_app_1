import Foundation

struct Row: Identifiable {
    let name, dimension: String
    let amount: Rational?
    let lines: [Ingredient]
    let estimated: Bool
    var custom: CustomGroceryItem?
    var id: String { if let custom { return "custom|" + custom.id }; return name + "|" + dimension }
    var aisle: String { custom?.aisle ?? Catalog.index[name]?.aisle ?? "other" }
    var signature: String { id + "|" + lines.map { $0.source + $0.raw + $0.signatureQuantity + $0.factor.description }.sorted().joined(separator:";") }
    var label: String { formatted("en") }
    func formatted(_ language: String) -> String {
        guard let amount, amount.valid else { return lines.map { $0.quantity(language) }.joined(separator:" · ") }
        let units = Set(lines.map(\.unit))
        let unit = units == ["medium"] ? "medium" : dimension
        let text = CulinaryUnitFormatter.format(amount, dimension:unit, units:units,
                                                metric:lines.first?.metric == true, language:language)
        let packs = Set(lines.map(\.pack))
        if packs.count == 1, let pack = packs.first, !pack.isEmpty { return text + " × " + pack }
        return text
    }
}

extension Ingredient {
    func quantity(_ language: String) -> String {
        guard let low else { return raw }
        let range = high.map { CulinaryUnitFormatter.number(low) + "–" + CulinaryUnitFormatter.number($0) }
        let text = CulinaryUnitFormatter.measure(low, unit, language, range)
        return pack.isEmpty ? text : text + " × " + pack
    }
}

enum CulinaryUnitFormatter {
    static func number(_ value: Rational) -> String {
        let parts = value.description.components(separatedBy:" ")
        if let glyph = Catalog.shared.fractions.first(where:{ $0.value == parts.last })?.key {
            return (Array(parts.dropLast()) + [glyph]).joined(separator:" ")
        }
        return value.display
    }

    static func measure(_ value: Rational, _ unit: String, _ language: String, _ override: String? = nil) -> String {
        let names = Catalog.shared.unitNames[language] ?? Catalog.shared.unitNames["en"]!
        let forms = (names[unit] ?? unit).components(separatedBy:"/")
        let noun = value <= Rational(1) && override == nil ? forms[0] : (forms.last ?? unit)
        let quantity = override ?? number(value)
        return language == "ja" && ["tsp","tbsp"].contains(unit) ? noun + quantity : quantity + " " + noun
    }

    static func format(_ amount: Rational, dimension: String, units: Set<String> = [],
                       metric: Bool = false, language: String = "en") -> String {
        func decimal(_ value: Rational, _ unit: String) -> String {
            let digits = String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),value.value)
                .replacingOccurrences(of:#"\.?0+$"#,with:"",options:.regularExpression)
            let separator = Locale(identifier:language).decimalSeparator ?? "."
            return measure(value,unit,language,digits.replacingOccurrences(of:".",with:separator))
        }
        if dimension == "g" {
            if !metric && !units.isDisjoint(with:["lb","oz"]) {
                let ounces = amount / Rational(226796185,8000000)
                return ounces >= Rational(16) ? measure(ounces/Rational(16),"lb",language) : measure(ounces,"oz",language)
            }
            return amount >= Rational(1000) ? decimal(amount/Rational(1000),"kg") : decimal(amount,"g")
        }
        guard dimension == "ml" else { return measure(amount,dimension,language) }
        if metric && amount >= Rational(1000) { return decimal(amount/Rational(1000),"l") }
        let spoons = amount / Rational(59147,12000)
        if metric && (units.isEmpty || !units.isSubset(of:["tsp","tbsp","cup"])) { return decimal(amount,"ml") }
        if units == ["cup"] {
            let cup = metric ? Rational(250) : Rational(59147,250)
            return measure(amount/cup,"cup",language)
        }
        if spoons >= Rational(48) { return measure(spoons/Rational(48),"cup",language) }
        if spoons >= Rational(3) { return measure(spoons/Rational(3),"tbsp",language) }
        return measure(spoons,"tsp",language)
    }
}

enum GroceryMergeEngine {
    static func rebuild(_ lines: [Ingredient], estimates: Set<String> = []) -> [Row] {
        var rows = [Row]()
        for (name,group) in Dictionary(grouping:lines,by:\.name) {
            let density = Catalog.index[name]?.densityGramsPerUsCup
            let canEstimate = estimates.contains(name) && density != nil && Set(group.map(\.dimension)).isSuperset(of:["g","ml"])
            let buckets = Dictionary(grouping:group) { line in
                line.amount == nil ? "raw" : (canEstimate && line.dimension == "ml" ? "g" : line.dimension)
            }
            for (dim,parts) in buckets {
                let estimated = canEstimate && dim == "g"
                let q = parts.reduce(Rational.zero) { total, part in
                    let amount = part.amount ?? .zero
                    return total + (estimated && part.dimension == "ml" ? amount * Rational(Int64(density ?? 0)) / Rational(236588,1000) : amount)
                }
                rows.append(Row(name:name,dimension:dim,amount:dim == "raw" || !q.valid ? nil : q,lines:parts,estimated:estimated))
            }
        }
        return rows.sorted { $0.id < $1.id }
    }
}
