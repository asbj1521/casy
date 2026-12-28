import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Where an event is and a note about it (#340), for the event and not for one of its dates:
/// rows whoever runs it writes from the moment it is sent, each in a small sheet of its own.
/// Once written, that is the row, over what it is. Everyone else reads what is written. A
/// blind date (#311) has what you will do as well, and no note, for anyone on it to write.
struct PlaceNoteRows: View {
    let event: SuggestedEvent
    /// Over: only to read.
    var closed = false

    @State private var editing: EventEdit.What?
    @Environment(\.openURL) private var openURL

    private var writes: Bool { !closed && (event.blind != nil || runsEvent(event)) }
    private var shown: [EventEdit.What] {
        (event.blind != nil ? [.what, .place] : [.place, .note]).filter { writes || $0.written(on: event) != nil }
    }

    var body: some View {
        if !shown.isEmpty {
            CardList {
                ForEach(shown) { what in
                    row(what)
                    if what == .place, let place = event.place { maps(place) }
                }
            }
            .sheet(item: $editing) { what in
                EventEdit(event: event, editing: what).nativeSheetLook(NativePreferences.shared)
            }
        }
    }

    @ViewBuilder private func row(_ what: EventEdit.What) -> some View {
        let written = what.written(on: event)
        let card = CardRow(written ?? what.label, detail: written == nil ? nil : what.label, chevron: writes) {
            CardRowIcon(what.icon)
        } trailing: {
            if written == nil {
                Text(CasyStrings.blindAdd).font(.casy(size: 14)).foregroundStyle(Theme.primary.color)
            }
        }
        .environment(\.cardRowWrapsLabel, true)
        Group {
            if writes {
                Button { editing = what } label: { card }.buttonStyle(.cardRow)
            } else {
                card.accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("event.\(what.rawValue)")
    }

    /// The place looked up in Apple's Kort, never in a browser.
    private func maps(_ place: String) -> some View {
        Button {
            var link = URLComponents()
            link.scheme = "maps"
            link.host = ""
            link.queryItems = [URLQueryItem(name: "q", value: place)]
            if let url = link.url { openURL(url) }
        } label: {
            CardRow(CasyStrings.eventOpenMaps, icon: "map", tone: .primary)
        }
        .buttonStyle(.cardRow)
        .accessibilityIdentifier("event.maps")
    }
}

/// One of an event's details, written: what you will do, where, or a note.
struct EventEdit: View {
    enum What: String, Identifiable {
        case what, place, note
        var id: String { rawValue }

        var label: String {
            switch self {
            case .what: CasyStrings.blindWhat
            case .place: CasyStrings.blindWhere
            case .note: CasyStrings.eventNote
            }
        }

        var icon: String {
            switch self {
            case .what: "pencil"
            case .place: "map-pin"
            case .note: "sticky-note"
            }
        }

        /// The longest the server keeps (`MAX_EVENT_TITLE_LENGTH`, `MAX_PLACE_LENGTH`, `MAX_NOTE_LENGTH`).
        var most: Int {
            switch self {
            case .what: 60
            case .place: 100
            case .note: 500
            }
        }

        func written(on event: SuggestedEvent) -> String? {
            switch self {
            // Called what its group is until somebody writes it.
            case .what: event.blind?.named == true ? event.title : nil
            case .place: event.place
            case .note: event.note
            }
        }
    }

    let event: SuggestedEvent
    let editing: What

    @Environment(\.dismiss) private var dismiss
    @State private var words: String
    @State private var saving = false
    @State private var failure: String?
    @State private var contentHeight: CGFloat = 80

    init(event: SuggestedEvent, editing: What) {
        self.event = event
        self.editing = editing
        _words = State(initialValue: editing.written(on: event) ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    CasyField(
                        nil, text: $words, lines: editing == .note ? 4 : 1, accessibilityLabel: editing.label, autofocus: true
                    )
                    .onChange(of: words) { _, now in
                        if now.count > editing.most { words = String(now.prefix(editing.most)) }
                    }
                    .accessibilityIdentifier("eventEdit.field")
                    if let failure { Notice(failure, tone: .error).padding(.top, 12) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("eventEdit.screen")
            .casySheetBar(editing.label, close: CasyStrings.cancel, disabled: saving) { dismiss() }
            .safeAreaInset(edge: .bottom) {
                FlowButton(busy: saving, action: save) { Text(CasyStrings.save) }
                    .accessibilityIdentifier("eventEdit.save")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .sheetFits(contentHeight)
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        saving = true
        failure = nil
        // The others go as they are: the server keeps what it is given.
        func now(_ what: What) -> String {
            what == editing ? words.trimmingCharacters(in: .whitespacesAndNewlines) : what.written(on: event) ?? ""
        }
        let title = event.blind == nil ? nil : now(.what)
        let place = now(.place)
        let note = now(.note)
        Task {
            defer { saving = false }
            do {
                try await EventsModel.shared.change(CasyStrings.blindEditFailed) {
                    try await $0.editEvent(
                        event.id, title: title, place: place, note: note, errorMessage: CasyStrings.blindEditFailed)
                }
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
