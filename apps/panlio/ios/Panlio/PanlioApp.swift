import SwiftUI
import StoreKit

@MainActor final class Kitchen: ObservableObject {
    private let file = URL.documentsDirectory.appendingPathComponent("workspace.mealpack")
    @Published private var stored = Workspace()
    var w: Workspace {
        get { stored }
        set { _ = save(newValue) }
    }
    func save(_ value: Workspace) -> Bool {
        var next = value
        next.revision = max(stored.revision,value.revision)+1
        next.stamp = now()
        if preview { stored = next; return true }
        do {
            try next.snapshot().write(to:file,options:[.atomic,.completeFileProtection])
            stored = next
            return true
        } catch { errorKey = "failed"; return false }
    }
    @Published var tab = 0
    @Published var day = 0
    @Published var week = Workspace.monday
    @Published var page = ""
    @Published var errorKey: String?
    @Published var wall: String?
    @Published var pending: Workspace?
    @Published var picker: String?
    @Published var draft: Recipe?
    @Published var sharing: Export?
    @Published var review = false
    @Published var quota = Quota() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(quota),forKey:"quota") }
    }
    let store = SubscriptionStore()
    @Published var lotKey = ""
    @Published var newLot: Lot?
    @Published var feedback = ""
    var preview = false
    var exportPath: String?
    var readyPath: String?
    var pro: Bool { store.pro || preview }

    func close() {
        page = ""
        draft = nil
        picker = nil
        pending = nil
        newLot = nil
    }

    func servings(_ amount: Rational) -> String {
        t("serves").replacingOccurrences(of:"{n}",with:CulinaryUnitFormatter.number(amount))
    }
    func time(_ r: Recipe) -> String {
        t("minutes").replacingOccurrences(of:"{n}",with:String(r.prepMinutes+r.cookMinutes))
    }
    func ingredient(_ name: String) -> String {
        Catalog.shared.displayNames[w.language]?[name] ?? name.capitalized
    }
    func date(_ day: Int) -> Date {
        let utc = Date(timeIntervalSince1970:Double(week+day)*86400+43200)
        return utc.addingTimeInterval(-Double(TimeZone.current.secondsFromGMT(for:utc)))
    }
    func showLot(_ key: String, initial: Lot? = nil) {
        lotKey = key
        newLot = initial
        page = "stock"
    }

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        func argument(_ key: String) -> String? {
            let prefix = "-UITEST_" + key + "="
            return args.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        }
        if argument("PRELOAD_DEMO") == "1" || argument("SCREEN") != nil || argument("EXPORT_CARD") != nil || argument("LANG") != nil {
            preview = true
            stored.language = argument("LANG") ?? "en"
            exportPath = argument("EXPORT_CARD")
            readyPath = argument("READY")
            if argument("PRELOAD_DEMO") == "1" {
                stored = Workspace.screenshot(week:week,language:stored.language)
            }
            switch argument("SCREEN") {
            case "plan_demo": tab = 0
            case "grocery_list": tab = 1
            case "recipes": tab = 2
            case "pantry": tab = 3
            case "paywall": wall = "settings"
            case "settings": page = "settings"
            default: break
            }
            return
        }
        #endif
        if FileManager.default.fileExists(atPath:file.path) {
            do { stored = try Workspace.decode(Data(contentsOf:file)) }
            catch {
                errorKey = "failed"
                try? FileManager.default.copyItem(at:file,to:file.deletingLastPathComponent().appendingPathComponent("recovery-\(now()).mealpack"))
            }
        } else {
            stored.language = Bundle.main.preferredLocalizations.first ?? "en"
        }
        if let data = UserDefaults.standard.data(forKey:"quota"), let q = try? JSONDecoder().decode(Quota.self,from:data) { quota = q }
    }
    var rows: [Row] { w.rows(week) }
    func t(_ key: String) -> String {
        let b = Bundle.main.path(forResource:w.language,ofType:"lproj").flatMap { Bundle(path:$0) } ?? Bundle.main
        return b.localizedString(forKey:key,value:nil,table:nil)
    }
    func gate(_ action: Action, existing: Bool = false) -> Bool {
        if quota.permits(action,pro:pro,existing:existing) { return true }
        wall = action.rawValue
        return false
    }
    func lock(_ key: String) -> String { t(key) + (pro ? "" : " 🔒") }
    func record(_ action: Action, _ count: Int) {
        quota.committed(action,count:count,pro:store.pro)
        if count > 0 { milestone(false) }
    }
    private let launched = now()
    func milestone(_ list: Bool) {
        let d = UserDefaults.standard
        let key = list ? "lists" : "imports"
        if list {
            let fingerprint = "\(week)" + rows.map(\.signature).joined()
            if rows.isEmpty || d.string(forKey:"lastList") == fingerprint { return }
            d.set(fingerprint,forKey:"lastList")
        }
        d.set(d.integer(forKey:key)+1,forKey:key)
        guard d.integer(forKey:key) >= (list ? 2 : 1), now()-launched >= 300,
              now()-Int64(d.integer(forKey:"lastReview")) >= 2592000, wall == nil, errorKey == nil else { return }
        d.set(Int(now()),forKey:"lastReview")
        review = true
    }
    func export(_ data: Data, _ ext: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Panlio-\(w.revision)."+ext)
        do { try data.write(to:url,options:.atomic); sharing = Export(items:[url]) } catch { errorKey = "failed" }
    }
}
@main struct PanlioApp: App {
    @StateObject private var k = Kitchen()
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            Home().environmentObject(k).environmentObject(k.store)
                .environment(\.locale,Locale(identifier:k.w.language))
                .task {
                    #if DEBUG
                    if let path = k.exportPath {
                        let text = ShareCardRenderer.text(k.w,week:k.week,hidePrices:true,pro:true,localize:k.t)
                        try? ShareCardRenderer.png(text,title:k.t("grocery_list"),more:k.t("more")).write(to:URL(fileURLWithPath:path),options:.atomic)
                    }
                    if let path = k.readyPath {
                        let ready = Data(k.w.language.utf8)
                        try? ready.write(to:URL(fileURLWithPath:path),options:.atomic)
                    }
                    #endif
                    await k.store.start()
                }
                .onChange(of:phase) { _,value in if value == .active { Task { await k.store.refresh() } } }
        }
    }
}
struct Home: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @Environment(\.requestReview) var requestReview
    var body: some View {
        VStack(spacing:0) {
            header.padding(.horizontal,16)
            if k.review && k.wall == nil && k.errorKey == nil {
                HStack {
                    Text(k.t("review"))
                    Button(k.t("rate")) { k.review = false; requestReview() }
                    Button(k.t("cancel")) { k.review = false }
                }.ceramic().padding(.horizontal)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    switch k.tab {
                    case 1: GroceryListView()
                    case 2: RecipesView()
                    case 3: PantryView()
                    default: PlanView()
                    }
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively).id(k.tab)
            if k.tab == 0 && !k.w.weekMeals(k.week).isEmpty {
                BuildListButton().padding(.horizontal,16).padding(.vertical,8)
            }
            tabBar
        }
        .font(.custom("Inter-Medium",size:16,relativeTo:.body))
        .rowStyle().background(Ceramic.linen.ignoresSafeArea()).tint(Ceramic.accent)
        .sheet(isPresented:Binding(get:{ !k.page.isEmpty },set:{ if !$0 { k.close() } })) {
            KitchenSheet().presentActions(k,inside:true)
        }
        .presentActions(k,inside:false)
    }
    var tabBar: some View {
        HStack {
            ForEach(tabs.indices,id:\.self) { i in
                Button { tactile { k.tab = i } } label: {
                    VStack(spacing:4) {
                        Image(systemName:symbols[i]).symbolVariant(.fill).font(.title3)
                        Text(k.t(tabs[i])).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(i == k.tab ? Ceramic.terra : Ceramic.muted)
                    .frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
                }
            }
        }.padding(.vertical,6)
            .overlay(alignment:.top) { Rectangle().fill(Ceramic.line).frame(height:1) }
            .background(Ceramic.card.ignoresSafeArea(edges:.bottom))
    }
    var header: some View {
        HStack(spacing:6) {
            Text("Panlio").font(.system(size:31,weight:.bold,design:.serif)).tracking(-1).fixedSize()
            Menu {
                ForEach(k.w.weekOffsets,id:\.self) { offset in
                    let week = Workspace.monday+offset*7
                    Button(weekName(week)) {
                        if offset == 0 || k.gate(.next,existing:!k.w.weekMeals(week).isEmpty) { k.week = week; k.day = 0 }
                    }
                }
            } label: {
                Text(weekName(k.week)+" ⌄").lineLimit(1).minimumScaleFactor(0.8).chip().frame(minHeight:44)
            }
            Spacer(minLength:0)
            Button { k.page = "share" } label: { RoundIcon(symbol:"square.and.arrow.up") }.accessibilityLabel(k.t("share"))
            Button { k.page = "settings" } label: { RoundIcon(symbol:"gearshape.fill") }.accessibilityLabel(k.t("settings"))
        }
    }
    func weekName(_ week: Int) -> String {
        let i = (week-Workspace.monday)/7
        if i == 0 { return k.t("week") }
        let label = Date(timeIntervalSince1970:Double(week)*86400+43200).formatted(date:.abbreviated,time:.omitted)
        return (i == 1 ? k.t("next") : label) + (store.pro || !k.w.weekMeals(week).isEmpty ? "" : " 🔒")
    }
}

extension View {
    @MainActor func presentActions(_ k: Kitchen, inside: Bool) -> some View {
        let visible = inside == !k.page.isEmpty
        return self.sheet(isPresented:Binding(get:{ visible && k.wall != nil },set:{ if !$0 { k.wall = nil } })) {
            PaywallView()
        }.sheet(item:Binding(get:{ visible ? k.sharing : nil },set:{ k.sharing = $0 })) { ShareSheet(items:$0.items) }
        .alert(k.t(k.errorKey ?? "failed"),isPresented:Binding(get:{ visible && k.errorKey != nil },set:{ if !$0 { k.errorKey = nil } })) {
            Button(k.t("done")) { k.errorKey = nil }
        }
    }
}

enum NumericField: Hashable { case price, quantity, budget }

struct KitchenSheet: View {
    @EnvironmentObject var k: Kitchen
    @FocusState private var focused: NumericField?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    switch k.page {
                    case "settings": SettingsView()
                    case "share": ShareView()
                    case "picker": RecipePicker()
                    case "filters": Filters()
                    case "recipe": if let recipe = k.draft { CookMode(recipe:recipe) }
                    case "schedule": if let recipe = k.draft { Schedule(recipe:recipe) }
                    case "stock": LotEditor(key:k.lotKey,lot:k.newLot ?? k.w.lots[k.lotKey] ?? Lot(confirmed:true),focused:$focused)
                    case "add_item": ItemEditor(focused:$focused)
                    case "budget": BudgetEditor(cap:k.w.cap,focused:$focused)
                    default: ImportView()
                    }
                }.padding(16).id(k.page).rowStyle()
            }.scrollDismissesKeyboard(.interactively)
                .background(Ceramic.linen.ignoresSafeArea())
                .navigationTitle(k.t(k.page)).navigationBarTitleDisplayMode(.inline)
                .textFieldStyle(.roundedBorder)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button { k.close() } label: { RoundIcon(symbol:"xmark") }.accessibilityLabel(k.t("cancel"))
                    }
                    ToolbarItemGroup(placement:.keyboard) {
                        Spacer()
                        Button(k.t("done")) {
                            focused = nil
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                        }
                    }
                }
        }.presentationDragIndicator(.visible)
    }
}

#if DEBUG
extension Workspace {
    static func screenshot(week: Int, language: String) -> Workspace {
        var seed = Workspace(language:language)
        seed.demo(week)
        seed.cap = "60"
        seed.deduct = true
        seed.stamp = now()
        let name = Catalog.shared.displayNames[language]?["flour"] ?? "flour"
        let flour = CustomGroceryItem(week:week,name:name,qty:"750",unit:"g",aisle:"pantry_staples")
        seed.customItems = [flour]
        let sample = Lot(qty:"300 g",size:"1 kg",price:"3.49",confirmed:true,confirmedDate:now())
        seed.lots["flour|g"] = sample
        seed.lots[flour.row.id] = sample
        for (i,row) in seed.rows(week).enumerated() where row.custom == nil {
            let unpriced = ["olive oil","garlic"].contains(row.name)
            let price = unpriced ? "" : (row.aisle == "meat_seafood" ? "8.50" : "2.25")
            let stocked = !unpriced && row.aisle != "meat_seafood" && i % 4 != 0
            let stock = stocked ? row.amount?.description ?? "" : ""
            seed.lots[row.id] = Lot(qty:stock,price:price,confirmed:stocked,confirmedDate:stocked ? seed.stamp : 0)
        }
        return seed
    }
}
#endif
