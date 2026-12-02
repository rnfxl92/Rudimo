import SwiftUI

/// What the rudiment is, always shown under its notation, with how to play and practise it one tap away.
struct RudimentGuideCard: View {
    let guide: RudimentGuide
    var large = false
    /// One switch for every rudiment: someone working through the library reads each guide, someone
    /// who knows the rudiments keeps them folded.
    @AppStorage("rudimentGuideExpanded") private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(guide.summary)
                .font(large ? .body : .callout)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
                    section(String(localized: "연주 방법"), guide.technique)
                    section(String(localized: "연습 팁"), guide.practice)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            } label: {
                Text(verbatim: String(localized: "연주 방법") + " · " + String(localized: "연습 팁"))
                    .font(.subheadline.weight(.medium))
            }
        }
        .padding(large ? 24 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(large ? .body : .callout)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
