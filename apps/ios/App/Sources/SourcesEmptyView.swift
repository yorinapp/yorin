import SwiftUI

/// First run: "Add your first source", with three ways in. No repos are built in.
struct SourcesEmptyView: View {
    let paste: () -> Void
    let addLink: (String) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.sourcesAccountSetup) private var setup
    @Environment(\.navigate) private var navigate
    @Environment(\.openURL) private var openURL
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sources").font(.largeTitle.weight(.heavy)).padding(.horizontal, 20).padding(.top, 8)
                VStack(spacing: 8) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(palette.readableAccent(on: palette.background))
                    Text("Add your first source").font(.title3.weight(.bold))
                    Text("Yorin comes without sources. Bring your own, and install them right here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
                VStack(spacing: 10) {
                    accountCard
                    pasteCard
                    findCard
                }
                .padding(.horizontal, 16)
            }
        }
        .themedBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var accountCard: some View {
        if let setup, let summary = setup.summary() {
            card {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(palette.readableAccent(on: palette.background))
                        .frame(width: 34, height: 34)
                        .background(palette.primary.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Copy from your other devices").font(.subheadline.weight(.semibold))
                        Text("\(summary.count) sources in your Yorin account").font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Set up") { setup.open() }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(palette.primary, in: Capsule())
                }
            }
        } else if app.account.isAvailable, !app.account.isSignedIn {
            Button { navigate(.accountSettings) } label: {
                card {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle")
                            .foregroundStyle(palette.readableAccent(on: palette.background))
                            .frame(width: 34, height: 34)
                            .background(palette.primary.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Sign in to copy your setup").font(.subheadline.weight(.semibold))
                            Text("Bring the sources from your other devices").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var pasteCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Paste a link").font(.subheadline.weight(.semibold))
                    Text("A repo, add-on, plugin list or server").font(.caption).foregroundStyle(.secondary)
                }
                Button(action: paste) {
                    HStack {
                        Text("https://").foregroundStyle(.secondary)
                        Spacer()
                        Text("Paste")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(
                                Color.primary.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .frame(height: 44)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Paste a link")
            }
        }
    }

    private var findCard: some View {
        Button { openURL(Brand.sourcesGuide) } label: {
            card {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Where to find sources").font(.subheadline.weight(.semibold))
                        Text("A short guide on yorin.app").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 44)
            .sourcesCard()
    }
}
