/// 名前を付けずに登録できる、お気に入りの仕上がり。登録した順に並び、同じ設定は重ねて持たない。
public struct PresetList: Equatable, Sendable {
    public static let limit = 5

    public private(set) var looks: [Look] = []

    /// 保存データから作るときは、使えない設定と上限を超えた分を取り除く。
    public init(_ looks: [Look] = []) {
        looks.forEach { add($0) }
    }

    public var isFull: Bool { looks.count >= Self.limit }

    /// 何も加工しない設定と、登録済みの設定は受け付けない。
    public func accepts(_ look: Look) -> Bool {
        !look.isOriginal && !looks.contains(look)
    }

    @discardableResult
    public mutating func add(_ look: Look) -> Bool {
        guard !isFull, accepts(look) else { return false }
        looks.append(look)
        return true
    }

    /// 並び順を変えずに入れ替える。
    @discardableResult
    public mutating func replace(_ old: Look, with new: Look) -> Bool {
        guard accepts(new), let index = looks.firstIndex(of: old) else { return false }
        looks[index] = new
        return true
    }

    public mutating func remove(_ look: Look) {
        looks.removeAll { $0 == look }
    }
}
