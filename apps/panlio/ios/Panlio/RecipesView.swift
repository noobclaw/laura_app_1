import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

extension Recipe {
    func matches(_ query: String, language: String) -> Bool {
        if query.isEmpty || title(in:language).localizedCaseInsensitiveContains(query) { return true }
        return ingredients.contains {
            $0.localizedCaseInsensitiveContains(query) || ingredient($0,language:language).localizedCaseInsensitiveContains(query)
        }
    }
    var categoryKey: String {
        ["Breakfast":"breakfast","Lunch":"lunch","Dinner":"dinner","Quick 20-Min":"quick","Budget Staples":"staples","Batch Prep":"batch"][category] ?? "recipe"
    }
}
struct Equipment: View {
    @EnvironmentObject var k: Kitchen
    var compact = false
    var body: some View {
        Text(k.t("equipment")).font(.caption.bold()).lineLimit(2)
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(compact ? ["stovetop","oven","one_pot"] : appliances,id:\.self) { key in
                    let owned = k.w.gear.contains(key)
                    Button {
                        if owned { k.w.gear.remove(key) } else { k.w.gear.insert(key) }
                    } label: { Text(k.t(key)+(owned ? " ✓" : "")).badge(owned ? Ceramic.sage : Ceramic.ink).frame(minHeight:44) }
                }
            }
        }
    }
}
struct Filters: View {
    @EnvironmentObject var k: Kitchen
    @State private var custom = ""
    @State private var selected = Set<String>()
    @State private var strict = false
    var body: some View {
        Equipment()
        Text(k.t("exclude")).font(.headline)
        LazyVGrid(columns:[GridItem(.adaptive(minimum:120))]) {
            ForEach(allergenKeys,id:\.self) { key in
                Button {
                    if !selected.insert(key).inserted { selected.remove(key) }
                } label: { Text(k.t(key)).chip(selected.contains(key)) }
            }
        }
        TextField(k.t("exclude"),text:$custom).textInputAutocapitalization(.never)
        Toggle(k.t("strict_mode"),isOn:$strict)
        Button {
            var next = k.w
            next.exclude = (selected.sorted()+[custom]).filter { !$0.isEmpty }.joined(separator:", ")
            next.strict = strict
            k.w = next
            k.close()
        } label: { Text(k.t("save")).primaryAction() }
        .onAppear {
            selected = k.w.exclusions.intersection(allergenKeys)
            custom = k.w.exclusions.subtracting(allergenKeys).sorted().map(k.ingredient).joined(separator:", ")
            strict = k.w.strict
        }
    }
}
struct RecipesView: View {
    @EnvironmentObject var k: Kitchen
    @State private var query = ""
    var body: some View {
        HStack {
            Text(k.t("recipes")).font(.title.bold())
            Spacer()
            Button { k.page = "manual" } label: {
                Label(k.t("manual"),systemImage:"plus").foregroundStyle(Ceramic.accent).frame(minHeight:44)
            }
        }
        HStack {
            Image(systemName:"magnifyingglass")
            TextField(k.t("search"),text:$query)
            Button { k.page = "filters" } label: { RoundIcon(symbol:"slider.horizontal.3") }.accessibilityLabel(k.t("filters"))
        }.padding(.leading,12).background(Ceramic.trough,in:RoundedRectangle(cornerRadius:16))
        Equipment(compact:true)
        if k.w.strict || !k.w.exclusions.isEmpty {
            let exclusions = k.w.exclusions.sorted().map { allergenKeys.contains($0) ? k.t($0) : k.ingredient($0) }
            Button { k.page = "filters" } label: {
                Text(k.t("exclude")+" · "+exclusions.joined(separator:", ")+(k.w.strict ? " · "+k.t("strict_mode") : "")).badge()
            }
        }
        Text(k.t("import_recipes")).font(Ceramic.bold)
        HStack(spacing:4) {
            ForEach([Action.web,.scan,.bulk,.paste],id:\.self) { action in
                Button { if k.gate(action) { k.page = action.rawValue } } label: {
                    VStack(spacing:6) {
                        Image(systemName:icon(action)).font(.title3).foregroundStyle(Ceramic.terra)
                        Text(k.t(action.rawValue)).font(.caption.bold()).multilineTextAlignment(.center)
                    }.frame(maxWidth:.infinity,minHeight:44)
                }
            }
        }.ceramic(inset:10).rowStyle()
        LazyVStack(spacing:10) {
            ForEach(k.w.suggestions.filter { $0.matches(query,language:k.w.language) }) { r in
                HStack {
                    Button { k.draft = r; k.page = "recipe" } label: { RecipeSummary(recipe:r) }
                    Spacer()
                    Button { k.draft = r; k.page = "schedule" } label: {
                        Image(systemName:"calendar.badge.plus").foregroundStyle(Ceramic.accent).frame(width:44,height:44)
                    }.accessibilityLabel(k.t("schedule"))
                }.ceramic(inset:10).rowStyle()
            }
        }
    }
    func icon(_ action: Action) -> String {
        switch action {
        case .web: return "globe"
        case .scan: return "text.viewfinder"
        case .bulk: return "archivebox.fill"
        default: return "doc.on.clipboard"
        }
    }
}
struct RecipeSummary: View {
    @EnvironmentObject var k: Kitchen
    let recipe: Recipe
    var body: some View {
        let gear = recipe.equipment.map(k.t).joined(separator:" + ")
        let meta = [k.t(recipe.categoryKey),gear,k.time(recipe),k.servings(Rational(Int64(recipe.servings)))]
        HStack {
            Capsule().fill(Ceramic.dot(recipe)).frame(width:5,height:44)
            VStack(alignment:.leading,spacing:4) {
                Text(meta.filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption)
                Text(recipe.title(in:k.w.language)).font(Ceramic.bold)
                if RecipeFilterEngine.tag(recipe,excluded:k.w.exclusions) == .unknown {
                    Text(k.t("unknown")).badge(Ceramic.honey)
                }
            }.multilineTextAlignment(.leading)
        }
    }
}
struct Schedule: View {
    @EnvironmentObject var k: Kitchen
    let recipe: Recipe
    @State private var slot = 2
    var body: some View {
        RecipeSummary(recipe:recipe)
        Picker(k.t("week"),selection:$k.day) {
            ForEach(0..<7,id:\.self) { i in Text(k.date(i),format:.dateTime.weekday(.wide)).tag(i) }
        }
        SlotPicker(slot:$slot)
        let key = "\(k.week)/\(k.day)/\(slot)"
        Button {
            k.w.meals[key] = Meal(recipe:recipe.id)
            k.tab = 0
            k.close()
        } label: { Text(k.t(k.w.meals[key] == nil ? "schedule" : "swap")).primaryAction() }
    }
}
struct CookMode: View {
    @EnvironmentObject var k: Kitchen
    let recipe: Recipe
    @State private var checked = Set<Int>()
    @State private var confirm = false
    var body: some View {
        RecipeSummary(recipe:recipe)
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                Text(k.time(recipe)).badge()
                Text(k.servings(Rational(Int64(recipe.servings)))).badge()
                ForEach(recipe.equipment,id:\.self) { Text(k.t($0)).badge() }
            }
        }
        Button { k.page = "schedule" } label: { Text(k.t("schedule")).primaryAction() }
        Text(k.t("ingredients")).font(.title2.bold())
        VStack(alignment:.leading) {
            ForEach(recipe.ingredients.indices,id:\.self) { i in
                Button {
                    tactile { if !checked.insert(i).inserted { checked.remove(i) } }
                } label: {
                    Label(recipe.ingredient(recipe.ingredients[i],language:k.w.language),systemImage:checked.contains(i) ? "checkmark.circle.fill" : "circle")
                        .strikethrough(checked.contains(i)).frame(minHeight:44)
                }
            }
        }.ceramic()
        Text(k.t("directions")).font(.title2.bold())
        ForEach(recipe.directions.indices,id:\.self) { i in
            HStack(alignment:.top) {
                Text(String(i+1)).badge(Ceramic.accent)
                Text(recipe.directions[i]).lineSpacing(4)
            }
        }
        Button(k.t("duplicate")) {
            var copy = recipe
            copy.id = UUID().uuidString
            copy.titles = nil
            copy.title = recipe.title(in:k.w.language) + " · "+k.t("copy_name")
            k.draft = copy
            k.page = "manual"
        }
        if k.w.recipes.contains(where:{ $0.id == recipe.id }) {
            Button(k.t("edit")) { k.page = "manual" }
            Button(k.t("delete_recipe"),role:.destructive) { confirm = true }
                .confirmationDialog(k.t("delete_recipe"),isPresented:$confirm,titleVisibility:.visible) {
                    Button(k.t("delete_recipe"),role:.destructive) { k.w.deleteRecipe(recipe.id); k.close() }
                }
        }
    }
}
struct ImportView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State private var source = ""
    @State private var result = ""
    @State private var photo: PhotosPickerItem?
    @State private var image: Data?
    @State private var camera = false
    @State private var file = false
    @State private var busy = false
    @State private var batch: Batch?
    var action: Action { Action(rawValue:k.page) ?? .manual }
    var body: some View {
        if let r = k.draft {
            if !source.isEmpty { DisclosureGroup(k.t("original")) { Text(source).textSelection(.enabled) } }
            RecipeForm(recipe:r,action:action,image:image)
        }
        else if let batch { bulkPreview(batch) }
        else if !result.isEmpty { Text(result).ceramic() }
        else {
            Text(k.t(action.rawValue)).font(.title.bold())
            if busy { ProgressView() }
            switch action {
            case .web,.paste:
                if action == .web { TextField("https://",text:$source).textInputAutocapitalization(.never).keyboardType(.URL) }
                else { TextEditor(text:$source).scrollContentBackground(.hidden).frame(minHeight:240).ceramic() }
                Button { Task {
                    busy = true; defer { busy = false }
                    let origin = action
                    do {
                        let recipe: Recipe
                        if origin == .web { recipe = try await RecipeImporter.web(source) }
                        else { recipe = RecipeImporter.text(source) }
                        if !Task.isCancelled && k.page == origin.rawValue { k.draft = recipe }
                    } catch { if k.page == origin.rawValue { k.errorKey = "fallback" } }
                } } label: { Text(k.t("preview")).primaryAction() }.disabled(busy || source.trim.isEmpty)
                if action == .web {
                    HStack {
                        Button(k.t("paste")) { k.page = "paste" }
                        Button(k.t("scan")) { if k.gate(.scan) { k.page = "scan" } }
                    }
                }
            case .scan:
                PhotosPicker(selection:$photo,matching:.images) { Label(k.t("photo"),systemImage:"photo").chip() }
                    .onChange(of:photo) { _,item in Task { await scan(try? await item?.loadTransferable(type:Data.self)) } }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(k.t("camera")) { camera = true }.sheet(isPresented:$camera) {
                        Camera { data in camera = false; if let data { Task { await scan(data) } } }
                    }
                }
            case .bulk:
                Button(k.t("archive_hint")) { file = true }
                    .fileImporter(isPresented:$file,allowedContentTypes:[.data]) { selection in
                        Task {
                            busy = true; defer { busy = false }
                            do {
                                let url = try selection.get()
                                let data = try readDocument(url)
                                if url.pathExtension == "mealpack" {
                                    k.page = "settings"; k.pending = try Workspace.decode(data)
                                } else { batch = try await Task.detached { try RecipeImporter.batch(data) }.value }
                            } catch { k.errorKey = "fallback" }
                        }
                    }
            default: RecipeForm(recipe:Recipe(),action:.manual,image:nil)
            }
        }
    }
    func scan(_ data: Data?) async {
        guard let data else { k.errorKey = "fallback"; return }
        busy = true; defer { busy = false }
        do {
            image = data
            let recipe = try await RecipeImporter.recognize(data)
            if k.page == "scan" { k.draft = recipe }
        } catch { k.errorKey = "fallback" }
    }
    func bulkPreview(_ b: Batch) -> some View {
        let p = b.preview(existing:k.w.all,limit:store.pro ? Int.max : 10-k.quota.bulk)
        let summary = "\(b.total) · "+k.t("imported")+" \(p.imported.count) · "+k.t("skipped")+" \(p.skipped) · "+k.t("failed")+" \(b.failed)"
        return VStack(alignment:.leading,spacing:12) {
            Text(k.t("preview")).font(.title.bold())
            Text(summary)
            if p.skipped > p.remaining {
                Text(k.t("duplicate_message")).badge(Ceramic.honey)
                Button(k.t("save_copy")) { batch = b.withCopies(existing:k.w.all,suffix:k.t("copy_name")) }
            }
            ForEach(Array(b.recipes.prefix(10))) { r in
                DisclosureGroup(r.title) { Text((r.ingredients+r.directions).joined(separator:"\n")) }.ceramic()
            }
            if p.remaining > 0 { Button("Panlio Pro · +\(p.remaining)") { k.wall = "bulk" } }
            Button(k.t("save")) {
                guard k.gate(.bulk) else { return }
                var next = k.w
                next.recipes.append(contentsOf:p.imported)
                guard k.save(next) else { return }
                k.record(.bulk,p.imported.count); result = summary; batch = nil
            }.disabled(p.imported.isEmpty)
        }
    }
}
struct RecipeForm: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State var recipe: Recipe
    @State private var duplicate = false
    let action: Action
    let image: Data?
    func lines(_ path: WritableKeyPath<Recipe,[String]>) -> Binding<String> {
        Binding(get:{ recipe[keyPath:path].joined(separator:"\n") },set:{ recipe[keyPath:path] = $0.components(separatedBy:"\n") })
    }
    var body: some View {
        if let image, let photo = UIImage(data:image) { Image(uiImage:photo).resizable().scaledToFit().frame(maxHeight:340) }
        Group {
            TextField(k.t("title"),text:$recipe.title)
            Stepper(k.t("servings")+" \(recipe.servings)",value:$recipe.servings,in:1...10000)
            Text(k.t("ingredients")).bold()
            TextEditor(text:lines(\.ingredients)).scrollContentBackground(.hidden).frame(minHeight:140).ceramic()
            Text(k.t("directions")).bold()
            TextEditor(text:lines(\.directions)).scrollContentBackground(.hidden).frame(minHeight:160).ceramic()
            ScrollView(.horizontal) {
                HStack {
                    ForEach(appliances,id:\.self) { item in
                        Button {
                            if recipe.equipment.contains(item) { recipe.equipment.removeAll { $0 == item } }
                            else { recipe.equipment.append(item) }
                        } label: { Text(k.t(item)).chip(recipe.equipment.contains(item)) }
                    }
                }
            }
            if recipe.unverified == true || action == .scan {
                Toggle(k.t("confirmed"),isOn:Binding(get:{ recipe.unverified != true },set:{ recipe.unverified = !$0 }))
            }
            Button { save(copy:false) } label: { Text(k.t("save")).primaryAction() }.disabled(!recipe.valid)
                .alert(k.t("duplicate_message"),isPresented:$duplicate) {
                    Button(k.t("save_copy")) { save(copy:true) }
                    Button(k.t("cancel"),role:.cancel) {}
                }
        }
    }
    func save(copy: Bool) {
        guard recipe.valid, k.gate(action) else { return }
        var next = k.w
        var value = recipe
        value.ingredients.removeAll { $0.trim.isEmpty }
        value.directions.removeAll { $0.trim.isEmpty }
        let titles = Set(next.all.filter { $0.id != value.id }.map { $0.title.trim.lowercased() })
        if copy {
            value.id = UUID().uuidString
            var suffix = 1
            repeat {
                value.title = recipe.title+" · "+k.t("copy_name")+" "+String(suffix)
                suffix += 1
            } while titles.contains(value.title.trim.lowercased())
        } else if titles.contains(value.title.trim.lowercased()) {
            duplicate = true
            return
        }
        if let i = next.recipes.firstIndex(where:{ $0.id == value.id }) { next.recipes[i] = value }
        else { next.recipes.append(value) }
        guard k.save(next) else { return }
        if action != .manual { k.record(action,1) }
        k.close()
    }
}
func readDocument(_ url: URL) throws -> Data {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    return try Data(contentsOf:url,options:.mappedIfSafe)
}
struct Camera: UIViewControllerRepresentable {
    let done: (Data?) -> Void
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void
        init(_ done: @escaping (Data?) -> Void) { self.done = done }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
        func imagePickerController(_ picker: UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]) {
            done((info[.originalImage] as? UIImage)?.jpegData(compressionQuality:0.9))
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController(); vc.sourceType = .camera; vc.delegate = context.coordinator; return vc
    }
    func updateUIViewController(_ uiViewController:UIImagePickerController,context:Context) {}
}
