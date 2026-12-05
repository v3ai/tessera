// Web installer worker: hashes a release file (.img.zst) and unpacks it into the page's private
// storage (Origin Private File System), in one pass and off the page's thread. The unpacked
// image (gigabytes for a system image) never has to fit in memory: fastboot reads it back in
// pieces.
//
// in:  {file: File, name: string}
// out: {type: "progress", read, total, written}
//      {type: "done", sha256, written}
//      {type: "error", message}
import { Decompress } from "../vendor/fzstd.mjs";
import { Sha256 } from "./sha256.js";

self.onmessage = async (ev) => {
    const { file, name } = ev.data;
    let access = null;
    try {
        const root = await navigator.storage.getDirectory();
        const handle = await root.getFileHandle(name, { create: true });
        access = await handle.createSyncAccessHandle();
        access.truncate(0);
        const hash = new Sha256();
        let written = 0, read = 0, lastReport = 0;
        const zstd = new Decompress((chunk) => {
            // Written at once: fzstd may reuse the memory of `chunk` for the next block.
            let off = 0;
            while (off < chunk.length)
                off += access.write(chunk.subarray(off), { at: written + off });
            written += chunk.length;
        });
        const reader = file.stream().getReader();
        for (;;) {
            const { value, done } = await reader.read();
            if (done)
                break;
            hash.update(value);
            zstd.push(value, false);
            read += value.length;
            if (read - lastReport > 8 * 1024 * 1024) {
                lastReport = read;
                self.postMessage({ type: "progress", read, total: file.size, written });
            }
        }
        zstd.push(new Uint8Array(0), true);
        access.flush();
        access.close();
        access = null;
        self.postMessage({ type: "done", sha256: hash.hex(), written });
    } catch (err) {
        if (access)
            access.close();
        self.postMessage({ type: "error", message: String(err && err.message || err) });
    }
};
