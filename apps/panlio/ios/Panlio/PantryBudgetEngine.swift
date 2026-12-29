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
        x.size = quantity(x.size,dimension:dimension,metric:metric)?.description ?? ""
        return x
    }
    static func purchase(_ need: Rational?, lot: Lot, deduct: Bool, optimize: Bool = true) -> Purchase {
        let stock = deduct && lot.confirmed ? Rational.parse(lot.qty) ?? .zero : .zero
        guard let need, need.valid else { return Purchase(net:nil,packs:0,cost:nil,surplus:.zero) }
        let delta = need - stock
        guard delta.valid else { return Purchase(net:nil,packs:0,cost:nil,surplus:.zero) }
        let net = max(.zero,delta)
        if net == .zero { return Purchase(net:net,packs:0,cost:0,surplus:.zero) }
        let size = Rational.parse(lot.size) ?? .zero
        let ratio = net / size
        let packs = ratio.valid ? ratio.ceiling : (optimize ? 0 : 1)
        let price = Rational.parse(lot.price.replacingOccurrences(of:",",with:"."))
        let cents = (price ?? .zero) * Rational(100) * Rational(packs)
        let priced = price != nil && cents.d == 1 && cents.n < 10000000000 && packs > 0
        return Purchase(net:net,packs:packs,cost:priced ? cents.n : nil,surplus:optimize && ratio.valid ? size * Rational(packs) - net : .zero)
    }
    static func budget(_ costs: [Int64?], cap: Int64) -> Budget {
        let known = costs.compactMap { $0 }
        if known.count < costs.count { return .incomplete(unpricedCount:costs.count-known.count) }
        return known.reduce(0,+) > cap ? .overBudget : .withinBudget
    }
}
