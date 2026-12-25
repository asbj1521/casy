import CasyAPI
import CasyUI
import SwiftUI

/// A group as its members (the web's GroupBubbles, `md`): their 32 point
/// pictures overlapping by 8, each ringed in the card's colour, the first
/// three full and two more fading away, paler and smaller; its own picture
/// instead when it has one, the users icon on orange-50 when it has nobody.
struct GroupBubbles: View {
    let members: [GroupMember]
    let picture: URL?

    private static let solid = 3
    private static let faded: [(opacity: Double, scale: Double)] = [(0.5, 0.88), (0.22, 0.76)]

    var body: some View {
        Group {
            if let picture {
                Avatar(name: "", index: 0, size: .medium, url: picture)
            } else if members.isEmpty {
                LucideIcon("users", size: 16)
                    .foregroundStyle(Theme.primary.color)
                    .frame(width: 32, height: 32)
                    .background(Theme.orange50.color, in: Circle())
            } else {
                let shown = Array(members.prefix(members.count > Self.solid ? Self.solid + Self.faded.count : Self.solid))
                HStack(spacing: -8) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, member in
                        let fade = i >= Self.solid ? Self.faded[i - Self.solid] : (opacity: 1, scale: 1)
                        Avatar(
                            name: member.name, index: i, size: .medium,
                            url: member.avatarUrl.flatMap(URL.init(string:))
                        )
                        .padding(2)
                        .background(Theme.card.color, in: Circle())
                        .padding(-2)
                        .opacity(fade.opacity)
                        .scaleEffect(fade.scale)
                        .zIndex(Double(-i))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
