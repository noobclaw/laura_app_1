import SwiftUI
import UniformTypeIdentifiers
import StoreKit

struct SettingsView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @Environment(\.requestReview) var requestReview
    @State private var open = false
    var body: some View {
        Button { k.wall = "settings" } label: {
            HStack {
                Image("panlio_brand").resizable().frame(width:62,height:62).clipShape(RoundedRectangle(cornerRadius:16))
                Text("Panlio Pro").font(.title2.bold())
                Spacer()
                Text(store.active.map { k.t($0.rawValue) } ?? "›")
            }.ceramic()
        }.rowStyle()
        HStack {
            Text(k.t("language")).bold()
            Spacer()
            Picker(k.t("language"),selection:$k.w.language) {
                ForEach(languages.indices,id:\.self) { i in Text(names[i]).tag(languages[i]) }
            }.pickerStyle(.menu)
        }.ceramic()
        LegalLinks().ceramic()
        Text(k.t("units")).font(.headline)
        Picker(k.t("units"),selection:$k.w.metric) {
            Text(k.t("us_cup")).tag(false)
            Text(k.t("metric")).tag(true)
        }.pickerStyle(.segmented)
        Button(k.t("filters")) { k.page = "filters" }
        if store.pro { Text(k.t("active")).font(.footnote) }
        StoreControls()
        Button(k.t("backup")) {
            do { k.export(try k.w.snapshot(),"mealpack") } catch { k.errorKey = "failed" }
        }
        Button(k.t("load_backup")) { open = true }
            .fileImporter(isPresented:$open,allowedContentTypes:[.data]) { selection in
                do { k.pending = try Workspace.decode(readDocument(selection.get())) }
                catch { k.errorKey = "failed" }
            }
        if let other = k.pending {
            VStack(alignment:.leading,spacing:12) {
                Text(k.t(k.w.conflict(other) ? "conflict" : "preview")).bold()
                Text("r\(k.w.revision) → r\(other.revision) · "+timestamp(other.stamp))
                Text(diff("recipes",k.w.recipes.count,other.recipes.count))
                Text(diff("plan",k.w.meals.count,other.meals.count))
                Text(diff("pantry",k.w.lots.count,other.lots.count))
                Text(diff("list",k.w.checked.count,other.checked.count))
                let changes = k.w.changes(to:other)
                ForEach(changes.indices,id:\.self) { i in Text(changes[i]).font(.caption) }
                Text(k.t("diff_hint")).font(.footnote)
                Button(k.t("replace"),role:.destructive) { k.w = other; k.pending = nil }
                Button(k.lock("merge")) { if k.gate(.merge) { k.w.merge(other); k.pending = nil } }
                Button(k.t("cancel")) { k.pending = nil }
            }.ceramic()
        }
        Button(k.t("rate")) {
            Task {
                let address = URL(string:"https://itunes.apple.com/lookup?bundleId=com.lauraco.panlio")!
                if let (data,_) = try? await URLSession.shared.data(from:address),
                   let response = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                   let id = (response["results"] as? [[String:Any]])?.first?["trackId"] as? Int,
                   let url = URL(string:"https://apps.apple.com/app/id\(id)?action=write-review") {
                    if !(await UIApplication.shared.open(url)) { requestReview() }
                } else { requestReview() }
            }
        }
    }
    func diff(_ key: String,_ a: Int,_ b: Int) -> String { k.t(key)+"  \(a) → \(b)" }
}
