//
//  HandoutHistory.swift
//  Handover
//
//  Created by JSilver on 12/27/26.
//

/// What the latest calls were given, so that what a caller did not stay for can
/// wait again. Whether an answer arrived is never said, only that its caller had
/// left before it.
public struct HandoutHistory<Item: Sendable>: Sendable {
    // MARK: - Property
    /// An agent on claude reads 10,000 UTF-16 units at once, the least of the
    /// backends. This leaves room for what a workflow says of the items.
    private static var sizeLimit: Int { 9_300 }
    private static var countLimit: Int { 200 }
    
    /// The latest is last. The items are held whole, since whoever keeps them
    /// lets go of older ones.
    private var given: [Handout<Item>] = []
    
    // MARK: - Initializer
    public init() {}
    
    // MARK: - Public
    /// The first of the items that wait under the name: as many as one call is
    /// given, and the first whatever it comes to. `size` is how many UTF-16
    /// units an item is as its reader gets it.
    public mutating func give(
        _ waiting: [Item],
        under name: String,
        to call: String,
        size: (Item) -> Int
    ) -> [Item] {
        guard !waiting.isEmpty else { return [] }
        
        var total = 0
        let fitting = waiting.prefix { item in
            total += size(item)
            
            return total <= Self.sizeLimit
        }
        let items = Array(waiting.prefix(max(1, fitting.count)))
        
        given.append(Handout(call: call, name: name, items: items))
        given.removeFirst(max(0, given.count - Self.countLimit))
        
        return items
    }
    
    /// The caller left before its answer. Nil where it was given nothing.
    public mutating func takeBack(from call: String) -> Handout<Item>? {
        guard let index = given.firstIndex(where: { handout in handout.call == call }) else { return nil }
        
        return given.remove(at: index)
    }
    
    // MARK: - Private
}
