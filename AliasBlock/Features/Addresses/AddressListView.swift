import SwiftUI

/// The main screen: all addresses of the selected domains.
struct AddressListView: View {
    enum Sheet: String, Identifiable {
        case blockOther, blockedSenders, generator
        var id: String { rawValue }
    }

    @Environment(Workspace.self) private var workspace
    @Environment(\.scenePhase) private var scenePhase
    /// `nil` shows all domains.
    @State private var domain: String?
    @State private var filter = AddressBook.StatusFilter.all
    @State private var search = ""
    /// Chosen in the list's menu. `nil` uses the default from Settings.
    @State private var chosenSortOrder: AddressSortOrder?
    @State private var sheet: Sheet?
    /// The address that is open, if any.
    @State private var path: [EmailAddress] = []
    /// Opened from the generator, so its messages are shown right away.
    @State private var watchedAddress: EmailAddress?
    @State private var blocker = BlockFlow()

    var body: some View {
        let book = workspace.addressBook
        let entries = book.entries(domain: domain, filter: filter, search: search, order: sortOrder)

        NavigationStack(path: $path) {
            CardList {
                Picker("Filter", selection: $filter) {
                    Text("All").tag(AddressBook.StatusFilter.all)
                    Text("Active").tag(AddressBook.StatusFilter.active)
                    Text("Blocked").tag(AddressBook.StatusFilter.blocked)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                AddressListNotices(book: book)
                AliasSuggestions()

                Section {
                    if entries.isEmpty {
                        emptyState(isLoading: book.isRefreshing)
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.address) {
                            AddressRow(entry: entry, showsDomain: domain != entry.address.domain, isChanging: book.isChanging(entry.address), blockEnd: book.blockTimer(for: entry.address)?.endsAt)
                        }
                        .swipeActions { swipeButton(for: entry, in: book) }
                    }
                }

                Section {
                    Button("Load older mail", systemImage: "clock.arrow.circlepath") {
                        Task { await workspace.loadOlderMail() }
                    }
                    .disabled(book.isRefreshing)
                    Button("Block another address", systemImage: "nosign") { sheet = .blockOther }
                    Button("Blocked senders", systemImage: "person.crop.circle.badge.xmark") { sheet = .blockedSenders }
                } footer: {
                    Text("Showing mail from the last \(workspace.settings.monthsOfMail) months.")
                }
            }
            .navigationTitle("Addresses")
            .navigationDestination(for: EmailAddress.self) { address in
                AddressDetailView(address: address, blocker: blocker, showsMessages: address == watchedAddress)
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Address or sender")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { domainMenu }
                ToolbarItem(placement: .topBarTrailing) { sortMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Suggest address", systemImage: "wand.and.sparkles") { sheet = .generator }
                }
            }
            .refreshable { await book.refresh() }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .blockOther: BlockOtherAddressView(blocker: blocker, startDomain: domain ?? workspace.defaultDomain)
            case .blockedSenders: BlockedSendersView()
            case .generator: GeneratorView(startDomain: domain ?? workspace.defaultDomain) { address in
                watchedAddress = address
                path = [address]
            }
            }
        }
        .modifier(BlockFlowAlerts(blocker: blocker, isActive: sheet == nil))
        .overlay(alignment: .bottom) { UndoBanner(blocker: blocker) }
        .task(id: RefreshTrigger(book: ObjectIdentifier(book), isActive: scenePhase == .active)) {
            if scenePhase == .active { await book.refresh() }
        }
        .onChange(of: workspace.domains) { domain = nil }
        .onChange(of: workspace.settings.sortOrder) { chosenSortOrder = nil }
    }

    /// Refreshes when the app is opened and when the account or domains change.
    private struct RefreshTrigger: Equatable {
        let book: ObjectIdentifier
        let isActive: Bool
    }

    private var sortOrder: AddressSortOrder { chosenSortOrder ?? workspace.settings.sortOrder }

    private var sortMenu: some View {
        Menu {
            SortOrderPicker(title: "Sort by", selection: Binding { sortOrder } set: { chosenSortOrder = $0 })
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }

    private var domainMenu: some View {
        Menu {
            Picker("Domain", selection: $domain) {
                Text("All domains").tag(String?.none)
                ForEach(workspace.domains) { Text(verbatim: $0.name).tag(String?.some($0.name)) }
            }
        } label: {
            Label("Domain", systemImage: domain == nil ? "globe" : "line.3.horizontal.decrease.circle.fill")
        }
    }

    @ViewBuilder
    private func swipeButton(for entry: AddressEntry, in book: AddressBook) -> some View {
        if book.reasonChangesAreUnavailable(for: entry.address) == nil {
            switch entry.status {
            case .active:
                Button("Block", systemImage: "nosign") { blocker.askToBlock(entry.address, for: workspace.settings.defaultBlockDuration) }
                    .tint(Color(.blocked))
            case .blocked:
                Button("Unblock", systemImage: "checkmark.circle") { blocker.unblock(entry.address, in: book) }
                    .tint(Color(.active))
            }
        }
    }

    @ViewBuilder
    private func emptyState(isLoading: Bool) -> some View {
        if isLoading {
            ProgressView("Reading received mail…")
        } else if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            ContentUnavailableView("No addresses", systemImage: "tray", description: Text("Addresses appear here once they receive mail."))
        }
    }
}

/// Offers to add alias domains that were found in the mail.
private struct AliasSuggestions: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        ForEach(workspace.newAliasSuggestions) { suggestion in
            Section {
                Text("There is also mail for **\(suggestion.name)**. Is it a domain alias of \(suggestion.main) in Migadu?")
                AsyncButton("Yes, add it") { try workspace.accept(suggestion) }
                Button("No, ignore it", role: .cancel) { workspace.ignore(suggestion) }
            }
        }
    }
}

/// Explains why the list may be incomplete or out of date.
private struct AddressListNotices: View {
    let book: AddressBook

    var body: some View {
        let hasNotices = book.savedDataDate != nil || !book.serverProblems.isEmpty || !book.mailProblems.isEmpty || !book.timerProblems.isEmpty || !book.renewalProblems.isEmpty
        if hasNotices {
            Section {
                if let date = book.savedDataDate {
                    Label("Saved list from \(date.formatted(date: .abbreviated, time: .shortened)). Blocking is paused until Migadu answers.", systemImage: "clock")
                }
                ForEach(book.serverProblems.sorted(by: { $0.key < $1.key }), id: \.key) { domain, problem in
                    Label { Text(verbatim: "\(domain): \(problem)") } icon: { Image(systemName: "wifi.exclamationmark") }
                }
                ForEach(book.timerProblems.sorted(by: { $0.key < $1.key }), id: \.key) { domain, problem in
                    Label("Some blocks of \(domain) have ended but could not be removed yet. \(problem)", systemImage: "timer")
                }
                ForEach(book.renewalProblems.sorted(by: { $0.key < $1.key }), id: \.key) { domain, problem in
                    Label("Some blocks of \(domain) don't work reliably yet, because they could not be renewed. \(problem)", systemImage: "exclamationmark.triangle")
                }
                ForEach(book.mailProblems.sorted(by: { $0.key < $1.key }), id: \.key) { domain, problem in
                    Label { Text(verbatim: "\(domain): \(problem)") } icon: { Image(systemName: "envelope.badge.shield.half.filled") }
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}
