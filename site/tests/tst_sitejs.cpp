// Runs the web installer's own JavaScript (site/js, site/vendor) in QJSEngine against reference
// tools: SHA-256 against QCryptographicHash, the Zstandard decoder against the zstd command, the
// sparse image rewriting against the expanded original, and the release asset lookup.
// The page's USB and browser storage parts are only exercised in a browser.
#include <QCryptographicHash>
#include <QJSEngine>
#include <QJSValue>
#include <QProcess>
#include <QRandomGenerator>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

class TstSiteJs : public QObject
{
    Q_OBJECT

    QJSEngine m_js;

    QJSValue module(const QString &file)
    {
        QJSValue m = m_js.importModule(QString::fromUtf8(SITE_DIR) + QLatin1Char('/') + file);
        if (m.isError())
            qWarning("%s: %s", qPrintable(file), qPrintable(m.toString()));
        return m;
    }

    QJSValue run(const QString &code)
    {
        QJSValue v = m_js.evaluate(code);
        if (v.isError())
            qWarning("%s (line %d)", qPrintable(v.toString()), v.property(QStringLiteral("lineNumber")).toInt());
        return v;
    }

    // Runs an async function and waits for its promise.
    QJSValue await(const QString &asyncFunction)
    {
        run(QStringLiteral("this.__done = false; this.__err = null; (%1)().then("
                           "(v) => { this.__value = v; this.__done = true; },"
                           "(e) => { this.__err = String(e && e.message || e); this.__done = true; })")
                .arg(asyncFunction));
        if (!QTest::qWaitFor([&] { return m_js.globalObject().property(QStringLiteral("__done")).toBool(); }, 30000)) {
            qWarning("async: no result after 30 s");
            return QJSValue();
        }
        const QJSValue err = m_js.globalObject().property(QStringLiteral("__err"));
        if (!err.isNull())
            qWarning("async: %s", qPrintable(err.toString()));
        return m_js.globalObject().property(QStringLiteral("__value"));
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_js.installExtensions(QJSEngine::ConsoleExtension);
        // A Blob as far as sparse.js uses one: parts, size, slice(), arrayBuffer().
        run(QStringLiteral(R"(
            var Blob = class {
                constructor(parts = []) {
                    const arrays = parts.map((p) => p instanceof Uint8Array ? p
                        : p instanceof ArrayBuffer ? new Uint8Array(p) : p.bytes);
                    const n = arrays.reduce((s, a) => s + a.length, 0);
                    this.bytes = new Uint8Array(n);
                    let o = 0;
                    for (const a of arrays) { this.bytes.set(a, o); o += a.length; }
                }
                get size() { return this.bytes.length; }
                slice(a, b) { return new Blob([this.bytes.slice(a, b)]); }
                arrayBuffer() { return Promise.resolve(this.bytes.slice().buffer); }
            };)"));
        // makeSparse(): a RAW chunk of 300 blocks, a FILL, a DONT_CARE and a small RAW chunk.
        run(QStringLiteral(R"(
            this.makeSparse = () => {
                const bs = 4096, parts = [];
                const head = new DataView(new ArrayBuffer(28));
                head.setUint32(0, 0xed26ff3a, true); head.setUint16(4, 1, true); head.setUint16(8, 28, true);
                head.setUint16(10, 12, true); head.setUint32(12, bs, true); head.setUint32(16, 300 + 5 + 7 + 3, true);
                head.setUint32(20, 4, true);
                parts.push(head.buffer);
                const ch = (type, blocks, data) => {
                    const v = new DataView(new ArrayBuffer(12));
                    v.setUint16(0, type, true); v.setUint32(4, blocks, true); v.setUint32(8, 12 + data.length, true);
                    parts.push(v.buffer, data);
                };
                const raw = new Uint8Array(300 * bs); for (let i = 0; i < raw.length; i++) raw[i] = (i * 31 + (i >> 12)) & 255;
                ch(0xcac1, 300, raw);
                ch(0xcac2, 5, new Uint8Array([1, 2, 3, 4]));
                ch(0xcac3, 7, new Uint8Array(0));
                const raw2 = new Uint8Array(3 * bs).fill(9);
                ch(0xcac1, 3, raw2);
                return new Blob(parts);
            };
            // The disk contents a sparse image describes (DONT_CARE as zeros).
            this.expand = (blob) => blob.arrayBuffer().then((buf) => {
                const u = new Uint8Array(buf), v = new DataView(buf);
                const bs = v.getUint32(12, true), blocks = v.getUint32(16, true), chunks = v.getUint32(20, true);
                const out = new Uint8Array(blocks * bs); let o = v.getUint16(8, true), at = 0, maxRaw = 0;
                for (let i = 0; i < chunks; i++) {
                    const type = v.getUint16(o, true), n = v.getUint32(o + 4, true), total = v.getUint32(o + 8, true);
                    const d = u.subarray(o + 12, o + total);
                    if (type === 0xcac1) { out.set(d, at * bs); maxRaw = Math.max(maxRaw, d.length); }
                    if (type === 0xcac2) for (let b = 0; b < n * bs; b += 4) out.set(d, at * bs + b);
                    at += n; o += total;
                }
                return { hex: new Sha.Sha256().update(out).hex(), blocks: at, chunks, maxRaw, end: o === u.length };
            });)"));
        const QJSValue sha = module(QStringLiteral("js/sha256.js"));
        const QJSValue sparse = module(QStringLiteral("js/sparse.js"));
        const QJSValue zstd = module(QStringLiteral("vendor/fzstd.mjs"));
        const QJSValue release = module(QStringLiteral("js/release.js"));
        QVERIFY(!sha.isError() && !sparse.isError() && !zstd.isError() && !release.isError());
        m_js.globalObject().setProperty(QStringLiteral("Sha"), sha);
        m_js.globalObject().setProperty(QStringLiteral("Sparse"), sparse);
        m_js.globalObject().setProperty(QStringLiteral("Zstd"), zstd);
        m_js.globalObject().setProperty(QStringLiteral("Release"), release);
    }

    void sha256Vectors()
    {
        // FIPS 180-4 examples.
        QCOMPARE(run(QStringLiteral("new Sha.Sha256().hex()")).toString(),
                 QStringLiteral("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));
        QCOMPARE(run(QStringLiteral("new Sha.Sha256().update(new Uint8Array([97,98,99])).hex()")).toString(),
                 QStringLiteral("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));
        QCOMPARE(run(QStringLiteral("const h = new Sha.Sha256(); const a = new Uint8Array(1000).fill(97);"
                                    "for (let i = 0; i < 1000; i++) h.update(a); h.hex()")).toString(),
                 QStringLiteral("cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"));
    }

    void sha256MatchesQtInPieces()
    {
        QByteArray data(3 * 1024 * 1024 + 77, Qt::Uninitialized);
        QRandomGenerator rng(7);
        for (char &c : data)
            c = char(rng.bounded(256));
        m_js.globalObject().setProperty(QStringLiteral("data"), m_js.toScriptValue(data));
        // Odd piece sizes cross the 64-byte block boundary everywhere.
        const QString js = run(QStringLiteral(
            "(() => { const u = new Uint8Array(data); const h = new Sha.Sha256(); let o = 0, n = 1;"
            "while (o < u.length) { const k = Math.min(n, u.length - o); h.update(u.subarray(o, o + k)); o += k; n = (n * 7 + 13) % 70001; }"
            "return h.hex(); })()")).toString();
        QCOMPARE(js, QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex()));
    }

    void zstdStreamMatchesTheTool()
    {
        const QString zstdTool = QStandardPaths::findExecutable(QStringLiteral("zstd"));
        if (zstdTool.isEmpty())
            QSKIP("zstd is not installed");
        // Compressible and incompressible runs, like a file system image.
        QByteArray data;
        QRandomGenerator rng(11);
        for (int i = 0; i < 60; i++) {
            QByteArray part(int(rng.bounded(20000, 200000)), Qt::Uninitialized);
            if (i % 3 == 0)
                part.fill(char(i));
            else
                for (char &c : part)
                    c = char(rng.bounded(i % 3 == 1 ? 256 : 4));
            data += part;
        }
        QTemporaryDir dir;
        QFile f(dir.filePath(QStringLiteral("x")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
        f.close();
        // The release settings: build-images.sh compresses with -19 -T0.
        QCOMPARE(QProcess::execute(zstdTool, {QStringLiteral("-q"), QStringLiteral("-19"), QStringLiteral("-T0"), QStringLiteral("-f"),
                                              f.fileName(), QStringLiteral("-o"), dir.filePath(QStringLiteral("x.zst"))}), 0);
        QFile z(dir.filePath(QStringLiteral("x.zst")));
        QVERIFY(z.open(QIODevice::ReadOnly));
        const QByteArray packed = z.readAll();
        m_js.globalObject().setProperty(QStringLiteral("packed"), m_js.toScriptValue(packed));
        // Fed in uneven pieces, as a file stream delivers them; output hashed as it comes.
        const QJSValue r = run(QStringLiteral(
            "(() => { const u = new Uint8Array(packed); const h = new Sha.Sha256(); const hin = new Sha.Sha256(); let n = 0;"
            "const d = new Zstd.Decompress((c) => { h.update(c); n += c.length; });"
            "let o = 0, k = 1000; while (o < u.length) { const e = Math.min(u.length, o + k); hin.update(u.subarray(o, e)); d.push(u.subarray(o, e), false); o = e; k = (k * 3 + 7) % 65536 + 1; }"
            "d.push(new Uint8Array(0), true); return [h.hex(), n, hin.hex()]; })()"));
        QCOMPARE(r.property(0).toString(), QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex()));
        QCOMPARE(r.property(1).toInt(), data.size());
        QCOMPARE(r.property(2).toString(), QString::fromLatin1(QCryptographicHash::hash(packed, QCryptographicHash::Sha256).toHex()));
    }

    void sparseRechunkKeepsTheImage()
    {
        const QJSValue r = await(QStringLiteral(
            "() => { const a = makeSparse(); let r, x;"
            "return Sparse.rechunk(a, 64 * 4096).then((res) => { r = res; return expand(a); })"
            ".then((ex) => { x = ex; return expand(r.blob); })"
            ".then((y) => [x.hex, y.hex, y.blocks, x.blocks, r.split, y.chunks, y.maxRaw, y.end, r.chunks]); }"));
        QVERIFY(!r.isUndefined());
        QCOMPARE(r.property(1).toString(), r.property(0).toString());   // same disk contents
        QCOMPARE(r.property(2).toInt(), r.property(3).toInt());
        QCOMPARE(r.property(4).toInt(), 1);                            // one chunk was split
        QCOMPARE(r.property(5).toInt(), 5 + 3);                        // 300 blocks -> 64*4 + 44, plus 3 others
        QVERIFY(r.property(6).toInt() <= 64 * 4096);
        QVERIFY(r.property(7).toBool());
        QCOMPARE(r.property(8).toInt(), 8);

        // Nothing to split: the same Blob comes back.
        const QJSValue same = await(QStringLiteral(
            "() => { const a = makeSparse(); return Sparse.rechunk(a, 512 * 4096).then((r) => [r.blob === a, r.split]); }"));
        QVERIFY(same.property(0).toBool());
        QCOMPARE(same.property(1).toInt(), 0);

        // Not sparse, or truncated: refused.
        const QJSValue bad = await(QStringLiteral(
            "() => { const out = []; const a = makeSparse();"
            "return Sparse.sparseHeader(new Blob([new Uint8Array(64)])).then((h) => { out.push(h);"
            "return Sparse.rechunk(a.slice(0, a.size - 100), 64 * 4096); })"
            ".then(() => { out.push('accepted'); return out; }, (e) => { out.push(e.message); return out; }); }"));
        QVERIFY(bad.property(0).isNull());
        QVERIFY(bad.property(1).toString().contains(QStringLiteral("truncated")));
    }

    void sparseFromRawKeepsTheImage()
    {
        // 10.5 blocks of data, 3 blocks per chunk: 4 chunks, the last one padded with zeros.
        const QJSValue r = await(QStringLiteral(
            "() => { const raw = new Uint8Array(4096 * 10 + 2048); for (let i = 0; i < raw.length; i++) raw[i] = (i * 7) & 255;"
            "const padded = new Uint8Array(4096 * 11); padded.set(raw);"
            "const s = Sparse.sparseFromRaw(new Blob([raw]), 3 * 4096);"
            "return expand(s).then((y) => [y.hex, new Sha.Sha256().update(padded).hex(), y.chunks, y.maxRaw, y.end, y.blocks]); }"));
        QVERIFY(!r.isUndefined());
        QCOMPARE(r.property(0).toString(), r.property(1).toString());
        QCOMPARE(r.property(2).toInt(), 4);
        QCOMPARE(r.property(3).toInt(), 3 * 4096);
        QVERIFY(r.property(4).toBool());
        QCOMPARE(r.property(5).toInt(), 11);
    }

    void releaseLookup()
    {
        // 0.7.3 lacks the boot image, so 0.7.2 is the newest complete release. (No "//" inside the
        // raw strings: moc reads it as a comment there and stops seeing the class.)
        const QJSValue r = run(QStringLiteral(R"((() => {
            const files = { boot: "vera-{version}-{device}-boot.img.zst", rootfs: "vera-{version}-{device}.img.zst" };
            const asset = (name) => ({ name, size: 10, digest: "sha256:ab", browser_download_url: "u/" + name });
            const list = [
                { tag_name: "v0.7.3", assets: [asset("vera-0.7.3-fairphone-fp4.img.zst")] },
                { tag_name: "v0.7.2", assets: [asset("vera-0.7.2-fairphone-fp4-boot.img.zst"), asset("vera-0.7.2-fairphone-fp4.img.zst"),
                                               asset("vera-0.7.2-pine64-pinephonepro.img.zst")] },
            ];
            const f = Release.findImages(list, "fairphone-fp4", files);
            const none = Release.findImages(list, "google-sargo", files);
            return [f.version, f.files.boot.name, f.files.rootfs.sha256, none === null];
        })())"));
        QCOMPARE(r.property(0).toString(), QStringLiteral("0.7.2"));
        QCOMPARE(r.property(1).toString(), QStringLiteral("vera-0.7.2-fairphone-fp4-boot.img.zst"));
        QCOMPARE(r.property(2).toString(), QStringLiteral("ab"));
        QVERIFY(r.property(3).toBool());
    }
};

QTEST_GUILESS_MAIN(TstSiteJs)
#include "tst_sitejs.moc"
