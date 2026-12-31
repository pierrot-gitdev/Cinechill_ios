import Combine
import Foundation
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

@MainActor
final class UserProfileStore: ObservableObject {
    /// Le nom à afficher sur ce téléphone, avec un repli quand le compte n'en
    /// a pas.
    @Published private(set) var displayName: String = ""
    /// Le nom que la personne s'est donné, et rien d'autre. C'est le seul qui
    /// part sur le profil public : le repli de `displayName` publiait le début
    /// de l'adresse e-mail, ou « Utilisateur », et l'indexait dans la recherche.
    @Published private(set) var chosenName: String?
    @Published private(set) var googlePhotoURL: URL? = nil
    @Published private(set) var customPhotoData: Data? = nil
    /// La photo choisie, telle que le serveur la garde. Elle ne sert que
    /// lorsque ce téléphone n'a pas l'original : après une réinstallation, ou
    /// quand la photo a été choisie sur un autre appareil.
    @Published private(set) var publishedPhotoURL: URL? = nil

    /// La photo choisie d'abord, celle du compte Google à défaut.
    var avatarData: Data? { customPhotoData }
    var avatarURL: URL? { customPhotoData == nil ? publishedPhotoURL ?? googlePhotoURL : nil }
    /// Il y a une photo à retirer, ici ou sur le serveur.
    var hasChosenPhoto: Bool { customPhotoData != nil || publishedPhotoURL != nil }

    private var loadedUID: String?

    func refresh() {
        guard let user = Auth.auth().currentUser else {
            displayName = ""
            chosenName = nil
            googlePhotoURL = nil
            customPhotoData = nil
            publishedPhotoURL = nil
            loadedUID = nil
            return
        }
        if loadedUID != user.uid {
            publishedPhotoURL = nil
            loadedUID = user.uid
        }
        // Un nom vide n'est pas un nom : Apple le renvoie parfois tel quel, et
        // le profil s'ouvrait sur un titre blanc.
        chosenName = user.displayName.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        displayName = chosenName
            ?? user.email?.components(separatedBy: "@").first.flatMap { $0.isEmpty ? nil : $0 }
            ?? String(localized: "Utilisateur", bundle: .app)
        googlePhotoURL = user.photoURL
        customPhotoData = UserDefaults.standard.data(forKey: Self.photoKey(uid: user.uid))
        if customPhotoData == nil { Task { await loadPublishedPhoto(uid: user.uid) } }
    }

    /// Relit la photo gardée par le serveur. Hors ligne, on garde ce qu'on a.
    private func loadPublishedPhoto(uid: String) async {
        guard !UserDefaults.standard.bool(forKey: Self.removalKey(uid: uid)),
              let document = try? await Firestore.firestore()
                .collection("users").document(uid)
                .collection("preferences").document("avatar")
                .getDocument(),
              Auth.auth().currentUser?.uid == uid,
              !UserDefaults.standard.bool(forKey: Self.removalKey(uid: uid))
        else { return }
        publishedPhotoURL = PublicProfile.trustedAvatarURL(document.data()?["url"])
    }

    func updateDisplayName(_ name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let user = Auth.auth().currentUser else { return }
        let request = user.createProfileChangeRequest()
        request.displayName = trimmed
        try await request.commitChanges()
        displayName = trimmed
        chosenName = trimmed
    }

    func setCustomPhoto(_ data: Data) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        UserDefaults.standard.set(data, forKey: Self.photoKey(uid: uid))
        UserDefaults.standard.removeObject(forKey: Self.removalKey(uid: uid))
        customPhotoData = data
        Task { await publishAvatar(uid: uid) }
    }

    func removeCustomPhoto() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        UserDefaults.standard.removeObject(forKey: Self.photoKey(uid: uid))
        UserDefaults.standard.set(true, forKey: Self.removalKey(uid: uid))
        customPhotoData = nil
        publishedPhotoURL = nil
        Task { await publishAvatar(uid: uid) }
    }

    nonisolated static func photoKey(uid: String) -> String { "cinechill_avatar_\(uid)" }

    // MARK: - La photo publiée

    /// La photo ne vivait que sur ce téléphone : le profil public n'en avait
    /// aucune, et personne ne la voyait dans le Hall. Elle part désormais sur
    /// le profil public à chaque changement, et une fois au lancement pour
    /// les comptes qui en avaient déjà une. Sans photo choisie, le serveur
    /// publie celle du compte Google.
    private nonisolated static func publishedKey(uid: String) -> String { "avatar.published.v1.\(uid)" }
    /// La personne a retiré sa photo, et le serveur ne l'a pas encore su. Sans
    /// cette trace, un retrait fait hors ligne ne repartirait jamais.
    private nonisolated static func removalKey(uid: String) -> String { "avatar.removal.v1.\(uid)" }

    /// Une fois par compte : publie la photo d'avant cette version.
    func publishAvatarIfNeeded() async {
        guard let uid = Auth.auth().currentUser?.uid,
              !UserDefaults.standard.bool(forKey: Self.publishedKey(uid: uid)) else { return }
        await publishAvatar(uid: uid)
    }

    /// Envoie la photo choisie, ou son retrait s'il a été demandé. Un échec se
    /// retente au lancement suivant.
    ///
    /// Un téléphone sans photo ne dit rien de celle du compte : après une
    /// réinstallation, « aucune photo » effaçait celle que tout le monde
    /// voyait. Le serveur garde alors la sienne, et ne publie la photo Google
    /// que s'il n'en a pas.
    private func publishAvatar(uid: String) async {
        let key = Self.publishedKey(uid: uid)
        UserDefaults.standard.set(false, forKey: key)
        let isRemoval = UserDefaults.standard.bool(forKey: Self.removalKey(uid: uid))
        let photo = UserDefaults.standard.data(forKey: Self.photoKey(uid: uid))
        let jpeg = photo.flatMap { Self.avatarJPEG($0) }
        // Une photo illisible ne part pas : mieux vaut aucune photo publiée
        // qu'un refus du serveur à chaque lancement.
        if photo != nil, jpeg == nil { return }
        do {
            try await AvatarClient().publish(jpeg, keepsChosen: !isRemoval)
            if isRemoval { UserDefaults.standard.removeObject(forKey: Self.removalKey(uid: uid)) }
            guard Auth.auth().currentUser?.uid == uid else { return }
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Rien à dire à l'écran : la photo reste sur le téléphone, et
            // repartira au prochain lancement.
        }
    }

    /// 256 pixels au plus long : assez pour la plus grande pastille du Hall,
    /// une vingtaine de Ko.
    private static func avatarJPEG(_ data: Data) -> Data? {
        guard let image = UIImage(data: data),
              let resized = image.resized(toMaxDimension: 256) else { return nil }
        return resized.jpegData(compressionQuality: 0.75)
    }
}

/// L'appel qui publie la photo de profil.
nonisolated struct AvatarClient: Sendable {
    /// - Parameters:
    ///   - jpeg: la photo, ou `nil` s'il n'y en a pas sur ce téléphone.
    ///   - keepsChosen: sans photo, garde celle que le serveur a déjà. Faux
    ///     pour la retirer.
    func publish(_ jpeg: Data?, keepsChosen: Bool) async throws {
        guard let url = await APIEndpoints.setAvatar() else { throw URLError(.badURL) }
        guard let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var body: [String: Any] = ["image": jpeg?.base64EncodedString() ?? NSNull()]
        if jpeg == nil, keepsChosen { body["keepChosen"] = true }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }
}
