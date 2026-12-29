import SwiftUI
struct GroceryListView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State private var mode = "aisles"
    var body: some View {
        let rows = k.rows
        let inventory = k.w.available(in:k.week)
        let sections = Dictionary(grouping:rows) { row -> String in
            if !store.pro || mode == "aisles" { return k.t(row.aisle) }
            let lot = k.w.lots[row.id] ?? Lot()
            let key = mode == "stores" ? lot.store : lot.zone
            return key.isEmpty ? k.t("other") : key
        }
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(["aisles","stores","zones"],id:\.self) { key in
                    Button { if key == "aisles" || k.gate(key == "stores" ? .stores : .zones) { mode = key } } label: {
                        Text(key == "aisles" ? k.t(key) : k.lock(key)).chip(mode == key)
                    }
                }
            }.padding(.horizontal)
        }
        Toggle(k.lock("deduct"),isOn:Binding(get:{ store.pro && k.w.deduct },set:{ value in if k.gate(.deduct) { k.w.deduct = value } })).padding(.horizontal)
        if !store.pro {
            Text(k.t("preview_qty").replacingOccurrences(of:"{n}",with:String(rows.filter { inventory.covered($0) }.count))).font(.caption)
        }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                Ledger(rows:rows)
                ForEach(sections.keys.sorted(),id:\.self) { section in
                    Text(section).font(.title2.bold())
                    let groups = Dictionary(grouping:sections[section] ?? [],by:\.name)
                    ForEach(groups.keys.sorted(),id:\.self) { name in
                        VStack(alignment:.leading,spacing:9) {
                            Text(name.capitalized).font(.headline)
                            ForEach(groups[name] ?? []) { row in GroceryLine(row:row,inventory:inventory) }
                            if let density = Catalog.index[name]?.densityGramsPerUsCup,
                               k.w.estimates.contains(name) || Set(rows.filter { $0.name == name }.map(\.dimension)).isSuperset(of:["g","ml"]) {
                                Button {
                                    if !k.w.estimates.insert(name).inserted { k.w.estimates.remove(name) }
                                } label: {
                                    Text(k.w.estimates.contains(name) ? k.t("estimated")+" · "+k.t("undo") : k.t("estimate")+" · \(density) g / US cup").chip()
                                }
                            }
                        }.ceramic()
                    }
                }
            }.padding()
        }
    }
}
struct GroceryLine: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    let row: Row
    let inventory: Workspace
    @State private var details = false
    @State private var edit = false
    var body: some View {
        let key = "\(k.week)/"+row.signature
        let checked = k.w.checked.contains(key)
        let p = inventory.purchase(row,pro:store.pro)
        HStack {
            Button {
                if checked { k.w.checked.remove(key) } else { k.w.checked.insert(key) }
            } label: { Image(systemName:checked ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(Ceramic.sage) }
            Button { details.toggle() } label: {
                Text(row.label+" ⌄").strikethrough(checked)
            }
            Spacer()
            Button { edit.toggle() } label: {
                Text(p.cost.map(money) ?? k.t("unpriced")).font(.caption.bold()).padding(8).background(Ceramic.honey.opacity(0.17),in:Capsule())
            }
        }
        if row.estimated { Text(k.t("estimated")).foregroundStyle(Ceramic.honey) }
        if let net = p.net, store.pro {
            let count = p.packs > 0 ? " · "+k.t("pack")+" × \(p.packs)" : ""
            Text(k.t("need")+" · "+net.display+" "+row.dimension+count).font(.caption)
        }
        if details {
            ForEach(row.lines.indices,id:\.self) { i in
                let line = row.lines[i]
                Text(line.source+" · "+line.raw).chip()
            }
        }
        if edit { LotEditor(key:row.id) }
    }
}
