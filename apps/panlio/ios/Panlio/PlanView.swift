import SwiftUI

struct PlanView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    var body: some View {
        HStack(spacing:3) {
            ForEach(0..<7,id:\.self) { i in
                let date = k.date(i)
                let selected = k.day == i
                let planned = k.w.meals.keys.contains { $0.hasPrefix("\(k.week)/\(i)/") }
                Button { tactile { k.day = i } } label: {
                    VStack(spacing:5) {
                        Text(date,format:.dateTime.weekday(.abbreviated)).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        Text(date,format:.dateTime.day()).font(.headline)
                        Circle().fill(planned ? (selected ? .white : Ceramic.terra) : Ceramic.line).frame(width:5,height:5)
                    }.frame(maxWidth:.infinity).padding(.vertical,10)
                        .foregroundStyle(selected ? Color.white : Ceramic.ink)
                        .background(selected ? Ceramic.buttonFill : Color.clear,in:Capsule())
                }.rowStyle()
            }
        }
        Ledger(rows:k.rows)
        if k.w.weekMeals(k.week).isEmpty {
            VStack(spacing:12) {
                Image("panlio_brand").resizable().frame(width:86,height:86).clipShape(RoundedRectangle(cornerRadius:23))
                Button {
                    guard Catalog.starters.prefix(3).allSatisfy({ RecipeFilterEngine.allows($0,gear:k.w.gear,excluded:k.w.exclusions,strict:k.w.strict) }) else {
                        k.errorKey = "filter_block"; return
                    }
                    k.w.demo(k.week); k.day = 0
                } label: { Text(k.t("demo")).primaryAction() }
                Button(k.t("import_recipes")) { k.tab = 2 }
            }.ceramic()
        }
        HStack {
            Text(k.t("plan")).font(.title2.bold())
            Spacer()
            Button { k.picker = nil; k.page = "picker" } label: {
                Label(k.t("add_meal"),systemImage:"plus").foregroundStyle(Ceramic.accent).frame(minHeight:44)
            }
        }
        let meals = k.w.weekMeals(k.week)
        ForEach(meals.keys.sorted(),id:\.self) { key in
            if let meal = meals[key], let r = k.w.all.first(where:{ $0.id == meal.recipe }) {
                MealCard(key:key,meal:meal,recipe:r)
            }
        }
        Button(k.lock("save_week")) { if k.gate(.save_week) { k.w.saveTemplate(k.week) } }.disabled(k.w.weekMeals(k.week).isEmpty)
        Button(k.lock("reuse_week")) { if k.gate(.reuse_week) { k.w.reuse(k.week) } }.disabled(store.pro && k.w.template.isEmpty)
    }
}
struct BuildListButton: View {
    @EnvironmentObject var k: Kitchen
    var body: some View {
        Button { tactile { k.tab = 1 }; k.milestone(true) } label: {
            Label(k.t("build_list"),systemImage:"basket.fill").primaryAction()
        }.rowStyle()
    }
}

struct Ledger: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    let rows: [Row]
    var body: some View {
        let inventory = k.w.available(in:k.week)
        let costs = rows.map { inventory.purchase($0,pro:k.pro).cost }
        let total = costs.compactMap { $0 }.reduce(0,+)
        let entered = Rational.parse(k.w.cap.replacingOccurrences(of:",",with:"."))
        let cap = ((entered ?? .zero) * Rational(100)).ceiling
        let state = PantryBudgetEngine.budget(costs,cap:cap)
        let color = entered == nil ? Ceramic.honey : (state == .withinBudget ? Ceramic.sage : (state == .overBudget ? Ceramic.terra : Ceramic.honey))
        let fraction = rows.map { inventory.coverage($0) }.reduce(0,+)/Double(max(1,rows.count))
        HStack(spacing:18) {
            ZStack {
                Canvas { ctx, size in
                    let mid = CGPoint(x:size.width/2,y:size.height/2)
                    for i in 0..<50 {
                        let start = Double(i)*7.2-90
                        var p = Path()
                        p.addArc(center:mid,radius:size.width/2-6,startAngle:.degrees(start),endAngle:.degrees(start+5.2),clockwise:false)
                        ctx.stroke(p,with:.color(rows.isEmpty ? Ceramic.line : (Double(i)+0.5 <= fraction*50 ? Ceramic.sage : Ceramic.terra)),lineWidth:10)
                    }
                }
                VStack { Text("\(Int((fraction*100).rounded()))%").font(.title2.bold()); Text(k.t("covered")).font(.caption2).multilineTextAlignment(.center).foregroundStyle(Ceramic.sage) }.minimumScaleFactor(0.75).padding(16)
            }.frame(width:118,height:118)
            VStack(alignment:.leading,spacing:4) {
                Button { k.page = "budget" } label: {
                    HStack {
                        Text(k.t("budget"))
                        Spacer()
                        Text(entered == nil ? "—" : money(cap))
                        Image(systemName:"pencil")
                    }.font(.caption.bold()).frame(minHeight:44)
                }
                Text(k.t("known")).font(.caption)
                Text(money(total)).font(.title2.bold())
                let missing = costs.filter { $0 == nil }.count
                BudgetTrack(progress:entered == nil ? 0 : min(1,Double(total)/Double(max(1,cap))),
                            missing:Double(missing)/Double(max(1,rows.count)),color:color)
                if case .incomplete(let count) = state {
                    Text(k.t("incomplete")+" · \(count) "+k.t("unpriced")).badge(color)
                } else if !rows.isEmpty {
                    let status = entered == nil ? "incomplete" : (state == .overBudget ? "over" : "within")
                    Text(k.t(status)).badge(color)
                }
            }
        }.ceramic(inset:12)
    }
}
struct BudgetTrack: View {
    let progress, missing: Double
    let color: Color
    var body: some View {
        Canvas { context, size in
            let width = size.width * CGFloat(missing)
            let start = size.width - width
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Ceramic.trough))
            let bar = CGRect(x:0,y:0,width:min(start,size.width*CGFloat(progress)),height:size.height)
            context.fill(Path(bar),with:.color(color))
            guard width > 0 else { return }
            context.clip(to:Path(CGRect(x:start,y:0,width:width,height:size.height)))
            for x in stride(from:start-10,to:size.width,by:7) {
                var path = Path()
                path.move(to:CGPoint(x:x,y:size.height))
                path.addLine(to:CGPoint(x:x+10,y:0))
                context.stroke(path,with:.color(Ceramic.ochre),lineWidth:3)
            }
        }.frame(height:9).clipShape(Capsule())
    }
}

struct BudgetEditor: View {
    @EnvironmentObject var k: Kitchen
    @State var cap: String
    var focused: FocusState<NumericField?>.Binding
    var body: some View {
        TextField(k.t("budget"),text:$cap).keyboardType(.decimalPad).focused(focused,equals:.budget)
        Button { k.w.cap = cap.trim; k.close() } label: { Text(k.t("save")).primaryAction() }
            .disabled(!cap.trim.isEmpty && Rational.parse(cap.replacingOccurrences(of:",",with:".")) == nil)
    }
}

struct MealCard: View {
    @EnvironmentObject var k: Kitchen
    let key: String
    let meal: Meal
    let recipe: Recipe
    var body: some View {
        let fields = key.split(separator:"/")
        let day = Int(fields[1]) ?? 0
        let slot = Int(fields[2]) ?? 2
        HStack(spacing:8) {
            Circle().fill(Ceramic.dot(recipe)).frame(width:10,height:10)
            Button { k.draft = recipe; k.page = "recipe" } label: {
                VStack(alignment:.leading,spacing:5) {
                    Text(k.date(day),format:.dateTime.weekday(.wide))
                        .font(.caption.bold()).foregroundStyle(day == k.day ? Ceramic.accent : Ceramic.ink)
                    Text(k.t(slots[slot])+" · "+k.time(recipe)).font(.caption)
                    Text(recipe.title(in:k.w.language)).font(Ceramic.bold).multilineTextAlignment(.leading)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            Menu {
                ForEach(Meal.halves,id:\.self) { n in
                    let portions = Rational(Int64(n),2)
                    Button(CulinaryUnitFormatter.number(portions)+"× · "+k.servings(portions * Rational(Int64(recipe.servings)))) {
                        k.w.meals[key] = Meal(recipe:recipe.id,scale:Int(portions.n),denominator:Int(portions.d))
                    }
                }
            } label: {
                Text(k.servings(meal.portions * Rational(Int64(recipe.servings)))+" ⌄").chip().frame(minHeight:44)
            }
            Menu {
                Button(k.t("swap")) { k.picker = key; k.page = "picker" }
                Button(k.t("remove_item"),role:.destructive) { k.w.meals[key] = nil }
            } label: { Image(systemName:"ellipsis").frame(width:44,height:44) }
        }.ceramic(inset:10).rowStyle()
    }
}

struct RecipePicker: View {
    @EnvironmentObject var k: Kitchen
    @State private var query = ""
    @State private var slot = 2
    var body: some View {
        if k.picker == nil {
            Text(k.date(k.day),format:.dateTime.weekday(.wide))
            SlotPicker(slot:$slot)
            if k.w.meals["\(k.week)/\(k.day)/\(slot)"] != nil { Text(k.t("swap")).badge(Ceramic.honey) }
        }
        TextField(k.t("search"),text:$query)
        LazyVStack {
            ForEach(k.w.suggestions.filter { $0.matches(query,language:k.w.language) }) { recipe in
                Button {
                    let key = k.picker ?? "\(k.week)/\(k.day)/\(slot)"
                    k.w.meals[key] = Meal(recipe:recipe.id)
                    k.close()
                } label: { RecipeSummary(recipe:recipe).ceramic() }
            }
        }
    }
}

struct SlotPicker: View {
    @EnvironmentObject var k: Kitchen
    @Binding var slot: Int
    var body: some View {
        Picker(k.t("add_meal"),selection:$slot) {
            ForEach(slots.indices,id:\.self) { i in Text(k.t(slots[i])).tag(i) }
        }.pickerStyle(.segmented)
    }
}
