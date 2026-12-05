// Android sparse images: the format `fastboot flash` sends in pieces of at most the
// bootloader's max-download-size. fastboot.js splits a sparse image between chunks but never
// inside one, and img2simg (pmbootstrap) writes one RAW chunk per run of used blocks, which can
// be larger than the bootloader accepts in one piece. rechunk() rewrites those RAW chunks as
// several smaller ones. Nothing is copied: the result is a Blob of new headers and slices of
// the original.
// Plain promise chains, no async/await: the same file runs in tst_sitejs (QJSEngine).
const MAGIC = 0xed26ff3a;
const RAW = 0xcac1;
const FILE_HEADER = 28;
const CHUNK_HEADER = 12;
const WINDOW = 65536;

export function sparseHeader(blob) {
    if (blob.size < FILE_HEADER)
        return Promise.resolve(null);
    return blob.slice(0, FILE_HEADER).arrayBuffer().then((buf) => {
        const v = new DataView(buf);
        if (v.getUint32(0, true) !== MAGIC)
            return null;
        return {
            major: v.getUint16(4, true),
            fileHeaderSize: v.getUint16(8, true),
            chunkHeaderSize: v.getUint16(10, true),
            blockSize: v.getUint32(12, true),
            blocks: v.getUint32(16, true),
            chunks: v.getUint32(20, true),
        };
    });
}

function chunkHeader(type, blocks, totalBytes) {
    const b = new ArrayBuffer(CHUNK_HEADER);
    const v = new DataView(b);
    v.setUint16(0, type, true);
    v.setUint16(2, 0, true);
    v.setUint32(4, blocks, true);
    v.setUint32(8, totalBytes, true);
    return b;
}

// Resolves to {blob, chunks, split} with no RAW chunk carrying more than maxData bytes, or the
// input unchanged (split 0) when none does. Rejects a malformed image.
export function rechunk(blob, maxData) {
    return sparseHeader(blob).then((h) => {
        if (!h)
            throw new Error("not a sparse image");
        if (h.major !== 1 || h.chunkHeaderSize < CHUNK_HEADER || h.fileHeaderSize < FILE_HEADER)
            throw new Error("unsupported sparse image version");
        const blocksPerPiece = Math.max(1, Math.floor(maxData / h.blockSize));
        const parts = [];
        let pos = h.fileHeaderSize;
        let i = 0, chunks = 0, split = 0, blocksSeen = 0;
        // Chunk headers are read in 64 KiB windows: one read per chunk is slow on big images.
        let win = null, winStart = 0;

        const handle = (c) => {
            const dataStart = pos + h.chunkHeaderSize;
            const dataBytes = c.total - h.chunkHeaderSize;
            if (dataBytes < 0 || dataStart + dataBytes > blob.size)
                throw new Error("sparse image is truncated");
            if (c.type === RAW && dataBytes !== c.blocks * h.blockSize)
                throw new Error("bad RAW chunk size");
            if (c.type === RAW && c.blocks > blocksPerPiece) {
                for (let b = 0; b < c.blocks; b += blocksPerPiece) {
                    const n = Math.min(blocksPerPiece, c.blocks - b);
                    const bytes = n * h.blockSize;
                    const from = dataStart + b * h.blockSize;
                    parts.push(chunkHeader(RAW, n, CHUNK_HEADER + bytes), blob.slice(from, from + bytes));
                    chunks++;
                }
                split++;
            } else {
                // Re-written as a 12-byte header (drops any extra header bytes), data as a slice.
                parts.push(chunkHeader(c.type, c.blocks, CHUNK_HEADER + dataBytes), blob.slice(dataStart, dataStart + dataBytes));
                chunks++;
            }
            blocksSeen += c.blocks;
            pos = dataStart + dataBytes;
            i++;
        };

        const finish = () => {
            if (blocksSeen !== h.blocks)
                throw new Error(`sparse image covers ${blocksSeen} of ${h.blocks} blocks`);
            if (!split && h.chunkHeaderSize === CHUNK_HEADER && h.fileHeaderSize === FILE_HEADER)
                return { blob, chunks: h.chunks, split: 0 };
            const head = new ArrayBuffer(FILE_HEADER);
            const v = new DataView(head);
            v.setUint32(0, MAGIC, true);
            v.setUint16(4, 1, true);
            v.setUint16(6, 0, true);
            v.setUint16(8, FILE_HEADER, true);
            v.setUint16(10, CHUNK_HEADER, true);
            v.setUint32(12, h.blockSize, true);
            v.setUint32(16, h.blocks, true);
            v.setUint32(20, chunks, true);
            v.setUint32(24, 0, true);   // no image checksum: it would no longer match
            return { blob: new Blob([head].concat(parts)), chunks, split };
        };

        // Handles every chunk whose header is in the current window, then loads the next one.
        const run = () => {
            while (i < h.chunks) {
                if (pos + h.chunkHeaderSize > blob.size)
                    throw new Error("sparse image is truncated");
                if (!win || pos < winStart || pos + h.chunkHeaderSize > winStart + win.byteLength) {
                    winStart = pos;
                    return blob.slice(pos, Math.min(blob.size, pos + WINDOW)).arrayBuffer().then((buf) => {
                        win = new DataView(buf);
                        return run();
                    });
                }
                const o = pos - winStart;
                handle({ type: win.getUint16(o, true), blocks: win.getUint32(o + 4, true), total: win.getUint32(o + 8, true) });
            }
            return finish();
        };
        return run();
    });
}

// A raw image as a sparse image of RAW chunks of at most maxData bytes, built from slices of
// the original. fastboot.js would read a raw image larger than the download size into memory
// to convert it, which is not an option for a multi-gigabyte file system.
export function sparseFromRaw(blob, maxData, blockSize = 4096) {
    const blocksPerPiece = Math.max(1, Math.floor(maxData / blockSize));
    const blocks = Math.ceil(blob.size / blockSize);
    const parts = [];
    let chunks = 0;
    for (let b = 0; b < blocks; b += blocksPerPiece) {
        const n = Math.min(blocksPerPiece, blocks - b);
        const from = b * blockSize;
        const to = Math.min(blob.size, from + n * blockSize);
        parts.push(chunkHeader(RAW, n, CHUNK_HEADER + n * blockSize), blob.slice(from, to));
        if (to - from < n * blockSize)
            parts.push(new Uint8Array(n * blockSize - (to - from)));   // pad the last block
        chunks++;
    }
    const head = new ArrayBuffer(FILE_HEADER);
    const v = new DataView(head);
    v.setUint32(0, MAGIC, true);
    v.setUint16(4, 1, true);
    v.setUint16(6, 0, true);
    v.setUint16(8, FILE_HEADER, true);
    v.setUint16(10, CHUNK_HEADER, true);
    v.setUint32(12, blockSize, true);
    v.setUint32(16, blocks, true);
    v.setUint32(20, chunks, true);
    v.setUint32(24, 0, true);
    return new Blob([head].concat(parts));
}
