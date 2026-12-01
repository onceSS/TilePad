import Foundation

/// 中文转拼音 + 首字母分组 + 模糊搜索（基于系统 CFStringTransform，无第三方依赖）。
enum Pinyin {
    private static let cache = NSCache<NSString, NSString>()
    /// 把字符串转成小写拼音/拉丁字母，例如「微信」→ "wei xin"。
    static func string(_ s: String) -> String {
        if let cached = cache.object(forKey: s as NSString) { return cached as String }
        let m = NSMutableString(string: s)
        CFStringTransform(m, nil, kCFStringTransformToLatin, false)
        CFStringTransform(m, nil, kCFStringTransformStripDiacritics, false)
        let result = (m as String).lowercased()
        cache.setObject(result as NSString, forKey: s as NSString)
        return result
    }

    /// 取首字母（A–Z）；非字母（含纯数字/符号/无法转拼音的）归入 "#"。
    static func firstLetter(_ s: String) -> String {
        let p = string(s)
        guard let c = p.first, c.isASCII, c.isLetter else { return "#" }
        return String(c).uppercased()
    }

    /// 模糊匹配：query 命中「名称 / 全拼 / 无空格全拼 / 拼音首字母 / 子序列」任一即匹配。
    static func fuzzyMatch(_ query: String, _ name: String) -> Bool {
        let q = query.lowercased().replacingOccurrences(of: " ", with: "")
        if q.isEmpty { return true }

        let n = name.lowercased()
        if n.contains(q) { return true }

        let py = string(name)                          // "yu que"
        if py.contains(q) { return true }

        let compact = py.replacingOccurrences(of: " ", with: "")   // "yuque"
        if compact.contains(q) { return true }

        let initials = py.split(separator: " ").compactMap { $0.first }.map(String.init).joined()  // "yq"
        if initials.contains(q) { return true }

        // 子序列模糊：例如 "yq" 命中 "yuque"，"wx" 命中 "weixin"
        if isSubsequence(q, of: compact) || isSubsequence(q, of: n) { return true }
        return false
    }

    private static func isSubsequence(_ q: String, of target: String) -> Bool {
        let qc = Array(q), tc = Array(target)
        var i = 0
        for c in tc {
            if i < qc.count && c == qc[i] { i += 1 }
            if i == qc.count { return true }
        }
        return i == qc.count
    }
}
