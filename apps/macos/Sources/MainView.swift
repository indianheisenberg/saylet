import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", dictionary = "Dictionary", snippets = "Snippets", languages = "Languages", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .dictionary: return "character.book.closed"
        case .snippets: return "scissors"
        case .languages: return "globe"
        case .settings: return "gearshape"
        }
    }
}

struct MainView: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings
    @ObservedObject var updater: Updater
    @State var page = Page.home

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 200)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UnevenPanel().fill(Theme.panel))
                .overlay(UnevenPanel().stroke(Theme.line))
                .padding(.top, 38)
        }
        .background(Theme.window)
        .ignoresSafeArea()
        .font(Theme.font(14)).foregroundStyle(Theme.text)
        .frame(minWidth: 860, minHeight: 560)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .home: HomeView(dictation: dictation, settings: settings)
        case .dictionary: DictionaryView(settings: settings)
        case .snippets: SnippetsView(settings: settings)
        case .languages: LanguagesView(dictation: dictation, settings: settings)
        case .settings: SettingsView(dictation: dictation, settings: settings, updater: updater)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Mark(height: 20)
                Text("Saylet").font(Theme.font(20, .semibold))
            }
            .padding(.leading, 10).padding(.top, 52).padding(.bottom, 20)
            ForEach(Page.allCases.filter { $0 != .settings }) { row($0) }
            Spacer()
            if let update = updater.available { updateCard(update) }
            row(.settings)
        }
        .padding(.horizontal, 12).padding(.bottom, 14)
    }

    private func row(_ p: Page) -> some View {
        Button { page = p } label: {
            HStack(spacing: 10) {
                Image(systemName: p.icon).frame(width: 18)
                Text(p.rawValue).font(Theme.font(14, .medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 7).fill(page == p ? Theme.selected : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(page == p ? .isSelected : [])
    }

    private func updateCard(_ u: Update) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Update available").font(Theme.font(13, .semibold))
            Text("Version \(u.version)").font(Theme.font(12)).foregroundStyle(Theme.faint)
            UpdateProgress(updater: updater)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .card(Theme.raised)
        .padding(.bottom, 8)
    }
}

struct UpdateProgress: View {
    @ObservedObject var updater: Updater
    var body: some View {
        switch updater.state {
        case .installing(let p): ProgressView(value: min(1, p)).tint(Theme.amber)
        case .failed(let why):
            Text(why).font(Theme.font(12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            Button("Try again") { updater.install() }.buttonStyle(AmberButton())
        default: Button("Install") { updater.install() }.buttonStyle(AmberButton())
        }
    }
}

/// Rounded where it meets the sidebar and the title bar, flush with the window elsewhere.
private struct UnevenPanel: Shape {
    func path(in r: CGRect) -> Path {
        let c: CGFloat = 18
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: r.origin)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// A page with a title.
struct PageView<Content: View>: View {
    let title: String
    var subtitle = ""
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(Theme.font(24, .semibold)).accessibilityAddTraits(.isHeader)
                    if !subtitle.isEmpty { Text(subtitle).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true) }
                }
                content
            }
            .padding(32).frame(maxWidth: 980, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
}
