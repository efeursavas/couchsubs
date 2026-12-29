// SPDX-License-Identifier: AGPL-3.0-only
// VaderSubs: hazır dublaj sesleri. Paketteki satırlar önceden seslendirilir (karakterin sesiyle), canlı üretilen sesler
// de saklanır; aynı satır yeniden gelince ses beklemeden çalar.

import CouchSubsCore
import CryptoKit
import Foundation

enum SpeechCache {
    /// ~/Library/Application Support/CouchSubs/speech-cache
    static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CouchSubs/speech-cache", isDirectory: true)

    static func key(_ turkish: String) -> String {
        let text = turkish.trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(text.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// Paketten önceden hazırlanan ses: konuşan karakterin sesiyle, hangi ses seçili olursa olsun önce bu çalar.
    static func packFile(_ turkish: String) -> URL {
        root.appendingPathComponent("pack/\(key(turkish)).wav")
    }

    /// Paket Yapıcı'nın ElevenLabs ya da Azure ile hazırladığı ses: en önce bu çalar, "Baştan Seslendir" silmez.
    static func studioFile(_ turkish: String) -> URL {
        root.appendingPathComponent("studio/\(key(turkish)).wav")
    }

    /// Canlı üretilip saklanan ses (seçilen sese göre).
    static func voiceFile(_ turkish: String, voice: DubbingVoice) -> URL {
        root.appendingPathComponent("\(voice.rawValue)/\(key(turkish)).wav")
    }

    static func load(_ url: URL) -> SpeechAudio? {
        guard let data = try? Data(contentsOf: url), data.count > 44 else { return nil }
        return try? SpeechAudio(wav: data)
    }

    static func lookup(_ turkish: String, voice: DubbingVoice) -> SpeechAudio? {
        load(studioFile(turkish)) ?? load(packFile(turkish)) ?? load(voiceFile(turkish, voice: voice))
    }

    static func save(_ audio: SpeechAudio, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? audio.wav.write(to: url, options: .atomic)
    }

    static func hasPacked(_ turkish: String) -> Bool {
        FileManager.default.fileExists(atPath: studioFile(turkish).path) || FileManager.default.fileExists(atPath: packFile(turkish).path)
    }

    /// Önceden hazırlanan seslerin hepsini siler (karakter sesleri değişince yeniden hazırlamak için).
    static func clearPacked() {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("pack", isDirectory: true))
    }
}

/// Seçili oyunun kullanıcı paketlerindeki satırlar; paket "speakers" alanı taşıyorsa (Paket Yapıcı, senaryodan yapılan
/// paketler) her satırın konuşanı da gelir.
enum PrevoiceSource {
    struct Line: Sendable {
        var speaker: String?
        var turkish: String
    }

    static func lines(forGame title: String) -> [Line] {
        let want = GameName.key(title.replacingOccurrences(of: " (ek satırlar)", with: ""))
        let files = (try? FileManager.default.contentsOfDirectory(at: GamePackLibrary.userDirectory,
                                                                    includingPropertiesForKeys: nil)) ?? []
        var out: [Line] = []
        var seen = Set<String>()
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let packTitle = object["title"] as? String,
                  let entries = object["entries"] as? [String: String],
                  GameName.key(packTitle.replacingOccurrences(of: " (ek satırlar)", with: "")) == want else { continue }
            let speakers = object["speakers"] as? [String: String] ?? [:]
            for (hash, turkish) in entries.sorted(by: { $0.key < $1.key }) {
                let text = turkish.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, seen.insert(text).inserted else { continue }
                out.append(Line(speaker: speakers[hash], turkish: text))
            }
        }
        return out
    }
}
