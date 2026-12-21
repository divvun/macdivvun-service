import DivvunRuntime
import SwiftUI

struct ContentView: View {
    @State private var bundles: [ProofingBundle] = []
    @State private var selection: ProofingBundle.ID?
    @State private var ruleStates: [ProofingBundle.ID: RuleState] = [:]
    private let store = IgnoredRulesStore()

    var body: some View {
        Group {
            if #available(macOS 13, *) {
                modernLayout
            } else {
                legacyLayout
            }
        }
        .onAppear(perform: reload)
        .onChange(of: selection) { _ in loadSelectedRules() }
    }

    @available(macOS 13, *)
    @ViewBuilder
    private var modernLayout: some View {
        NavigationSplitView {
            List(bundles, selection: $selection) { bundle in
                row(for: bundle).tag(bundle.id as ProofingBundle.ID?)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 240)
        } detail: {
            detailPane(for: selection)
        }
    }

    @ViewBuilder
    private var legacyLayout: some View {
        NavigationView {
            List(bundles, selection: $selection) { bundle in
                row(for: bundle).tag(bundle.id as ProofingBundle.ID?)
            }
            .frame(minWidth: 200)
            detailPane(for: selection)
        }
    }

    @ViewBuilder
    private func row(for bundle: ProofingBundle) -> some View {
        VStack(alignment: .leading) {
            Text(displayName(for: bundle.tag))
            Text(bundle.tag).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// A private-use part, such as that of `et-x-plamk`, has no name of its own.
    private func displayName(for tag: String) -> String {
        let parts = tag.components(separatedBy: "-x-")
        let name = Locale.current.localizedString(forIdentifier: parts[0]) ?? parts[0]
        return parts.count > 1 ? "\(name) (\(parts[1]))" : name
    }

    @ViewBuilder
    private func detailPane(for id: ProofingBundle.ID?) -> some View {
        if let id = id,
           let bundle = bundles.first(where: { $0.id == id }),
           let state = ruleStates[id] {
            detail(for: bundle, state: state)
        } else if bundles.isEmpty {
            emptyState(
                title: "No proofing tools installed",
                systemImage: "questionmark.folder",
                message: "Install the proofing tools for a language to see it here."
            )
        } else {
            emptyState(title: "Pick a language", systemImage: "globe", message: nil)
        }
    }

    @ViewBuilder
    private func emptyState(title: String, systemImage: String, message: String?) -> some View {
        if #available(macOS 14, *) {
            if let message = message {
                ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
            } else {
                ContentUnavailableView(title, systemImage: systemImage)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text(title).font(.title3).bold()
                if let message = message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func detail(for bundle: ProofingBundle, state: RuleState) -> some View {
        switch state {
        case .loading:
            ProgressView().controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let message):
            emptyState(title: "Couldn't load \(displayName(for: bundle.tag))",
                       systemImage: "exclamationmark.triangle",
                       message: message)
        case .loaded(let rules, var ignored):
            VStack(spacing: 0) {
                List {
                    Section(header: Text("Grammar rules for \(displayName(for: bundle.tag))")) {
                        if rules.isEmpty {
                            Text("There is no grammar checker for this language.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(rules, id: \.id) { rule in
                            Toggle(isOn: Binding(
                                get: { !ignored.contains(rule.id) },
                                set: { enabled in
                                    if enabled { ignored.remove(rule.id) }
                                    else { ignored.insert(rule.id) }
                                    store.setIgnored(ignored, for: bundle.tag)
                                    ruleStates[bundle.id] = .loaded(rules: rules, ignored: ignored)
                                }
                            )) {
                                VStack(alignment: .leading) {
                                    Text(rule.title)
                                    Text(rule.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if Feedback.endpoint != nil { AccessibilitySettings().padding(8) }
            }
        }
    }

    private func reload() {
        bundles = ProofingBundle.installed()
        if selection == nil { selection = bundles.first?.id }
        loadSelectedRules()
    }

    /// Reading a language's rules loads its whole grammar checker, so only the
    /// language being looked at has it done.
    private func loadSelectedRules() {
        guard let bundle = bundles.first(where: { $0.id == selection }), ruleStates[bundle.id] == nil else { return }
        let ignored = store.ignored(for: bundle.tag)
        guard bundle.mayCheckGrammar else {
            ruleStates[bundle.id] = .loaded(rules: [], ignored: ignored)
            return
        }
        ruleStates[bundle.id] = .loading
        Task.detached(priority: .userInitiated) {
            let state: RuleState
            do {
                let rules = try PipelineBundle.fromBundle(bundle.url.path)
                    .errorPreferences(locales: messageLocales())
                    .filter { $0.key != TextError.unknownWord }
                    .map { Rule(id: $0.key, title: $0.value) }
                    .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
                state = .loaded(rules: rules, ignored: ignored)
            } catch {
                state = .error(message: error.localizedDescription)
            }
            await MainActor.run { ruleStates[bundle.id] = state }
        }
    }
}

struct Rule: Hashable {
    let id: String
    let title: String
}

enum RuleState {
    case loading
    case error(message: String)
    case loaded(rules: [Rule], ignored: Set<String>)
}
