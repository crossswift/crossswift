import CrossUIBridge
import XCTest

final class CrossUIBridgeTests: XCTestCase {
  private let testSchema = BridgeSchema(
    toolkitId: "test-toolkit",
    schemaVersion: 1,
    schemaHash: "sha256:0123456789abcdef"
  )

  // MARK: - Wire JSON Flat Tagged Encoding & Round-Trip

  func testFlatTaggedNativeValueJSONRoundTrip() throws {
    let vector = VectorLeafPayload(
      viewBoxWidth: 256,
      viewBoxHeight: 256,
      autoMirrorInRTL: true,
      layers: [
        VectorLayerPayload(
          svgPath: "M12 2L2 22h20Z",
          fillRule: "evenodd",
          fillColor: nil,
          fillCurrentContent: true,
          strokeColor: 0xFF112233,
          strokeCurrentContent: false,
          strokeWidth: 1.5
        )
      ]
    )

    let cases: [(NativeValue, String)] = [
      (.bool(true), #"{"t":"bool","b":true}"#),
      (.int(-42), #"{"t":"int","i":-42}"#),
      (.double(12.5), #"{"t":"double","d":12.5}"#),
      (.string("hi \"quoted\"\nline"), #"{"t":"string","s":"hi \"quoted\"\nline"}"#),
      (.stringList(["Alpha", "Beta \"2\""]), #"{"t":"stringList","sl":["Alpha","Beta \"2\""]}"#),
      (.color(0xFF336699), #"{"t":"color","c":4281558681}"#),
      (.enumCode(3), #"{"t":"enum","e":3}"#),
      (.handler(99), #"{"t":"handler","h":99}"#),
    ]

    for (val, expectedJSON) in cases {
      let encoded = NativeWireJSON.encodeValue(val)
      XCTAssertEqual(encoded, expectedJSON)
      let decoded = try NativeWireJSON.decodeValue(encoded)
      XCTAssertEqual(decoded, val)
    }

    let vectorJSON = NativeWireJSON.encodeValue(.vector(vector))
    XCTAssertTrue(vectorJSON.hasPrefix(#"{"t":"vector","v":{"viewBoxWidth":256.0"#))
    XCTAssertEqual(try NativeWireJSON.decodeValue(vectorJSON), .vector(vector))
  }

  func testBatchAndEventJSONRoundTrip() throws {
    let root = NativeNode(
      nodeId: 123456789012345,
      kindId: 1,
      props: [NativeProp(propId: 10, value: .string("Hello"))],
      modifiers: [
        NativeModifierOp(modifierId: 1, args: [.double(16)]),
        NativeModifierOp(modifierId: 2, args: [.color(0xFF00FF00)]),
        NativeModifierOp(modifierId: 1, args: [.double(8)]),
      ],
      slots: [
        NativeSlot(
          slotId: 5,
          children: [NativeNode(nodeId: 222, kindId: 2)]
        )
      ],
      children: [NativeNode(nodeId: 333, kindId: 3)]
    )
    let batch = NativeCommitBatch(
      schema: testSchema,
      sessionEpoch: 2,
      mode: "full",
      root: root,
      patches: [],
      ackEdits: [
        ControlledAck(
          sessionEpoch: 2,
          nodeId: 333,
          propId: 7,
          ackEditSeq: 4,
          stateRev: 1,
          forceOverride: true
        )
      ]
    )

    let batchJSON = NativeWireJSON.encodeBatch(batch)
    let decodedBatch = try NativeWireJSON.decodeBatch(batchJSON)
    XCTAssertEqual(decodedBatch, batch)

    let event = NativeHostEvent(
      sessionEpoch: 2,
      nodeId: 333,
      propId: 7,
      handlerToken: 42,
      localEditSeq: 5,
      isComposing: true,
      value: .string("nihao")
    )
    let eventJSON = NativeWireJSON.encodeEvent(event)
    let decodedEvent = try NativeWireJSON.decodeEvent(eventJSON)
    XCTAssertEqual(decodedEvent, event)
  }

  // MARK: - Handshake Validation & Dual-Side Abort

  func testSchemaHandshakeMismatchAbortsSession() throws {
    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1)
    }
    var terminatedError: BridgeError?
    session.onTerminate { terminatedError = $0 }

    let mismatched = BridgeSchema(
      toolkitId: testSchema.toolkitId,
      schemaVersion: testSchema.schemaVersion,
      schemaHash: "sha256:DIFFERENT"
    )

    XCTAssertThrowsError(try session.validateHandshake(hostSchema: mismatched)) { err in
      XCTAssertEqual(
        err as? BridgeError,
        .schemaMismatch(expected: testSchema, actual: mismatched)
      )
    }
    XCTAssertTrue(session.terminated)
    XCTAssertEqual(
      terminatedError,
      .schemaMismatch(expected: testSchema, actual: mismatched)
    )

    // Terminated session stops flushing batches and drops events.
    let batch = session.render(forceFull: true)
    XCTAssertEqual(batch.mode, "noop")
    XCTAssertNil(batch.root)
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: 1, propId: 1, handlerToken: 1)
      )
    )

    // Host side also aborts atomically on schema mismatch.
    let host = NativeHeadlessHost(hostSchema: mismatched)
    let validSession = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1)
    }
    let fullBatch = validSession.render()
    XCTAssertThrowsError(try host.applyBatch(fullBatch)) { err in
      XCTAssertEqual(
        err as? BridgeError,
        .schemaMismatch(expected: mismatched, actual: testSchema)
      )
    }
    XCTAssertTrue(host.terminated)
    XCTAssertNil(host.root)
  }

  // MARK: - Tri-State Diffing (noop / delta / full) & 70% Fallback Threshold

  func testTriStateDiffingAnd70PercentFallbackThreshold() throws {
    var labels = (0..<9).map { "Item \($0)" }
    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1, buildChildren: {
        labels.enumerated().map { idx, text in
          builder.emitNode(
            kindId: 2,
            explicitKey: "row-\(idx)",
            props: [NativeProp(propId: 1, value: .string(text))]
          )
        }
      })
    }
    try session.validateHandshake(hostSchema: testSchema)
    let host = NativeHeadlessHost(hostSchema: testSchema)

    // 1. Initial render -> full (10 total nodes: 1 root + 9 leaves)
    let initial = session.render()
    XCTAssertEqual(initial.mode, "full")
    XCTAssertNotNil(initial.root)
    try host.applyBatch(initial)
    XCTAssertEqual(host.root, session.currentRoot)

    // 2. No state change -> noop
    let noop = session.render()
    XCTAssertEqual(noop.mode, "noop")
    XCTAssertNil(noop.root)
    XCTAssertTrue(noop.patches.isEmpty)
    try host.applyBatch(noop)

    // 3. Single leaf change (1/10 = 10% < 70%) -> delta with 1 patch
    labels[3] = "Item 3 updated"
    let delta = session.render()
    XCTAssertEqual(delta.mode, "delta")
    XCTAssertNil(delta.root)
    XCTAssertEqual(delta.patches.count, 1)
    XCTAssertEqual(delta.patches[0].props, [NativeProp(propId: 1, value: .string("Item 3 updated"))])
    try host.applyBatch(delta)
    XCTAssertEqual(host.root, session.currentRoot)

    // 4. Bulk update >= 70% (7/10 = 70% >= 70%, total 10 >= 8) -> automatic full fallback
    for i in 0..<7 {
      labels[i] = "Bulk \(i)"
    }
    let fullFallback = session.render()
    XCTAssertEqual(fullFallback.mode, "full")
    XCTAssertNotNil(fullFallback.root)
    XCTAssertTrue(fullFallback.patches.isEmpty)
    try host.applyBatch(fullFallback)
    XCTAssertEqual(host.root, session.currentRoot)
  }

  func testLargeListDiffAcrossStructuralChanges() throws {
    var rows = (1...2000).map { NativeNode(nodeId: UInt64($0), kindId: 2) }
    let session = BridgeSession(schema: testSchema) { _ in
      NativeNode(nodeId: 0, kindId: 1, children: rows)
    }
    let host = NativeHeadlessHost(hostSchema: testSchema)
    let full = session.render()
    try host.applyBatch(full)
    rows[999] = NativeNode(nodeId: 1000, kindId: 2, props: [NativeProp(propId: 1, value: .string("你好"))])
    let delta = session.render()
    XCTAssertEqual(delta.patches.map(\.nodeId), [1000])
    XCTAssertLessThan(session.encodeBatchJSON(delta).utf8.count * 100, session.encodeBatchJSON(full).utf8.count)
    try host.applyBatch(delta)
    XCTAssertEqual(session.render().mode, "noop")
    rows.swapAt(4, 999)
    let moved = session.render()
    XCTAssertEqual(moved.mode, "delta")
    XCTAssertEqual(moved.patches.map(\.nodeId), [0])
    try host.applyBatch(moved)
    XCTAssertEqual(host.root, session.currentRoot)
    rows.removeLast(1500)
    let trimmed = session.render()
    XCTAssertEqual(trimmed.mode, "full")
    try host.applyBatch(trimmed)
    XCTAssertEqual(host.root, session.currentRoot)
  }

  // MARK: - Re-entrant Pass Limit (Max 8)

  func testReentrantPassCapAt8() {
    var observedCounter = 0
    var sessionRef: BridgeSession!
    let session = BridgeSession(schema: testSchema) { builder in
      observedCounter += 1
      // Unconditionally dirty on every pass to verify hard cap at 8.
      sessionRef.markDirty()
      return builder.emitNode(
        kindId: 1,
        props: [NativeProp(propId: 1, value: .int(observedCounter))]
      )
    }
    sessionRef = session

    let batch = session.render()
    XCTAssertEqual(session.lastRenderPassCount, 8)
    XCTAssertTrue(session.didHitReentrantPassLimit)
    XCTAssertEqual(observedCounter, 8)
    XCTAssertEqual(batch.root?.props, [NativeProp(propId: 1, value: .int(8))])
  }

  // MARK: - Ordered Modifier Chains & Named Slot NodeID Isolation

  func testOrderedModifierChainsPreserveDuplicatesAndOrder() {
    let chain = NativeModifierChain.empty
      .appending(modifierId: 1, args: [.double(16)]) // padding(16)
      .appending(modifierId: 2, args: [.color(0xFF112233)]) // background
      .appending(modifierId: 3, args: [.double(12)]) // clipRounded(12)
      .appending(modifierId: 1, args: [.double(8)]) // padding(8)

    let builder = NativeTreeBuilder()
    let node = builder.emitNode(kindId: 10, props: [], modifiers: chain)
    XCTAssertEqual(node.modifiers.map(\.modifierId), [1, 2, 3, 1])
    XCTAssertEqual(node.modifiers[0].args, [.double(16)])
    XCTAssertEqual(node.modifiers[3].args, [.double(8)])
  }

  func testNamedSlotNodeIdIsolationAndKeyedIdentityStability() {
    let builder = NativeTreeBuilder()
    let scaffold = builder.emitNode(
      kindId: 100,
      buildProps: { _, _ in [] },
      buildSlots: {
        [
          builder.withSlot(1) {
            [builder.emitNode(kindId: 200, props: [NativeProp(propId: 1, value: .string("Same"))])]
          },
          builder.withSlot(2) {
            [builder.emitNode(kindId: 200, props: [NativeProp(propId: 1, value: .string("Same"))])]
          },
        ]
      },
      buildChildren: {
        [builder.emitNode(kindId: 200, props: [NativeProp(propId: 1, value: .string("Same"))])]
      }
    )

    let slot1Id = scaffold.slots[0].children[0].nodeId
    let slot2Id = scaffold.slots[1].children[0].nodeId
    let childId = scaffold.children[0].nodeId
    XCTAssertNotEqual(slot1Id, slot2Id)
    XCTAssertNotEqual(slot1Id, childId)
    XCTAssertNotEqual(slot2Id, childId)

    // Verify 53-bit JS/ArkTS safe integer bound on all generated nodeIds.
    let maxSafeJSInt: UInt64 = (1 << 53) - 1
    XCTAssertLessThanOrEqual(scaffold.nodeId, maxSafeJSInt)
    XCTAssertLessThanOrEqual(slot1Id, maxSafeJSInt)
    XCTAssertLessThanOrEqual(slot2Id, maxSafeJSInt)
    XCTAssertLessThanOrEqual(childId, maxSafeJSInt)

    // Verify explicit key preserves nodeId across list reordering.
    var order = ["alpha", "beta", "gamma"]
    let session = BridgeSession(schema: testSchema) { b in
      b.emitNode(kindId: 1, buildChildren: {
        order.map { key in
          b.withKey(key) {
            b.emitNode(kindId: 2, props: [NativeProp(propId: 1, value: .string(key))])
          }
        }
      })
    }
    let firstRoot = session.render().root!
    let idsBefore = Dictionary(
      uniqueKeysWithValues: firstRoot.children.map {
        (extractString($0.props[0].value), $0.nodeId)
      }
    )

    order = ["gamma", "alpha", "beta"]
    let secondBatch = session.render()
    XCTAssertEqual(secondBatch.mode, "delta")
    let secondRoot = session.currentRoot!
    let idsAfter = Dictionary(
      uniqueKeysWithValues: secondRoot.children.map {
        (extractString($0.props[0].value), $0.nodeId)
      }
    )
    XCTAssertEqual(idsBefore, idsAfter)
  }

  // MARK: - Anti-Stale Event Guard & Session Epoch Recovery

  func testAntiStaleGuardAndSessionEpochRecovery() throws {
    var showButton = true
    var clicks = 0
    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1, buildChildren: {
        if showButton {
          return [
            builder.emitNode(
              kindId: 2,
              buildProps: { nodeId, b in
                let token = b.registerHandler(nodeId: nodeId, propId: 10) { _ in
                  clicks += 1
                }
                return [NativeProp(propId: 10, value: .handler(token))]
              }
            )
          ]
        }
        return []
      })
    }

    let host = NativeHeadlessHost(hostSchema: testSchema)
    let first = session.render()
    try host.applyBatch(first)
    let buttonNode = first.root!.children[0]
    guard case .handler(let token1) = buttonNode.props[0].value else {
      return XCTFail("Expected handler token")
    }

    // Valid event in epoch 1 succeeds.
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: buttonNode.nodeId,
          propId: 10,
          handlerToken: token1
        )
      )
    )
    XCTAssertEqual(clicks, 1)

    // Wrong nodeId or wrong handlerToken or wrong epoch is rejected.
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: buttonNode.nodeId + 1, propId: 10, handlerToken: token1)
      )
    )
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: buttonNode.nodeId, propId: 10, handlerToken: token1 + 99)
      )
    )
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 2, nodeId: buttonNode.nodeId, propId: 10, handlerToken: token1)
      )
    )
    XCTAssertEqual(clicks, 1)

    // Unmount button -> in-flight click with old token is dropped.
    showButton = false
    _ = session.render()
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: buttonNode.nodeId, propId: 10, handlerToken: token1)
      )
    )
    XCTAssertEqual(clicks, 1)

    // Begin new session epoch (simulating host Activity/Page recreation):
    showButton = true
    session.beginNewSessionEpoch()
    XCTAssertEqual(session.sessionEpoch, 2)
    let resync = session.render()
    XCTAssertEqual(resync.mode, "full")
    XCTAssertEqual(resync.sessionEpoch, 2)
    try host.applyBatch(resync)
    XCTAssertEqual(host.sessionEpoch, 2)

    XCTAssertThrowsError(try host.applyBatch(first))
    XCTAssertEqual(host.sessionEpoch, 2)
    XCTAssertEqual(host.root, resync.root)

    // Old epoch 1 event is rejected even after remount; new epoch 2 token works.
    XCTAssertFalse(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: buttonNode.nodeId, propId: 10, handlerToken: token1)
      )
    )
    guard case .handler(let token2) = resync.root!.children[0].props[0].value else {
      return XCTFail("Expected handler token in epoch 2")
    }
    XCTAssertNotEqual(token1, token2)
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 2,
          nodeId: resync.root!.children[0].nodeId,
          propId: 10,
          handlerToken: token2
        )
      )
    )
    XCTAssertEqual(clicks, 2)
  }

  func testCloseReleasesMountAndRunsHooksOnce() throws {
    final class Model { var edits = 0 }
    var model: Model? = Model()
    let retainedModel = { [weak model] in model }
    let session = BridgeSession(schema: testSchema) { [model] builder in
      builder.emitNode(kindId: 1, buildProps: { id, b in
        let token = b.registerHandler(nodeId: id, propId: 2) { _ in model?.edits += 1 }
        return [NativeProp(propId: 2, value: .handler(token))]
      })
    }
    var errors: [BridgeError] = []
    session.onTerminate { errors.append($0) }
    let root = try XCTUnwrap(session.render().root)
    guard case .handler(let token) = root.props[0].value else { return XCTFail() }
    model = nil
    XCTAssertNotNil(retainedModel())
    session.close()
    session.close()
    XCTAssertNil(retainedModel())
    XCTAssertEqual(errors, [.sessionTerminated])
    XCTAssertFalse(session.dispatchEvent(NativeHostEvent(
      sessionEpoch: 1, nodeId: root.nodeId, propId: 2, handlerToken: token)))
    XCTAssertEqual(session.render(forceFull: true).mode, "noop")
    XCTAssertNil(session.currentRoot)
  }

  func testLateFormattingDoesNotOverwriteNewerInputAndRemovalDropsLocalValue() throws {
    var mounted = true
    var value = ""
    var updates = 0
    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(kindId: 1, buildProps: { id, b in
        guard mounted else { return [] }
        let token = b.registerHandler(nodeId: id, propId: 2) { event in
          updates += 1
          if case .string(let text) = event.value { value = text.uppercased() }
        }
        return [NativeProp(propId: 1, value: .string(value)), NativeProp(propId: 2, value: .handler(token))]
      })
    }
    let host = NativeHeadlessHost(hostSchema: testSchema)
    try host.applyBatch(session.render())
    let root = try XCTUnwrap(host.root)
    guard case .handler(let token) = root.props[1].value else { return XCTFail() }
    let edit = host.simulateUserEdit(nodeId: root.nodeId, propId: 1, handlerToken: token, newValue: .string("a"))
    XCTAssertTrue(session.dispatchEvent(edit))
    XCTAssertFalse(session.dispatchEvent(edit))
    XCTAssertEqual(updates, 1)
    let delayed = session.render()
    XCTAssertEqual(delayed.ackEdits.first?.forceOverride, true)
    _ = host.simulateUserEdit(nodeId: root.nodeId, propId: 1, handlerToken: token,
      newValue: .string("ab"), isComposing: true)
    try host.applyBatch(delayed)
    XCTAssertEqual(host.displayedValue(nodeId: root.nodeId, propId: 1), .string("ab"))
    mounted = false
    try host.applyBatch(session.render())
    XCTAssertNil(host.displayedValue(nodeId: root.nodeId, propId: 1))
    mounted = true
    try host.applyBatch(session.render())
    XCTAssertEqual(host.displayedValue(nodeId: root.nodeId, propId: 1), .string("A"))
  }

  // MARK: - Controlled Write-Back, ackEditSeq, stateRev Idempotency & IME Composing

  func testControlledWriteBackAndIMECompositionProtection() throws {
    var textValue = ""
    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(
        kindId: 50,
        buildProps: { nodeId, b in
          let token = b.registerHandler(nodeId: nodeId, propId: 1) { event in
            if case .string(let s)? = event.value {
              // Simulate formatter that uppercases non-composing text (max 5 chars).
              if event.isComposing {
                textValue = s
              } else {
                textValue = String(s.uppercased().prefix(5))
              }
            }
          }
          return [
            NativeProp(propId: 1, value: .string(textValue)),
            NativeProp(propId: 2, value: .handler(token)),
          ]
        }
      )
    }

    let host = NativeHeadlessHost(hostSchema: testSchema)
    let first = session.render()
    try host.applyBatch(first)
    let inputId = first.root!.nodeId
    guard case .handler(let token) = first.root!.props[1].value else {
      return XCTFail("Expected handler token")
    }

    // 1. User types "a" (editSeq=1) and immediately types "ab" (editSeq=2) before batch for 1 returns.
    let edit1 = host.simulateUserEdit(
      nodeId: inputId, propId: 1, handlerToken: token, newValue: .string("a"), isComposing: false
    )
    let edit2 = host.simulateUserEdit(
      nodeId: inputId, propId: 1, handlerToken: token, newValue: .string("ab"), isComposing: false
    )

    // Process ONLY edit1 on Swift side (imagine edit1 echoed back without override):
    // First test exact echo scenario where Swift keeps "a" as-is:
    var echoText = ""
    let echoSession = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(
        kindId: 50,
        buildProps: { nodeId, b in
          let tok = b.registerHandler(nodeId: nodeId, propId: 1) { event in
            if case .string(let s)? = event.value { echoText = s }
          }
          return [
            NativeProp(propId: 1, value: .string(echoText)),
            NativeProp(propId: 2, value: .handler(tok)),
          ]
        }
      )
    }
    let echoHost = NativeHeadlessHost(hostSchema: testSchema)
    let echoInit = echoSession.render()
    try echoHost.applyBatch(echoInit)
    let echoId = echoInit.root!.nodeId
    guard case .handler(let echoTok) = echoInit.root!.props[1].value else {
      return XCTFail("Expected handler token")
    }
    let e1 = echoHost.simulateUserEdit(
      nodeId: echoId, propId: 1, handlerToken: echoTok, newValue: .string("a")
    )
    _ = echoHost.simulateUserEdit(
      nodeId: echoId, propId: 1, handlerToken: echoTok, newValue: .string("ab")
    )
    XCTAssertTrue(echoSession.dispatchEvent(e1))
    let echoBatch1 = echoSession.render()
    XCTAssertEqual(echoBatch1.ackEdits.count, 1)
    XCTAssertEqual(echoBatch1.ackEdits[0].ackEditSeq, 1)
    XCTAssertFalse(echoBatch1.ackEdits[0].forceOverride)
    try echoHost.applyBatch(echoBatch1)
    // Stale echo (ackEditSeq=1 < localEditSeq=2) MUST NOT clobber "ab"!
    XCTAssertEqual(echoHost.displayedValue(nodeId: echoId, propId: 1), .string("ab"))

    // 2. IME composition: even if Swift disagrees with composing text, routine validation
    // MUST NOT emit forceOverride = true while isComposing == true!
    _ = edit1
    XCTAssertTrue(session.dispatchEvent(edit2))
    let formattedBatch = session.render()
    XCTAssertEqual(formattedBatch.ackEdits.count, 1)
    XCTAssertTrue(formattedBatch.ackEdits[0].forceOverride)
    XCTAssertEqual(formattedBatch.ackEdits[0].stateRev, 1)
    try host.applyBatch(formattedBatch)
    // Non-composing formatter overrode "ab" -> "AB" with zero echo loop.
    XCTAssertEqual(host.displayedValue(nodeId: inputId, propId: 1), .string("AB"))
    XCTAssertEqual(host.echoedOnChangeCount, 0)

    // Now user enters IME composing region:
    let composingEvent = host.simulateUserEdit(
      nodeId: inputId,
      propId: 1,
      handlerToken: token,
      newValue: .string("ABni'hao"),
      isComposing: true
    )
    // Even if Swift truncates internally while composing:
    XCTAssertTrue(session.dispatchEvent(composingEvent))
    textValue = "AB" // suppose validation refused to accept composing string
    let composingBatch = session.render()
    XCTAssertEqual(composingBatch.ackEdits.count, 1)
    XCTAssertFalse(composingBatch.ackEdits[0].forceOverride)
    try host.applyBatch(composingBatch)
    // Composing text MUST remain undisturbed on host!
    XCTAssertEqual(host.displayedValue(nodeId: inputId, propId: 1), .string("ABni'hao"))

    // 3. Explicit external reset (`requestForceOverride`) safely terminates composition & overrides:
    textValue = ""
    session.requestForceOverride(nodeId: inputId, propId: 1)
    let resetBatch = session.render()
    XCTAssertEqual(resetBatch.ackEdits.count, 1)
    XCTAssertTrue(resetBatch.ackEdits[0].forceOverride)
    XCTAssertEqual(resetBatch.ackEdits[0].stateRev, 2)
    try host.applyBatch(resetBatch)
    XCTAssertEqual(host.displayedValue(nodeId: inputId, propId: 1), .string(""))

    // 4. Full snapshot resync MUST NOT replay old forceOverride after user types new text!
    _ = host.simulateUserEdit(
      nodeId: inputId,
      propId: 1,
      handlerToken: token,
      newValue: .string("fresh"),
      isComposing: false
    )
    let fullResync = session.render(forceFull: true)
    XCTAssertEqual(fullResync.mode, "full")
    try host.applyBatch(fullResync)
    XCTAssertEqual(host.displayedValue(nodeId: inputId, propId: 1), .string("fresh"))
  }

  func testIndependentControlledPropsOnSameNodeAndModifierClickStability() throws {
    var startVal = 10.0
    var endVal = 90.0
    var modifierClicks = 0

    let session = BridgeSession(schema: testSchema) { builder in
      builder.emitNode(
        kindId: 60,
        modifiers: NativeModifierChain.empty.appendingHandler(modifierId: 7) { _ in
          modifierClicks += 1
        },
        buildProps: { nodeId, b in
          let startTok = b.registerHandler(nodeId: nodeId, propId: 1) { ev in
            if case .double(let v)? = ev.value { startVal = v }
          }
          let endTok = b.registerHandler(nodeId: nodeId, propId: 2) { ev in
            if case .double(let v)? = ev.value { endVal = v }
          }
          return [
            NativeProp(propId: 1, value: .double(startVal)),
            NativeProp(propId: 2, value: .double(endVal)),
            NativeProp(propId: 11, value: .handler(startTok)),
            NativeProp(propId: 12, value: .handler(endTok)),
          ]
        }
      )
    }

    let host = NativeHeadlessHost(hostSchema: testSchema)
    let initBatch = session.render()
    try host.applyBatch(initBatch)

    // Unchanged render with modifier handler must remain noop (stable handlerToken).
    let noopBatch = session.render()
    XCTAssertEqual(noopBatch.mode, "noop")

    let node = initBatch.root!
    guard case .handler(let modToken) = node.modifiers[0].args[0] else {
      return XCTFail("Expected modifier handler token")
    }
    // Modifier click fires with propId=0 or propId=modifierId.
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(sessionEpoch: 1, nodeId: node.nodeId, propId: 0, handlerToken: modToken)
      )
    )
    XCTAssertEqual(modifierClicks, 1)

    // Independent controlled props on the same nodeId maintain isolated localEditSeq.
    guard case .handler(let startTok) = node.props[2].value,
      case .handler(let endTok) = node.props[3].value
    else {
      return XCTFail("Expected controlled prop handler tokens")
    }
    let startEdit1 = host.simulateUserEdit(
      nodeId: node.nodeId, propId: 1, handlerToken: startTok, newValue: .double(20.0)
    )
    let endEdit1 = host.simulateUserEdit(
      nodeId: node.nodeId, propId: 2, handlerToken: endTok, newValue: .double(80.0)
    )
    let endEdit2 = host.simulateUserEdit(
      nodeId: node.nodeId, propId: 2, handlerToken: endTok, newValue: .double(75.0)
    )

    XCTAssertTrue(session.dispatchEvent(startEdit1))
    XCTAssertTrue(session.dispatchEvent(endEdit1))
    let batch = session.render()
    XCTAssertEqual(batch.ackEdits.count, 2)
    try host.applyBatch(batch)
    // propId 1 is caught up (ackEditSeq=1 == localEditSeq=1); propId 2 still has unacked edit 2 (75.0)!
    XCTAssertEqual(host.displayedValue(nodeId: node.nodeId, propId: 1), .double(20.0))
    XCTAssertEqual(host.displayedValue(nodeId: node.nodeId, propId: 2), .double(75.0))
    _ = endEdit2
  }

  private func extractString(_ value: NativeValue) -> String {
    if case .string(let s) = value { return s }
    return ""
  }
}
