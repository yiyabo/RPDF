import Foundation
import SwiftUI

let applicationName = Bundle.main.object(forInfoDictionaryKey:"CFBundleName") as? String ?? "RPDF"

enum InterfaceLanguage: String, CaseIterable, Identifiable {
    case system, chinese = "zh-Hans", english = "en"
    var id: String { rawValue }
    static let key = "interfaceLanguage"
    static var current: Self {
        Self(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .system
    }
    var code: String {
        if self != .system { return rawValue }
        return Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh-Hans" : "en"
    }
    static var isEnglish: Bool { current.code == "en" }
    var title: String {
        switch self {
        case .system: return tr("跟随系统")
        case .chinese: return "简体中文"
        case .english: return "English"
        }
    }
    private static let en: Bundle? = Bundle.main.url(forResource:"en",withExtension:"lproj").flatMap { Bundle(url:$0) }
    static func lookup(_ key:String) -> String {
        guard isEnglish, let en else { return key }
        return en.localizedString(forKey:key,value:key,table:"Interface")
    }
}

func tr(_ zh:String) -> String { InterfaceLanguage.lookup(zh) }
func tr(_ zh:String,_ en:String) -> String { InterfaceLanguage.isEnglish ? en : zh }
func pageLabel(_ n:Int) -> String { tr("第 \(n) 页","Page \(n)") }
func pageCountLabel(_ n:Int) -> String { tr("\(n) 页", n == 1 ? "1 page" : "\(n) pages") }
func noteCountLabel(_ n:Int) -> String { tr("\(n) 条标注", n == 1 ? "1 annotation" : "\(n) annotations") }

extension Vendor {
    var label:String { tr(rawValue) }
}
extension Scope {
    var label:String { tr(rawValue) }
}
extension SidePanel {
    var label:String { tr(rawValue) }
}

struct TranslateSymbol: View {
    var body: some View {
        if InterfaceLanguage.isEnglish {
            Image(systemName:"character.bubble").accessibilityLabel("Translate")
        } else { Text("译") }
    }
}

struct LanguageMenu: View {
    @ObservedObject var r: Reader
    var body: some View {
        Menu {
            ForEach(InterfaceLanguage.allCases) { language in
                Button { r.setLanguage(language) } label: {
                    if r.language == language { Label(language.title,systemImage:"checkmark") }
                    else { Text(language.title) }
                }
            }
        } label: {
            HStack(spacing:10) {
                Image(systemName:"globe").font(.system(size:15))
                Text(tr("语言")).fontWeight(.medium).fixedSize()
                Spacer()
                Text(r.language == .system ? tr("跟随系统") : r.language == .english ? "EN" : "中文")
                    .lineLimit(1).font(.system(size:11.5)).foregroundStyle(Color.muted)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:9,weight:.medium))
            }.padding(.horizontal,9).frame(maxWidth:.infinity,minHeight:34).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .foregroundStyle(Color.pine).padding(.horizontal,14).help("Language · 语言")
    }
}
