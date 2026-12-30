import ExtensionRuntime
import SwiftUI

/// A Paperback, Mana, Suwatte or Seanime source's settings form (contracts/source-shims/README.md, "Manga context"):
/// rows from `getSettingsForm`, every change through `setSetting`, which answers the refreshed form (a value can change
/// other rows). Rows the shim cannot run are greyed with "Not supported in Yorin yet".
struct ShimSettingsView: View {
    let source: JSSource

    @State private var form: ShimForm?
    @State private var failure: String?
    @State private var drafts: [String: String] = [:]

    var body: some View {
        Form {
            if let form {
                ForEach(form.sections) { section in
                    Section {
                        ForEach(section.rows) { row in
                            rowView(row)
                        }
                    } header: {
                        if let title = section.title { Text(title) }
                    } footer: {
                        if let footer = section.footer { Text(footer) }
                    }
                }
                if form.sections.isEmpty {
                    ContentUnavailableView("No settings", systemImage: "gearshape")
                }
            } else if failure == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .task { await load() }
        .navigationTitle(source.name)
    }

    @ViewBuilder
    private func rowView(_ row: ShimFormRow) -> some View {
        switch row.type {
        case .toggle:
            Toggle(isOn: Binding(get: { row.value?.bool ?? false }, set: { change(row, .bool($0)) })) { label(row) }
        case .select:
            Picker(selection: Binding(get: { row.value?.string ?? "" }, set: { change(row, .string($0)) })) {
                ForEach(row.options ?? [], id: \.value) { Text($0.label).tag($0.value) }
            } label: { label(row) }
        case .multiSelect:
            DisclosureGroup {
                ForEach(row.options ?? [], id: \.value) { option in
                    let chosen = row.value?.strings ?? []
                    Toggle(option.label, isOn: Binding(
                        get: { chosen.contains(option.value) },
                        set: { on in
                            var updated = chosen.filter { $0 != option.value }
                            if on { updated.append(option.value) }
                            guard updated.count >= (row.minCount ?? 0), updated.count <= (row.maxCount ?? Int.max) else { return }
                            change(row, .array(updated.map(ShimValue.string)))
                        }
                    ))
                }
            } label: { label(row) }
        case .text:
            VStack(alignment: .leading) {
                label(row)
                let binding = Binding(get: { drafts[row.key] ?? row.value?.string ?? "" }, set: { drafts[row.key] = $0 })
                if row.secret == true {
                    SecureField(row.placeholder ?? "", text: binding).onSubmit { commit(row) }
                } else {
                    TextField(row.placeholder ?? "", text: binding).onSubmit { commit(row) }
                }
            }
        case .stepper:
            Stepper(value: Binding(get: { row.value?.number ?? 0 }, set: { change(row, .number($0)) }),
                    in: (row.min ?? 0) ... (row.max ?? 1_000_000), step: row.step ?? 1) {
                LabeledContent { Text((row.value?.number).map { String(format: "%g", $0) } ?? "") } label: { label(row) }
            }
        case .label:
            LabeledContent { Text(row.value?.string ?? "") } label: { label(row) }
        case .unsupported:
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                Text("Not supported in Yorin yet").font(.caption)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func label(_ row: ShimFormRow) -> some View {
        VStack(alignment: .leading) {
            Text(row.title)
            if let subtitle = row.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        do {
            form = try await source.settingsForm()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func commit(_ row: ShimFormRow) {
        if let text = drafts[row.key] { change(row, .string(text)) }
    }

    private func change(_ row: ShimFormRow, _ value: ShimValue) {
        Task {
            do {
                form = try await source.setSetting(key: row.key, value: value)
                drafts[row.key] = nil
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
