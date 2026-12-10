//
//  VideoLinkSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// Ajouter un film depuis le lien d'une vidéo TikTok, collé dans l'app.
///
/// Le même parcours que le bouton Partager de TikTok, pour qui a copié le
/// lien plutôt que partagé la vidéo. TikTok seulement : voir `TikTokLink`. Une fois le lien collé,
/// c'est la feuille de l'extension (`ShareView`) qui prend la suite, à
/// l'identique : même lecture, mêmes propositions, même ajout.
///
/// Le bouton Coller est celui du système (`PasteButton`) : lire le
/// presse-papiers par son biais ne déclenche pas l'alerte d'autorisation
/// d'iOS, que la lecture directe afficherait à chaque ouverture.
struct VideoLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var fieldFocused: Bool

    @State private var link = "" {
        didSet { if link != oldValue { rejected = false } }
    }
    /// Un lien collé ou validé qui ne mène pas à TikTok. Le message n'apparaît
    /// qu'à ce moment-là, jamais pendant la frappe.
    @State private var rejected = false
    @State private var model: ShareModel?

    var body: some View {
        ZStack {
            Ink.ground.ignoresSafeArea()

            if let model {
                ShareView(model: model)
                    .transition(.opacity)
            } else {
                entry
                    .transition(.opacity)
            }
        }
        .animation(Metrics.shift, value: model == nil)
        .preferredColorScheme(.dark)
    }

    // MARK: - La saisie

    private var entry: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("Annuler", bundle: .app)
                        .planFont(14)
                        .foregroundStyle(Ink.ink2)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(.top, 6)

            Text("Ajouter depuis TikTok", bundle: .app)
                .planTitle()
                .foregroundStyle(Ink.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 10)

            Text("Colle le lien d'une vidéo TikTok. On cherche le film dont elle parle.", bundle: .app)
                .planFont(13)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            field
                .padding(.top, 22)

            if rejected {
                Text("Ce lien ne mène pas à TikTok.", bundle: .app)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .transition(.opacity)
            }

            PasteButton(payloadType: URL.self) { urls in
                guard let url = urls.first else { return }
                link = url.absoluteString
                submit()
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.roundedRectangle(radius: Metrics.radius))
            .tint(Ink.ground3)
            .padding(.top, 12)

            Spacer(minLength: 24)

            PlanButton(
                title: String(localized: "Chercher le film", bundle: .app),
                isEnabled: typedURL != nil
            ) {
                submit()
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, Metrics.margin)
        .animation(Metrics.shift, value: rejected)
    }

    private var field: some View {
        TextField(
            "",
            text: $link,
            prompt: Text("Lien de la vidéo", bundle: .app).foregroundStyle(Ink.ink3)
        )
        .planFont(15)
        .foregroundStyle(Ink.ink)
        .keyboardType(.URL)
        .textContentType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .focused($fieldFocused)
        .onSubmit { submit() }
        .padding(.horizontal, 12)
        .frame(minHeight: Metrics.control)
        .background(Ink.ground2, in: RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(fieldFocused ? Ink.ruleSet : Ink.rule, lineWidth: 1)
        }
    }

    /// Un lien web, éventuellement collé au milieu d'un texte (« Regarde ça
    /// https://vm.tiktok.com/… »). TikTok ou non, c'est `submit` qui le dit.
    private var typedURL: URL? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap(\.url)
            .first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }

    private func submit() {
        guard let typed = typedURL else { return }
        guard let url = TikTokLink.normalized(typed) else {
            rejected = true
            return
        }
        start(with: url)
    }

    private func start(with url: URL) {
        fieldFocused = false
        let model = ShareModel(pastedURL: url) { dismiss() }
        self.model = model
        model.start()
    }
}
