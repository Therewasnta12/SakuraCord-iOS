@testable import SakuraCordCore
import SwiftUI

/// The clear root of the reporter's window; it exists to hold the sheet.
struct PadBugReportHost: View {
    let screen: String
    let startsAtForm: Bool
    let closed: () -> Void
    @State private var isPresented = false

    var body: some View {
        Color.clear
            .sheet(isPresented: $isPresented, onDismiss: closed) {
                PadBugReportSheet(screen: screen, showsForm: startsAtForm)
            }
            .onAppear { isPresented = true }
    }
}

private struct PadBugReportSheet: View {
    private static let promptDetent = PresentationDetent.height(340)

    let screen: String
    @State private var showsForm: Bool
    @State private var detent: PresentationDetent

    init(screen: String, showsForm: Bool) {
        self.screen = screen
        _showsForm = State(initialValue: showsForm)
        _detent = State(initialValue: showsForm ? .large : Self.promptDetent)
    }

    var body: some View {
        Group {
            if showsForm {
                PadBugReportForm(screen: screen)
                    .transition(.blurReplace)
            } else {
                PadBugReportPrompt {
                    withAnimation(.smooth) {
                        showsForm = true
                        detent = .large
                    }
                }
                .transition(.blurReplace)
            }
        }
        // No background of its own: the system gives the sheet its Liquid Glass.
        .presentationDetents(showsForm ? [.large] : [Self.promptDetent, .large], selection: $detent)
        .presentationDragIndicator(.visible)
    }
}

private struct PadBugReportPrompt: View {
    let report: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "ladybug.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.tint)
                    .frame(width: 76, height: 76)
                    .glassEffect(.regular, in: .circle)
                    .accessibilityHidden(true)
                Text("Found a bug?")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Tell us what went wrong. You'll see everything before it's sent.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        Button(action: report) { Text("Report a Bug").fontWeight(.semibold) }
                            .buttonStyle(.glassProminent)
                        Button("Not Now") { dismiss() }
                            .buttonStyle(.glass)
                    }
                    .buttonSizing(.flexible)
                    .controlSize(.large)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 28)
            .padding(.top, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct PadBugReportForm: View {
    private enum Delivery: Equatable {
        case editing, sending, sent, failed(String)
    }

    private struct Report: Encodable {
        let description: String
        let email: String
        let diagnostics: String
        let category: String
    }

    /// The same names the developer's app files reports under.
    private static let categories = ["Uncategorized", "Crash", "Interface", "Feature request", "Other"]

    let screen: String
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var email = ""
    @State private var category = categories[0]
    @State private var includesDiagnostics = true
    /// Collected once, so what is previewed is what is sent.
    @State private var diagnostics: String?
    @State private var delivery = Delivery.editing

    private var report: Report {
        Report(description: text, email: email, diagnostics: includesDiagnostics ? diagnostics ?? "" : "",
               category: category)
    }

    private var canSend: Bool {
        delivery != .sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!includesDiagnostics || diagnostics != nil)
    }

    var body: some View {
        NavigationStack {
            Group {
                if delivery == .sent {
                    ContentUnavailableView("Report Sent", systemImage: "checkmark.circle.fill",
                                           description: Text("Thank you for helping fix SakuraCord."))
                } else {
                    form
                }
            }
            .navigationTitle("Report a Bug")
            .navigationBarTitleDisplayMode(.inline)
            .containerBackground(.clear, for: .navigation)
            .toolbar {
                ToolbarItem(placement: delivery == .sent ? .confirmationAction : .cancellationAction) {
                    Button(role: delivery == .sent ? .confirm : .cancel) { dismiss() }
                }
            }
        }
        // A swipe must not throw away what was typed; the close button still can.
        .interactiveDismissDisabled(delivery != .sent && !(text.isEmpty && email.isEmpty))
        .task { diagnostics = await PadBugReportDiagnostics.collect(screen: screen) }
    }

    private var form: some View {
        Form {
            Group {
                Section("What happened?") {
                    TextField("Describe the bug", text: $text, axis: .vertical)
                        .lineLimit(5...10)
                    Picker("Category", selection: $category) {
                        ForEach(Self.categories, id: \.self) { Text(verbatim: $0) }
                    }
                }
                Section {
                    TextField("Email (optional)", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Include diagnostics", isOn: $includesDiagnostics)
                }
                Section {
                    preview
                } header: {
                    Text("What will be sent")
                } footer: {
                    Text("Sent through ntfy.sh, encrypted so only the developer can read it.")
                }
            }
            .listRowBackground(Color.primary.opacity(0.06))
            .disabled(delivery == .sending)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) { sendBar }
    }

    private var preview: some View {
        let report = report
        let lines = """
        Category: \(report.category)
        Description: \(report.description)
        Email: \(report.email)
        Diagnostics: \(includesDiagnostics && diagnostics == nil ? "Collecting…" : report.diagnostics)
        """.components(separatedBy: "\n")
        return ScrollView {
            // Lazy by line: one Text holding 30,000 characters is too tall to draw.
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(lines.indices, id: \.self) { Text(verbatim: lines[$0]) }
            }
            .font(.caption.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 220)
    }

    private var sendBar: some View {
        VStack(spacing: 8) {
            if case let .failed(message) = delivery {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button {
                Task { await send() }
            } label: {
                Group {
                    if delivery == .sending {
                        ProgressView().accessibilityLabel("Sending")
                    } else if case .failed = delivery {
                        Text("Retry")
                    } else {
                        Text("Send")
                    }
                }
                .fontWeight(.semibold)
            }
            .buttonStyle(.glassProminent)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .disabled(!canSend)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func send() async {
        delivery = .sending
        do {
            try await PadBugReportSender.send(JSONEncoder().encode(report))
            delivery = .sent
        } catch {
            delivery = .failed(error.localizedDescription)
        }
    }
}

/// Added to Settings > Diagnostics by the source sync.
struct PadBugReportSettingsSection: View {
    @AppStorage(PadBugReporter.shakeKey) private var shakes = true

    var body: some View {
        Section {
            Toggle("Shake to report a bug", isOn: $shakes)
                .tint(SakuraCordAccentColor.color)
            Button("Report a Bug") {
                PadBugReporter.present(screen: "Settings (diagnostics)", startsAtForm: true)
            }
        } header: {
            Text(verbatim: "Bug Reports")
        }
    }
}
