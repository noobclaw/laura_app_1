import SwiftUI
struct PantryView: View {
    @EnvironmentObject var k: Kitchen
    @State private var input = ""
    var body: some View {
        Text(k.t("pantry")).font(.largeTitle.bold())
        HStack {
            TextField(k.t("ingredients"),text:$input)
            Button("＋") {
                let item = IngredientParser.parse(input,metric:k.w.metric)
                let id = item.name+"|"+item.dimension
                if k.w.lots[id] == nil { k.w.lots[id] = Lot(qty:item.amount?.description ?? "") }
                input = ""
            }.disabled(input.trim.isEmpty)
        }
        ForEach(k.w.lots.keys.sorted(),id:\.self) { key in
            DisclosureGroup {
                LotEditor(key:key)
                Button(k.t("remove_item"),role:.destructive) { k.w.lots[key] = nil }
            } label: {
                VStack(alignment:.leading) {
                    Text(key.replacingOccurrences(of:"|",with:" · ").capitalized).bold()
                    let lot = k.w.lots[key] ?? Lot()
                    Text(lot.qty+" "+k.t(lot.confirmed ? "confirmed" : "unconfirmed")).foregroundStyle(lot.confirmed ? Ceramic.sage : Ceramic.honey)
                    if lot.confirmedDate > 0 { Text(timestamp(lot.confirmedDate)).font(.caption) }
                }
            }.ceramic()
        }
    }
}
struct LotEditor: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    let key: String
    var lot: Lot { k.w.lots[key] ?? Lot() }
    func field(_ path: WritableKeyPath<Lot,String>) -> Binding<String> {
        Binding(get:{ lot[keyPath:path] },set:{ value in
            var x = lot; x[keyPath:path] = value
            if path == \Lot.qty && x.confirmed { x.confirmedDate = now() }
            k.w.lots[key] = x
        })
    }
    var body: some View {
        let dim = key.components(separatedBy:"|").last ?? ""
        TextField(k.t("qty")+" · "+dim,text:field(\.qty))
        Toggle(k.t(lot.confirmed ? "confirmed" : "unconfirmed"),isOn:Binding(get:{ lot.confirmed },set:{ flag in
            var x = lot; x.confirmed = flag; x.confirmedDate = flag ? now() : 0; k.w.lots[key] = x
        }))
        TextField(k.t("pack")+" · "+dim,text:field(\.size))
        TextField(k.t(!store.pro && lot.size.isEmpty ? "portion_price" : "price"),text:field(\.price)).keyboardType(.decimalPad)
        if store.pro {
            TextField(k.t("stores"),text:field(\.store))
            TextField(k.t("zones"),text:field(\.zone))
        }
        if let row = k.rows.first(where:{ $0.id == key }) {
            let available = k.w.deduct ? (k.w.available(in:k.week).lots[key] ?? lot) : lot
            let normalized = PantryBudgetEngine.normalized(available,dimension:dim,metric:k.w.metric)
            let p = PantryBudgetEngine.purchase(row.amount,lot:normalized,deduct:k.w.deduct && store.pro)
            if p.surplus > .zero {
                Button(k.lock("surplus")+" · "+p.surplus.display+" "+dim) {
                    guard k.gate(.deduct) else { return }
                    var x = lot
                    let base = !k.w.deduct && x.confirmed ? Rational.parse(normalized.qty) ?? .zero : .zero
                    x.qty = (base+p.surplus).description; x.confirmed = true; x.confirmedDate = now()
                    k.w.lots[key] = x
                    k.w.checked.insert("\(k.week)/"+row.signature)
                }.disabled(k.w.checked.contains("\(k.week)/"+row.signature))
            }
        }
    }
}
