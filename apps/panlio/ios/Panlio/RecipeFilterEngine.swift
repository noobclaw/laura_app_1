import Foundation

enum MatchState: String { case excluded, unknown, matched }
let allergenKeys = ["peanuts","shellfish","tree_nuts","milk","eggs","soy","sesame","wheat","fish"]
let appliances = ["stovetop","oven","air_fryer","microwave","slow_cooker","instant_pot","blender","grill","one_pot"]
struct Recipe: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title = "", category = "", prepMinutes = 0, cookMinutes = 0, servings = 1
    var equipment = [String](), allergenTags = [String](), ingredients = [String](), directions = [String]()
    var titles: [String:String]?
    func title(in language: String) -> String { titles?[language] ?? title }
    func ingredient(_ raw: String, language: String) -> String {
        guard titles != nil, language != "en" else { return raw }
        let line = IngredientParser.parse(raw)
        guard let name = Catalog.shared.displayNames[language]?[line.name] else { return raw }
        return line.quantity(language)+" "+name
    }
    var unverified: Bool?
    var adaptedFrom: String?
    var valid: Bool { !title.trim.isEmpty && ingredients.contains { !$0.trim.isEmpty } && directions.contains { !$0.trim.isEmpty } && servings > 0 }
}
enum RecipeFilterEngine {
    static func tag(_ recipe: Recipe, excluded: Set<String>) -> MatchState {
        var unknown = recipe.unverified == true
        if !excluded.isDisjoint(with:recipe.allergenTags) { return .excluded }
        for raw in recipe.ingredients {
            let line = IngredientParser.parse(raw)
            if excluded.contains(line.name) || !excluded.isDisjoint(with:line.item?.allergenTags ?? []) { return .excluded }
            if line.item == nil {
                unknown = true
                let words = Set(raw.lowercased().components(separatedBy:CharacterSet.letters.inverted))
                for key in excluded {
                    if let risks = Catalog.shared.allergenWords[key],
                       !words.isDisjoint(with:risks.components(separatedBy:" ")) { return .excluded }
                }
            }
        }
        return unknown ? .unknown : .matched
    }
    static func allows(_ r: Recipe, gear: Set<String>, excluded: Set<String>, strict: Bool) -> Bool {
        let state = tag(r,excluded:excluded)
        return gear.isSuperset(of:r.equipment) && state != .excluded && (!strict || state == .matched)
    }
}
