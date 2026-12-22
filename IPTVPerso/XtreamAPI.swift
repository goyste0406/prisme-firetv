import Foundation

// MARK: - Compte

struct XtreamAccount: Codable, Equatable {
    var server: String
    var username: String
    var password: String

    /// Adresse du serveur nettoyée (ajoute http:// si absent, retire le / final).
    var baseURL: String {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/player_api.php") { s = String(s.dropLast("/player_api.php".count)) }
        return s
    }
}

enum XtreamError: LocalizedError {
    case badURL, badStatus(Int), authFailed

    var errorDescription: String? {
        switch self {
        case .badURL: return "Adresse du serveur invalide."
        case .badStatus(let code): return "Le serveur a répondu avec le code \(code)."
        case .authFailed: return "Identifiants refusés par le serveur."
        }
    }
}

// MARK: - Décodage tolérant (les serveurs Xtream mélangent texte et nombres)

struct FlexString: Codable, Hashable {
    let value: String

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(d) }
        else if let b = try? c.decode(Bool.self) { value = b ? "1" : "0" }
        else { value = "" }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

// MARK: - Modèles

struct AuthResponse: Decodable {
    struct UserInfo: Decodable {
        let auth: FlexString?
        let status: String?
        let exp_date: FlexString?
    }
    let user_info: UserInfo?
}

// MARK: - API Xtream

struct XtreamAPI {
    let account: XtreamAccount

    private func apiURL(_ action: String?, _ params: [String: String] = [:]) -> URL? {
        guard var comps = URLComponents(string: account.baseURL + "/player_api.php") else { return nil }
        var items = [
            URLQueryItem(name: "username", value: account.username),
            URLQueryItem(name: "password", value: account.password)
        ]
        if let action { items.append(URLQueryItem(name: "action", value: action)) }
        for (k, v) in params { items.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = items
        // Un "+" dans le mot de passe serait lu comme un espace par le serveur
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return comps.url
    }

    private func get<T: Decodable>(_ type: T.Type, _ action: String?, _ params: [String: String] = [:]) async throws -> T {
        guard let url = apiURL(action, params) else { throw XtreamError.badURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw XtreamError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func authenticate() async throws {
        let response: AuthResponse
        do { response = try await get(AuthResponse.self, nil) }
        catch is DecodingError { throw XtreamError.authFailed }
        guard response.user_info?.auth?.value == "1" else { throw XtreamError.authFailed }
    }
}

extension String {
    /// Identifiant ou mot de passe placé dans une adresse de lecture (…/live/identifiant/motdepasse/123.ts) :
    /// un « / » y est codé aussi, sinon le serveur le lit comme un dossier et refuse la lecture.
    var xtreamPath: String { addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? self }
}
