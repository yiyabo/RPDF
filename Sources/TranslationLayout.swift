import Foundation
import PDFKit

// Only a small mathematical vocabulary is executable. All document text,
// filenames and template commands originate in separate trust domains.
enum ReadingTeX {
    static let commands = Set("""
    sum prod int iint iiint oint infty partial forall exists log exp sin cos tan max min arg lim sup inf
    sqrt frac dfrac tfrac binom overline underline hat bar vec tilde dot ddot widehat widetilde
    text mathbf mathrm mathit mathsf mathcal mathbb mathop mathrm boldsymbol operatorname
    left right big Big bigg Bigg bigl bigr Bigl Bigr langle rangle lvert rvert lVert rVert vert Vert
    alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi
    pi rho varrho sigma tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma
    Upsilon Phi Psi Omega approx sim le ge leq geq ne neq equiv pm mp times div cdot cap cup in notin
    subset subseteq supset supseteq ldots cdots vdots ddots dots rightarrow leftarrow to mapsto
    propto circ perp mid parallel emptyset nabla top otimes oplus odot quad qquad displaystyle
    """.split(whereSeparator:\.isWhitespace).map(String.init))
    static func math(_ raw:String) -> String? {
        let s = raw.clean
        guard !s.isEmpty, s.count <= 1500, !s.contains("^^"), !s.contains("\\\\") else { return nil }
        var depth = 0, result = "", i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            i = s.index(after:i)
            if c == "\\" {
                let start = i
                while i < s.endIndex && s[i].isASCII && s[i].isLetter { i = s.index(after:i) }
                if i == start {
                    guard i < s.endIndex, ",;:! {}|%_".contains(s[i]) else { return nil }
                    i = s.index(after:i)
                } else if !commands.contains(String(s[start..<i])) { return nil }
                result += "\\" + s[start..<i]
            } else {
                guard c.isASCII && (c.isLetter || c.isNumber || " .+-*/(),:;=<>[]^_{}|'!?".contains(c)) else { return nil }
                if c == "{" { depth += 1 }
                if c == "}" { depth -= 1 }
                if depth < 0 || depth > 24 { return nil }
                result.append(c)
            }
        }
        return depth == 0 ? result : nil
    }

    static let literals:[Character:String] = [
        "\\":"\\textbackslash{}", "{":"\\{","}":"\\}","%":"\\%","#":"\\#","$":"\\$","&":"\\&",
        "^":"\\textasciicircum{}","_":"\\_","~":"\\textasciitilde{}","□":"\\(\\square\\)","■":"\\(\\blacksquare\\)","☒":"\\(\\boxtimes\\)","\u{200B}":"",
        "✓":"\\(\\checkmark\\)","✔":"\\(\\checkmark\\)","☑":"\\(\\checkmark\\)","☐":"\\(\\square\\)",
        "≤":"\\(\\leq\\)","≥":"\\(\\geq\\)","≠":"\\(\\ne\\)","∞":"\\(\\infty\\)","→":"\\(\\to\\)",
        "⋯":"\\(\\cdots\\)","∣":"\\(\\vert\\)","−":"\\(-\\)","±":"\\(\\pm\\)","≈":"\\(\\approx\\)",
        "α":"\\(\\alpha\\)","β":"\\(\\beta\\)","γ":"\\(\\gamma\\)","δ":"\\(\\delta\\)","λ":"\\(\\lambda\\)",
        "μ":"\\(\\mu\\)","θ":"\\(\\theta\\)","σ":"\\(\\sigma\\)","Δ":"\\(\\Delta\\)","π":"\\(\\pi\\)",
        "′":"\\(^{\\prime}\\)","•":"\\textbullet{}"," ":"\\,"," ":"~","­":"", " ":"\\,"
    ]
    static func escape(_ s:String) -> String {
        var result = "", run = 0
        for c in s {
            if c.isNewline || c == "\t" { result += " "; run = 0; continue }
            if c.unicodeScalars.contains(where:{ $0.value < 32 || $0.value == 127 }) { continue }
            if c.isASCII && !c.isWhitespace {
                run += 1
                if run > 23 || (run > 7 && "/-_?&.".contains(c)) {
                    result += "\\allowbreak{}"; run = 0
                }
            } else { run = 0 }
            result += literals[c] ?? String(c)
        }
        return result
    }
    static func prose(_ value:String, formulas:Bool) -> String {
        let s = value.replacingOccurrences(of:#"\\url\{([^{}]*)\}"#,with:"$1",options:.regularExpression)
        guard formulas else { return escape(s) }
        let marked = s.replacingOccurrences(of:"\\(",with:"$").replacingOccurrences(of:"\\)",with:"$")
        let pieces = marked.components(separatedBy:"$")
        if pieces.count % 2 == 0 { return escape(s) }
        return pieces.enumerated().map{ n,part in
            if n % 2 == 0 { return escape(part) }
            if let eq = math(part) { return "\\(" + eq + "\\)" }
            return escape("$"+part+"$")
        }.joined()
    }
    static func equation(_ text:String) -> String? {
        var expr = text.clean.trimmingCharacters(in:CharacterSet(charactersIn:"$")).clean
        if expr.hasPrefix("\\["),expr.hasSuffix("\\]") {expr = String(expr.dropFirst(2).dropLast(2)).clean}
        var number = ""
        if let r = expr.range(of:#"(\\tag\{[0-9]{1,4}[a-z]?\}|\s+\([0-9]{1,4}[a-z]?\))$"#,options:.regularExpression) {
            number = String(expr[r].filter{ $0.isNumber || $0.isLetter }).replacingOccurrences(of:"tag",with:"")
            expr.removeSubrange(r)
        }
        guard let equation = math(expr) else { return nil }
        return "\\RFormula{"+equation+"}{"+number+"}"
    }
    static func preamble(language:String) throws -> String {
        let title = escape(language)
        var cjk = #"""
        \setCJKmainfont{FandolSong-Regular.otf}[BoldFont=FandolSong-Bold.otf]
        \setCJKsansfont{FandolHei-Regular.otf}[BoldFont=FandolHei-Bold.otf]
        """#
        if language == "日本語" {
            cjk = "\\setCJKmainfont{Hiragino Mincho ProN}\n\\setCJKsansfont{Hiragino Sans}"
        } else if language == "한국어" {
            cjk = "\\setCJKmainfont{Apple SD Gothic Neo}\n\\setCJKsansfont{Apple SD Gothic Neo}"
        } else if language == "繁體中文" {
            cjk = "\\setCJKmainfont{Songti TC}\n\\setCJKsansfont{PingFang TC}"
        }
        guard let path = Bundle.main.url(forResource:"Translation", withExtension:"tex") else {
            throw AIError(tr("缺少排版模板，请重新安装 RPDF。","Missing translation template. Reinstall RPDF."))
        }
        return try String(contentsOf:path,encoding:.utf8)
            .replacingOccurrences(of:"@@FONTS@@", with:cjk)
            .replacingOccurrences(of:"@@LANGUAGE@@", with:title)
    }
}

// The image model can predict an overly tight sub-panel. For a top-of-page
// plate followed by a printed caption, use the actual PDF text baseline.
enum FigureLayout {
    static func anchoredPlate(_ page:PDFPage) -> CGRect? {
        let bounds = page.bounds(for:.cropBox)
        guard page.rotation == 0,bounds.height > 0,let s = page.string,
              let match = s.range(of:#"(?im)^[ \t]*(?:Extended Data )?(?:Fig(?:ure)?\.?|Table)\s*\d+\s*[\|:]"#,options:.regularExpression) else { return nil }
        let index = NSRange(match,in:s).location
        guard index < page.numberOfCharacters else { return nil }
        guard let line = page.selection(for:NSRange(match,in:s))?.bounds(for:page) else { return nil }
        guard line.width>0, line.minX < bounds.midX-0.2*bounds.width else { return nil }
        let previous = s[..<match.lowerBound].split(separator:"\n")
        let header = previous.first.map{ $0.localizedCaseInsensitiveContains("doi.org/") } ?? false
        // A dense preceding text column indicates a normal article page rather than a plate.
        let fullLines = previous.filter{ $0.count > 65 && $0.split(separator:" ").count > 8 }
        guard fullLines.count < 5 else { return nil }
        let bottom = (bounds.maxY-line.maxY)/bounds.height - 0.003
        let top:CGFloat = header ? 0.054 : 0.008
        guard bottom > top + 0.08, bottom < 0.95 else { return nil }
        return CGRect(x:0.046,y:top,width:0.908,height:bottom-top)
    }
    static func crop(page:PDFPage, region:CGRect, to dest:URL) throws {
        let image = try PageInput.render(page,longEdge:2800)
        let w=CGFloat(image.width),h=CGFloat(image.height)
        let r = CGRect(x:region.minX*w,y:region.minY*h,width:region.width*w,height:region.height*h)
        guard let piece = image.cropping(to:r.integral) else { throw AIError(tr("无法截取插图。","Could not extract a figure.")) }
        try PageInput.encode(piece,png:true).write(to:dest,options:.atomic)
    }
}
