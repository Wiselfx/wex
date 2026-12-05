import GhosttyVt

/// Bytes of a snapshot received so far, read by libghostty's decoder through a callback.
///
/// The decoder's reads are synchronous and must not run dry before FINISH: an empty read
/// means end-of-file to it. ``SnapshotStream`` only calls the decoder when its record index
/// says the bytes are buffered; if a read still finds nothing, this reports an error rather
/// than blocking the terminal's thread, and the stream is abandoned (the app resyncs).
final class SnapshotSource {
    private(set) var buffer: [UInt8] = []
    private(set) var position = 0
    var receivedAll = false
    private(set) var ranDry = false

    func append(_ bytes: [UInt8]) {
        buffer.append(contentsOf: bytes)
    }

    fileprivate func read(into destination: UnsafeMutablePointer<UInt8>, capacity: Int, count: UnsafeMutablePointer<Int>) -> Bool {
        let available = buffer.count - position
        guard available > 0 else {
            count.pointee = 0
            if receivedAll { return true }
            ranDry = true
            return false
        }
        let n = min(available, capacity)
        buffer.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            destination.update(from: base + position, count: n)
        }
        position += n
        count.pointee = n
        return true
    }

    /// A C reader bound to this source. The source must outlive the decoder using it.
    var reader: GhosttyReader {
        GhosttyReader(
            read: { userdata, destination, capacity, count in
                guard let userdata, let destination, let count else { return false }
                let source = Unmanaged<SnapshotSource>.fromOpaque(userdata).takeUnretainedValue()
                return source.read(into: destination, capacity: capacity, count: count)
            },
            userdata: Unmanaged.passUnretained(self).toOpaque()
        )
    }
}
