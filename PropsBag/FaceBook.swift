import Foundation

// MARK: - The photo on the outside cards: whose is whose
// An NHL player's own photo on the cards that lead to his player card (the board, My Picks, Market Movers and
// Search), the same picture his card shows at the top. The addresses come with the five position rank tables the
// daily hockey job posts (PosRankMath.swift reads them); this file only decides which player of those tables a
// card means. It imports Foundation only, so Checks/face_book_check.swift builds it on its own with
// PosRankMath.swift. The website's page does the same in its FACE-CORE block; the rules are in
// props-board-site/tests/row_photo_contract.md.

/// Every ranked NHL player, by the ways his name can be written on the board.
struct FaceBook {
    struct Face: Equatable {
        let id: Int
        /// the club of his latest game, as the tables write it
        let club: String
        /// the photo's address; "" when the table has none for him
        let address: String
    }

    /// folded name -> the players who go by it (two players can share a name)
    private(set) var byName: [String: [Face]] = [:]
    /// how many players there are, and how many of them have a photo
    private(set) var players = 0
    private(set) var photos = 0

    init(tables: [PRTable]) {
        var seen = Set<Int>()
        for t in tables {
            for p in t.pl where seen.insert(p.id).inserted {
                let face = Face(id: p.id, club: p.t, address: FaceBook.safe(p.hs))
                players += 1
                if !face.address.isEmpty { photos += 1 }
                // his name as the table spells it, and the board's own spellings the table lists for him
                for key in Set([prFold(p.n)] + (t.al[String(p.id)] ?? [])) where !key.isEmpty {
                    byName[key, default: []].append(face)
                }
            }
        }
    }

    /// The photo that belongs to a card's player: the one ranked player under that name. When two share the name
    /// it is the one whose club is the card's; `club` is only asked then. nil when nobody fits, when it cannot be
    /// told which of two is meant, and when the player has no photo.
    func address(player: String, club: () -> String?) -> String? {
        let key = prFold(player)
        guard !key.isEmpty, let list = byName[key], !list.isEmpty else { return nil }
        let face: Face
        if list.count == 1 {
            face = list[0]
        } else {
            guard let ab = club(), !ab.isEmpty else { return nil }
            let mine = list.filter { $0.club == ab }
            guard mine.count == 1 else { return nil }
            face = mine[0]
        }
        return face.address.isEmpty ? nil : face.address
    }

    /// An address is only used when it is a plain https one: "https://", a host, a slash, then nothing but the plain
    /// characters a web address is written in, and no more than 300 characters in all. Anything else counts as no
    /// photo. The page uses the same rule (FACE_OK), so both show the same photos.
    static func safe(_ s: String) -> String {
        guard s.utf16.count <= 300, FaceBook.addressRule.firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) != nil else { return "" }
        return s
    }

    private static let addressRule = try! NSRegularExpression(
        pattern: #"\Ahttps://[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?(?::[0-9]{1,5})?/[!#$%&()*+,\-./0-9:;=?@A-Z\[\]_a-z~]*\z"#)
}
