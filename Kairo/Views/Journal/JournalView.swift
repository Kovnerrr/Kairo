//
//  JournalView.swift
//  Kairo
//
//  Created by Andrii Kovner on 28.07.26.
//

import SwiftUI
import SwiftData

// MARK: - Reflection Navigation

private enum DailyReflectionRoute: Hashable {
    case history
    case detail(dayKey: String)
}

// MARK: - Reflection Sheet
private struct DailyReflectionSheet: Identifiable {
    let dayKey: String

    var id: String { dayKey }
}

struct JournalView: View {
    // MARK: - Data

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.timeZone) private var timeZone

    @Query(
        sort: \JournalEntry.createdAt,
        order: .reverse
    )
    private var entries: [JournalEntry]

    // MARK: - State

    @State private var displayMode: JournalDisplayMode
    @State private var entryToOpen: JournalEntry?
    @State private var isCreateSheetPresented = false
    @State private var entryToDelete: JournalEntry?
    @State private var deleteErrorMessage: String?
    @State private var fileStorage: JournalFileStorage
    @State private var fileSessionID: UUID?
    @State private var currentDate = Date.now
    private let previewReferenceDate: Date?

    // MARK: - Reflection State

    @State private var reflectionState: DailyReflectionCardState = .loading
    @State private var reflectionRoute: DailyReflectionRoute?
    @State private var reflectionSheet: DailyReflectionSheet?

    // MARK: - Initialization

    init(
        fileStorage: JournalFileStorage = JournalFileStorage(),
        displayMode: JournalDisplayMode = .entries,
        previewReferenceDate: Date? = nil
    ) {
        _fileStorage = State(initialValue: fileStorage)
        _displayMode = State(initialValue: displayMode)
        _currentDate = State(initialValue: previewReferenceDate ?? .now)
        self.previewReferenceDate = previewReferenceDate
    }

    // MARK: - Memories

    private var onThisDayMemories: [JournalEntry] {
        OnThisDayMatcher.memories(
            from: entries,
            referenceDate: currentDate,
            calendar: .current
        )
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                AnimatedAppBackground()
                    .opacity(AppTheme.Journal.backgroundOpacity)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    displayModePicker

                    Group {
                        switch displayMode {
                        case .entries:
                            entriesContent

                        case .photos:
                            photosContent
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                }
            }
            .navigationTitle("Journal")
            .navigationDestination(item: $entryToOpen) { entry in
                JournalEntryDetailView(
                    entry: entry
                )
            }
            .navigationDestination(item: $reflectionRoute) { route in
                switch route {
                case .history:
                    DailyReflectionHistoryView()

                case .detail(let dayKey):
                    DailyReflectionDetailView(
                        dayKey: dayKey
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isCreateSheetPresented = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add journal entry")
                }
            }
            .sheet(
                isPresented: $isCreateSheetPresented,
                onDismiss: closeFileSession
            ) {
                JournalEntryFormView(
                    navigationTitle: "New Entry",
                    fileStorage: fileStorage,
                    fileSessionID: $fileSessionID,
                    isPresented: $isCreateSheetPresented
                ) { formData in
                    try await createEntry(from: formData)
                }
            }
            .sheet(
                item: $reflectionSheet,
                onDismiss: {
                    refreshReflectionState()
                }
            ) { sheet in
                DailyReflectionFormView(
                    draft: DailyReflectionDraft(
                        dayKey: sheet.dayKey
                    ),
                    onSave: {}
                )
            }
            .alert(
                "Delete Journal Entry?",
                isPresented: Binding(
                    get: {
                        entryToDelete != nil
                    },
                    set: { isPresented in
                        if !isPresented {
                            entryToDelete = nil
                        }
                    }
                ),
                presenting: entryToDelete
            ) { entry in
                Button("Delete", role: .destructive) {
                    deleteEntry(entry)
                }

                Button("Cancel", role: .cancel) { }
            } message: { entry in
                Text(
                    "Delete “\(entry.title)”? This action cannot be undone."
                )
            }

            .alert(
                "Couldn't Delete Entry",
                isPresented: Binding(
                    get: {
                        deleteErrorMessage != nil
                    },
                    set: { isPresented in
                        if !isPresented {
                            deleteErrorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(deleteErrorMessage ?? "An unknown error occurred.")
            }

            .onAppear {
                if previewReferenceDate == nil {
                    currentDate = .now
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else {
                    return
                }

                if previewReferenceDate == nil {
                    currentDate = .now
                }

                if displayMode == .entries {
                    refreshReflectionState()
                }
            }
            .onChange(of: timeZone) { _, _ in
                if displayMode == .entries {
                    refreshReflectionState()
                }
            }
            .task {
                for await _ in NotificationCenter.default.messages(
                    of: Calendar.self,
                    for: .calendarDayChanged
                ) {
                    guard previewReferenceDate == nil else {
                        continue
                    }

                    currentDate = .now

                    if displayMode == .entries {
                        refreshReflectionState()
                    }
                }
            }
        }
    }

    // MARK: - Components

    private var displayModePicker: some View {
        Picker("Journal display mode", selection: $displayMode) {
            ForEach(JournalDisplayMode.allCases) { mode in
                Text(mode.title)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var entriesContent: some View {
        let memories = onThisDayMemories

        return List {
            DailyReflectionCardView(
                state: reflectionState,
                onToday: handleTodayReflection,
                onHistory: {
                    reflectionRoute = .history
                }
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if !memories.isEmpty {
                Section("On This Day") {
                    ForEach(memories) { entry in
                        if let yearsAgo = OnThisDayMatcher.yearsAgo(
                            entryDate: entry.entryDate,
                            referenceDate: currentDate,
                            calendar: .current
                        ) {
                            NavigationLink {
                                JournalEntryDetailView(entry: entry)
                            } label: {
                                OnThisDayCardView(
                                    entry: entry,
                                    yearsAgo: yearsAgo
                                )
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
            }

            if entries.isEmpty {
                EmptyStateView(
                    systemImageName: "book.closed",
                    title: "No Journal Entries",
                    message: "Write about your day or anything you want to remember"
                )
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                ForEach(entries) { entry in
                    Button {
                        entryToOpen = entry
                    } label: {
                        JournalEntryCardView(
                            entry: entry,
                            showsChevron: true
                        )
                    }
                    .buttonStyle(.plain)
                    .swipeActions(
                        edge: .trailing,
                        allowsFullSwipe: false
                    ) {
                        Button(role: .destructive) {
                            entryToDelete = entry
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(
                        EdgeInsets(
                            top: AppTheme.Journal.cardSpacing / 2,
                            leading: 20,
                            bottom: AppTheme.Journal.cardSpacing / 2,
                            trailing: 20
                        )
                    )
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .onAppear {
            refreshReflectionState()
        }
    }

    private var photosContent: some View {
        JournalPhotoGalleryView(
            entries: entries,
            onOpenEntry: { entry in
                entryToOpen = entry
            }
        )
    }

    // MARK: - Reflection Actions

    private var todayReflectionDayKey: String {
        MoodDayKey.make(
            for: previewReferenceDate ?? .now,
            timeZone: timeZone
        )
    }

    private func refreshReflectionState() {
        reflectionState = .loading

        let dayKey = todayReflectionDayKey

        let readContext = ModelContext(
            modelContext.container
        )
        readContext.autosaveEnabled = false

        do {
            let reflection = try DailyReflectionPersistence.fetch(
                dayKey: dayKey,
                in: readContext
            )

            reflectionState = reflection == nil
            ? .absent
            : .present
        } catch {
            reflectionState = .error
        }
    }

    private func handleTodayReflection() {
        if reflectionState == .error {
            refreshReflectionState()
            return
        }

        let dayKey = todayReflectionDayKey

        let readContext = ModelContext(
            modelContext.container
        )
        readContext.autosaveEnabled = false

        do {
            let reflection = try DailyReflectionPersistence.fetch(
                dayKey: dayKey,
                in: readContext
            )

            if reflection != nil {
                reflectionState = .present
                reflectionRoute = .detail(dayKey: dayKey)
            } else {
                reflectionState = .absent
                reflectionSheet = DailyReflectionSheet(
                    dayKey: dayKey
                )
            }
        } catch {
            reflectionState = .error
        }
    }

    // MARK: - Actions

    private func createEntry(
        from formData: JournalEntryFormData
    ) async throws {
        guard formData.isValid else {
            throw JournalEntrySaveError.invalidForm
        }

        let preparedFiles = try await fileStorage.preparePermanentCopies(
            from: formData.files
        )

        do {
            try Task.checkCancellation()

            guard isCreateSheetPresented else {
                throw CancellationError()
            }

            // No await between this pre-save and the final SwiftData save.
            if modelContext.hasChanges {
                try modelContext.save()
            }

            do {
                let now = Date.now

                let newEntry = JournalEntry(
                    title: formData.title.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ),
                    bodyText: formData.bodyText.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ),
                    entryDate: formData.entryDate,
                    createdAt: now,
                    updatedAt: now,
                    coverKey: formData.resolvedCoverKey
                )

                for (position, draft) in formData.photos.enumerated() {
                    guard case let .imported(imageData) = draft.source else {
                        throw JournalEntrySaveError.invalidForm
                    }

                    let photo = JournalPhoto(
                        id: draft.id,
                        position: position,
                        imageData: imageData,
                        thumbnailData: draft.thumbnailData,
                        entry: newEntry
                    )

                    newEntry.photos.append(photo)
                }

                for (position, draft) in formData.files.enumerated() {
                    guard case let .imported(importedFile) = draft,
                          let prepared = preparedFiles.first(
                            where: { $0.id == importedFile.id }
                          ) else {
                        throw JournalEntrySaveError.attachmentUnavailable
                    }

                    let file = JournalFile(
                        id: prepared.id,
                        displayName: prepared.displayName,
                        storedFileName: prepared.storedFileName,
                        contentTypeIdentifier: prepared.contentTypeIdentifier,
                        fileSize: prepared.fileSize,
                        position: position,
                        entry: newEntry
                    )

                    newEntry.files.append(file)
                }

                modelContext.insert(newEntry)
                try modelContext.save()

            } catch {
                // Only changes made after the successful pre-save are pending.
                modelContext.rollback()
                throw error
            }

        } catch {
            await fileStorage.removePermanentFiles(
                storedFileNames: preparedFiles.map(\.storedFileName)
            )

            throw error
        }

        isCreateSheetPresented = false
    }

    @MainActor
    private func deleteEntry(_ entry: JournalEntry) {
        defer {
            entryToDelete = nil
        }

        guard entry.modelContext != nil,
              !entry.isDeleted else {
            deleteErrorMessage =
            JournalEntrySaveError.entryUnavailable.localizedDescription
            return
        }

        do {
            if modelContext.hasChanges {
                try modelContext.save()
            }
        } catch {
            deleteErrorMessage = error.localizedDescription
            return
        }

        // Read filenames before deleting the models.
        let storedFileNames = entry.files.map(\.storedFileName)

        modelContext.delete(entry)

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deleteErrorMessage = error.localizedDescription
            return
        }

        // The database deletion has already succeeded.
        Task {
            await fileStorage.removePermanentFiles(
                storedFileNames: storedFileNames
            )
        }
    }

    private func closeFileSession() {
        guard let sessionID = fileSessionID else {
            return
        }

        fileSessionID = nil

        Task {
            await fileStorage.closeSession(id: sessionID)
        }
    }
}

// MARK: - Previews

#Preview("Entries") {
    JournalView()
        .modelContainer(PreviewContainer.container)
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("Journal - Mixed Covers") {
    let photoEntry = SampleData.journalEntryWithPhotoCover
    let entries = SampleData.journalEntries

    return JournalView()
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [photoEntry] + entries
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("Empty") {
    JournalView()
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: []
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("Journal - Photos Across Entries") {
    let now = Date.now
    let yesterday = Calendar.current.date(
        byAdding: .day,
        value: -1,
        to: now
    ) ?? now

    let firstEntry = SampleData.journalEntryWithPhotos
    firstEntry.title = "Today — Entry A"
    firstEntry.entryDate = now
    firstEntry.createdAt = yesterday

    let secondEntry = SampleData.journalEntryWithPhotos
    secondEntry.title = "Yesterday — Entry B"
    secondEntry.entryDate = yesterday
    secondEntry.createdAt = now

    return JournalView(displayMode: .photos)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [
                    secondEntry,
                    firstEntry
                ]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("Journal - Empty Photos") {
    JournalView(displayMode: .photos)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [],
                moods: []
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("Journal - Photos Dark Mode") {
    let entry = SampleData.journalEntryWithPhotos

    JournalView(displayMode: .photos)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
        .preferredColorScheme(.dark)
}

#Preview("On This Day - One Memory") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2026,
            month: 11,
            day: 19,
            hour: 12
        )
    )!

    let previousYear = calendar.date(
        from: DateComponents(
            year: 2025,
            month: 11,
            day: 19,
            hour: 9
        )
    )!

    let entry = JournalEntry(
        title: "A memory from last year",
        bodyText: "A lovely day worth remembering.",
        entryDate: previousYear
    )

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("On This Day - Multiple Years") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2026,
            month: 11,
            day: 19,
            hour: 12
        )
    )!

    let memories = [2025, 2023, 2024].map { (year: Int) in
        JournalEntry(
            title: "Memory from \(year)",
            bodyText: "An entry from November 19, \(year).",
            entryDate: calendar.date(
                from: DateComponents(
                    year: year,
                    month: 11,
                    day: 19,
                    hour: 9
                )
            )!
        )
    }

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: memories
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("On This Day - With Photo") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2026,
            month: 11,
            day: 19,
            hour: 12
        )
    )!

    let entry = SampleData.journalEntryWithPhotos

    entry.title = "Photo memory"

    entry.entryDate = calendar.date(
        from: DateComponents(
            year: 2025,
            month: 11,
            day: 19,
            hour: 9
        )
    )!

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("On This Day - No Matches") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2026,
            month: 11,
            day: 19,
            hour: 12
        )
    )!

    let entry = JournalEntry(
        title: "Different day",
        bodyText: "This entry should not appear in On This Day.",
        entryDate: calendar.date(
            from: DateComponents(
                year: 2025,
                month: 11,
                day: 18,
                hour: 9
            )
        )!
    )

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("On This Day - Leap Day") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2028,
            month: 2,
            day: 29,
            hour: 12
        )
    )!

    let entry = JournalEntry(
        title: "Leap day memory",
        bodyText: "February 29 should match February 29 only.",
        entryDate: calendar.date(
            from: DateComponents(
                year: 2024,
                month: 2,
                day: 29,
                hour: 9
            )
        )!
    )

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
}

#Preview("On This Day - Dark Mode") {
    let calendar = Calendar.current

    let referenceDate = calendar.date(
        from: DateComponents(
            year: 2026,
            month: 11,
            day: 19,
            hour: 12
        )
    )!

    let entry = JournalEntry(
        title: "A memory in dark mode",
        bodyText: "Checking the appearance of the memory card.",
        entryDate: calendar.date(
            from: DateComponents(
                year: 2025,
                month: 11,
                day: 19,
                hour: 9
            )
        )!
    )

    return JournalView(previewReferenceDate: referenceDate)
        .modelContainer(
            PreviewContainer.make(
                tasks: [],
                journalEntries: [entry]
            )
        )
        .font(AppTheme.Typography.body)
        .tint(AppTheme.accent)
        .preferredColorScheme(.dark)
}

#Preview("Daily Reflection - Completed Today") {
    let referenceDate = Date.now

    let reflection = DailyReflection(
        dayKey: MoodDayKey.make(
            for: referenceDate
        ),
        wentWell: "I made progress with SwiftUI.",
        wasChallenging: "Understanding navigation.",
        gratefulFor: "My family and the opportunity to learn."
    )

    JournalView(
        previewReferenceDate: referenceDate
    )
    .modelContainer(
        PreviewContainer.make(
            tasks: [],
            journalEntries: [],
            reflections: [reflection]
        )
    )
    .font(AppTheme.Typography.body)
    .tint(AppTheme.accent)
}
