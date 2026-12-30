import SwiftUI

struct GroceryListView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State private var mode = "aisles"
    var body: some View {
        let inventory = k.w.available(in:k.week)
        let aisles = mode == "aisles" || !k.pro
        let sections = Dictionary(grouping:k.rows) { row -> String in
            if aisles { return row.aisle }
            let lot = k.w.lots[row.id]
            let key = (mode == "stores" ? lot?.store : lot?.zone) ?? ""
            return key.isEmpty ? k.t("other") : key
        }
        HStack {
            Text(k.t("grocery_list")).font(.title.bold())
            Spacer()
            Button { k.page = "add_item" } label: {
                Label(k.t("add_item"),systemImage:"plus").foregroundStyle(Ceramic.accent).frame(minHeight:44)
            }
        }
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(["aisles","stores","zones"],id:\.self) { key in
                    Button {
                        if key == "aisles" || k.gate(key == "stores" ? .stores : .zones) { mode = key }
                    } label: { Text(key == "aisles" ? k.t(key) : k.lock(key)).chip(mode == key) }
                }
                Toggle(k.lock("pantry"),isOn:Binding(get:{ k.pro && k.w.deduct },set:{ value in
                    if k.gate(.deduct) { k.w.deduct = value }
                })).fixedSize().tint(Ceramic.sage)
            }
        }
        if sections.isEmpty { Text(k.t("empty_list")).ceramic() }
        let order = aisles ? Catalog.shared.aisles : sections.keys.sorted()
        LazyVStack(alignment:.leading,spacing:12) {
            ForEach(order,id:\.self) { section in
                if let rows = sections[section] {
                    Text(aisles ? k.t(section) : section).font(.title3.bold())
                    GrocerySection(rows:rows,inventory:inventory)
                }
            }
        }.rowStyle()
    }
}

struct GrocerySection: View {
    @EnvironmentObject var k: Kitchen
    let rows: [Row]
    let inventory: Workspace
    var body: some View {
        let groups = Dictionary(grouping:rows,by:\.name)
        VStack(alignment:.leading,spacing:10) {
            ForEach(groups.keys.sorted(),id:\.self) { name in
                let items = groups[name] ?? []
                if groups.keys.min() != name { Divider() }
                Text(items.first?.custom?.name ?? k.ingredient(name)).font(Ceramic.bold)
                ForEach(items) { row in
                    GroceryLine(row:row,inventory:inventory,split:items.count > 1)
                }
                if let density = Catalog.index[name]?.densityGramsPerUsCup,
                   k.w.estimates.contains(name) || Set(items.map(\.dimension)).isSuperset(of:["g","ml"]) {
                    Button {
                        var next = k.w
                        if !next.estimates.insert(name).inserted { next.estimates.remove(name) }
                        k.w = next
                    } label: {
                        Text(k.w.estimates.contains(name) ? k.t("estimated")+" · "+k.t("undo") :
                                k.t("estimate")+" · \(density) g / "+k.t("us_cup")).chip()
                    }
                }
            }
        }.ceramic()
    }
}

struct GroceryLine: View {
    @EnvironmentObject var k: Kitchen
    let row: Row
    let inventory: Workspace
    let split: Bool
    @State private var details = false
    var body: some View {
        let key = "\(k.week)/"+row.signature
        let checked = k.w.checked.contains(key)
        let p = inventory.purchase(row,pro:k.pro)
        HStack(spacing:6) {
            Button {
                tactile {
                    if checked { k.w.checked.remove(key) } else { k.w.checked.insert(key) }
                }
            } label: {
                Image(systemName:checked ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(Ceramic.sage).frame(width:44,height:44)
            }.accessibilityLabel(row.custom?.name ?? k.ingredient(row.name))
            Button { details.toggle() } label: {
                Text(row.formatted(k.w.language)+(row.custom == nil ? " ⌄" : "")).strikethrough(checked).frame(minHeight:44)
            }
            Spacer()
            if let item = row.custom {
                Text(p.cost.map(money) ?? k.t("unpriced")).badge(p.priced ? Ceramic.sage : Ceramic.honey)
                Button(role:.destructive) {
                    var next = k.w
                    next.customItems.removeAll { $0.id == item.id }
                    next.checked.remove(key)
                    next.lots[row.id] = nil
                    k.w = next
                } label: { Image(systemName:"trash").frame(width:44,height:44) }
            } else {
                Button { k.showLot(row.id) } label: {
                    Text(p.cost.map(money) ?? k.t("unpriced")).badge(p.priced ? Ceramic.sage : Ceramic.honey).frame(minHeight:44)
                }
            }
        }
        if row.estimated { Text(k.t("estimated")).badge(Ceramic.honey) }
        if details || split || Set(row.lines.map(\.pack)).count > 1 {
            ForEach(row.lines.indices,id:\.self) { i in
                let line = row.lines[i]
                if !line.source.isEmpty {
                    HStack {
                        Text(line.quantity(k.w.language)).font(.footnote)
                        Spacer()
                        let title = Catalog.starters.first { $0.title == line.source }?.title(in:k.w.language)
                        Text(title ?? line.source).badge(Ceramic.ink)
                    }
                }
            }
        }
        if let lot = inventory.lots[row.id], lot.confirmed && !lot.qty.isEmpty {
            Equation(row:row,lot:lot,deduct:k.pro && k.w.deduct)
        }
    }
}

struct ItemEditor: View {
    @EnvironmentObject var k: Kitchen
    var focused: FocusState<NumericField?>.Binding
    @State private var name = ""
    @State private var qty = "1"
    @State private var unit = "each"
    @State private var aisle = "other"
    @State private var price = ""
    var body: some View {
        TextField(k.t("title"),text:$name)
        TextField(k.t("quantity"),text:$qty).keyboardType(.decimalPad).focused(focused,equals:.quantity)
        Picker(k.t("units"),selection:$unit) {
            ForEach(["each","medium","g","kg","ml","l","cup","tbsp","tsp","lb","oz","can","bag","bunch","clove","slice","bottle","box"],id:\.self) { u in
                Text(CulinaryUnitFormatter.measure(Rational(1),u,k.w.language)).tag(u)
            }
        }
        Picker(k.t("aisles"),selection:$aisle) {
            ForEach(Catalog.shared.aisles,id:\.self) { Text(k.t($0)).tag($0) }
        }
        TextField(k.t("portion_price"),text:$price).keyboardType(.decimalPad).focused(focused,equals:.price)
        let item = CustomGroceryItem(week:k.week,name:name.trim,qty:qty.replacingOccurrences(of:",",with:"."),unit:unit,aisle:aisle,price:price)
        Button { k.w.customItems.append(item); k.close() } label: { Text(k.t("save")).primaryAction() }
            .disabled(!item.valid)
    }
}
