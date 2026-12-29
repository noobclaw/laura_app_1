import SwiftUI

struct PlanView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    var body: some View {
        HStack(spacing:4) {
            ForEach(0..<7,id:\.self) { i in
                let date = Date(timeIntervalSince1970:Double(k.week+i)*86400+43200)
                Button { k.day = i } label: {
                    VStack(spacing:5) {
                        Text(date,format:.dateTime.weekday(.narrow)).font(.caption)
                        Text(date,format:.dateTime.day()).font(.headline)
                        HStack(spacing:3) {
                            ForEach(0..<3,id:\.self) { j in
                                Circle().fill(k.w.meals["\(k.week)/\(i)/\(j)"] == nil ? Color.secondary.opacity(0.25) : (k.day == i ? Color.white : Ceramic.terra)).frame(width:4,height:4)
                            }
                        }
                    }.frame(maxWidth:.infinity).padding(.vertical,10).foregroundStyle(k.day == i ? Color.white : Ceramic.ink).background(k.day == i ? Ceramic.terra : Ceramic.card,in:Capsule())
                }
            }
        }
        Ledger(rows:k.rows)
        if k.w.weekMeals(k.week).isEmpty {
            VStack(spacing:12) {
                Image("panlio_brand").resizable().frame(width:86,height:86).clipShape(RoundedRectangle(cornerRadius:23))
                Button {
                    guard Catalog.starters.prefix(3).allSatisfy({ RecipeFilterEngine.allows($0,gear:k.w.gear,excluded:k.w.exclusions,strict:k.w.strict) }) else {
                        k.error = "filter_block"; return
                    }
                    k.w.demo(k.week); k.day = 0
                } label: { Text(k.t("demo")).primaryAction() }
                Button(k.t("import_recipes")) { k.tab = 2 }
            }.ceramic()
        } else {
            Button { k.tab = 1; k.milestone(true) } label: { Text(k.t("build_list")).primaryAction() }
        }
        ForEach(slots.indices,id:\.self) { j in
            let key = "\(k.week)/\(k.day)/\(j)"
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(k.t(slots[j])).font(.caption.bold()).textCase(.uppercase).foregroundStyle(Ceramic.sage)
                    Spacer()
                    Button(k.w.meals[key] == nil ? "＋" : k.t("swap")) { k.picker = key; k.page = "picker" }
                }
                if let meal = k.w.meals[key], let r = k.w.all.first(where:{ $0.id == meal.recipe }) {
                    Button { k.draft = r; k.page = "recipe" } label: { Text(r.title).font(.title3.bold()) }
                    HStack {
                        ForEach([1,2,4,6],id:\.self) { n in
                            Button { k.w.meals[key]?.scale = n } label: { Text("\(n)×").chip(n == meal.scale) }
                        }
                        Spacer()
                        Button { k.w.meals[key] = nil } label: { Image(systemName:"trash") }
                    }
                }
            }.ceramic()
        }
        Button(k.lock("save_week")) { if k.gate(.save_week) { k.w.saveTemplate(k.week) } }.disabled(k.w.weekMeals(k.week).isEmpty)
        Button(k.lock("reuse_week")) { if k.gate(.reuse_week) { k.w.reuse(k.week) } }.disabled(store.pro && k.w.template.isEmpty)
    }
}
struct Ledger: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    let rows: [Row]
    var body: some View {
        let inventory = k.w.available(in:k.week)
        let costs = rows.map { inventory.purchase($0,pro:store.pro).cost }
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
                VStack { Text("\(Int((fraction*100).rounded()))%").font(.title2.bold()); Text(k.t("covered")).font(.caption2).multilineTextAlignment(.center) }.padding(14)
            }.frame(width:110,height:110)
            VStack(alignment:.leading,spacing:7) {
                Text(k.t("known")).font(.caption)
                Text(money(total)).font(.title2.bold())
                ProgressView(value:entered == nil ? 0 : min(1,Double(total)/Double(max(1,cap)))).tint(color)
                if case .incomplete(let count) = state {
                    Text(k.t("incomplete")+" · \(count) "+k.t("unpriced")).font(.caption.bold()).foregroundStyle(color)
                } else if !rows.isEmpty && entered != nil { Text(k.t(state == .overBudget ? "over" : "within")).font(.caption.bold()).foregroundStyle(color) }
                HStack { Text(k.t("budget")).font(.caption); TextField("0",text:$k.w.cap).keyboardType(.decimalPad) }
            }
        }.ceramic()
    }
}
struct RecipePicker: View {
    @EnvironmentObject var k: Kitchen
    var body: some View {
        Text(k.t("swap")).font(.title.bold())
        ForEach(k.w.suggestions) { r in
            Button { if let key = k.picker { k.w.meals[key] = Meal(recipe:r.id); k.page = ""; k.picker = nil } } label: { Text(r.title).ceramic() }
        }
    }
}
