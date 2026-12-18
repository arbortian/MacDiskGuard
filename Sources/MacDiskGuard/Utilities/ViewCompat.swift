import AppKit
import SwiftUI

/// Compatibility helpers for older macOS SwiftUI surfaces.
extension View {
    func mdFillBackground<S: InsettableShape>(_ color: Color, in shape: S) -> some View {
        self.background(color, in: shape)
    }

    func mdMaterialBackground<S: InsettableShape>(in shape: S) -> some View {
        self.background(.regularMaterial, in: shape)
    }

    func mdForeground(_ color: Color) -> some View {
        self.foregroundStyle(color)
    }

    func mdTint(_ color: Color) -> some View {
        self.tint(color)
    }

    func mdBorderedProminent() -> some View {
        self.buttonStyle(.borderedProminent)
    }

    func mdTask(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        self.task { await action() }
    }
}

extension Color {
    static var mdTertiary: Color { Color.secondary.opacity(0.7) }
}

struct MDEmptyState: View {
    let title: String
    var systemImage: String = "tray"
    var description: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            if let description, !description.isEmpty {
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
