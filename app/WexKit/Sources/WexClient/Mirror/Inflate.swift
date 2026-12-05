import CZlib

/// Raw DEFLATE decompression (the data channel's `ChunkCompression.deflate`).
enum Inflate {
    struct Failure: Error, Hashable, Sendable {
        let code: Int32
    }

    /// Decompresses one standalone raw DEFLATE stream, appending to `output`.
    static func raw(_ input: [UInt8], into output: inout [UInt8]) throws(Failure) {
        var stream = z_stream()
        let initResult = inflateInit2_(&stream, -MAX_WBITS, zlibVersion(), Int32(MemoryLayout<z_stream>.size))
        guard initResult == Z_OK else { throw Failure(code: initResult) }
        defer { inflateEnd(&stream) }

        var chunk = [UInt8](repeating: 0, count: max(64 * 1024, input.count * 4))
        var status: Int32 = Z_OK
        var inputCopy = input
        inputCopy.withUnsafeMutableBufferPointer { src in
            stream.next_in = src.baseAddress
            stream.avail_in = uInt(src.count)
            while status == Z_OK {
                let produced: Int = chunk.withUnsafeMutableBufferPointer { dst in
                    stream.next_out = dst.baseAddress
                    stream.avail_out = uInt(dst.count)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return dst.count - Int(stream.avail_out)
                }
                output.append(contentsOf: chunk.prefix(produced))
                if status == Z_BUF_ERROR, stream.avail_in > 0 { status = Z_OK }
            }
        }
        guard status == Z_STREAM_END else { throw Failure(code: status) }
    }
}
