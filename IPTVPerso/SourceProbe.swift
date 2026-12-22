import Foundation
import TVVLCKit

/// Contenu réel des sources, gardé d'une fois sur l'autre (cache : relu si l'Apple TV l'efface).
/// Clé : identifiant du film ou de la série chez le fournisseur ; jamais l'adresse, qui contient les identifiants.
enum SourceStore {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var map: [String: SourceFacts] = load()
    nonisolated(unsafe) private static var cats: [String: String] = [:]
    nonisolated(unsafe) private static var saving = false
    private static var file: URL? { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("sources-v1.json") }

    private static func load() -> [String: SourceFacts] {
        guard let f = file, let d = try? Data(contentsOf: f) else { return [:] }
        return (try? JSONDecoder().decode([String: SourceFacts].self, from: d)) ?? [:]
    }
    static func facts(_ id: String) -> SourceFacts? { lock.lock(); defer { lock.unlock() }; return map[id] }
    static func put(_ id: String, _ f: SourceFacts) {
        guard !id.isEmpty else { return }
        lock.lock()
        if map[id] == f { lock.unlock(); return }
        if map.count > 6000 { for k in map.keys.prefix(1500) { map[k] = nil } }
        map[id] = f
        let schedule = !saving; saving = true
        lock.unlock()
        guard schedule else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            lock.lock(); let m = map; saving = false; lock.unlock()
            if let f = file, let d = try? JSONEncoder().encode(m) { try? d.write(to: f, options: .atomic) }
        }
    }
    /// noms des catégories déjà lus (« pid:cid » → nom)
    static func category(_ m: MediaItem) -> String? { lock.lock(); defer { lock.unlock() }; return cats[m.kind.rawValue + m.pid + ":" + m.cid] }
    static func remember(_ kind: MediaKind, _ d: [String: String]) {
        lock.lock(); if cats.count > 20000 { cats.removeAll() }; for (k, v) in d { cats[kind.rawValue + k] = v }; lock.unlock()
    }

    static func read(_ m: MediaItem) -> SourceRead { .make(name: m.name, title: m.clean.title, category: category(m), facts: facts(m.id)) }
}

/// Vérifie les sources d'un titre l'une après l'autre : quelques centaines de Ko au début du fichier, une seule
/// connexion à la fois, et tout s'arrête dès qu'une lecture commence (beaucoup d'abonnements n'en permettent qu'une).
@MainActor
final class SourceProbe: ObservableObject {
    @Published private(set) var version = 0      // change à chaque source vérifiée
    @Published private(set) var left = 0
    private var task: Task<Void, Never>?
    /// sources illisibles pendant cette session : pas redemandées
    private static var failed = Set<String>()

    /// `url` : adresse de la source (pour une série : d'un de ses épisodes)
    func run(_ items: [MediaItem], delay: Double = 0, url: @escaping (MediaItem) async -> URL?) {
        guard UserDefaults.standard.object(forKey: "prisme.pref.probe") as? Bool ?? true else { return }
        let todo = items.filter { SourceStore.facts($0.id)?.tracks != true && !Self.failed.contains($0.id) }.prefix(12)
        stop()
        guard !todo.isEmpty else { return }
        left = todo.count
        task = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
            for m in todo {
                if Task.isCancelled || PlaybackActivity.playing { break }
                if let u = await url(m), !Task.isCancelled {
                    if let f = await Self.look(u) { SourceStore.put(m.id, f) } else if !Task.isCancelled { Self.failed.insert(m.id) }
                }
                if Task.isCancelled { break }
                self?.left -= 1; self?.version += 1
            }
            if !Task.isCancelled { self?.left = 0 }
        }
    }
    func stop() { task?.cancel(); task = nil; left = 0 }

    nonisolated static func look(_ url: URL) async -> SourceFacts? {
        await ContainerReader(fetch: { o, n in await bytes(url, o, n) }).facts()
    }
    private nonisolated static func bytes(_ url: URL, _ from: UInt64, _ count: Int) async -> Data? {
        if Task.isCancelled { return nil }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        r.setValue("bytes=\(from)-\(from + UInt64(count) - 1)", forHTTPHeaderField: "Range")
        r.setValue("VLC/3.0.20 LibVLC/3.0.20", forHTTPHeaderField: "User-Agent")     // le moteur de lecture de prisme
        guard let (stream, resp) = try? await URLSession.shared.bytes(for: r) else { return nil }
        defer { stream.task.cancel() }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 206 || (code == 200 && from == 0) else { return nil }
        var d = Data(); d.reserveCapacity(count)
        do { for try await b in stream { d.append(b); if d.count >= count { break } } } catch { return nil }
        return d
    }
}

extension SourceFacts {
    /// Ce que VLC a trouvé dans le fichier en cours de lecture.
    static func playing(_ p: VLCMediaPlayer) -> SourceFacts? {
        var f = SourceFacts()
        let audio = zip(p.audioTrackIndexes as? [NSNumber] ?? [], p.audioTrackNames as? [String] ?? []).filter { $0.0.int32Value >= 0 }.map(\.1)
        let subs = zip(p.videoSubTitlesIndexes as? [NSNumber] ?? [], p.videoSubTitlesNames as? [String] ?? []).filter { $0.0.int32Value >= 0 }.map(\.1)
        f.width = Int(p.videoSize.width); f.height = Int(p.videoSize.height)
        f.audio = audio.map { Track(name: $0) }; f.subs = subs.map { Track(name: $0) }
        f.tracks = !audio.isEmpty
        return f.width > 0 && f.tracks ? f : nil
    }
}
