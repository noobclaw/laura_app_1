import Foundation

struct Lot: Codable, Equatable {
    var qty = "", size = "", price = "", store = "", zone = ""
    var confirmed = false
    var confirmedDate: Int64 = 0
}
enum Budget: Equatable {
    case withinBudget, overBudget, incomplete(unpricedCount:Int)
}
struct Purchase {
    var priced: Bool { cost != nil }
    var net: Rational?
    var packs: Int64
    var cost: Int64?
    var surplus: Rational
}
enum PantryBudgetEngine {
    // Bare values are in the row's base unit. An explicit size such as 1 kg
    // may only convert within that same dimension.
    static func quantity(_ s: String, dimension: String, metric: Bool) -> Rational? {
        let value = s.replacingOccurrences(of:",",with:".")
        if let number = Rational.parse(value) { return number }
        let parsed = IngredientParser.parse(value+" lotmarker",metric:metric)
        guard parsed.name == "lotmarker", parsed.dimension == dimension, let q = parsed.amount, q.valid else { return nil }
        return q
    }
    static func normalized(_ lot: Lot, dimension: String, metric: Bool) -> Lot {
        var x = lot
        x.qty = quantity(x.qty,dimension:dimension,metric:metric)?.description ?? ""
        x.size = quantity(x.size,dimension:dimension,metric:metric)?.description ?? (lot.size.trim.isEmpty ? "" : "?")
        return x
    }
    static func purchase(_ need: Rational?, lot: Lot, deduct: Bool, optimize: Bool = true) -> Purchase {
        let stock = deduct && lot.confirmed ? Rational.parse(lot.qty) ?? .zero : .zero
        let usePack = optimize && !lot.size.trim.isEmpty
        guard let need, need.valid else {
            // A line price can be confirmed even for a range or "to taste".
            let cost = usePack ? nil : subtotal(lot.price,packs:1)
            return Purchase(net:nil,packs:cost == nil ? 0 : 1,cost:cost,surplus:.zero)
        }
        let delta = need - stock
        guard delta.valid else { return Purchase(net:nil,packs:0,cost:nil,surplus:.zero) }
        let net = max(.zero,delta)
        if net == .zero { return Purchase(net:net,packs:0,cost:0,surplus:.zero) }
        let size = Rational.parse(lot.size) ?? .zero
        let ratio = net / size
        let packs = usePack ? ratio.ceiling : 1
        let extra = usePack && ratio.valid ? size * Rational(packs) - net : .zero
        return Purchase(net:net,packs:packs,cost:subtotal(lot.price,packs:packs),surplus:extra)
    }
    private static func subtotal(_ raw: String, packs: Int64) -> Int64? {
        guard packs > 0, let price = Rational.parse(raw.replacingOccurrences(of:",",with:".")) else { return nil }
        let cents = price * Rational(100) * Rational(packs)
        return cents.d == 1 && cents.n < 10000000000 ? cents.n : nil
    }
    static func budget(_ costs: [Int64?], cap: Int64) -> Budget {
        let known = costs.compactMap { $0 }
        if known.count < costs.count { return .incomplete(unpricedCount:costs.count-known.count) }
        return known.reduce(0,+) > cap ? .overBudget : .withinBudget
    }
}
