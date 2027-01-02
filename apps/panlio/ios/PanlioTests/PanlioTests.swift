import XCTest
import UIKit
@testable import Panlio

private struct Vectors: Decodable {
    let culinary,fractions,exact,separate: [[String]]
    let estimate,swap,counts,pack,budget,image,revisions,quota: [Int]
    let html,errors,gear,excluded,products: [String]
    let richHtml,ocr,archive,unknown: String
    let starterCount: Int
}
final class PanlioTests: XCTestCase {
    private let v: Vectors = bundled("merge_test_vectors",in:Bundle(for:PanlioTests.self))
    private func pair(_ data:[String],_ metric:Bool = false) -> [Ingredient] {
        data.prefix(2).enumerated().map { IngredientParser.parse($0.element,metric:metric,source:String($0.offset)) }
    }
    func testTC01Scaling() {
        for a in v.fractions {
            let line = IngredientParser.parse(a[0],scale:2)
            XCTAssertEqual(line.label.components(separatedBy:" ")[0],a[1])
        }
        XCTAssertEqual(Rational.parse("1/3")! * Rational(3),Rational(1))
        XCTAssertNil(Rational.parse("1/0"))
    }
    func testTC02Merge() {
        for a in v.exact {
            for i in 0...1 {
                let rows = GroceryMergeEngine.rebuild(pair(a,i == 1))
                XCTAssertEqual(rows.count,1)
                XCTAssertEqual(rows.first?.amount?.display,a[2+i])
                XCTAssertEqual(rows.first?.lines.map(\.source),["0","1"])
            }
        }
    }
    func testTC03Separate() {
        for a in v.separate {
            let rows = GroceryMergeEngine.rebuild(pair(a))
            XCTAssertEqual(Set(rows.map(\.name)).count,1)
            if a[0] == "salt" { XCTAssertNil(rows.first?.amount); XCTAssertTrue(rows.first?.label.contains("to taste") == true) }
            else { XCTAssertEqual(rows.count,2) }
            XCTAssertEqual(Set(rows.flatMap(\.lines).map(\.raw)),Set(a))
        }
    }
    func testTC04Undo() {
        let lines = pair(v.separate[0])
        let rows = GroceryMergeEngine.rebuild(lines,estimates:["flour"])
        XCTAssertEqual(Catalog.index["flour"]?.densityGramsPerUsCup,v.estimate[0])
        XCTAssertEqual(rows.first?.amount,Rational(Int64(v.estimate[1])))
        XCTAssertTrue(rows[0].estimated)
        XCTAssertEqual(rows[0].lines.count,2)
        XCTAssertEqual(GroceryMergeEngine.rebuild(lines).count,v.estimate[2])
    }
    func testTC05Swap() {
        var w = Workspace(); w.demo(0)
        let before = w.rows(0)
        let key = before.first { $0.name == "paprika" }!.signature
        w.checked.insert("0/"+key)
        XCTAssertEqual(before.first { $0.name == "garlic" }?.amount,Rational(9))
        XCTAssertTrue(before.contains { $0.name == "chickpeas" })
        w.meals["0/1/2"] = Meal(recipe:Catalog.starters[v.swap[3]].id)
        XCTAssertFalse(w.rows(0).contains { $0.name == "chickpeas" })
        XCTAssertEqual(w.rows(0).first { $0.name == "garlic" }?.amount,Rational(7))
        XCTAssertTrue(w.rows(0).contains { w.checked.contains("0/"+$0.signature) })
    }
    func testTC06Web() throws {
        for s in v.html {
            let r = try RecipeImporter.html(s)
            XCTAssertEqual(r.title,"Pan Bread")
            XCTAssertEqual(r.ingredients,["1 cup flour","1 tsp salt"])
            XCTAssertEqual(r.directions,["Mix.","Bake."])
        }
        for s in v.errors { XCTAssertThrowsError(try RecipeImporter.html(s)) }
    }
    func testTC07Text() {
        let r = RecipeImporter.text(v.ocr,ocr:true)
        XCTAssertEqual(r.servings,4)
        XCTAssertEqual(r.ingredients,["large pinch of salt","l/2 cup milk"])
        XCTAssertEqual(r.directions,["Whisk.","Cook."])
        XCTAssertEqual(r.unverified,true)
        XCTAssertFalse(RecipeImporter.text("").valid)
    }
    func testTC08Archive() throws {
        let b = try RecipeImporter.batch(XCTUnwrap(Data(base64Encoded:v.archive)))
        let p = b.preview(existing:[],limit:10)
        XCTAssertEqual([p.imported.count,p.skipped,b.failed,b.total],v.counts)
        XCTAssertEqual(p.imported.count+p.skipped+b.failed,b.total)
        XCTAssertEqual(p.remaining,2)
        XCTAssertEqual(b.withCopies(existing:[],suffix:"1").preview(existing:[],limit:100).imported.count,b.recipes.count)
        XCTAssertEqual(b.preview(existing:[],limit:100).imported.count,12)
        XCTAssertTrue(p.imported[0].ingredients[0].contains("½"))
    }
    func testTC09Starters() {
        XCTAssertEqual(Catalog.starters.count,v.starterCount)
        for r in Catalog.starters {
            XCTAssertTrue(r.valid && r.ingredients.count >= 3 && r.directions.count >= 2)
            XCTAssertTrue(Set(appliances).isSuperset(of:r.equipment))
            XCTAssertFalse((r.ingredients+r.directions+[r.title]).joined().lowercased().contains("lorem"))
            for line in r.ingredients { XCTAssertNotNil(IngredientParser.parse(line).item,line) }
        }
    }
    func testLocalizedCatalogAndLegacySnapshot() throws {
        let old = try Workspace().snapshot()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:old) as? [String:Any])
        object.removeValue(forKey:"customItems")
        let legacy = try JSONSerialization.data(withJSONObject:object)
        XCTAssertTrue(try Workspace.decode(legacy).customItems.isEmpty)
        for language in languages {
            for recipe in Catalog.starters {
                XCTAssertNotNil(recipe.titles?[language])
                for raw in recipe.ingredients {
                    let line = IngredientParser.parse(raw)
                    XCTAssertNotNil(Catalog.shared.displayNames[language]?[line.name],raw)
                    XCTAssertNotNil(Catalog.shared.unitNames[language]?[line.unit],raw)
                }
            }
        }
        XCTAssertTrue(Catalog.starters[0].matches("Knoblauch",language:"de"))
        XCTAssertEqual(Catalog.stock("300 g 中筋面粉",metric:true,language:"zh-Hans").name,"flour")
    }

    func testTC10Equipment() {
        var w = Workspace(); w.gear = Set(v.gear)
        XCTAssertFalse(w.suggestions.isEmpty)
        XCTAssertTrue(w.suggestions.allSatisfy { Set($0.equipment).isDisjoint(with:["oven","air_fryer"]) })
        XCTAssertFalse(RecipeFilterEngine.allows(Recipe(equipment:["air_fryer"]),gear:w.gear,excluded:[],strict:false))
    }
    func testTC11Allergens() {
        let exclusions = Set(v.excluded)
        for name in ["shrimp","crab","peanut"] {
            XCTAssertEqual(RecipeFilterEngine.tag(Recipe(ingredients:[name]),excluded:exclusions),.excluded)
        }
        for r in [Recipe(ingredients:[v.unknown]),Recipe(ingredients:["salt"],unverified:true)] {
            XCTAssertEqual(RecipeFilterEngine.tag(r,excluded:exclusions),.unknown)
            XCTAssertFalse(RecipeFilterEngine.allows(r,gear:[],excluded:exclusions,strict:true))
        }
    }
    func testTC12Budget() {
        XCTAssertEqual(PantryBudgetEngine.quantity("1 kg",dimension:"g",metric:false),Rational(1000))
        XCTAssertNil(PantryBudgetEngine.quantity("1 cup",dimension:"g",metric:false))
        let flour = GroceryMergeEngine.rebuild(pair(v.exact[0]))[0]
        let pantry = Workspace(lots:[flour.id:Lot(qty:"300 g",size:"1 kg",price:"3.49",confirmed:true)],deduct:true)
        XCTAssertEqual(pantry.coverage(flour),0.4,accuracy:0.0001)
        XCTAssertEqual(pantry.purchase(flour,pro:true).cost,349)
        var weeks = Workspace(lots:["garlic|clove":Lot(qty:"12",confirmed:true)],deduct:true)
        weeks.demo(0); weeks.demo(7)
        XCTAssertEqual(weeks.available(in:7,starting:0).lots["garlic|clove"]?.qty,"3")
        XCTAssertEqual(weeks.lots["garlic|clove"]?.qty,"12")
        let a = v.pack.map { Int64($0) }
        var lot = Lot(qty:String(a[1]),size:String(a[3]),price:"3.49",confirmed:true)
        let p = PantryBudgetEngine.purchase(Rational(a[0]),lot:lot,deduct:true)
        XCTAssertEqual(p.net,Rational(a[2])); XCTAssertEqual(p.cost,a[4]); XCTAssertEqual(p.packs,a[5])
        lot.confirmed = false
        XCTAssertEqual(PantryBudgetEngine.purchase(Rational(a[0]),lot:lot,deduct:true).net,Rational(a[0]))
        let b = v.budget, cap = Int64(b[3])
        let costs = [Int64?](repeating:Int64(b[1]),count:b[0])
        XCTAssertEqual(PantryBudgetEngine.budget(costs+Array(repeating:nil,count:b[2]),cap:cap),.incomplete(unpricedCount:b[2]))
        XCTAssertEqual(PantryBudgetEngine.budget(costs,cap:cap),.withinBudget)
        XCTAssertEqual(PantryBudgetEngine.budget([Int64(b[4])],cap:cap),.overBudget)
    }
    func testTC13Share() throws {
        var w = Workspace(); w.demo(0); w.revision = 8; w.stamp = 1700000000
        w.lots["olive oil|ml"] = Lot(price:"3.49")
        let s = ShareCardRenderer.text(w,week:0,hidePrices:true)
        XCTAssertTrue(s.contains("Panlio · r8") && s.contains("PRODUCE") && s.contains(timestamp(w.stamp)))
        XCTAssertFalse(s.contains(money(349)))
        XCTAssertTrue(ShareCardRenderer.text(w,week:0,hidePrices:false).contains(money(349)))
        let image = try XCTUnwrap(UIImage(data:ShareCardRenderer.png(s))?.cgImage)
        XCTAssertEqual([image.width,image.height],v.image)
        let data = try XCTUnwrap(image.dataProvider?.data)
        let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
        let distinct = stride(from:0,to:CFDataGetLength(data),by:4).contains { pixels[$0] != pixels[0] || pixels[$0+1] != pixels[1] }
        XCTAssertTrue(distinct)
    }
    func testTC14Snapshot() throws {
        var w = Workspace(); w.demo(0); w.recipes = [RecipeImporter.text(v.ocr)]
        w.lots["flour|g"] = Lot(qty:"300",confirmed:true); w.checked = ["0/"+w.rows(0)[0].signature]
        w.revision = Int64(v.revisions[0])
        let data = try w.snapshot()
        let restored = try Workspace.decode(data)
        XCTAssertEqual(restored,w)
        w.revision = Int64(v.revisions[1])
        XCTAssertTrue(w.conflict(restored))
        w.meals["0/0/2"] = Meal(recipe:Catalog.starters[4].id)
        XCTAssertTrue(w.changes(to:restored).contains { $0.contains(Catalog.starters[4].title) })
        XCTAssertThrowsError(try Workspace.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try Workspace.decode(Data()))
    }
    @MainActor func testTC15Free() async {
        let defaults = UserDefaults(suiteName:UUID().uuidString)!
        XCTAssertFalse(SubscriptionStore(defaults:defaults).pro)
        var w = Workspace(); XCTAssertTrue(w.meals.isEmpty)
        w.demo(0); XCTAssertEqual(w.meals.count,3); XCTAssertFalse(w.rows(0).isEmpty)
    }
    func testTC16Expiry() throws {
        var q = Quota()
        q.committed(.web,count:0,pro:false)
        XCTAssertEqual(q.web,0)
        for (i,a) in [Action.web,.scan,.bulk].enumerated() {
            XCTAssertTrue(q.permits(a,pro:false))
            q.committed(a,count:v.quota[i],pro:false)
            XCTAssertFalse(q.permits(a,pro:false))
            XCTAssertTrue(q.permits(a,pro:true))
        }
        var w = Workspace(); w.demo(14); w.saveTemplate(14); w.recipes = [RecipeImporter.text(v.ocr)]; w.checked = ["14/"+w.rows(14)[0].signature]
        let saved = try w.snapshot()
        let now = Date()
        XCTAssertTrue(SubscriptionStore.valid(revoked:nil,expiration:.distantFuture,now:now))
        XCTAssertFalse(SubscriptionStore.valid(revoked:now,expiration:.distantFuture,now:now))
        XCTAssertFalse(SubscriptionStore.valid(revoked:nil,expiration:.distantPast,now:now))
        XCTAssertFalse(SubscriptionStore.valid(revoked:nil,expiration:now,now:now))
        XCTAssertFalse(SubscriptionStore.valid(revoked:nil,expiration:nil,now:now))
        XCTAssertTrue(q.permits(.next,pro:false,existing:!w.weekMeals(14).isEmpty))
        XCTAssertFalse(q.permits(.next,pro:false)); XCTAssertFalse(q.permits(.save_week,pro:false))
        XCTAssertEqual(try Workspace.decode(saved),w)
    }
    func testTC17Store() {
        XCTAssertEqual(v.products,["com.lauraco.panlio.pro.annual"])
        XCTAssertEqual(Tier.allCases.map(\.id),v.products)
        XCTAssertEqual(Tier.annual.cta(false),"subscribe")
        XCTAssertEqual(Tier.annual.cta(true),"trial_cta")
        XCTAssertEqual(privacyURL.absoluteString,"https://256btc.com/privacy/")
        XCTAssertEqual(termsURL.absoluteString,"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
        for key in ["legal","restore","manage","terms","privacy","free_plan"] {
            let value = Bundle.main.localizedString(forKey:key,value:nil,table:nil)
            XCTAssertNotEqual(value,key)
            if key == "legal" { XCTAssertTrue(value.contains("24")) }
        }
    }

    func testCulinaryUnits() {
        for sample in v.culinary {
            for i in 0...1 {
                XCTAssertEqual(GroceryMergeEngine.rebuild(pair(sample,i == 1)).first?.label,sample[i+2],sample[0])
            }
        }
        var w = Workspace()
        w.demo(0)
        let rows = w.rows(0)
        let labels = rows.map(\.label)
        XCTAssertEqual(rows.first { $0.name == "garlic" }?.label,"9 cloves")
        XCTAssertEqual(rows.first { $0.name == "oregano" }?.label,"1 tsp")
        XCTAssertEqual(rows.first { $0.name == "salt" }?.label,"1 ½ tsp")
        XCTAssertEqual(rows.first { $0.name == "olive oil" }?.label,"5 tbsp")
        for bad in ["4.9 ml","7.4 ml","73.9 ml","9 clove","2"] { XCTAssertFalse(labels.contains(bad)) }
        XCTAssertTrue(Catalog.starters.prefix(3).allSatisfy { RecipeFilterEngine.tag($0,excluded:["milk"]) == .matched })
    }

    func testProRowPrice() throws {
        XCTAssertEqual(PantryBudgetEngine.purchase(nil,lot:Lot(price:"4.50"),deduct:true).cost,450)
        let row = try XCTUnwrap(GroceryMergeEngine.rebuild(pair(v.exact[0])).first)
        for size in [""," \n"] {
            let w = Workspace(lots:[row.id:Lot(size:size,price:"4.50")])
            for pro in [false,true] {
                let p = w.purchase(row,pro:pro)
                XCTAssertTrue(p.priced)
                XCTAssertEqual(p.packs,1)
                XCTAssertEqual(p.cost,450)
            }
        }
    }

    func testKitchenRoundTrip() throws {
        var w = Workspace()
        w.demo(0)
        w.meals["0/0/2"] = Meal(recipe:"panlio-1",scale:1,denominator:2)
        w.customItems = [CustomGroceryItem(week:0,name:"Soap",qty:"2",price:"3.25")]
        let copy = try Workspace.decode(w.snapshot())
        XCTAssertEqual(copy,w)
        XCTAssertEqual(copy.rows(0).first { $0.name == "garlic" }?.amount,Rational(7))
        XCTAssertEqual(copy.purchase(try XCTUnwrap(copy.rows(0).last),pro:true).cost,325)
        XCTAssertTrue(copy.rows(7).isEmpty)
        let tomato = IngredientParser.parse("2 (14 oz) cans diced tomatoes")
        XCTAssertEqual(tomato.name,"tomatoes")
        XCTAssertEqual(tomato.pack,"14 oz")
        XCTAssertEqual(tomato.unit,"can")
        XCTAssertEqual(IngredientParser.parse("1/2 - 3/4 cup rice").high,Rational(3,4))
        XCTAssertEqual(IngredientParser.parse("flour").stockDimension,"g")
        for line in ["heavy whipping cream","shredded cheddar","shrimp paste"] {
            XCTAssertEqual(RecipeFilterEngine.tag(Recipe(ingredients:[line]),excluded:["milk","shellfish"]),.excluded)
        }
        let r = try RecipeImporter.html(v.richHtml)
        XCTAssertEqual(r.title,"Chef’s – ½ & °")
        XCTAssertEqual([r.prepMinutes,r.cookMinutes,r.servings],[15,90,1])
        XCTAssertEqual(r.ingredients,["1 cup milk"])
        XCTAssertEqual(RecipeImporter.text("Bread\nPrep: 5\nCook: 10\n1 cup flour\nDirections:\nMix").ingredients,["1 cup flour"])
        XCTAssertFalse(ShareCardRenderer.text(Workspace(),week:0,hidePrices:true).contains("1970"))
    }

    #if DEBUG
    func testScreenshotFixture() {
        for lang in ["en","de","zh-Hans"] {
            let seed = Workspace.screenshot(week:0,language:lang)
            XCTAssertEqual(seed.rows(0).filter { !seed.purchase($0,pro:true).priced }.count,2)
            XCTAssertEqual(seed.cap,"60")
            XCTAssertEqual(seed.lots["flour|g"]?.price,"3.49")
            XCTAssertEqual(seed.weekMeals(0).count,3)
        }
    }
    #endif
}
