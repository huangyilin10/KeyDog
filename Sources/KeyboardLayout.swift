import CoreGraphics

/// Physical ANSI positions. The keyboard faces the dog, so the positions are
/// listed from the viewer's left to right with the spacebar nearest the dog.
struct TypingKey: Equatable, Hashable, Sendable {
    enum Side: Sendable { case left, right }

    let code: UInt16
    let label: String
    let side: Side
    let corners: [CGPoint]

    var center: CGPoint {
        CGPoint(x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2)
    }

    static func == (left: Self, right: Self) -> Bool { left.code == right.code }
    func hash(into hasher: inout Hasher) { hasher.combine(code) }

    static func at(code: UInt16) -> Self? { positions[code] }
    static let a = positions[0]!
    static let p = positions[35]!

    private typealias Cap = (code: UInt16, label: String, left: Int, right: Int)

    private static let positions: [UInt16: Self] = {
        let rows: [(top: Int, bottom: Int, leftCount: Int, caps: [Cap])] = [
            (591, 608, 3, [
                (124, "→", 236, 270), (125, "↓", 275, 308), (123, "←", 314, 347),
                (49, "空格", 392, 627)
            ]),
            (613, 633, 6, [
                (126, "↑", 194, 228), (44, "/", 301, 336), (47, ".", 340, 375),
                (43, ",", 380, 414), (46, "M", 419, 453), (45, "N", 459, 492),
                (11, "B", 498, 532), (9, "V", 537, 571), (8, "C", 576, 611),
                (7, "X", 615, 650), (6, "Z", 654, 689)
            ]),
            (636, 658, 7, [
                (36, "回车", 190, 274), (39, "'", 279, 314), (41, ";", 319, 354),
                (37, "L", 358, 394), (40, "K", 398, 433), (38, "J", 438, 473),
                (4, "H", 478, 513), (5, "G", 518, 552), (3, "F", 557, 592),
                (2, "D", 597, 632), (1, "S", 637, 672), (0, "A", 676, 712)
            ]),
            (661, 685, 8, [
                (42, "\\", 184, 242), (30, "]", 245, 282), (33, "[", 286, 322),
                (35, "P", 326, 362), (31, "O", 367, 402), (34, "I", 407, 442),
                (32, "U", 448, 483), (16, "Y", 488, 523), (17, "T", 528, 564),
                (15, "R", 568, 604), (14, "E", 609, 645), (13, "W", 649, 685),
                (12, "Q", 689, 726), (48, "Tab", 729, 787)
            ]),
            (688, 715, 8, [
                (51, "删除", 180, 259), (24, "=", 262, 300), (27, "-", 303, 340),
                (29, "0", 345, 381), (25, "9", 386, 422), (28, "8", 427, 462),
                (26, "7", 468, 503), (22, "6", 509, 544), (23, "5", 549, 586),
                (21, "4", 590, 627), (20, "3", 631, 668), (19, "2", 671, 709),
                (18, "1", 712, 750), (50, "`", 753, 790)
            ])
        ]
        let keys = rows.flatMap { row in
            row.caps.enumerated().map { index, cap in
                let top = Double(row.top + 1)
                let bottom = Double(row.bottom - 1)
                let left = Double(cap.left) + 1.5
                let right = Double(cap.right) - 1.5
                // The rows broaden toward the viewer. Follow that perspective for the pressed key.
                let skew = ((left + right) / 2 - 488) * 0.012
                let corners = [
                    CGPoint(x: left - skew, y: top), CGPoint(x: right - skew, y: top),
                    CGPoint(x: right + skew, y: bottom), CGPoint(x: left + skew, y: bottom)
                ]
                return Self(code: cap.code, label: cap.label, side: index < row.leftCount ? .left : .right,
                            corners: corners)
            }
        }
        return Dictionary(uniqueKeysWithValues: keys.map { ($0.code, $0) })
    }()
}
