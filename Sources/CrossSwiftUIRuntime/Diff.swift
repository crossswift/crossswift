/// Allocates a fresh ``NodeID`` for a newly created element.

/// Emits the commands that build a brand-new subtree.

/// Reconciles one old/new pair and returns the mounted new element.

/// Reconciles a sibling list, emitting one remove per vanished subtree, one
/// move per reordered key, and a create/insert only for genuinely new keys.
struct NodeIDAllocator {
  private var next = 1
  // Reset before each reconciliation. Removals may not allocate any new ID.
  var structureChanged = false

  mutating func allocate() -> NodeID {
    structureChanged = true
    defer { next += 1 }
    return NodeID(rawValue: next)
  }
}
func createSubtree(
  _ element: Element,
  parent: NodeID?,
  index: Int,
  commands: inout [RenderCommand]?,
  allocator: inout NodeIDAllocator
) -> Element {
  var result = element
  mountSubtree(&result, parent: parent, index: index, commands: &commands, allocator: &allocator)
  return result
}

func mountSubtree(
  _ element: inout Element, parent: NodeID?, index: Int,
  commands: inout [RenderCommand]?, allocator: inout NodeIDAllocator
) {
  let id = allocator.allocate()
  element.id = id

  commands?.append(.create(id: id, kind: element.kind, props: element.props))
  commands?.append(.insert(id: id, parent: parent, index: index))
  commands?.append(.setFrame(id: id, frame: element.frame))

  for childIndex in element.children.indices {
    mountSubtree(
      &element.children[childIndex],
      parent: id,
      index: childIndex,
      commands: &commands,
      allocator: &allocator
    )
  }
}
func diffElement(
  old: Element?,
  new: Element,
  parent: NodeID?,
  index: Int,
  commands: inout [RenderCommand]?,
  allocator: inout NodeIDAllocator
) -> Element {
  var result = new
  reconcile(old: old, new: &result, parent: parent, index: index, commands: &commands,
            allocator: &allocator)
  return result
}

func reconcile(
  old: Element?, new: inout Element, parent: NodeID?, index: Int,
  commands: inout [RenderCommand]?, allocator: inout NodeIDAllocator
) {
  guard let old, old.key == new.key else {
    mountSubtree(
      &new,
      parent: parent,
      index: index,
      commands: &commands,
      allocator: &allocator
    )
    return
  }

  // Same key, different kind: the native control cannot be reused. Replace it
  // in place rather than trying to mutate one control into another.
  guard old.kind == new.kind else {
    commands?.append(.remove(id: old.id))
    mountSubtree(
      &new,
      parent: parent,
      index: index,
      commands: &commands,
      allocator: &allocator
    )
    return
  }
  if new.reusesLayout && old.id == new.id && (commands == nil || old.frame == new.frame) { return }
  new.id = old.id

  if commands != nil, old.props != new.props {
    commands?.append(.setProps(id: old.id, props: new.props))
  }
  if commands != nil, old.frame != new.frame {
    commands?.append(.setFrame(id: old.id, frame: new.frame))
  }

  if old.children.count == new.children.count
    && new.children.indices.allSatisfy({ i in
      // A reused node with the same mounted ID at the same index has
      // already passed the identity comparison during resolution.
      (new.children[i].reusesLayout && new.children[i].id.rawValue != 0
        && old.children[i].id == new.children[i].id)
        || old.children[i].key == new.children[i].key
    })
  {
    for i in new.children.indices {
      // A read-only check avoids copying the child buffer just to enter an
      // inout call that would immediately return for a mounted subtree.
      if new.children[i].reusesLayout && old.children[i].id == new.children[i].id
        && old.children[i].kind == new.children[i].kind
        && (commands == nil || old.children[i].frame == new.children[i].frame) { continue }
      reconcile(old: old.children[i], new: &new.children[i], parent: old.id, index: i,
                commands: &commands, allocator: &allocator)
    }
  } else {
    allocator.structureChanged = true
    new.children = diffChildren(
      old: old.children, new: new.children, parent: old.id, commands: &commands,
      allocator: &allocator)
  }
}
/// Generic keyed sibling reconciliation shared by `Diff.swift` (Element tree)
/// and `NativeTreeSession` (retained native node arena).
func reconcileKeyedChildren<Key: Hashable, OldItem, NewItem, Output>(
  old: [OldItem],
  new: [NewItem],
  oldKey: (OldItem) -> Key?,
  newKey: (NewItem) -> Key,
  trackOrder: Bool,
  removeOld: (OldItem) -> Void,
  kindChanged: (OldItem, NewItem) -> Bool,
  moveOld: (OldItem, Int) -> Void,
  reconcileMatch: (OldItem, NewItem, Int) -> Output,
  createNew: (NewItem, Int) -> Output
) -> [Output] {
  var oldByKey: [Key: OldItem] = [:]
  oldByKey.reserveCapacity(old.count)
  for item in old {
    if let k = oldKey(item), oldByKey[k] == nil {
      oldByKey[k] = item
    }
  }

  var liveKeys: [Key]?
  if trackOrder {
    let newKeySet = Set(new.map(newKey))
    // Remove old-only children in reverse order before calculating moves and insertions.
    for item in old.reversed() {
      if let k = oldKey(item), !newKeySet.contains(k) {
        removeOld(item)
      }
    }
    liveKeys = old.compactMap { item -> Key? in
      guard let k = oldKey(item), newKeySet.contains(k) else { return nil }
      return k
    }
  }

  var result: [Output] = []
  result.reserveCapacity(new.count)

  for (index, child) in new.enumerated() {
    let key = newKey(child)
    if let oldChild = oldByKey.removeValue(forKey: key) {
      let currentPosition = liveKeys?.firstIndex(of: key) ?? index
      let replaced = kindChanged(oldChild, child)
      if !replaced && currentPosition != index {
        moveOld(oldChild, index)
        if let count = liveKeys?.count, currentPosition < count {
          liveKeys?.remove(at: currentPosition)
        }
        if let count = liveKeys?.count {
          liveKeys?.insert(key, at: min(index, count))
        }
      }
      let reconciled = reconcileMatch(oldChild, child, index)
      if replaced {
        if let pos = liveKeys?.firstIndex(of: key) {
          liveKeys?.remove(at: pos)
        }
        if let count = liveKeys?.count {
          liveKeys?.insert(key, at: min(index, count))
        }
      }
      result.append(reconciled)
    } else {
      let created = createNew(child, index)
      if let count = liveKeys?.count {
        liveKeys?.insert(key, at: min(index, count))
      }
      result.append(created)
    }
  }
  return result
}

private func diffChildren(
  old: [Element],
  new: [Element],
  parent: NodeID,
  commands: inout [RenderCommand]?,
  allocator: inout NodeIDAllocator
) -> [Element] {
  reconcileKeyedChildren(
    old: old,
    new: new,
    oldKey: { $0.key },
    newKey: { $0.key },
    trackOrder: commands != nil,
    removeOld: { commands?.append(.remove(id: $0.id)) },
    kindChanged: { $0.kind != $1.kind },
    moveOld: { commands?.append(.move(id: $0.id, parent: parent, index: $1)) },
    reconcileMatch: { oldChild, newChild, index in
      diffElement(
        old: oldChild,
        new: newChild,
        parent: parent,
        index: index,
        commands: &commands,
        allocator: &allocator
      )
    },
    createNew: { newChild, index in
      createSubtree(
        newChild,
        parent: parent,
        index: index,
        commands: &commands,
        allocator: &allocator
      )
    }
  )
}
