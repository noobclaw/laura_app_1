import Foundation

struct Rational: Equatable, Comparable, CustomStringConvertible {
    let n: Int64
    let d: Int64
    static let zero = Rational(0)
    var valid: Bool { d > 0 }
    init(_ numerator: Int64, _ denominator: Int64 = 1) {
        guard denominator > 0, numerator != Int64.min else { n = 0; d = 0; return }
        let factor = Self.gcd(abs(numerator), denominator)
        n = numerator / factor
        d = denominator / factor
    }
    private static func gcd(_ a: Int64, _ b: Int64) -> Int64 {
        b == 0 ? max(a,1) : gcd(b, a % b)
    }
    static func * (a: Self, b: Self) -> Self {
        let x = gcd(abs(a.n), b.d), y = gcd(abs(b.n), a.d)
        let (top,o) = (a.n/x).multipliedReportingOverflow(by: b.n/y)
        let (bottom,p) = (a.d/y).multipliedReportingOverflow(by: b.d/x)
        return Self(top, o || p ? 0 : bottom)
    }
    static func + (a: Self, b: Self) -> Self {
        let x = gcd(a.d,b.d)
        let (u,o) = a.n.multipliedReportingOverflow(by: b.d/x)
        let (v,p) = b.n.multipliedReportingOverflow(by: a.d/x)
        let (w,q) = u.addingReportingOverflow(v)
        let (den,r) = a.d.multipliedReportingOverflow(by: b.d/x)
        return Self(w, o || p || q || r ? 0 : den)
    }
    static func - (a: Self, b: Self) -> Self { a + Self(-b.n,b.d) }
    static func / (a: Self, b: Self) -> Self { a * Self(b.d,b.n) }
    static func < (a: Self, b: Self) -> Bool {
        let x = a.n.multipliedFullWidth(by:b.d), y = b.n.multipliedFullWidth(by:a.d)
        return (x.high,x.low) < (y.high,y.low)
    }
    var ceiling: Int64 { valid ? n/d + (n%d > 0 ? 1 : 0) : 0 }
    var value: Double { valid ? Double(n)/Double(d) : 0 }
    var description: String {
        guard valid else { return "?" }
        if d == 1 { return String(n) }
        return (n/d == 0 ? "" : "\(n/d) ") + "\(n%d)/\(d)"
    }
    var display: String {
        if d <= 16 { return description }
        return String(format:"%.1f",value).replacingOccurrences(of:".0$",with:"",options:.regularExpression)
    }
    static func parse(_ text: String) -> Rational? {
        let parts = expand(text).split(separator:" ")
        guard !parts.isEmpty, parts.count <= 2 else { return nil }
        var total = zero
        for part in parts {
            let dec = part.contains(".")
            let bits = part.split(separator:dec ? "." : "/",omittingEmptySubsequences:false)
            guard bits.count <= 2, let a = Int64(bits[0].isEmpty && dec ? "0" : String(bits[0])), a >= 0 else { return nil }
            if bits.count == 1 { total = total + Self(a) }
            else {
                guard let b = Int64(bits[1]), b >= 0, bits[1].count <= 9 else { return nil }
                total = total + (dec ? Self(a) + Self(b,Int64(pow(10.0, Double(bits[1].count)))) : Self(a,b))
            }
        }
        return total.valid ? total : nil
    }
    static func expand(_ s: String) -> String {
        s.map { ch in Catalog.shared.fractions[String(ch)].map { " " + $0 } ?? String(ch) }.joined().trim
    }
}
extension String {
    var trim: String { trimmingCharacters(in:.whitespacesAndNewlines) }
    func match(_ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]) else { return [] }
        return re.matches(in:self,range:NSRange(startIndex...,in:self)).map { result in
            (0..<result.numberOfRanges).map { i in Range(result.range(at:i),in:self).map { String(self[$0]) } ?? "" }
        }
    }
}
