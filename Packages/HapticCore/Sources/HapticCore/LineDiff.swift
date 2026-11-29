public struct DiffLine: Equatable, Sendable {
    public enum Kind: Sendable {
        case unchanged, added, removed, skipped
    }

    public let kind: Kind
    public let text: String
}

public func lineDiff(from old: String, to new: String, context: Int = 3) -> [DiffLine] {
    let before = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let after = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var removed: Set<Int> = []
    var inserted: Set<Int> = []
    for change in after.difference(from: before) {
        if case .remove(let offset, _, _) = change { removed.insert(offset) }
        if case .insert(let offset, _, _) = change { inserted.insert(offset) }
    }

    var lines: [DiffLine] = []
    var (i, j) = (0, 0)
    while i < before.count || j < after.count {
        if i < before.count, removed.contains(i) {
            lines.append(DiffLine(kind: .removed, text: before[i]))
            i += 1
        } else if j < after.count, inserted.contains(j) {
            lines.append(DiffLine(kind: .added, text: after[j]))
            j += 1
        } else {
            lines.append(DiffLine(kind: .unchanged, text: before[i]))
            i += 1
            j += 1
        }
    }

    let changes = lines.indices.filter { lines[$0].kind != .unchanged }
    var shown: [DiffLine] = []
    for (index, line) in lines.enumerated() {
        if changes.contains(where: { abs($0 - index) <= context }) {
            shown.append(line)
        } else if shown.last?.kind != .skipped {
            shown.append(DiffLine(kind: .skipped, text: ""))
        }
    }
    return shown
}
