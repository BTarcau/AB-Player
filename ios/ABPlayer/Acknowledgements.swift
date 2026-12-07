import SwiftUI

/// Credits and licences for the voices and libraries Lamplight is built on.
struct AcknowledgementsView: View {
    private struct Credit: Identifiable {
        let name: String, license: String, detail: String, url: String
        var id: String { name }
    }

    private let credits: [Credit] = [
        Credit(name: "Phonon", license: "Apache-2.0",
               detail: "The Phonon voices: Phonon 31m by Gradium (gradium.ai), with its English voices, run on the Neural Engine by Gradium's own library (MIT or Apache-2.0).",
               url: "https://github.com/gradium-ai/xn-ptts"),
        Credit(name: "Kokoro-82M", license: "Apache-2.0", detail: "The Kokoro voices, by hexgrad.",
               url: "https://huggingface.co/hexgrad/Kokoro-82M"),
        Credit(name: "kokoro-coreml", license: "Apache-2.0", detail: "Runs Kokoro on the Neural Engine. By Matt Mireles.",
               url: "https://github.com/mattmireles/kokoro-coreml"),
        Credit(name: "MisakiSwift", license: "Apache-2.0", detail: "Turns text into Kokoro's phonemes.",
               url: "https://github.com/mattmireles/MisakiSwift"),
        Credit(name: "MLX Swift", license: "MIT", detail: "By Apple. Used by MisakiSwift.",
               url: "https://github.com/ml-explore/mlx-swift"),
        Credit(name: "ZIPFoundation", license: "MIT", detail: "By Thomas Zoechling.",
               url: "https://github.com/weichsel/ZIPFoundation"),
    ]

    var body: some View {
        List(credits) { c in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(c.name).font(.headline)
                    Spacer()
                    Text(c.license).font(.caption).foregroundStyle(.secondary)
                }
                Text(c.detail).font(.subheadline)
                if let url = URL(string: c.url) { Link(c.url, destination: url).font(.caption) }
            }
            .padding(.vertical, 2)
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}
