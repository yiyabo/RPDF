//! Build XeLaTeX from typed data. Never accept TeX files or commands from IPC.
use regex::Regex;
use std::sync::LazyLock;
const TEMPLATE: &str = include_str!("../../../Resources/Translation.tex");
const ALLOWED:&str="
    sum prod int iint iiint oint infty partial forall exists log exp sin cos tan max min arg lim sup inf
    sqrt frac dfrac tfrac binom overline underline hat bar vec tilde dot ddot widehat widetilde
    text mathbf mathrm mathit mathsf mathcal mathbb mathop mathrm boldsymbol operatorname
    left right big Big bigg Bigg bigl bigr Bigl Bigr langle rangle lvert rvert lVert rVert vert Vert
    alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi
    pi rho varrho sigma tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma
    Upsilon Phi Psi Omega approx sim le ge leq geq ne neq equiv pm mp times div cdot cap cup in notin
    subset subseteq supset supseteq ldots cdots vdots ddots dots rightarrow leftarrow to mapsto
    propto circ perp mid parallel emptyset nabla top otimes oplus odot quad qquad displaystyle
    ";
fn math(s: &str) -> bool {
    if s.trim().is_empty() || s.len() > 1500 || !s.is_ascii() || s.contains("^^") {
        return false;
    }
    let mut depth = 0;
    let mut chars = s.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '\\' => {
                let mut name = String::new();
                while chars.peek().is_some_and(|c| c.is_ascii_alphabetic()) {
                    name.push(chars.next().unwrap());
                }
                if name.is_empty() {
                    if !chars.next().is_some_and(|x| ",;:! {}|%_".contains(x)) {
                        return false;
                    }
                } else if !ALLOWED.split_ascii_whitespace().any(|s| s == name) {
                    return false;
                }
            }
            '{' => {
                depth += 1;
                if depth > 24 {
                    return false;
                }
            }
            '}' => {
                depth -= 1;
                if depth < 0 {
                    return false;
                }
            }
            _ if c.is_ascii_alphanumeric() || " .+-*/(),:;=<>[]^_|'!?".contains(c) => (),
            _ => return false,
        }
    }
    depth == 0
}
pub fn escape(s: &str) -> String {
    let mut r = String::new();
    let mut run = 0;
    for c in s.chars() {
        if c.is_ascii() && !c.is_ascii_whitespace() {
            run += 1;
            if run > 23 || (run > 7 && "/-_?&.".contains(c)) {
                r.push_str("\\allowbreak{}");
                run = 0
            }
        } else {
            run = 0
        }
        let literal = match c {
            '\\' => "\\textbackslash{}",
            '{' => "\\{",
            '}' => "\\}",
            '%' => "\\%",
            '#' => "\\#",
            '$' => "\\$",
            '&' => "\\&",
            '^' => "\\textasciicircum{}",
            '_' => "\\_",
            '~' => "\\textasciitilde{}",
            '□' => "\\(\\square\\)",
            '■' => "\\(\\blacksquare\\)",
            '☒' => "\\(\\boxtimes\\)",
            '​' => "",
            '✓' => "\\(\\checkmark\\)",
            '✔' => "\\(\\checkmark\\)",
            '☑' => "\\(\\checkmark\\)",
            '☐' => "\\(\\square\\)",
            '≤' => "\\(\\leq\\)",
            '≥' => "\\(\\geq\\)",
            '≠' => "\\(\\ne\\)",
            '∞' => "\\(\\infty\\)",
            '→' => "\\(\\to\\)",
            '⋯' => "\\(\\cdots\\)",
            '∣' => "\\(\\vert\\)",
            '−' => "\\(-\\)",
            '±' => "\\(\\pm\\)",
            '≈' => "\\(\\approx\\)",
            'α' => "\\(\\alpha\\)",
            'β' => "\\(\\beta\\)",
            'γ' => "\\(\\gamma\\)",
            'δ' => "\\(\\delta\\)",
            'λ' => "\\(\\lambda\\)",
            'μ' => "\\(\\mu\\)",
            'θ' => "\\(\\theta\\)",
            'σ' => "\\(\\sigma\\)",
            'Δ' => "\\(\\Delta\\)",
            'π' => "\\(\\pi\\)",
            '′' => "\\(^{\\prime}\\)",
            '•' => "\\textbullet{}",
            ' ' => "\\,",
            ' ' => "~",
            '­' => "",
            ' ' => "\\,",
            _ if c.is_control() => " ",
            _ => {
                r.push(c);
                continue;
            }
        };
        r.push_str(literal)
    }
    r
}

pub fn prose(s: &str, allow_math: bool) -> String {
    static URL: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\\url\{([^{}]*)\}").unwrap());
    let original = URL.replace_all(s, "$1");
    if !allow_math {
        return escape(&original);
    }
    let value = original.replace(r"\(", "$").replace(r"\)", "$");
    if value.matches('$').count() % 2 == 1 {
        return escape(&original);
    }
    value
        .split('$')
        .enumerate()
        .map(|(i, part)| {
            if i % 2 == 0 {
                escape(part)
            } else if math(part) {
                format!(r"\({part}\)")
            } else {
                escape(&format!("${part}$"))
            }
        })
        .collect()
}
pub fn equation(input: &str) -> Option<String> {
    static TAG: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?:\\tag\{([0-9]{1,4}[a-z]?)\}|\s+\(([0-9]{1,4}[a-z]?)\))$").unwrap()
    });
    let s = input.trim().trim_matches('$').trim();
    let s = s
        .strip_prefix(r"\[")
        .and_then(|x| x.strip_suffix(r"\]"))
        .unwrap_or(s)
        .trim();
    let (expr, tag) = if let Some(c) = TAG.captures(s) {
        (
            &s[..c.get(0)?.start()],
            c.get(1).or_else(|| c.get(2))?.as_str(),
        )
    } else {
        (s, "")
    };
    math(expr).then(|| format!(r"\RFormula{{{expr}}}{{{tag}}}"))
}
pub fn preamble(language: &str) -> String {
    let fonts = match language {
        "日本語" => {
            r"\IfFontExistsTF{Noto Serif CJK JP}{\setCJKmainfont{Noto Serif CJK JP}\setCJKsansfont{Noto Sans CJK JP}}{\setCJKmainfont{Yu Mincho}\setCJKsansfont{Yu Gothic}}"
        }
        "한국어" => {
            r"\IfFontExistsTF{Noto Serif CJK KR}{\setCJKmainfont{Noto Serif CJK KR}\setCJKsansfont{Noto Sans CJK KR}}{\setCJKmainfont{Malgun Gothic}\setCJKsansfont{Malgun Gothic}}"
        }
        "繁體中文" => {
            r"\IfFontExistsTF{Noto Serif CJK TC}{\setCJKmainfont{Noto Serif CJK TC}\setCJKsansfont{Noto Sans CJK TC}}{\setCJKmainfont{Microsoft JhengHei}\setCJKsansfont{Microsoft JhengHei}}"
        }
        _ => {
            r"\setCJKmainfont{FandolSong-Regular.otf}[BoldFont=FandolSong-Bold.otf]
\setCJKsansfont{FandolHei-Regular.otf}[BoldFont=FandolHei-Bold.otf]"
        }
    };
    TEMPLATE
        .replace("@@FONTS@@", fonts)
        .replace("@@LANGUAGE@@", &escape(language))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn restricted_math_and_text() {
        assert_eq!(
            equation(r"\frac{a}{b} \tag{4}").unwrap(),
            r"\RFormula{\frac{a}{b} }{4}"
        );
        for s in [
            r"\input{note}",
            r"\catcode",
            r"\special{hello}",
            r"\def\foo{}",
            r"x^^41",
            r"x} {y",
            r"\text{\write18{bad}}",
        ] {
            assert!(equation(s).is_none())
        }
        let out = prose(r"Hello 10%_# $\input{file}$ and $\alpha_1$", true);
        assert!(!out.contains(r"\input"));
        assert!(out.contains(r"10\%\_\#"));
        assert!(out.contains(r"\(\alpha_1\)"));
        assert!(!preamble("简体中文").contains("@@"));
    }
}
