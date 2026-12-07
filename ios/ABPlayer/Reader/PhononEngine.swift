@preconcurrency import AVFoundation
import Foundation
import PhononTTS

/// Gradium's Phonon 31m (Apache 2.0) on the Neural Engine, through its own Swift
/// package. The model and its voices are bundled in ios/PhononRuntime/ (see
/// setup-phonon.sh); voice files added from the Files app go into the installed
/// copy's voices folder and are kept there.
final class PhononEngine: @unchecked Sendable {
    static let shared = PhononEngine()

    static var bundleDir: URL? { Bundle.main.url(forResource: "PhononRuntime", withExtension: nil) }

    /// Fixed so a voice sounds the same from one sentence to the next.
    static let seed: UInt64 = 42

    static var unavailableReason: String? {
        guard let dir = bundleDir, FileManager.default.fileExists(atPath: dir.appendingPathComponent("bundle.json").path) else {
            return "The Phonon voice model isn't in this build. Run ios/Scripts/setup-phonon.sh, then build again."
        }
        return nil
    }

    /// Where the model is installed (Core ML compiles it beside itself, so it can't
    /// run from the read-only app bundle).
    private static var installDir: URL { PhononModels.defaultDirectory }
    private static var voicesDir: URL { installDir.appendingPathComponent("voices", isDirectory: true) }

    /// Every voice: the bundled ones and any added from Files, sorted, with "default" left out.
    static var voices: [String] {
        var names = Set<String>()
        for dir in [bundleDir?.appendingPathComponent("voices"), voicesDir].compactMap({ $0 }) {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            for f in files where f.hasSuffix(".safetensors") { names.insert((f as NSString).deletingPathExtension) }
        }
        names.remove("default")
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Phonon's character voices ("Grub the Ogre"), as opposed to its narrators and voices of your own.
    static let characterVoices: Set<String> = [
        "Captain Silas Blackwater", "Morwenna of the Deep", "Old Mortlake", "Azgorath", "Fennick the Young Elf",
        "The Thing Under the Stairs", "Vyrmathrax the Ancient", "Grub the Ogre", "Master Aldric", "The Snow Queen",
        "Sir Bramwell", "Fairy Godmother",
    ]
    static func isCharacterVoice(_ name: String) -> Bool { characterVoices.contains(name) }

    /// Voices that aren't in Phonon's catalog: ones cloned in Gradium Studio.
    static var ownVoices: [String] {
        let known = Set(CastVoices.phononMale + CastVoices.phononFemale).union(characterVoices)
        return voices.filter { !known.contains($0) }
    }

    private let lock = NSLock()
    private let serial = Serial()
    private var tts: Phonon?
    private var loading: Task<Phonon, Error>?
    /// Voice files added since the model was loaded: it only reads its voices folder when loading.
    private var stale = false

    var isLoaded: Bool { lock.withLock { tts != nil } }

    /// Frees the model (about 95 MB); the next sentence loads it again, in about a second.
    func unload() {
        lock.withLock { tts = nil; loading = nil }
    }

    func prepare(voice: String) async throws {
        try await serial.run {
            let tts = try await self.model()
            if tts.voice != voice { try await tts.setVoice(voice) }
        }
    }

    /// One sentence of speech at 24 kHz mono. The narrator and the characters take
    /// turns, so switching voice and speaking go together, one sentence at a time.
    func generate(text: String, voice: String) async throws -> AVAudioPCMBuffer {
        let samples = try await serial.run {
            let tts = try await self.model()
            if tts.voice != voice { try await tts.setVoice(voice) }
            await tts.setSeed(Self.seed)
            return try await tts.synthesize(text)
        }
        guard !samples.isEmpty,
              let buf = AVAudioPCMBuffer(pcmFormat: ClipAudio.format, frameCapacity: AVAudioFrameCount(samples.count)),
              let dst = buf.floatChannelData?[0] else { throw VoiceError.noAudio }
        samples.withUnsafeBufferPointer { dst.update(from: $0.baseAddress!, count: samples.count) }
        buf.frameLength = AVAudioFrameCount(samples.count)
        return buf
    }

    /// Adds a voice file (.safetensors, from Gradium Studio's "Download for Phonon")
    /// and returns its name. It can be picked straight away.
    func addVoice(from url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "safetensors" else {
            throw VoiceError.unavailable("That isn't a Phonon voice file. In Gradium Studio, choose ⋮ › Download for Phonon on the voice.")
        }
        try Self.install()
        let name = url.deletingPathExtension().lastPathComponent
        let dest = Self.voicesDir.appendingPathComponent(name + ".safetensors")
        let data = try Self.voiceFile(Data(contentsOf: url))
        try? FileManager.default.removeItem(at: dest)
        try data.write(to: dest)
        lock.withLock { stale = true }
        return name
    }

    /// A voice file the Core ML model can read: an `emb` tensor. Gradium Studio's
    /// downloads hold `speaker_wavs` latents instead, which the desktop Phonon puts
    /// through the model's speaker projection as it loads them; that projection is
    /// bundled (speaker-proj.f32, from setup-phonon.sh), so it's applied here.
    static func voiceFile(_ file: Data) throws -> Data {
        let bad = VoiceError.unavailable("That file isn't a Phonon voice. In Gradium Studio, choose ⋮ › Download for Phonon on the voice.")
        guard file.count > 8 else { throw bad }
        let n = Int(file.prefix(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian })
        guard n > 0, 8 + n <= file.count,
              let header = try? JSONSerialization.jsonObject(with: file.subdata(in: 8..<8 + n)) as? [String: Any] else { throw bad }
        if header["emb"] != nil { return file }
        guard let entry = header["speaker_wavs"] as? [String: Any], entry["dtype"] as? String == "F32",
              let shape = entry["shape"] as? [Int], shape.count == 3, shape[0] == 1,
              let offsets = entry["data_offsets"] as? [Int], offsets.count == 2 else { throw bad }
        let (c, t) = (shape[1], shape[2])
        let body = file.subdata(in: 8 + n + offsets[0]..<8 + n + offsets[1])
        guard body.count == c * t * 4,
              let projURL = bundleDir?.appendingPathComponent("speaker-proj.f32"),
              let projData = try? Data(contentsOf: projURL), projData.count % (c * 4) == 0 else { throw bad }
        let d = projData.count / (c * 4)
        let lat = body.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }   // [C, T]
        let w = projData.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } // [D, C]
        var emb = [Float](repeating: 0, count: t * d)                              // [T, D]
        for i in 0..<t {
            for j in 0..<d {
                var sum: Float = 0
                for k in 0..<c { sum += lat[k * t + i] * w[j * c + k] }
                emb[i * d + j] = sum
            }
        }
        var json = "{\"emb\":{\"dtype\":\"F32\",\"shape\":[1,\(t),\(d)],\"data_offsets\":[0,\(emb.count * 4)]}}"
        json += String(repeating: " ", count: (8 - json.utf8.count % 8) % 8)
        var out = Data()
        withUnsafeBytes(of: UInt64(json.utf8.count).littleEndian) { out.append(contentsOf: $0) }
        out.append(Data(json.utf8))
        emb.withUnsafeBytes { out.append(contentsOf: $0) }
        return out
    }

    private func model() async throws -> Phonon {
        let task: Task<Phonon, Error> = lock.withLock {
            if stale { tts = nil; loading = nil; stale = false }
            if let tts { return Task { tts } }
            if let loading { return loading }
            let t = Task.detached(priority: .userInitiated) { () throws -> Phonon in
                try Self.install()
                return try await Phonon.load(models: Self.installDir, language: .english)
            }
            loading = t
            return t
        }
        do {
            let tts = try await task.value
            lock.withLock { if loading == task { self.tts = tts; loading = nil } }
            return tts
        } catch {
            lock.withLock { if loading == task { loading = nil } }
            throw error
        }
    }

    /// Copies the bundled model out once (again when a new one ships), then any
    /// bundled voice files the installed copy doesn't have yet.
    private static func install() throws {
        guard let bundled = bundleDir else { throw VoiceError.unavailable(unavailableReason ?? "") }
        let fm = FileManager.default
        func built(_ dir: URL) -> Int? {
            (try? Data(contentsOf: dir.appendingPathComponent("bundle.json")))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["built"] as? Int
        }
        if PhononModels.isInstalled(at: installDir), built(installDir) == built(bundled) {
            // Installed and current: only bundled voices it doesn't have yet are copied below.
        } else {
            // A new model replaces the installed folder; keep the voices added from Files.
            let keep = fm.temporaryDirectory.appendingPathComponent("phonon-voices", isDirectory: true)
            try? fm.removeItem(at: keep)
            if fm.fileExists(atPath: voicesDir.path) { try? fm.copyItem(at: voicesDir, to: keep) }
            try PhononModels.install(bundled: bundled, to: installDir)
            for f in (try? fm.contentsOfDirectory(at: keep, includingPropertiesForKeys: nil)) ?? [] {
                let dest = voicesDir.appendingPathComponent(f.lastPathComponent)
                if !fm.fileExists(atPath: dest.path) { try? fm.copyItem(at: f, to: dest) }
            }
            try? fm.removeItem(at: keep)
        }
        // Bundled voices it doesn't have yet, or that have changed since.
        for f in (try? fm.contentsOfDirectory(at: bundled.appendingPathComponent("voices"), includingPropertiesForKeys: nil)) ?? [] {
            let dest = voicesDir.appendingPathComponent(f.lastPathComponent)
            if fm.contentsEqual(atPath: f.path, andPath: dest.path) { continue }
            try? fm.removeItem(at: dest)
            try? fm.copyItem(at: f, to: dest)
        }
        // Any voice still in Gradium's raw form (added before the app converted them) is converted now.
        for f in (try? fm.contentsOfDirectory(at: voicesDir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "safetensors" {
            guard let data = try? Data(contentsOf: f) else { continue }
            if let fixed = try? voiceFile(data) {
                if fixed != data { try? fixed.write(to: f) }
            } else {
                try? fm.removeItem(at: f)   // unreadable: it would stop the voice from loading
            }
        }
    }
}

/// Runs async work one piece at a time, in the order it was asked for.
private actor Serial {
    private var tail: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task { () async throws -> T in
            await previous?.value
            return try await work()
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }
}
