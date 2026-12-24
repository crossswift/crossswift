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
///
/// Guarantees a strict partial bijection between `old` and `new` occurrences
/// (disambiguating duplicate sibling keys in FIFO order so every unmatched old
/// item calls `removeOld` and zero zombie native views can leak), with an
/// `O(N)` prefix/suffix fast path and `O(M log M)` LIS minimal-move emission.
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
  if !trackOrder {
    var headForKey: [Key: Int] = [:]
    headForKey.reserveCapacity(old.count)
    var nextInBucket = [Int](repeating: -1, count: old.count)
    for oi in stride(from: old.count - 1, through: 0, by: -1) {
      if let k = oldKey(old[oi]) {
        nextInBucket[oi] = headForKey[k] ?? -1
        headForKey[k] = oi
      }
    }
    var result: [Output] = []
    result.reserveCapacity(new.count)
    for (index, child) in new.enumerated() {
      let key = newKey(child)
      if let oi = headForKey[key], oi != -1 {
        headForKey[key] = nextInBucket[oi]
        result.append(reconcileMatch(old[oi], child, index))
      } else {
        result.append(createNew(child, index))
      }
    }
    return result
  }

  var oldStart = 0
  var oldEnd = old.count
  var newStart = 0
  var newEnd = new.count

  var result: [Output] = []
  result.reserveCapacity(new.count)

  // 1. Common prefix fast path: zero allocations, zero moves.
  while oldStart < oldEnd && newStart < newEnd {
    guard let ok = oldKey(old[oldStart]), ok == newKey(new[newStart]) else { break }
    result.append(reconcileMatch(old[oldStart], new[newStart], newStart))
    oldStart += 1
    newStart += 1
  }

  // 2. Common suffix trim (reconciled after middle settles at final indices).
  while oldEnd > oldStart && newEnd > newStart {
    guard let ok = oldKey(old[oldEnd - 1]), ok == newKey(new[newEnd - 1]) else { break }
    oldEnd -= 1
    newEnd -= 1
  }

  let midOldCount = oldEnd - oldStart
  let midNewCount = newEnd - newStart

  // 3. Reconcile middle window.
  if midOldCount == 0 {
    for ni in newStart..<newEnd {
      result.append(createNew(new[ni], ni))
    }
  } else if midNewCount == 0 {
    for oi in stride(from: oldEnd - 1, through: oldStart, by: -1) {
      removeOld(old[oi])
    }
  } else {
    // FIFO per-key linked list over midOld so duplicate sibling keys match 1-to-1.
    var headForKey: [Key: Int] = [:]
    headForKey.reserveCapacity(midOldCount)
    var nextInBucket = [Int](repeating: -1, count: midOldCount)
    for rel in stride(from: midOldCount - 1, through: 0, by: -1) {
      if let k = oldKey(old[oldStart + rel]) {
        nextInBucket[rel] = headForKey[k] ?? -1
        headForKey[k] = rel
      }
    }

    var matchedOldRel = [Int](repeating: -1, count: midNewCount)
    var oldIsMatched = [Bool](repeating: false, count: midOldCount)
    for relNew in 0..<midNewCount {
      let k = newKey(new[newStart + relNew])
      if let relOld = headForKey[k], relOld != -1 {
        headForKey[k] = nextInBucket[relOld]
        matchedOldRel[relNew] = relOld
        oldIsMatched[relOld] = true
      }
    }

    // Remove EVERY unmatched old child (including nil-keyed or excess duplicate keys)
    // in reverse order before emitting moves and inserts.
    for relOld in stride(from: midOldCount - 1, through: 0, by: -1) where !oldIsMatched[relOld] {
      removeOld(old[oldStart + relOld])
    }

    // Compress surviving matched old items to dense ranks 0..<survivingCount.
    var rankOfOldRel = [Int](repeating: -1, count: midOldCount)
    var survivingCount = 0
    for relOld in 0..<midOldCount where oldIsMatched[relOld] {
      rankOfOldRel[relOld] = survivingCount
      survivingCount += 1
    }

    var isKindChanged = [Bool](repeating: false, count: midNewCount)
    var lisInputNewIdx: [Int] = []
    var lisInputRanks: [Int] = []
    lisInputNewIdx.reserveCapacity(midNewCount)
    lisInputRanks.reserveCapacity(midNewCount)

    for relNew in 0..<midNewCount {
      let relOld = matchedOldRel[relNew]
      guard relOld != -1 else { continue }
      let changed = kindChanged(old[oldStart + relOld], new[newStart + relNew])
      isKindChanged[relNew] = changed
      if !changed {
        lisInputNewIdx.append(relNew)
        lisInputRanks.append(rankOfOldRel[relOld])
      }
    }

    // O(M log M) Longest Increasing Subsequence over surviving non-kind-changed ranks.
    var inLIS = [Bool](repeating: false, count: midNewCount)
    if !lisInputRanks.isEmpty {
      var tailPos: [Int] = [] // indices into lisInputRanks
      tailPos.reserveCapacity(lisInputRanks.count)
      var prevLink = [Int](repeating: -1, count: lisInputRanks.count)
      for i in 0..<lisInputRanks.count {
        let rank = lisInputRanks[i]
        var lo = 0
        var hi = tailPos.count
        while lo < hi {
          let mid = (lo + hi) >> 1
          if lisInputRanks[tailPos[mid]] < rank {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        if lo > 0 {
          prevLink[i] = tailPos[lo - 1]
        }
        if lo == tailPos.count {
          tailPos.append(i)
        } else {
          tailPos[lo] = i
        }
      }
      var cur = tailPos.last ?? -1
      while cur != -1 {
        inLIS[lisInputNewIdx[cur]] = true
        cur = prevLink[cur]
      }
    }

    // Right-to-left placement: LIS items never move; every non-LIS item moves or
    // inserts at `newStart + leftUnmovedCount` in O(1) amortized time.
    var unmoved = [Bool](repeating: true, count: survivingCount)
    var lastLISRank = survivingCount
    var leftUnmovedCount = survivingCount
    var midResults = [Output?](repeating: nil, count: midNewCount)

    for relNew in stride(from: midNewCount - 1, through: 0, by: -1) {
      let relOld = matchedOldRel[relNew]
      let newItem = new[newStart + relNew]
      if relOld == -1 {
        let targetIdx = newStart + leftUnmovedCount
        midResults[relNew] = createNew(newItem, targetIdx)
      } else if inLIS[relNew] {
        let rank = rankOfOldRel[relOld]
        while lastLISRank > rank {
          lastLISRank -= 1
          if unmoved[lastLISRank] {
            leftUnmovedCount -= 1
          }
        }
        midResults[relNew] = reconcileMatch(old[oldStart + relOld], newItem, newStart + leftUnmovedCount)
      } else {
        let rank = rankOfOldRel[relOld]
        unmoved[rank] = false
        if rank < lastLISRank {
          leftUnmovedCount -= 1
        }
        let targetIdx = newStart + leftUnmovedCount
        let oldItem = old[oldStart + relOld]
        if isKindChanged[relNew] {
          midResults[relNew] = reconcileMatch(oldItem, newItem, targetIdx)
        } else {
          moveOld(oldItem, targetIdx)
          midResults[relNew] = reconcileMatch(oldItem, newItem, targetIdx)
        }
      }
    }

    for item in midResults {
      if let item { result.append(item) }
    }
  }

  // 4. Reconcile suffix items at their final post-middle indices.
  let suffixCount = old.count - oldEnd
  for k in 0..<suffixCount {
    result.append(reconcileMatch(old[oldEnd + k], new[newEnd + k], newEnd + k))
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
