/// `{"id": 1, "method": "block.create", "params": {...}}`
public struct ControlRequest: Hashable, Sendable, Encodable {
    public var id: UInt64
    public var call: ControlCall

    public init(id: UInt64, call: ControlCall) {
        self.id = id
        self.call = call
    }

    enum CodingKeys: String, CodingKey {
        case id, method, params
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(call.method, forKey: .method)
        switch call {
        case .hello(let p): try c.encode(p, forKey: .params)
        case .blockList, .blockUndoClose, .sessionList: break
        case .blockGet(let p): try c.encode(p, forKey: .params)
        case .blockClose(let p): try c.encode(p, forKey: .params)
        case .blockAttach(let p): try c.encode(p, forKey: .params)
        case .blockCreate(let p): try c.encode(p, forKey: .params)
        case .blockRename(let p): try c.encode(p, forKey: .params)
        case .blockUpload(let p): try c.encode(p, forKey: .params)
        case .blockDownload(let p): try c.encode(p, forKey: .params)
        case .blockWrite(let p): try c.encode(p, forKey: .params)
        case .sessionCreate(let p): try c.encode(p, forKey: .params)
        case .sessionDestroy(let p): try c.encode(p, forKey: .params)
        case .sessionView(let p): try c.encode(p, forKey: .params)
        case .sessionSetLabel(let p): try c.encode(p, forKey: .params)
        case .sessionNewWindow(let p): try c.encode(p, forKey: .params)
        case .sessionNewSplit(let p): try c.encode(p, forKey: .params)
        case .sessionCloseWindow(let p): try c.encode(p, forKey: .params)
        case .sessionSetWindowLabel(let p): try c.encode(p, forKey: .params)
        case .sessionMoveWindow(let p): try c.encode(p, forKey: .params)
        case .sessionFocusWindow(let p): try c.encode(p, forKey: .params)
        case .sessionFocusBlock(let p): try c.encode(p, forKey: .params)
        case .sessionFocusDirection(let p): try c.encode(p, forKey: .params)
        case .sessionFocusNextPane(let p): try c.encode(p, forKey: .params)
        case .sessionFocusPreviousPane(let p): try c.encode(p, forKey: .params)
        case .sessionFocusNextWindow(let p): try c.encode(p, forKey: .params)
        case .sessionFocusPreviousWindow(let p): try c.encode(p, forKey: .params)
        case .sessionZoomBlock(let p): try c.encode(p, forKey: .params)
        case .sessionResizePane(let p): try c.encode(p, forKey: .params)
        case .sessionBalanceWindow(let p): try c.encode(p, forKey: .params)
        case .sessionSwapBlocks(let p): try c.encode(p, forKey: .params)
        case .sessionMoveBlock(let p): try c.encode(p, forKey: .params)
        case .sessionDetachBlock(let p): try c.encode(p, forKey: .params)
        }
    }
}
