//
//  WatchTimeShareSheet.swift
//  Cinechill_iOS
//

import Photos
import SwiftUI
import UniformTypeIdentifiers

/// « Partager mon temps » : choisir un sticker et sa couleur, puis le copier
/// ou l'enregistrer. L'aperçu est l'image exportée elle-même.
struct WatchTimeShareSheet: View {
    let watch: WatchTime

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var sticker = WatchSticker.crown
    @State private var ink = StickerInk.white
    @State private var image: UIImage?
    @State private var done: Done?
    @State private var showsDenied = false
    @State private var showsFailure = false

    private enum Done {
        case copied
        case saved
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            // Texte agrandi : tout défile, l'aperçu garde une taille lisible.
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 14) {
                        preview.frame(height: 300)
                        controls
                    }
                }
            } else {
                preview
                controls
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(Ink.ground)
        .onChange(of: sticker, initial: true) { render() }
        .onChange(of: ink) { render() }
        .task(id: done) {
            guard done != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Metrics.shift) { done = nil }
        }
        .alert(
            String(localized: "Autorise l'ajout de photos", bundle: .app),
            isPresented: $showsDenied
        ) {
            Button(String(localized: "Ouvrir les réglages", bundle: .app)) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        } message: {
            Text("Cinechill en a besoin pour enregistrer ton sticker.", bundle: .app)
        }
        .alert(
            String(localized: "L'image n'a pas pu être enregistrée.", bundle: .app),
            isPresented: $showsFailure
        ) {
            Button(String(localized: "OK", bundle: .app), role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            Text("Partager mon temps", bundle: .app)
                .planFont(17, weight: .semibold)
                .foregroundStyle(Ink.ink)
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .planFont(15, weight: .light)
                    .foregroundStyle(Ink.ink)
                    .frame(width: Metrics.control, height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.9))
            .accessibilityLabel(String(localized: "Fermer", bundle: .app))
            .padding(.trailing, -14)
        }
    }

    private var preview: some View {
        ZStack {
            Checkerboard()
            if let image {
                // Jamais agrandi au-delà de sa taille : un petit sticker reste petit.
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                    .padding(8)
                    .accessibilityLabel(
                        String(localized: "Aperçu du sticker : \(WatchDuration(minutes: watch.totalMinutes).compact) devant l'écran", bundle: .app)
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // L'encre noire ne se voit que sur un damier clair.
        .environment(\.checkerboardIsLight, ink == .black)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(WatchSticker.allCases) { choice in
                    chip(choice.name, isOn: sticker == choice) { sticker = choice }
                }
            }
            HStack(spacing: 8) {
                chip(String(localized: "Texte blanc", bundle: .app), isOn: ink == .white) { ink = .white }
                chip(String(localized: "Texte noir", bundle: .app), isOn: ink == .black) { ink = .black }
            }

            PlanButton(
                title: done == .copied
                    ? String(localized: "Sticker copié", bundle: .app)
                    : String(localized: "Copier le sticker", bundle: .app),
                action: copy
            )
            PlanSecondaryButton(
                title: done == .saved
                    ? String(localized: "Enregistré dans Photos", bundle: .app)
                    : String(localized: "Enregistrer dans Photos", bundle: .app)
            ) {
                Task { await save() }
            }

            Text("Colle-le sur ta photo dans ta story.", bundle: .app)
                .planFont(12)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .planFont(11.5, weight: isOn ? .semibold : .regular)
                .foregroundStyle(isOn ? Ink.ink : Ink.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: Metrics.control)
                .overlay {
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .strokeBorder(isOn ? Ink.ink : Ink.rule, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - L'image

    private func render() {
        done = nil
        let renderer = ImageRenderer(
            content: WatchStickerView(sticker: sticker, watch: watch, ink: ink)
        )
        // Trois points par point : net sur une story en 1080 de large.
        renderer.scale = 3
        // `isOpaque` reste faux : le PNG garde sa transparence.
        image = renderer.uiImage
    }

    private func copy() {
        guard let data = image?.pngData() else { return }
        UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
        withAnimation(Metrics.shift) { done = .copied }
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Sticker copié", bundle: .app))
    }

    private func save() async {
        guard let data = image?.pngData() else { return }
        do {
            guard try await StickerLibrary.add(data) else {
                showsDenied = true
                return
            }
            withAnimation(Metrics.shift) { done = .saved }
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Enregistré dans Photos", bundle: .app))
        } catch {
            showsFailure = true
        }
    }
}

/// Hors du main actor : Photos exécute son bloc de modification sur sa propre
/// file.
private nonisolated enum StickerLibrary {
    /// Ajoute le PNG tel quel, transparence comprise. `false` si l'accès est
    /// refusé.
    static func add(_ png: Data) async throws -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
        }
        return true
    }
}

private extension EnvironmentValues {
    @Entry var checkerboardIsLight = false
}

/// Le damier qui dit « pas de fond ».
private struct Checkerboard: View {
    @Environment(\.checkerboardIsLight) private var isLight

    var body: some View {
        let base = isLight ? Color(hex: 0xD3DAE5) : Color(hex: 0x1A2030)
        let square = isLight ? Color(hex: 0xC2CBDA) : Color(hex: 0x232A3C)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let side: CGFloat = 10
            for row in 0 ... Int(size.height / side) {
                for column in stride(from: row % 2, through: Int(size.width / side), by: 2) {
                    let cell = CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)
                    context.fill(Path(cell), with: .color(square))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
