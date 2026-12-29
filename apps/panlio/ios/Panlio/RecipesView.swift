import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Filters: View {
    @EnvironmentObject var k: Kitchen
    var body: some View {
        Text(k.t("equipment")).font(.headline)
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(appliances,id:\.self) { key in
                    Button {
                        if k.w.gear.contains(key) { k.w.gear.remove(key) } else { k.w.gear.insert(key) }
                    } label: { Text(k.t(key)).chip(k.w.gear.contains(key)) }
                }
            }
        }
        Text(k.t("exclude")).font(.headline)
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(allergenKeys,id:\.self) { key in
                    let selected = k.w.exclusions.contains(key)
                    Button {
                        var keys = k.w.exclusions
                        if selected { keys.remove(key) } else { keys.insert(key) }
                        k.w.exclude = keys.sorted().joined(separator:", ")
                    } label: { Text(k.t(key)).chip(selected) }
                }
            }
        }
        TextField(k.t("exclude")+" · CSV",text:$k.w.exclude).textInputAutocapitalization(.never)
        Toggle(k.t("strict_mode"),isOn:$k.w.strict)
    }
}
struct RecipesView: View {
    @EnvironmentObject var k: Kitchen
    @State private var query = ""
    var body: some View {
        TextField(k.t("search"),text:$query)
        Filters()
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
            ForEach([Action.web,.scan,.bulk,.paste,.manual],id:\.self) { action in
                Button { if k.gate(action) { k.page = action.rawValue } } label: {
                    Label(k.t(action.rawValue),systemImage:icon(action)).chip()
                }
            }
        }
        LazyVStack(alignment:.leading) {
            ForEach(k.w.suggestions.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }) { r in
                Button { k.draft = r; k.page = "recipe" } label: {
                    VStack(alignment:.leading,spacing:6) {
                        Text(r.title).font(.title3.bold())
                        let state = RecipeFilterEngine.tag(r,excluded:k.w.exclusions)
                        Text(k.t(state.rawValue)+" · \(r.prepMinutes+r.cookMinutes) min · \(r.servings) "+k.t("servings")).font(.caption).foregroundStyle(state == .unknown ? Ceramic.honey : Ceramic.sage)
                    }.ceramic()
                }.multilineTextAlignment(.leading)
            }
        }
    }
    func icon(_ a: Action) -> String {
        switch a {
        case .web: return "link"
        case .scan: return "text.viewfinder"
        case .bulk: return "folder"
        case .paste: return "doc.on.clipboard"
        default: return "plus"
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
                else { TextEditor(text:$source).frame(minHeight:240).ceramic() }
                Button { Task {
                    busy = true; defer { busy = false }
                    let origin = action
                    do {
                        let recipe: Recipe
                        if origin == .web { recipe = try await RecipeImporter.web(source) }
                        else { recipe = RecipeImporter.text(source) }
                        if !Task.isCancelled && k.page == origin.rawValue { k.draft = recipe }
                    } catch { if k.page == origin.rawValue { k.error = "fallback" } }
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
                Button(".paprikarecipes · JSON · TXT · .mealpack") { file = true }
                    .fileImporter(isPresented:$file,allowedContentTypes:[.data]) { selection in
                        Task {
                            busy = true; defer { busy = false }
                            do {
                                let url = try selection.get()
                                let data = try readDocument(url)
                                if url.pathExtension == "mealpack" {
                                    k.page = "settings"; k.pending = try Workspace.decode(data)
                                } else { batch = try await Task.detached { try RecipeImporter.batch(data) }.value }
                            } catch { k.error = "fallback" }
                        }
                    }
            default: RecipeForm(recipe:Recipe(),action:.manual,image:nil)
            }
        }
    }
    func scan(_ data: Data?) async {
        guard let data else { k.error = "fallback"; return }
        busy = true; defer { busy = false }
        do {
            image = data
            let recipe = try await RecipeImporter.recognize(data)
            if k.page == "scan" { k.draft = recipe }
        } catch { k.error = "fallback" }
    }
    func bulkPreview(_ b: Batch) -> some View {
        let p = b.preview(existing:k.w.all,limit:store.pro ? Int.max : 10-k.quota.bulk)
        let summary = "\(b.total) · "+k.t("imported")+" \(p.imported.count) · "+k.t("skipped")+" \(p.skipped) · "+k.t("failed")+" \(b.failed)"
        return VStack(alignment:.leading,spacing:12) {
            Text(k.t("preview")).font(.title.bold())
            Text(summary)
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
    let action: Action
    let image: Data?
    func lines(_ path: WritableKeyPath<Recipe,[String]>) -> Binding<String> {
        Binding(get:{ recipe[keyPath:path].joined(separator:"\n") },set:{ recipe[keyPath:path] = $0.components(separatedBy:"\n") })
    }
    var body: some View {
        let starter = Catalog.starters.contains { $0.id == recipe.id }
        if let image, let photo = UIImage(data:image) { Image(uiImage:photo).resizable().scaledToFit().frame(maxHeight:340) }
        if starter {
            Text(recipe.title).font(.title.bold())
            Text("\(recipe.servings) "+k.t("servings")+" · \(recipe.prepMinutes+recipe.cookMinutes) min")
            Text(recipe.ingredients.joined(separator:"\n")).ceramic()
            Text(recipe.directions.joined(separator:"\n\n")).ceramic()
            if let credit = recipe.adaptedFrom { Text(credit).font(.caption) }
        } else {
            TextField(k.t("title"),text:$recipe.title)
            Stepper(k.t("servings")+" \(recipe.servings)",value:$recipe.servings,in:1...10000)
            Text(k.t("ingredients")).bold()
            TextEditor(text:lines(\.ingredients)).frame(minHeight:140).ceramic()
            Text(k.t("directions")).bold()
            TextEditor(text:lines(\.directions)).frame(minHeight:160).ceramic()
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
            Button {
                guard recipe.valid, k.gate(action) else { return }
                recipe.ingredients.removeAll { $0.trim.isEmpty }
                recipe.directions.removeAll { $0.trim.isEmpty }
                if let index = k.w.recipes.firstIndex(where:{ $0.id == recipe.id }) { k.w.recipes[index] = recipe }
                else {
                    guard !k.w.all.contains(where:{ $0.title.trim.lowercased() == recipe.title.trim.lowercased() }) else { k.error = "skipped"; return }
                    var next = k.w
                    next.recipes.append(recipe)
                    guard k.save(next) else { return }
                    if action != .manual { k.record(action,1) }
                }
                k.draft = nil; k.page = ""
            } label: { Text(k.t("save")).primaryAction() }.disabled(!recipe.valid)
        }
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
