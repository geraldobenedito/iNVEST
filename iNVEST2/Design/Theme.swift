import SwiftUI
import InvestCore

enum Theme {
    static let background = Color(hex: 0xF4F7FC)
    static let ink = Color(hex: 0x101727)
    static let midnight = Color(hex: 0x040F47)
    static let blue = Color(hex: 0x075CDD)
    static let cyan = Color(hex: 0x00DDEE)
    static let ice = Color(hex: 0xE8F3FF)
    static let muted = Color(hex: 0x596780)
    static let border = Color(hex: 0xE2EAF5)
    static let amber = Color(hex: 0x955300)
    static let hero = LinearGradient(colors: [midnight, Color(hex: 0x063789), blue], startPoint: .topLeading, endPoint: .bottomTrailing)
    static func color(_ kind: AssetClass) -> Color {
        switch kind {
        case .fixedIncome: blue
        case .realEstate: Color(hex: 0x007F99)
        case .brazilStocks: Color(hex: 0x16336D)
        case .global: Color(hex: 0x6654CF)
        case .other: Color(hex: 0x64748B)
        }
    }
}

struct Screen<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) { content }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 28).frame(maxWidth: 760).frame(maxWidth: .infinity) }
            .background(Theme.background).toolbarBackground(Theme.background, for: .navigationBar)
            .foregroundStyle(Theme.ink)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(20).background(.white, in: RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.border.opacity(0.7), lineWidth: 1) }
    }
}

/// Secondary actions are visibly tappable, left aligned and wrap with larger text.
/// Apply only to an individual text action, never to a container.
struct ActionSurfaceStyle:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        let accent=configuration.role == .destructive ? Color.red:Theme.blue
        return configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.leading)
            .frame(maxWidth:.infinity,minHeight:24,alignment:.leading)
            .padding(.horizontal,14).padding(.vertical,12)
            .foregroundStyle(enabled ? accent:Theme.muted)
            .background(accent.opacity(configuration.isPressed ? 0.14:0.06),in:RoundedRectangle(cornerRadius:14))
            .overlay {RoundedRectangle(cornerRadius:14).strokeBorder(accent.opacity(enabled ? 0.20:0.08),lineWidth:1)}
            .contentShape(RoundedRectangle(cornerRadius:14)).opacity(enabled ? 1:0.55)
    }
}

struct PageHeading: View {
    var eyebrow: String
    var title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.uppercased()).font(.caption2.bold()).tracking(1.3).foregroundStyle(Theme.blue)
            Text(title).font(.system(.title, design: .default).weight(.bold)).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted) }
        }.accessibilityElement(children: .combine)
    }
}

struct SectionHeading: View {
    var title: String
    var caption: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.semibold))
            if let caption { Text(caption).font(.caption).foregroundStyle(Theme.muted) }
        }
    }
}

struct Tag: View {
    var text: String
    var color: Color = Theme.blue
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(color).background(color.opacity(0.09), in: Capsule())
    }
}

struct PrimaryButton: View {
    var title: String
    var icon: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 17)
        }.buttonStyle(BrandButtonStyle())
    }
}

private struct BrandButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.white)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 17))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
}

struct PositionRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var position: Position
    var hideValues = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: position.assetClass.icon).font(.title3).foregroundStyle(Theme.color(position.assetClass))
                .frame(width: 44, height: 44).background(Theme.color(position.assetClass).opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { identity; values }
            } else {
                identity
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) { values }
            }
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
    }
    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(position.symbol).font(.subheadline.bold()).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            Text(position.institution).font(.caption).foregroundStyle(Theme.muted).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            FamilyOwnerCaption(key:"position:"+position.id)
        }
    }
    @ViewBuilder private var values: some View {
        Text(hideValues ? "••••" : position.currentValue.map(FinancialFormat.money) ?? "Sem avaliação").font(.subheadline.weight(.semibold))
        Text(position.brokerage?.quantityIsReported == false ? "Quantidade não informada" : "\(FinancialFormat.number(position.quantity, digits: 6)) un.").font(.caption).foregroundStyle(Theme.muted)
    }
}

struct InsightCard: View {
    var insight: RadarInsight
    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: insight.icon).foregroundStyle(insight.priority == .attention ? Theme.amber : Theme.blue)
                    .font(.title3).frame(width: 30)
                VStack(alignment: .leading, spacing: 7) {
                    Text(insight.title).font(.subheadline.bold())
                    Text(insight.detail).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension View {
    func moneyPrivacy(_ hide: Bool) -> some View {
        privacySensitive()
            .opacity(hide ? 0 : 1)
            .accessibilityHidden(hide)
            .overlay(alignment: .leading) {
                if hide {
                    Text("••••").font(.headline).accessibilityHidden(true).allowsHitTesting(false)
                }
            }
    }
}

/// Fixed-size icon action: does not consume the width reserved for the heading.
struct CompactIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold))
            .frame(width:44,height:44)
            .background(.primary.opacity(configuration.isPressed ? 0.15:0.06),in:Circle())
            .overlay {Circle().strokeBorder(.primary.opacity(0.18))}
            .contentShape(Circle())
    }
}
