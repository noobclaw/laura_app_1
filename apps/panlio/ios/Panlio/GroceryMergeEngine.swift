import Foundation

struct Row: Identifiable {
    let name, dimension: String
    let amount: Rational?
    let lines: [Ingredient]
    let estimated: Bool
    var id: String { name + "|" + dimension }
    var aisle: String { Catalog.index[name]?.aisle ?? "other" }
    var signature: String { id + "|" + lines.map { $0.source + $0.raw + $0.label + $0.factor.description }.sorted().joined(separator:";") }
    var label: String {
        guard let amount, amount.valid else { return lines.map(\.label).joined(separator:" · ") }
        if lines.count == 1 && !estimated {
            let line = lines[0]
            if !line.scaled && ["medium ","chopped ","diced "].contains(where:{ line.raw.lowercased().contains($0) }) { return line.raw }
            return line.label
        }
        if dimension == "ml" && amount == Rational(1000) { return "1 L" }
        return amount.display + (dimension == "each" ? "" : " " + dimension)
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
