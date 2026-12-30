import SwiftUI

let staples = ["olive oil","kosher salt","garlic","flour","eggs","rice","butter","onion"]

struct PantryView: View {
    @EnvironmentObject var k: Kitchen
    @State private var input = ""
    var body: some View {
        Text(k.t("pantry")).font(.largeTitle.bold())
        HStack {
            TextField(k.t("ingredients"),text:$input).onSubmit { add(input) }
            Button { add(input) } label: { RoundIcon(symbol:"plus") }.disabled(input.trim.isEmpty)
        }
        let keys = k.w.lots.keys.filter { !(k.w.lots[$0]?.qty ?? "").isEmpty && !$0.hasPrefix("custom|") }
        if keys.isEmpty { Text(k.t("pantry_hint")).ceramic() }
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(staples,id:\.self) { name in
                    Button { add(name) } label: { Text("+ "+k.ingredient(name)).chip() }
                }
            }
        }
        if !k.feedback.isEmpty { Text(k.t(k.feedback)).badge() }
        let groups = Dictionary(grouping:keys) { key in Catalog.index[key.components(separatedBy:"|")[0]]?.aisle ?? "other" }
        ForEach(Catalog.shared.aisles,id:\.self) { aisle in
            if let ids = groups[aisle] {
                Text(k.t(aisle)).font(.title3.bold())
                VStack(alignment:.leading,spacing:10) {
                    ForEach(ids.sorted(),id:\.self) { id in
                        if let lot = k.w.lots[id] { stock(id,lot) }
                    }
                }.ceramic().rowStyle()
            }
        }
    }
    func add(_ raw: String) {
        guard !raw.trim.isEmpty else { return }
        let item = Catalog.stock(raw,metric:k.w.metric,language:k.w.language)
        let id = item.name+"|"+item.stockDimension
        var lot = k.w.lots[id] ?? Lot()
        if let amount = item.amount {
            let current = PantryBudgetEngine.quantity(lot.qty,dimension:item.dimension,metric:k.w.metric) ?? .zero
            lot.qty = (amount+current).description
        }
        lot.confirmed = true
        lot.confirmedDate = now()
        input = ""
        k.showLot(id,initial:lot)
    }
    func stock(_ id: String,_ lot: Lot) -> some View {
        let parts = id.components(separatedBy:"|")
        let dim = parts.last ?? "each"
        let qty = PantryBudgetEngine.quantity(lot.qty,dimension:dim,metric:k.w.metric)
        return Button { k.showLot(id) } label: {
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Text(k.ingredient(parts[0])).font(Ceramic.bold)
                    Spacer()
                    Text(qty.map { CulinaryUnitFormatter.format($0,dimension:dim,metric:k.w.metric,language:k.w.language) } ?? lot.qty)
                }
                Text(k.t(lot.confirmed ? "confirmed" : "unconfirmed") + (lot.confirmedDate > 0 ? " · "+timestamp(lot.confirmedDate) : ""))
                    .font(.caption).foregroundStyle(lot.confirmed ? Ceramic.sage : Ceramic.honey)
                if let row = k.rows.first(where:{ $0.id == id || (k.preview && id == "flour|g" && $0.custom != nil) }) {
                    Equation(row:row,lot:lot,deduct:k.pro && k.w.deduct)
                }
            }
        }.rowStyle()
    }
}

struct Equation: View {
    @EnvironmentObject var k: Kitchen
    let row: Row
    let lot: Lot
    let deduct: Bool
    var body: some View {
        let normalized = PantryBudgetEngine.normalized(lot,dimension:row.dimension,metric:k.w.metric)
        let p = PantryBudgetEngine.purchase(row.amount,lot:normalized,deduct:deduct)
        let stock = Rational.parse(normalized.qty) ?? .zero
        let onHand = format(stock)
        let packed = Rational.parse(normalized.size).map { "\(p.packs) × "+format($0)+" "+k.t("pack_short") }
        let buy = packed ?? p.net.map(format) ?? "—"
        let sign = deduct && lot.confirmed ? " − " : " · "
        let need = k.t("required")+" "+row.formatted(k.w.language)
        let pantry = k.t("pantry")+" "+onHand
        let purchase = k.t("need")+" "+buy
        Text(need+sign+pantry+" → "+purchase).badge()
    }
    func format(_ amount: Rational) -> String {
        CulinaryUnitFormatter.format(amount,dimension:row.dimension,units:Set(row.lines.map(\.unit)),metric:k.w.metric,language:k.w.language)
    }
}

struct LotEditor: View {
    @EnvironmentObject var k: Kitchen
    let key: String
    @State var lot: Lot
    var focused: FocusState<NumericField?>.Binding
    var body: some View {
        let dim = key.components(separatedBy:"|").last ?? ""
        let unit = Catalog.shared.unitNames[k.w.language]?[dim]?.components(separatedBy:"/").first ?? dim
        Text(k.ingredient(key.components(separatedBy:"|")[0])).font(.title2.bold())
        TextField(k.t("qty")+" · "+unit,text:$lot.qty)
        Toggle(k.t(lot.confirmed ? "confirmed" : "unconfirmed"),isOn:$lot.confirmed)
        TextField(k.t("pack")+" · "+unit,text:$lot.size)
        TextField(k.t(lot.size.trim.isEmpty ? "portion_price" : "price"),text:$lot.price).keyboardType(.decimalPad).focused(focused,equals:.price)
        if k.pro {
            TextField(k.t("stores"),text:$lot.store)
            TextField(k.t("zones"),text:$lot.zone)
        }
        let normalized = PantryBudgetEngine.normalized(lot,dimension:dim,metric:k.w.metric)
        let invalid = (!lot.qty.trim.isEmpty && normalized.qty.isEmpty) || normalized.size == "?" || normalized.size == "0"
        if invalid { Text(k.t("invalid_qty")).badge(Ceramic.honey) }
        if let row = k.rows.first(where:{ $0.id == key }) {
            Equation(row:row,lot:lot,deduct:k.w.deduct && k.pro)
            let p = PantryBudgetEngine.purchase(row.amount,lot:normalized,deduct:k.w.deduct && k.pro)
            if k.week == Workspace.monday && p.surplus > .zero && !invalid {
                Button(k.lock("surplus")) {
                    guard k.gate(.deduct) else { return }
                    let base = !k.w.deduct && lot.confirmed ? Rational.parse(normalized.qty) ?? .zero : .zero
                    lot.qty = (base+p.surplus).description
                    lot.confirmed = true
                    save(checked:"\(k.week)/"+row.signature)
                }.disabled(k.w.checked.contains("\(k.week)/"+row.signature))
            }
        }
        Button { save() } label: { Text(k.t("save")).primaryAction() }
            .disabled(invalid || (k.newLot != nil && lot.qty.trim.isEmpty))
        Button(k.t("remove_item"),role:.destructive) { k.w.lots[key] = nil; k.close() }
    }
    func save(checked: String? = nil) {
        var next = k.w
        lot.confirmedDate = lot.confirmed ? now() : 0
        next.lots[key] = lot
        if let checked { next.checked.insert(checked) }
        if k.save(next) { k.feedback = "updated"; k.close() }
    }
}
