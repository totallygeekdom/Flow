import SwiftUI

/// One row under a comment: a reply, folded replies (`id` is their parent's), or the next page.
struct ThreadRow {
    enum Kind: String { case reply, folded, more }

    let kind: Kind
    let id: String
    let count: Int
    let lines: ThreadLines

    /// A folded row has its parent's id, which a reply row has too.
    var key: String { "\(kind.rawValue) \(id)" }
}

/// Where one row of a reply thread sits, and the lines it draws, by column. Column 0 is the
/// top comment's picture; column N is the picture of a reply indented N steps.
struct ThreadLines {
    var column = 1
    var elbowFrom = 0
    var through: [Int] = []
    /// The line that drops from this row's own picture into its replies.
    var ownLine: Int?

    /// A picture and the space beside it.
    static let step: CGFloat = 42
    static let picture: CGFloat = 32
    static let spacing: CGFloat = 12
}

/// The lines of one row, drawn from the edge of the replies list, which starts at column 1.
struct ThreadLineShape: Shape {
    let lines: ThreadLines
    /// A label turns in at its middle; a reply at the middle of its picture.
    var atCentre = false

    func path(in rect: CGRect) -> Path {
        func x(_ column: Int) -> CGFloat { CGFloat(column - 1) * ThreadLines.step + ThreadLines.picture / 2 }
        var path = Path()
        for column in lines.through {
            path.move(to: CGPoint(x: x(column), y: rect.minY))
            path.addLine(to: CGPoint(x: x(column), y: rect.maxY))
        }
        let turn = atCentre ? rect.midY + ThreadLines.spacing / 2 : ThreadLines.spacing + ThreadLines.picture / 2
        let from = x(lines.elbowFrom)
        let radius: CGFloat = 10
        let end = CGFloat(lines.column - 1) * ThreadLines.step - 2
        path.move(to: CGPoint(x: from, y: rect.minY))
        if lines.column > lines.elbowFrom, end > from + radius {
            path.addLine(to: CGPoint(x: from, y: turn - radius))
            path.addQuadCurve(to: CGPoint(x: from + radius, y: turn), control: CGPoint(x: from, y: turn))
            path.addLine(to: CGPoint(x: end, y: turn))
        }
        if let own = lines.ownLine {
            path.move(to: CGPoint(x: x(own), y: ThreadLines.spacing + ThreadLines.picture))
            path.addLine(to: CGPoint(x: x(own), y: rect.maxY))
        }
        return path
    }
}
