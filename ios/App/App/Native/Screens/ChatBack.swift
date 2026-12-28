import CasyCore
import CasyUI
import SwiftUI
import UIKit

/// The agreed date sent back to the chat it started in (#274): the message
/// as it will look there, a sent bubble ("Vi ses fredag 14. marts kl. 19")
/// typed in as it appears, with the event its link leads to under the words.
/// A tap opens the share sheet with the words and the event's link: everyone
/// in the chat is in the group already, so the link opens the event itself
/// in the app (`/events/<id>`, in the association file).
struct ChatBack: View {
    let event: SuggestedEvent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var typed = false
    @State private var sharing = false

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    private var message: String? {
        event.currentDate.map { seeYouMessage(event.settings.kind, start: $0.start, end: $0.end, lang, repeating: event.settings.repeat?.rule) }
    }

    var body: some View {
        if let message {
            Button { share(message) } label: {
                HStack(alignment: .bottom, spacing: 10) {
                    Spacer(minLength: 24)
                    ZStack(alignment: .bottomTrailing) {
                        if typed {
                            bubble(message)
                                .transition(
                                    .asymmetric(
                                        insertion: .scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity),
                                        removal: .identity))
                        } else {
                            TypingDots()
                                .transition(.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity))
                        }
                    }
                    Circle()
                        .fill(Theme.cta.color)
                        .frame(width: 36, height: 36)
                        .overlay {
                            if sharing {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "arrow.up").font(.casy(size: 17, weight: .bold)).foregroundStyle(.white)
                            }
                        }
                }
                .contentShape(Rectangle())
            }
            .overlay(alignment: .bottomTrailing) {
                // Under the bubble, as Messages says "Leveret": what a tap does.
                Text(CasyStrings.chatBackSend)
                    .font(.casy(size: 12))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.trailing, 46)
                    .offset(y: 18)
                    .opacity(typed ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.bottom, 18)
            .buttonStyle(.card)
            .disabled(sharing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CasyStrings.chatBackSend)
            .accessibilityValue(message)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("chatBack")
            .task {
                if reduceMotion || typed {
                    typed = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { typed = true }
            }
        }
    }

    /// The message as a sent bubble: the words, and where the link goes under them.
    private func bubble(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: message)
                .font(.casy(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            // The link that goes with it: to the event.
            HStack(spacing: 4) {
                LucideIcon("link-2", size: 11)
                Text(verbatim: event.title).lineLimit(1)
            }
            .font(.casy(size: 12))
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18,
                style: .continuous
            )
            .fill(Theme.cta.color))
    }

    private func share(_ message: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        sharing = true
        Task {
            defer { sharing = false }
            Self.send(message, link: Self.link(event.id), subject: event.title)
        }
    }

    /// The share sheet with a message and its link, for the group's chat.
    static func send(_ message: String, link: String, subject: String) {
        #if DEBUG
            if TestLaunch.isActive { HomeModel.shared.testAction = "chatBack \(message) \(link)" }
        #endif
        guard let top = top(), let url = URL(string: link) else { return }
        let sheet = UIActivityViewController(activityItems: [message, url], applicationActivities: nil)
        sheet.setValue(CasyStrings.eventTitle(subject), forKey: "subject")
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }

    /// The event's own link: it opens the event in the app.
    static func link(_ id: String) -> String {
        "https://vifinderligeendag.dk/events/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)"
    }

    private static func top() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// Someone typing, as Messages draws it: three dots rising in turn in a grey bubble.
private struct TypingDots: View {
    @State private var phase = 0.0

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Theme.mutedForeground.color)
                    .frame(width: 8, height: 8)
                    .offset(y: -3 * sin((phase - Double(i) * 0.33) * .pi * 2).clamped(0, 1))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Capsule().fill(Theme.secondary.color))
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}

extension Double {
    fileprivate func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}
