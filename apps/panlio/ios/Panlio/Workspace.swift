import Foundation

struct Meal: Codable, Equatable {
    var recipe: String
    var scale = 1
    var denominator: Int?
    var portions: Rational { Rational(Int64(scale), Int64(denominator ?? 1)) }
    var valid: Bool {
        [1, 2].contains(denominator ?? 1) && [1,2,3,4,6].contains(scale)
    }
    static let halves = [1,2,3,4,6,8]
    init(recipe: String, scale: Int = 1, denominator: Int? = nil) {
        self.recipe = recipe
        self.scale = scale
        self.denominator = denominator
    }
}

struct CustomGroceryItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var week: Int
    var name: String
    var qty = "1", unit = "each", aisle = "other", price = ""
    var valid: Bool {
        !name.trim.isEmpty && (Rational.parse(qty) ?? .zero) > .zero &&
        Catalog.shared.aisles.contains(aisle) && Catalog.shared.unitAliases.values.contains(unit)
    }
    var row: Row {
        let line = IngredientParser.parse(qty + " " + unit + " item")
        return Row(name:name, dimension:line.dimension, amount:line.amount, lines:[line], estimated:false, custom:self)
    }
}
struct Workspace: Codable, Equatable {
    var revision: Int64 = 0, stamp: Int64 = 0
    var customItems = [CustomGroceryItem]()
    var recipes = [Recipe]()
    var meals = [String:Meal](), template = [String:Meal]()
    var lots = [String:Lot]()
    var checked = Set<String>(), estimates = Set<String>()
    var gear = Set(appliances)
    var exclude = "", cap = "", language = "en"
    var strict = false, metric = false, deduct = false
    var all: [Recipe] { recipes + Catalog.starters }
    var exclusions: Set<String> {
        Set(exclude.lowercased().components(separatedBy:",").map { Catalog.canonical($0,language:language) }.filter { !$0.isEmpty })
    }
    var suggestions: [Recipe] {
        let hidden = exclusions
        return all.filter { RecipeFilterEngine.allows($0,gear:gear,excluded:hidden,strict:strict) }
    }
    static var monday: Int {
        var calendar = Calendar(identifier:.iso8601)
        calendar.timeZone = .current
        let start = calendar.dateInterval(of:.weekOfYear,for:Date())!.start
        return Int((start.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for:start)))/86400)
    }
    func weekMeals(_ week: Int) -> [String:Meal] {
        meals.filter { $0.key.hasPrefix("\(week)/") }
    }
    var weekOffsets: [Int] {
        let base = Self.monday
        let days = meals.keys.compactMap { Int($0.components(separatedBy:"/")[0]) }
        let offsets = Set(days.map { ($0-base)/7 }).subtracting(0...12)
        return Array(0...12) + offsets.sorted(by:>)
    }
    mutating func demo(_ week: Int) {
        for (i,r) in Catalog.starters.prefix(3).enumerated() { meals["\(week)/\(i)/2"] = Meal(recipe:r.id) }
    }
    mutating func saveTemplate(_ week: Int) {
        template = [:]
        for (key,value) in weekMeals(week) { template[String(key.dropFirst("\(week)/".count))] = value }
    }
    mutating func reuse(_ week: Int) {
        for (key,value) in template { meals["\(week)/"+key] = value }
    }
    func rows(_ week: Int) -> [Row] {
        var lines = [Ingredient]()
        for key in weekMeals(week).keys.sorted() {
            guard let meal = meals[key], let r = all.first(where:{ $0.id == meal.recipe }) else { continue }
            lines += r.ingredients.map { IngredientParser.parse($0,metric:metric,scale:meal.scale,source:r.title,denominator:meal.denominator ?? 1) }
        }
        return GroceryMergeEngine.rebuild(lines,estimates:estimates)
            + customItems.filter { $0.week == week }.map(\.row)
    }
    mutating func deleteRecipe(_ id: String) {
        recipes.removeAll { $0.id == id }
        meals = meals.filter { $0.value.recipe != id }
        template = template.filter { $0.value.recipe != id }
    }
    // Project earlier planned uses without mutating the confirmed on-hand lot.
    func available(in week: Int, starting first: Int = Workspace.monday) -> Workspace {
        guard week > first, lots.values.contains(where:{ $0.confirmed }) else { return self }
        var projected = self
        let weeks = Set(meals.keys.compactMap { Int($0.components(separatedBy:"/")[0]) })
        for day in weeks.sorted() where day >= first && day < week {
            for row in rows(day) {
                guard let need = row.amount, var lot = projected.lots[row.id], lot.confirmed,
                      let qty = PantryBudgetEngine.quantity(lot.qty,dimension:row.dimension,metric:metric) else { continue }
                lot.qty = max(.zero,qty - need).description
                projected.lots[row.id] = lot
            }
        }
        return projected
    }
    func purchase(_ row: Row, pro: Bool) -> Purchase {
        let original = lots[row.id] ?? Lot(price:row.custom?.price ?? "")
        let lot = PantryBudgetEngine.normalized(original,dimension:row.dimension,metric:metric)
        return PantryBudgetEngine.purchase(row.amount,lot:lot,deduct:pro && deduct,optimize:!original.size.trim.isEmpty)
    }
    func coverage(_ row: Row) -> Double {
        guard let lot = lots[row.id], lot.confirmed, let need = row.amount, need > .zero,
              let qty = PantryBudgetEngine.quantity(lot.qty,dimension:row.dimension,metric:metric) else { return 0 }
        return min(1,(qty/need).value)
    }
    func covered(_ row: Row) -> Bool { coverage(row) > 0 }
    func snapshot() throws -> Data { try JSONEncoder().encode(self) }
    static func decode(_ data: Data) throws -> Workspace {
        guard var root = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ImportFailure.unreadable }
        if root["customItems"] == nil { root["customItems"] = [] }
        let w = try JSONDecoder().decode(Workspace.self,from:JSONSerialization.data(withJSONObject:root))
        guard w.customItems.allSatisfy(\.valid), Set(w.customItems.map(\.id)).count == w.customItems.count else {
            throw ImportFailure.unreadable
        }
        let ids = Set(w.all.map(\.id))
        guard w.revision >= 0, w.revision < Int64.max-1000000, ids.count == w.all.count,
              w.recipes.allSatisfy(\.valid), w.gear.isSubset(of:appliances),
              w.meals.keys.allSatisfy({ !$0.match(#"^-?\d{1,7}/[0-6]/[0-2]$"#).isEmpty }),
              w.template.keys.allSatisfy({ !$0.match(#"^[0-6]/[0-2]$"#).isEmpty }),
              Array(w.meals.values).allSatisfy({ ids.contains($0.recipe) && $0.valid }),
              w.template.values.allSatisfy({ ids.contains($0.recipe) && $0.valid })
        else { throw ImportFailure.unreadable }
        return w
    }
    func conflict(_ other: Workspace) -> Bool { other.revision <= revision && self != other }
    func changes(to other: Workspace) -> [String] {
        func delta(_ left: Set<String>, _ right: Set<String>) -> [String] {
            left.subtracting(right).sorted().map { "− "+$0 } + right.subtracting(left).sorted().map { "+ "+$0 }
        }
        func planned(_ w: Workspace) -> Set<String> {
            let titles = Dictionary(w.all.map { ($0.id,$0.title) },uniquingKeysWith:{ first,_ in first })
            return Set(w.meals.map { key,meal in key+" · "+(titles[meal.recipe] ?? meal.recipe)+" ×\(meal.portions)" })
        }
        var result = recipes.filter { !other.recipes.contains($0) }.map { "− "+$0.title }
        result += other.recipes.filter { !recipes.contains($0) }.map { "+ "+$0.title }
        result += delta(Set(customItems.map { $0.name+" "+$0.qty+" "+$0.unit }), Set(other.customItems.map { $0.name+" "+$0.qty+" "+$0.unit }))
        result += delta(planned(self),planned(other))
        for key in Set(lots.keys).union(other.lots.keys).sorted() where lots[key] != other.lots[key] {
            let before = lots[key], after = other.lots[key]
            result.append(key+" · "+(before?.qty ?? "–")+" → "+(after?.qty ?? "–"))
            let oldPrice = (before?.size ?? "–")+" @ "+(before?.price ?? "–")
            let newPrice = (after?.size ?? "–")+" @ "+(after?.price ?? "–")
            result.append(oldPrice+" → "+newPrice)
        }
        result += delta(checked,other.checked).map { String($0.prefix(80)) }
        return result
    }
    mutating func merge(_ other: Workspace) {
        // Local entries win conflicts. Only add missing records and unmodified meal references.
        for recipe in other.recipes where !recipes.contains(where:{ $0.id == recipe.id }) { recipes.append(recipe) }
        for item in other.customItems where !customItems.contains(where:{ $0.id == item.id }) { customItems.append(item) }
        meals.merge(other.meals) { local,_ in local }
        lots.merge(other.lots) { local,_ in local }
        template.merge(other.template) { local,_ in local }
        checked.formUnion(other.checked)
        revision = max(revision,other.revision)
    }
}
enum Action: String { case web, scan, bulk, next, save_week, reuse_week, stores, zones, deduct, merge, manual, paste }
struct Quota: Codable {
    var month = "", web = 0, scan = 0, bulk = 0
    static var current: String {
        let c = Calendar(identifier:.gregorian).dateComponents([.year,.month],from:Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }
    func permits(_ action: Action, pro: Bool, existing: Bool = false) -> Bool {
        if pro { return true }
        switch action {
        case .manual,.paste: return true
        case .web: return month != Self.current || web < 5
        case .scan: return month != Self.current || scan < 3
        case .bulk: return bulk < 10
        case .next: return existing
        default: return false
        }
    }
    mutating func committed(_ action: Action, count: Int, pro: Bool) {
        guard count > 0, !pro else { return }
        if month != Self.current { month = Self.current; web = 0; scan = 0 }
        if action == .web { web += count }
        if action == .scan { scan += count }
        if action == .bulk { bulk += count }
    }
}
