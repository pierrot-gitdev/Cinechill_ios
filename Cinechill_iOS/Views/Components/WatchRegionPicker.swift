//
//  WatchRegionPicker.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le pays des plateformes, au-dessus de la grille. Un tap ouvre la liste.
///
/// Il vit avec les plateformes, et pas dans un réglage à lui : c'est en
/// cherchant Netflix qu'on se demande lequel.
struct WatchRegionRow: View {
    @State private var region = WatchRegionStore.shared
    @State private var showsPicker = false

    var body: some View {
        Button {
            showsPicker = true
        } label: {
            HStack(spacing: 12) {
                Text("Pays", bundle: .app)
                    .planFont(15)
                    .foregroundStyle(Ink.ink)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Text(verbatim: SearchCountry.name(region.current))
                    .planFont(14)
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.down")
                    .planFont(9, weight: .semibold)
                    .foregroundStyle(Ink.ink3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 50)
            .overlay(alignment: .top) { PlanEdge() }
            .overlay(alignment: .bottom) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Pays", bundle: .app))
        .accessibilityValue(SearchCountry.name(region.current))
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $showsPicker) { WatchRegionSheet() }
    }
}

/// La liste des pays, celui de l'App Store en tête.
private struct WatchRegionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var region = WatchRegionStore.shared
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()

            VStack(spacing: 0) {
                PlanHeader(String(localized: "Ton pays", bundle: .app), leading: .close)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Les films disponibles changent d'un pays à l'autre, même sur Netflix. Choisis celui où tu regardes.", bundle: .app)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    HallSearchField(
                        placeholder: String(localized: "Chercher un pays", bundle: .app),
                        text: $query
                    )
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 16)
                .padding(.bottom, 6)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if isSearching {
                            let found = SearchCountry.matching(query, in: Array(WatchRegion.supported))
                            if found.isEmpty {
                                Text("Aucun pays à ce nom.", bundle: .app)
                                    .planFont(13.5)
                                    .foregroundStyle(Ink.ink2)
                                    .padding(.top, 18)
                            }
                            ForEach(found, id: \.self) { country($0) }
                        } else {
                            automatic
                            ForEach(SearchCountry.sorted(Array(WatchRegion.supported)), id: \.self) { country($0) }
                        }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .presentationDetents([.large])
    }

    private var automatic: some View {
        row(
            String(localized: "Automatique", bundle: .app),
            note: WatchRegion.hasStoreAnswer
                ? String(localized: "\(SearchCountry.name(WatchRegion.automatic)), d'après ton App Store", bundle: .app)
                : SearchCountry.name(WatchRegion.automatic),
            isOn: region.isAutomatic
        ) { choose(nil) }
    }

    private func country(_ code: String) -> some View {
        row(SearchCountry.name(code), isOn: !region.isAutomatic && region.current == code) { choose(code) }
    }

    private func choose(_ code: String?) {
        Haptics.impact(.light)
        region.select(code)
        dismiss()
    }

    private func row(
        _ title: String, note: String? = nil, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .planFont(15, weight: isOn ? .semibold : .regular)
                        .foregroundStyle(isOn ? Ink.paper : Ink.ink)
                    if let note {
                        Text(note)
                            .planFont(12.5)
                            .foregroundStyle(Ink.ink2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isOn {
                    Image(systemName: "checkmark")
                        .planFont(13, weight: .semibold)
                        .foregroundStyle(Ink.light)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 46)
            .overlay(alignment: .bottom) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
