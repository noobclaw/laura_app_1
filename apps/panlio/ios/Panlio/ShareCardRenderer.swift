import SwiftUI
struct Export: Identifiable { let id = UUID(); let items: [Any] }
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context:Context) -> UIActivityViewController { UIActivityViewController(activityItems:items,applicationActivities:nil) }
    func updateUIViewController(_ uiViewController:UIActivityViewController,context:Context) {}
}
enum ShareCardRenderer {
    static func text(_ w: Workspace,week:Int,hidePrices:Bool,pro:Bool = false,localize:(String)->String = { $0 }) -> String {
        let sections = Dictionary(grouping:w.rows(week),by:\.aisle)
        let inventory = w.available(in:week)
        var lines = ["Panlio · r\(w.revision) · "+timestamp(w.stamp)]
        if sections.isEmpty { lines.append(localize("empty_list")) }
        for aisle in Catalog.shared.aisles where sections[aisle] != nil {
            lines.append(localize(aisle).uppercased())
            for row in sections[aisle] ?? [] {
                let checked = w.checked.contains("\(week)/"+row.signature)
                let name = row.custom?.name ?? Catalog.shared.displayNames[w.language]?[row.name] ?? row.name
                var s = (checked ? "✓ " : "○ ")+name+" · "+row.formatted(w.language)
                if row.estimated { s += " · "+localize("estimated") }
                if !hidePrices { s += " · "+(inventory.purchase(row,pro:pro).cost.map(money) ?? localize("unpriced")) }
                lines.append(s)
            }
        }
        return lines.joined(separator:"\n")
    }
    static func png(_ text:String,title:String = "Panlio",more:String = "+{n}") -> Data {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:f).pngData { ctx in
            Ceramic.rgb(0xFAF6F0).setFill(); ctx.fill(CGRect(x:0,y:0,width:1080,height:1350))
            func line(_ s:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ size:CGFloat,_ color:Int,_ bold:Bool) {
                let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
                let font = UIFont(name:size > 55 ? "Georgia-Bold" : (bold ? "Inter-Bold" : "Inter-Medium"),size:size)
                    ?? UIFont.systemFont(ofSize:size,weight:bold ? .bold : .medium)
                (s as NSString).draw(in:CGRect(x:x,y:y,width:width,height:size*1.45),withAttributes:[.font:font,.foregroundColor:Ceramic.rgb(color),.paragraphStyle:style])
            }
            let lines = text.components(separatedBy:"\n")
            line(title,64,45,950,66,0x1F1B18,true)
            line(String((lines.first ?? "").dropFirst("Panlio · ".count)),66,136,940,26,0x715F50,false)
            func item(_ s:String) -> Bool { s.hasPrefix("✓") || s.hasPrefix("○") }
            let body = Array(lines.dropFirst())
            var visible = Array(body.prefix(15))
            if visible.last.map({ !item($0) }) == true && body.count > 1 { visible.removeLast() }
            for (i,s) in visible.enumerated() {
                let y = CGFloat(195+i*63)
                let heading = !item(s)
                let accent = i.isMultiple(of:2) ? 0x2D6E4E : 0xAD3C1E
                Ceramic.rgb(heading ? accent : 0xFFFEFC).setFill()
                let bounds = CGRect(x:60,y:y,width:heading ? 670 : 960,height:54)
                UIBezierPath(roundedRect:bounds,cornerRadius:heading ? 27 : 16).fill()
                line(s,84,y+8,bounds.width-48,28,heading ? 0xFFFFFF : 0x211D19,heading)
            }
            let remaining = body.dropFirst(visible.count).filter(item).count
            if remaining > 0 { line(more.replacingOccurrences(of:"{n}",with:String(remaining)),74,1150,930,30,0xAD3C1E,true) }
            Ceramic.rgb(0xF1E8DC).setFill()
            UIBezierPath(roundedRect:CGRect(x:435,y:1235,width:210,height:70),cornerRadius:35).fill()
            line("Panlio",478,1246,155,38,0xAD3C1E,true)
        }
    }
}
struct ShareView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State private var hide = true
    var body: some View {
        let text = ShareCardRenderer.text(k.w,week:k.week,hidePrices:hide,pro:store.pro,localize:k.t)
        Toggle(k.t("hide_prices"),isOn:$hide)
        Button { k.export(ShareCardRenderer.png(text,title:k.t("grocery_list"),more:k.t("more")),"png") } label: { Text(k.t("share")+" · PNG").primaryAction() }
        Button(k.t("text_list")) { k.sharing = Export(items:[text]) }
        Text(text).ceramic()
    }
}
