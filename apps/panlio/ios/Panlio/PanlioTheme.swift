import SwiftUI

enum Ceramic {
    static let linen = dynamic(0xFAF6F0,0x181512)
    static let card = dynamic(0xFFFFFF,0x24201B)
    static let line = dynamic(0xE8DFD3,0x3E372F)
    static let ink = dynamic(0x1F1B18,0xFAF6F0)
    static let trough = dynamic(0xF1E8DC,0x2A251F)
    static let buttonFill = Color(uiColor:rgb(0xBE421F))
    static let terra = Color(uiColor:rgb(0xD64E2A))
    static let sage = dynamic(0x2D6E4E,0x6BC492)
    static let honey = dynamic(0x945E00,0xF6C86D)
    static let ochre = Color(uiColor:rgb(0xD69422))
    static let muted = dynamic(0x7A7269,0xA39A90)
    static let accent = dynamic(0xAC391C,0xFF9979)
    static let bold = Font.custom("Inter-Bold",size:17,relativeTo:.headline)
    static func dot(_ r: Recipe) -> Color {
        if r.equipment.contains("oven") { return r.equipment.count > 1 ? terra : ochre }
        return r.category == "Breakfast" ? ochre : sage
    }
    static func rgb(_ x: Int) -> UIColor {
        UIColor(red:CGFloat(x >> 16)/255,green:CGFloat(x >> 8 & 255)/255,blue:CGFloat(x & 255)/255,alpha:1)
    }
    static func dynamic(_ day: Int,_ night: Int) -> Color {
        Color(uiColor:UIColor { rgb($0.userInterfaceStyle == .dark ? night : day) })
    }
}
extension View {
    func ceramic(_ selected: Bool = false, inset: CGFloat = 16) -> some View {
        self.frame(maxWidth:.infinity,alignment:.leading).padding(inset)
            .background(Ceramic.card,in:RoundedRectangle(cornerRadius:21))
            .overlay(RoundedRectangle(cornerRadius:21).stroke(selected ? Ceramic.terra : Ceramic.line,lineWidth:selected ? 2 : 1))
    }
    func primaryAction() -> some View {
        self.font(Ceramic.bold).foregroundStyle(.white).frame(maxWidth:.infinity).padding(14)
            .background(Ceramic.buttonFill,in:Capsule()).shadow(color:Color.black.opacity(0.08),radius:2,y:2)
    }
    func chip(_ on: Bool = false) -> some View {
        self.font(.subheadline.weight(.medium)).padding(.horizontal,12).padding(.vertical,9)
            .foregroundStyle(on ? Color.white : Ceramic.ink).background(on ? Ceramic.buttonFill : Ceramic.trough,in:Capsule())
            .frame(minHeight:44).contentShape(Rectangle())
    }
}
let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let names = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]
let tabs = ["plan","list","recipes","pantry"]
let symbols = ["calendar","basket","book","cabinet"]
let slots = ["breakfast","lunch","dinner"]
func money(_ cents: Int64) -> String {
    (Double(cents)/100).formatted(.currency(code:Locale.current.currency?.identifier ?? "USD"))
}
func now() -> Int64 { Int64(Date().timeIntervalSince1970) }
func timestamp(_ value: Int64) -> String {
    (value == 0 ? Date() : Date(timeIntervalSince1970:TimeInterval(value))).formatted(date:.abbreviated,time:.shortened)
}

extension View {
    func rowStyle() -> some View {
        buttonStyle(.plain).foregroundStyle(Ceramic.ink)
    }
    func badge(_ color: Color = Ceramic.sage) -> some View {
        font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal,9).padding(.vertical,6)
            .background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
    }
}

struct RoundIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName:symbol).font(.headline).foregroundStyle(Ceramic.ink)
            .frame(width:38,height:38).background(Ceramic.card,in:Circle())
            .overlay(Circle().stroke(Ceramic.line,lineWidth:1))
            .frame(width:44,height:44).contentShape(Rectangle())
    }
}
@MainActor func tactile(_ action: () -> Void) {
    UIImpactFeedbackGenerator(style:.light).impactOccurred()
    withAnimation(.snappy,action)
}
