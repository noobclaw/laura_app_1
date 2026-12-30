import Foundation
import Vision
import Compression

enum ImportFailure: Error { case unreadable, blocked }
struct Batch {
    var recipes = [Recipe]()
    var failed = 0
    func withCopies(existing: [Recipe], suffix: String) -> Batch {
        var used = Set(existing.map { $0.title.trim.lowercased() })
        let copies = recipes.map { entry -> Recipe in
            var result = entry
            var number = 1
            while !used.insert(result.title.trim.lowercased()).inserted {
                result.id = UUID().uuidString
                result.title = entry.title+" · "+suffix+" "+String(number)
                number += 1
            }
            return result
        }
        return Batch(recipes:copies,failed:failed)
    }
    var total: Int { recipes.count + failed }
    func preview(existing: [Recipe], limit: Int) -> (imported:[Recipe],skipped:Int,remaining:Int) {
        var known = Set(existing.map { $0.title.trim.lowercased() })
        let unique = recipes.filter { known.insert($0.title.trim.lowercased()).inserted }
        let accepted = Array(unique.prefix(max(0,limit)))
        return (accepted,recipes.count - accepted.count,unique.count - accepted.count)
    }
}
enum RecipeImporter {
    static func web(_ address: String) async throws -> Recipe {
        guard let url = URL(string:address.trim), ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { throw ImportFailure.blocked }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url,timeoutInterval:8)
        request.setValue("Panlio/1.0 (iOS recipe importer)",forHTTPHeaderField:"User-Agent")
        request.setValue("text/html",forHTTPHeaderField:"Accept")
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count < 8000000 else { throw ImportFailure.blocked }
        return try html(String(decoding:data,as:UTF8.self))
    }
    // WHATWG named character references, shared with Android.
    static let entities: [String:String] = bundled("entities")
    static func clean(_ s: String) -> String {
        let plain = s.replacingOccurrences(of:"<[^>]+>",with:" ",options:.regularExpression)
        guard plain.contains("&") else { return plain.trim }
        let re = try! NSRegularExpression(pattern:#"&(#(?:[xX][0-9a-fA-F]+|\d+)|[a-zA-Z0-9]+);"#)
        var result = "", cursor = plain.startIndex
        for hit in re.matches(in:plain,range:NSRange(plain.startIndex...,in:plain)) {
            guard let span = Range(hit.range,in:plain), let key = Range(hit.range(at:1),in:plain) else { continue }
            result += plain[cursor..<span.lowerBound]
            let name = String(plain[key])
            let hex = name.lowercased().hasPrefix("#x")
            if name.hasPrefix("#"), let code = UInt32(name.dropFirst(hex ? 2 : 1),radix:hex ? 16 : 10),
               let scalar = UnicodeScalar(code) { result += String(scalar) }
            else { result += entities[name] ?? String(plain[span]) }
            cursor = span.upperBound
        }
        return (result + String(plain[cursor...])).replacingOccurrences(of:"\u{a0}",with:" ").trim
    }
    static func minutes(_ text: String?) -> Int {
        guard let text else { return 0 }
        if let m = text.match(#"PT(?:(\d{1,5})H)?(?:(\d{1,5})M)?"#).first {
            return (Int(m[1]) ?? 0)*60 + (Int(m[2]) ?? 0)
        }
        return Int(text.match(#"\d{1,5}"#).first?.first ?? "") ?? 0
    }

    static func scope(_ page: String) -> String? {
        guard let start = page.range(of:#"<[\w-]+\b[^>]*\bitemtype\s*=\s*["']https?://schema\.org/Recipe/?["'][^>]*>"#,options:[.regularExpression,.caseInsensitive]),
              let tag = String(page[start]).match(#"^<([\w-]+)"#).first?[1] else { return nil }
        let tokens = try! NSRegularExpression(pattern:"</?"+tag+"\\b[^>]*>",options:.caseInsensitive)
        var depth = 1
        for hit in tokens.matches(in:page,range:NSRange(start.upperBound...,in:page)) {
            guard let span = Range(hit.range,in:page) else { continue }
            depth += page[span].hasPrefix("</") ? -1 : 1
            if depth == 0 { return String(page[start.upperBound..<span.lowerBound]) }
        }
        return nil
    }
    static func strings(_ value: Any?) -> [String] {
        if let s = value as? String { return s.components(separatedBy:.newlines).map(clean).filter { !$0.isEmpty } }
        if let a = value as? [Any] { return a.flatMap(strings) }
        if let o = value as? [String:Any] { return strings(o["itemListElement"] ?? o["text"] ?? o["name"]) }
        return []
    }
    static func object(_ obj: Any, schema: Bool) -> Recipe? {
        if let array = obj as? [Any] {
            for entry in array { if let r = object(entry,schema:schema) { return r } }
        }
        guard let o = obj as? [String:Any] else { return nil }
        if let graph = o["@graph"], let r = object(graph,schema:true) { return r }
        if schema && !strings(o["@type"]).contains(where: { $0.lowercased().split(separator:"/").last == "recipe" }) { return nil }
        let title = strings(o["name"] ?? o["title"]).first ?? ""
        let yieldText = String(describing:o["recipeYield"] ?? o["servings"] ?? 1)
        let r = Recipe(title:title,prepMinutes:minutes(o["prepTime"] as? String),cookMinutes:minutes(o["cookTime"] as? String),
                       servings:max(1,Int(yieldText.match("[0-9]+").first?.first ?? "") ?? 1),
                       ingredients:strings(o["recipeIngredient"] ?? o["ingredients"]),
                       directions:strings(o["recipeInstructions"] ?? o["directions"]))
        return r.valid ? r : nil
    }
    static func html(_ s: String) throws -> Recipe {
        for m in s.match(#"<script\b[^>]*application/ld\+json[^>]*>(.*?)</script\s*>"#) {
            if let obj = try? JSONSerialization.jsonObject(with:Data(m[1].utf8)), let r = object(obj,schema:true) { return r }
        }
        if let body = scope(s) {
            func props(_ key: String) -> [String] {
                let prefix = #"<([\w-]+)\b([^>]*\bitemprop\s*=\s*["']"# + key + #"["'][^>]*)>"#
                let attrs = body.match(prefix).compactMap { $0[2].match(#"\b(?:content|datetime)=["']([^"']+)["']"#).first?[1] }
                if !attrs.isEmpty { return attrs.map(clean) }
                return body.match(prefix + #"(.*?)</\1\s*>"#).map { clean($0[3]) }
            }
            let count = props("recipeYield").first?.match("[0-9]+").first?.first ?? ""
            let r = Recipe(title:props("name").first ?? "",prepMinutes:minutes(props("prepTime").first),
                           cookMinutes:minutes(props("cookTime").first),servings:max(1,Int(count) ?? 1),
                           ingredients:props("recipeIngredient"),directions:props("recipeInstructions"))
            if r.valid { return r }
        }
        throw ImportFailure.unreadable
    }
    static func text(_ s: String, ocr: Bool = false) -> Recipe {
        var r = Recipe(unverified:ocr), section = 0
        for line in s.components(separatedBy:.newlines).map(\.trim) where !line.isEmpty {
            let key = line.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:": "))
            if ["ingredients","材料","食材","zutaten","ingrédients","ingredientes","ingredienti","재료"].contains(key) { section = 1 }
            else if ["directions","instructions","method","步骤","步驟","作り方","zubereitung","préparation","preparación","preparo","preparazione","조리법"].contains(key) { section = 2 }
            else if key.hasPrefix("servings") || key.hasPrefix("serves") { r.servings = max(1,Int(line.match("[0-9]+").first?.first ?? "") ?? 1) }
            else if key.hasPrefix("prep:") { r.prepMinutes = minutes(key) }
            else if key.hasPrefix("cook:") { r.cookMinutes = minutes(key) }
            else if section == 2 { r.directions.append(line) }
            else if section == 0 && r.title.isEmpty { r.title = line.replacingOccurrences(of:"^Title: *",with:"",options:[.caseInsensitive,.regularExpression]) }
            else { r.ingredients.append(line) }
        }
        return r
    }
    static func recognize(_ data: Data) async throws -> Recipe {
        try await Task.detached {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try VNImageRequestHandler(data:data,options:[:]).perform([request])
            let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
            guard !lines.isEmpty else { throw ImportFailure.unreadable }
            return text(lines.joined(separator:"\n"),ocr:true)
        }.value
    }
    static func batch(_ data: Data) throws -> Batch {
        if data.starts(with:[80,75]) { return try PaprikaArchive.read(data) }
        var result = Batch()
        if let obj = try? JSONSerialization.jsonObject(with:data) {
            let items = (obj as? [String:Any])?["recipes"] as? [Any] ?? (obj as? [Any] ?? [obj])
            for item in items {
                if let r = object(item,schema:false) { result.recipes.append(r) } else { result.failed += 1 }
            }
        } else {
            for part in String(decoding:data,as:UTF8.self).replacingOccurrences(of:"\r",with:"").components(separatedBy:"\n---\n") {
                let r = text(part)
                if r.valid { result.recipes.append(r) } else { result.failed += 1 }
            }
        }
        return result
    }
}

// ZIP central-directory sizes also handle archives written with data descriptors.
// Compression's ZLIB stream format is raw DEFLATE. Strip gzip framing and check both CRCs.
enum PaprikaArchive {
    private static func number(_ a: [UInt8], _ p: Int, _ n: Int = 2) throws -> Int {
        guard p >= 0, p+n <= a.count else { throw ImportFailure.unreadable }
        return (0..<n).reduce(0) { $0 | (Int(a[p+$1]) << (8*$1)) }
    }
    private static func checked(_ bytes: [UInt8], _ crc: Int) throws -> [UInt8] {
        var c = UInt32.max
        for b in bytes {
            c ^= UInt32(b)
            for _ in 0..<8 { c = (c >> 1) ^ (c & 1 == 1 ? 0xedb88320 : 0) }
        }
        guard Int(~c) == crc else { throw ImportFailure.unreadable }
        return bytes
    }
    private static func inflate(_ bytes: [UInt8], _ size: Int) throws -> [UInt8] {
        guard !bytes.isEmpty, (1...8388608).contains(size) else { throw ImportFailure.unreadable }
        var output = [UInt8](repeating:0,count:size+1)
        let n = compression_decode_buffer(&output,size+1,bytes,bytes.count,nil,COMPRESSION_ZLIB)
        guard n == size else { throw ImportFailure.unreadable }
        return Array(output.prefix(n))
    }
    private static func gunzip(_ a: [UInt8]) throws -> Data {
        guard a.count >= 18, a.starts(with:[31,139,8]) else { throw ImportFailure.unreadable }
        var p = 10
        if a[3] & 4 != 0 { let length = try number(a,p); p += 2+length }
        for flag in [UInt8(8),UInt8(16)] where a[3] & flag != 0 {
            while p < a.count && a[p] != 0 { p += 1 }
            p += 1
        }
        if a[3] & 2 != 0 { p += 2 }
        guard p < a.count-8 else { throw ImportFailure.unreadable }
        let out = try inflate(Array(a[p..<(a.count-8)]),number(a,a.count-4,4))
        return try Data(checked(out,number(a,a.count-8,4)))
    }
    static func read(_ data: Data) throws -> Batch {
        let a = [UInt8](data)
        guard a.count >= 22, let end = stride(from:a.count-22,through:max(0,a.count-65557),by:-1).first(where:{ (try? number(a,$0,4)) == 0x06054b50 }) else { throw ImportFailure.unreadable }
        var p = try number(a,end+16,4), result = Batch(), used = 0
        let count = try number(a,end+10)
        for _ in 0..<count {
            guard try number(a,p,4) == 0x02014b50 else { throw ImportFailure.unreadable }
            let len = try number(a,p+28), q = p+46
            let next = try q+len+number(a,p+30)+number(a,p+32)
            guard next <= a.count else { throw ImportFailure.unreadable }
            let name = String(decoding:a[q..<(q+len)],as:UTF8.self)
            defer { p = next }
            if !name.lowercased().hasSuffix(".paprikarecipe") || name.hasPrefix("__MACOSX/") { continue }
            do {
                let offset = try number(a,p+42,4), method = try number(a,p+10)
                let start = try offset+30+number(a,offset+26)+number(a,offset+28)
                let finish = try start+number(a,p+20,4)
                guard finish <= a.count, finish-start <= 8388608, method == 0 || method == 8 else { throw ImportFailure.unreadable }
                var chunk = Array(a[start..<finish])
                if method == 8 { chunk = try inflate(chunk,number(a,p+24,4)) }
                let json = try gunzip(checked(chunk,number(a,p+16,4)))
                used += json.count
                guard used <= 67108864, let r = try RecipeImporter.object(JSONSerialization.jsonObject(with:json),schema:false) else { throw ImportFailure.unreadable }
                result.recipes.append(r)
            } catch { result.failed += 1 }
        }
        return result
    }
}
