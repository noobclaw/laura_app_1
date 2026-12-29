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
        do {
            try next.snapshot().write(to:file,options:[.atomic,.completeFileProtection])
            stored = next
            return true
        } catch { error = "failed"; return false }
    }
    @Published var tab = 0
    @Published var day = 0
    @Published var week = Workspace.monday
    @Published var page = ""
    @Published var error = ""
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
    init() {
        if FileManager.default.fileExists(atPath:file.path) {
            do { stored = try Workspace.decode(Data(contentsOf:file)) }
            catch {
                error = "failed"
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
        if quota.permits(action,pro:store.pro,existing:existing) { return true }
        wall = action.rawValue
        return false
    }
    func lock(_ key: String) -> String { t(key) + (store.pro ? "" : " 🔒") }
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
              now()-Int64(d.integer(forKey:"lastReview")) >= 2592000, wall == nil, error.isEmpty else { return }
        d.set(Int(now()),forKey:"lastReview")
        review = true
    }
    func export(_ data: Data, _ ext: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Panlio-\(w.revision)."+ext)
        do { try data.write(to:url,options:.atomic); sharing = Export(items:[url]) } catch { error = "failed" }
    }
}
@main struct PanlioApp: App {
    @StateObject private var k = Kitchen()
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            Home().environmentObject(k).environmentObject(k.store)
                .environment(\.locale,Locale(identifier:k.w.language))
                .task { await k.store.start() }
                .onChange(of:phase) { _,value in if value == .active { Task { await k.store.refresh() } } }
        }
    }
}
struct Home: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @Environment(\.requestReview) var requestReview
    var body: some View {
        VStack(spacing:10) {
            header.padding(.horizontal,18)
            if k.page.isEmpty {
                if k.review && k.wall == nil && k.error.isEmpty {
                    HStack {
                        Text(k.t("review"))
                        Button(k.t("rate")) { k.review = false; requestReview() }
                        Button(k.t("cancel")) { k.review = false }
                    }.ceramic().padding(.horizontal)
                }
                if k.tab == 1 { GroceryListView() }
                else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            switch k.tab {
                            case 2: RecipesView()
                            case 3: PantryView()
                            default: PlanView()
                            }
                        }.padding(16)
                    }.id(k.tab)
                }
                HStack {
                    ForEach(tabs.indices,id:\.self) { i in
                        Button { k.tab = i } label: {
                            VStack(spacing:5) {
                                Image(systemName:symbols[i]).font(.title3)
                                Text(k.t(tabs[i])).font(.caption.weight(.semibold))
                            }.foregroundStyle(i == k.tab ? Ceramic.terra : Ceramic.ink).frame(maxWidth:.infinity)
                        }
                    }
                }.padding(.vertical,10).background(Ceramic.card)
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:14) {
                        switch k.page {
                        case "settings": SettingsView()
                        case "share": ShareView()
                        case "picker": RecipePicker()
                        default: ImportView()
                        }
                    }.padding(16)
                }.id(k.page)
            }
        }.font(.custom("Inter-Medium",size:16,relativeTo:.body))
            .foregroundStyle(Ceramic.ink).background(Ceramic.linen.ignoresSafeArea()).tint(Ceramic.terra)
            .textFieldStyle(.roundedBorder)
            .sheet(isPresented:Binding(get:{ k.wall != nil },set:{ if !$0 { k.wall = nil } })) { PaywallView() }
            .sheet(item:$k.sharing) { ShareSheet(items:$0.items) }
            .alert(k.t(k.error),isPresented:Binding(get:{ !k.error.isEmpty },set:{ if !$0 { k.error = "" } })) { Button("OK") { k.error = "" } }
    }
    var header: some View {
        HStack(spacing:12) {
            Text("Panlio").font(.system(size:31,weight:.bold,design:.serif)).tracking(-1)
            if k.page.isEmpty {
                Menu {
                    ForEach(k.w.weekOffsets,id:\.self) { offset in
                        let week = Workspace.monday+offset*7
                        Button(weekName(week)) {
                            if offset == 0 || k.gate(.next,existing:!k.w.weekMeals(week).isEmpty) { k.week = week; k.day = 0 }
                        }
                    }
                } label: { Text(weekName(k.week)+" ⌄").chip() }
                Spacer()
                Button { k.page = "share" } label: { Image(systemName:"square.and.arrow.up") }.accessibilityLabel(k.t("share"))
                Button { k.page = "settings" } label: { Image(systemName:"gearshape") }.accessibilityLabel(k.t("settings"))
            } else {
                Spacer()
                Button { k.page = ""; k.draft = nil; k.picker = nil; k.pending = nil } label: { Image(systemName:"xmark.circle.fill").font(.title2) }
            }
        }
    }
    func weekName(_ week: Int) -> String {
        let i = (week-Workspace.monday)/7
        if i == 0 { return k.t("week") }
        let label = Date(timeIntervalSince1970:Double(week)*86400+43200).formatted(date:.abbreviated,time:.omitted)
        return (i == 1 ? k.t("next") : label) + (store.pro || !k.w.weekMeals(week).isEmpty ? "" : " 🔒")
    }
}
