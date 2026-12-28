// Barcode reading for both scanners — the web app's (barcode_scan_controller)
// and the pocket app's (pocket.js) — so they read the same things the same
// way (docs/CATALOG.md, "Scanning US mass-markets"). zxing-cpp compiled to
// WebAssembly (zxing_reader.js / .wasm, zxing-wasm 3.1.6, served from our
// own assets so the pocket app scans offline), not the browser's
// BarcodeDetector: that can't read the 5-digit add-on beside a US
// mass-market's retail UPC, which is the only part of it that identifies
// the book — and it doesn't exist at all in Safari.
//
// Read as UPC-A through the EAN-13 reader, a UPC comes back as 13 digits
// with a leading 0; the add-on is reported apart, in `extra`.
(function () {
  let prepared = false;
  let canvas = null;

  function prepare(wasmUrl) {
    if (prepared) return;
    window.ZXingWASM.prepareZXingModule({
      overrides: { locateFile: (path, prefix) => (path.endsWith(".wasm") ? wasmUrl : prefix + path) },
    });
    prepared = true;
  }

  // The camera, asked for HD: at a phone's default 640x480 a UPC add-on's
  // bars are a pixel or two wide and read wrong (Beggars and Choosers'
  // 55010 as 25011 every time; from a full-size photo zxing reads it
  // right, 2026-11-08).
  const CAMERA = {
    video: {
      facingMode: "environment",
      width: { ideal: 1920 },
      height: { ideal: 1080 },
      advanced: [{ focusMode: "continuous" }],
    },
  };

  // One video frame -> zxing results, decoding the middle of the frame
  // (where the on-screen guide box is) at full resolution.
  async function readFrame(video) {
    const w = video.videoWidth, h = video.videoHeight;
    const cw = Math.round(w * 0.8), ch = Math.round(h * 0.6);
    canvas = canvas || document.createElement("canvas");
    canvas.width = cw;
    canvas.height = ch;
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    ctx.drawImage(video, (w - cw) / 2, (h - ch) / 2, cw, ch, 0, 0, cw, ch);
    const image = ctx.getImageData(0, 0, cw, ch);
    return window.ZXingWASM.readBarcodes(image, {
      formats: ["EAN13", "UPCA"], eanAddOnSymbol: "Read", tryHarder: true, maxNumberOfSymbols: 2,
    });
  }

  function addOnOf(result) {
    try {
      const addOn = JSON.parse(result.extra || "{}").EanAddOn;
      return /^(\d{2}|\d{5})$/.test(addOn || "") ? addOn : null;
    } catch (_) {
      return null;
    }
  }

  // zxing results -> { kind: "isbn", isbn } | { kind: "magazine", code } |
  // { kind: "upc", upc, addOn } | null. An ISBN wins; a UPC read with its
  // add-on beats one without. A magazine's is a 977 (its ISSN), or a UPC with
  // a two-digit add-on; a US paperback's add-on has five.
  function interpret(results) {
    let upc = null;
    for (const r of results || []) {
      const code = (r.text || "").slice(0, 13);
      if (/^97[89]\d{10}$/.test(code)) return { kind: "isbn", isbn: code };
      if (/^977\d{10}$/.test(code)) return { kind: "magazine", code };
      const digits = /^0\d{12}$/.test(code) ? code.slice(1) : (/^\d{12}$/.test(r.text || "") ? r.text : null);
      if (digits) {
        const addOn = addOnOf(r);
        if (!upc || (addOn && !upc.addOn)) upc = { kind: "upc", upc: digits, addOn };
      }
    }
    return upc && upc.addOn && upc.addOn.length === 2 ? { kind: "magazine", code: upc.upc, addOn: upc.addOn } : upc;
  }

  // Add-ons misread now and then (25011 for 55010, 2026-11-08), so one is
  // trusted only once the same five digits have been read twice. Fed each
  // frame's interpretation; -> the code to act on, or null to keep looking.
  function confirmer() {
    const seen = {};
    return function (code) {
      if (!code) return null;
      if (!code.addOn) return code.kind === "upc" ? null : code;
      const key = (code.upc || code.code) + " " + code.addOn;
      seen[key] = (seen[key] || 0) + 1;
      return seen[key] >= 2 ? code : null;
    };
  }

  window.OpsimathScan = { prepare, readFrame, interpret, confirmer, CAMERA };
})();
