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
        for aisle in sections.keys.sorted() {
            lines.append(localize(aisle).uppercased())
            for row in sections[aisle] ?? [] {
                let checked = w.checked.contains("\(week)/"+row.signature)
                var s = (checked ? "✓ " : "○ ")+row.name+" · "+row.label
                if row.estimated { s += " · "+localize("estimated") }
                if !hidePrices { s += " · "+(inventory.purchase(row,pro:pro).cost.map(money) ?? localize("unpriced")) }
                lines.append(s)
            }
        }
        return lines.joined(separator:"\n")
    }
    static func png(_ text:String) -> Data {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:f).pngData { ctx in
            Ceramic.rgb(0xFAF6F0).setFill(); ctx.fill(CGRect(x:0,y:0,width:1080,height:1350))
            func line(_ s:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ size:CGFloat,_ color:Int,_ bold:Bool) {
                let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
                let font = UIFont.systemFont(ofSize:size,weight:bold ? .bold : .medium)
                (s as NSString).draw(in:CGRect(x:x,y:y,width:width,height:size*1.45),withAttributes:[.font:font,.foregroundColor:Ceramic.rgb(color),.paragraphStyle:style])
            }
            let lines = text.components(separatedBy:"\n")
            line("Panlio",62,45,940,80,0xD64E2A,true)
            line(lines.first ?? "",64,153,950,28,0x1F1B18,false)
            let body = Array(lines.dropFirst())
            let cols = body.count > 32 ? 2 : 1
            let rows = max(1,(body.count+cols-1)/cols)
            let gap = min(60,1050/CGFloat(rows))
            for (i,s) in body.enumerated() {
                let heading = !(s.hasPrefix("✓") || s.hasPrefix("○"))
                line(s,64+CGFloat(i/rows)*480,221+CGFloat(i%rows)*gap,cols == 1 ? 945 : 460,min(cols == 1 ? 34 : 23,gap*0.7),heading ? 0x2D6E4E : 0x1F1B18,heading)
            }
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
        Button { k.export(ShareCardRenderer.png(text),"png") } label: { Text(k.t("share")+" · PNG").primaryAction() }
        Button(k.t("text_list")) { k.sharing = Export(items:[text]) }
        Text(text).ceramic()
    }
}
