// avi_first_and_last_planes.ijm
// Choose a folder. For every .avi in it:
//   1. convert to 8-bit grayscale (MJPEG AVIs open as RGB)
//   2. left panel  = average of planes 5-15
//      right panel = average of 15th-to-last through 5th-to-last plane
//   3. measure, between those two averaged images:
//        - SHIFT: how far the prep moved (pixels), by FFT cross-correlation,
//                 sub-pixel, central region only (so static dark borders don't bias it)
//        - BRIGHTNESS: mean pixel intensity of the entire image at beg and at end, and % change
//   4. combine side by side with shared contrast, add labels + metrics (white text, top right)
//   5. save as <animal>_acq#FirstAndLastPlanes.jpg in the same folder
//   6. at the end, combine all the JPEGs from this run into one multi-page PDF:
//      <animal>_AllAcqsFirstAndLastPlanes.pdf
//        - page 1: summary explaining how the images, shift and mean brightness were made,
//                  plus a table (acq #, means, % change, shift) of acquisitions whose mean
//                  brightness increased by more than brightThresh %  (continues on extra pages if long)
//        - then one page per acquisition, ordered by animal then acq #
// e.g. 111126_ASW172E7_000_001_FULL.avi -> ASW172E7_acq1FirstAndLastPlanes.jpg
// animal = 2nd underscore section; acq# = section just before "FULL" (001 -> 1)
// Note: the PDF step uses Fiji's built-in Jython, so run this in Fiji (not plain ImageJ).

// Settings
var begStart = 5;          // left panel: first plane
var begStop = 15;          // left panel: last plane
var endFromLast1 = 15;     // right panel starts this many planes from the end (15th-to-last)
var endFromLast2 = 5;      // right panel ends this many planes from the end (5th-to-last)
var saturated = 0.35;      // % saturated pixels for contrast stretch
var makePDF = true;
var brightThresh = 20;     // summary table lists acqs with a mean brightness increase above this (%)
var cropFrac = 0.10;       // shift measurement ignores this fraction of each edge (static borders)
var maxShift = 40;         // largest shift (pixels) the measurement will look for
var stripH = 52;           // height of the black label strip added above the images

var peakX = 0;
var peakY = 0;

dir = getDirectory("Choose folder containing the .avi files");
list = getFileList(dir);
setBatchMode(true);
count = 0;
outKeys = newArray(list.length);
mAnimal = newArray(list.length);
mAcq = newArray(list.length);
mBeg = newArray(list.length);
mEnd = newArray(list.length);
mPct = newArray(list.length);
mShift = newArray(list.length);
firstAnimal = "";

for (i = 0; i < list.length; i++) {
    if (!endsWith(toLowerCase(list[i]), ".avi")) continue;

    path = dir + list[i];
    base = File.getNameWithoutExtension(path);   // e.g. 111126_ASW172E7_000_001_FULL

    parts = split(base, "_");
    if (parts.length < 3) {
        print("Skipping " + list[i] + " (unexpected file name)");
        continue;
    }
    animal = parts[1];                            // ASW172E7
    acq = parseInt(parts[parts.length - 2]);      // parseInt drops leading zeros
    if (isNaN(acq)) {
        print("Skipping " + list[i] + " (could not read acquisition number)");
        continue;
    }
    outName = animal + "_acq" + d2s(acq, 0) + "FirstAndLastPlanes";

    open(path);
    run("8-bit");
    origID = getImageID();
    n = nSlices;

    if (n < 20) {
        print("Skipping " + list[i] + " (only " + n + " planes)");
        close();
        continue;
    }

    // Left panel
    selectImage(origID);
    run("Z Project...", "start=" + begStart + " stop=" + begStop + " projection=[Average Intensity]");
    rename("beg");

    // Right panel
    selectImage(origID);
    run("Z Project...", "start=" + (n - endFromLast1 + 1) + " stop=" + (n - endFromLast2 + 1) + " projection=[Average Intensity]");
    rename("end");

    // ---- Metrics: overall brightness and shift ----
    selectImage("beg");
    getStatistics(area, meanBeg);
    selectImage("end");
    getStatistics(area, meanEnd);
    pctChange = (meanEnd - meanBeg) / meanBeg * 100;
    shiftPx = measureShift("beg", "end");

    sign = "";
    if (pctChange >= 0) sign = "+";
    line1 = "Shift beg-end: " + d2s(shiftPx, 1) + " px";
    line2 = "Mean brightness: " + d2s(meanBeg, 1) + " -> " + d2s(meanEnd, 1) + " (" + sign + d2s(pctChange, 1) + "%)";

    // Side by side, shared contrast, bake into RGB
    run("Combine...", "stack1=beg stack2=end");
    rename("combined");
    run("Enhance Contrast", "saturated=" + saturated);
    run("RGB Color");

    // Label strip on top
    w = getWidth();
    h = getHeight();
    setBackgroundColor(0, 0, 0);
    run("Canvas Size...", "width=" + w + " height=" + (h + stripH) + " position=Bottom-Center zero");
    setColor(255, 255, 255);
    setFont("SansSerif", 16);
    drawString("beg of acq " + acq, 5, 22);
    drawString("end of acq " + acq, w / 2 + 5, 22);

    // Metrics, right-aligned in the top right corner
    setFont("SansSerif", 13);
    drawString(line1, w - 5 - getStringWidth(line1), 22);
    drawString(line2, w - 5 - getStringWidth(line2), 44);

    saveAs("Jpeg", dir + outName + ".jpg");

    run("Close All");
    if (count == 0) firstAnimal = animal;
    outKeys[count] = animal + "_" + IJ.pad(acq, 5) + "|" + dir + outName + ".jpg";
    mAnimal[count] = animal;
    mAcq[count] = acq;
    mBeg[count] = meanBeg;
    mEnd[count] = meanEnd;
    mPct[count] = pctChange;
    mShift[count] = shiftPx;
    count++;
    print("Done: " + outName + "  |  " + line1 + "  |  " + line2);
}

// ---- Combine all JPEGs from this run into one multi-page PDF ----
if (makePDF && count > 0) {
    outKeys = Array.trim(outKeys, count);
    Array.sort(outKeys);                          // animal, then acq number

    fileList = "files = [";
    for (k = 0; k < count; k++) {
        p = substring(outKeys[k], indexOf(outKeys[k], "|") + 1);
        p = replace(p, "\\", "/");
        fileList = fileList + "'" + p + "'";
        if (k < count - 1) fileList = fileList + ", ";
    }
    fileList = fileList + "]\n";

    pdfPath = replace(dir, "\\", "/") + firstAnimal + "_AllAcqsFirstAndLastPlanes.pdf";
    // settings + per-acquisition metrics, handed to the Python PDF writer
    rowsStr = "rows = [";
    for (k = 0; k < count; k++) {
        rowsStr = rowsStr + "['" + mAnimal[k] + "', " + d2s(mAcq[k], 0) + ", " + d2s(mBeg[k], 4) + ", " + d2s(mEnd[k], 4) + ", " + d2s(mPct[k], 4) + ", " + d2s(mShift[k], 4) + "]";
        if (k < count - 1) rowsStr = rowsStr + ", ";
    }
    rowsStr = rowsStr + "]\n";

    pyBody = "out_path = '" + pdfPath + "'\n" + fileList + rowsStr;
    pyBody = pyBody + "begStart = " + d2s(begStart, 0) + "\n";
    pyBody = pyBody + "begStop = " + d2s(begStop, 0) + "\n";
    pyBody = pyBody + "endFromLast1 = " + d2s(endFromLast1, 0) + "\n";
    pyBody = pyBody + "endFromLast2 = " + d2s(endFromLast2, 0) + "\n";
    pyBody = pyBody + "saturated = " + d2s(saturated, 2) + "\n";
    pyBody = pyBody + "cropFrac = " + d2s(cropFrac, 3) + "\n";
    pyBody = pyBody + "maxShift = " + d2s(maxShift, 0) + "\n";
    pyBody = pyBody + "thresh = " + d2s(brightThresh, 0) + "\n";
    pyBody = pyBody + "import traceback\n";
    pyBody = pyBody + "import textwrap\n";
    pyBody = pyBody + "try:\n";
    pyBody = pyBody + "    def jpeg_info(data):\n";
    pyBody = pyBody + "        i = 2\n";
    pyBody = pyBody + "        n = len(data)\n";
    pyBody = pyBody + "        while i + 9 < n:\n";
    pyBody = pyBody + "            if data[i] != 0xFF:\n";
    pyBody = pyBody + "                i += 1\n";
    pyBody = pyBody + "                continue\n";
    pyBody = pyBody + "            m = data[i + 1]\n";
    pyBody = pyBody + "            if m == 0xFF:\n";
    pyBody = pyBody + "                i += 1\n";
    pyBody = pyBody + "                continue\n";
    pyBody = pyBody + "            if m in (0xC0, 0xC1, 0xC2):\n";
    pyBody = pyBody + "                h = data[i + 5] * 256 + data[i + 6]\n";
    pyBody = pyBody + "                w = data[i + 7] * 256 + data[i + 8]\n";
    pyBody = pyBody + "                return w, h, data[i + 9]\n";
    pyBody = pyBody + "            i += 2 + data[i + 2] * 256 + data[i + 3]\n";
    pyBody = pyBody + "        raise ValueError('no SOF marker found')\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def enc(s):\n";
    pyBody = pyBody + "        return s.encode('latin-1')\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def pesc(s):\n";
    pyBody = pyBody + "        return s.replace('\\\\', '\\\\\\\\').replace('(', '\\\\(').replace(')', '\\\\)')\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    # ---------- build the summary page(s) ----------\n";
    pyBody = pyBody + "    fh0 = open(files[0], 'rb')\n";
    pyBody = pyBody + "    w0 = jpeg_info(bytearray(fh0.read()))[0]\n";
    pyBody = pyBody + "    fh0.close()\n";
    pyBody = pyBody + "    pageW = max(w0, 612)\n";
    pyBody = pyBody + "    pageH = 612\n";
    pyBody = pyBody + "    M = 40\n";
    pyBody = pyBody + "    pages = []\n";
    pyBody = pyBody + "    cur = {'ops': [], 'y': pageH - M}\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def newpage():\n";
    pyBody = pyBody + "        pages.append(cur['ops'])\n";
    pyBody = pyBody + "        cur['ops'] = []\n";
    pyBody = pyBody + "        cur['y'] = pageH - M\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def text(x, y, s, bold, size):\n";
    pyBody = pyBody + "        font = 'F2' if bold else 'F1'\n";
    pyBody = pyBody + "        cur['ops'].append('BT /%s %s Tf 1 0 0 1 %.1f %.1f Tm (%s) Tj ET' % (font, size, x, y, pesc(s)))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def para(s, size=10, bold=False):\n";
    pyBody = pyBody + "        maxc = int((pageW - 2 * M) / (size * 0.52))\n";
    pyBody = pyBody + "        for ln in textwrap.wrap(s, maxc):\n";
    pyBody = pyBody + "            if cur['y'] - size * 1.4 < M:\n";
    pyBody = pyBody + "                newpage()\n";
    pyBody = pyBody + "            cur['y'] -= size * 1.4\n";
    pyBody = pyBody + "            text(M, cur['y'], ln, bold, size)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def heading(s):\n";
    pyBody = pyBody + "        if cur['y'] - 40 < M:\n";
    pyBody = pyBody + "            newpage()\n";
    pyBody = pyBody + "        cur['y'] -= 8\n";
    pyBody = pyBody + "        para(s, 11.5, True)\n";
    pyBody = pyBody + "        cur['y'] -= 2\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    rows.sort(key=lambda r: (r[0], r[1]))\n";
    pyBody = pyBody + "    hits = [r for r in rows if r[4] > thresh]\n";
    pyBody = pyBody + "    animals = sorted(set([r[0] for r in rows]))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    para('First and last planes: acquisition summary', 17, True)\n";
    pyBody = pyBody + "    cur['y'] -= 2\n";
    pyBody = pyBody + "    para('Animal: %s    |    Acquisitions processed: %d' % (', '.join(animals), len(rows)), 10)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    heading('How the images were made')\n";
    pyBody = pyBody + "    para('Each AVI was converted to 8-bit grayscale. The left panel of each page (labeled \"beg\") is the average-intensity projection of planes %d to %d. The right panel (\"end\") is the average-intensity projection of planes N-%d to N-%d, where N is the total number of planes in the acquisition (the last %d planes are skipped).' % (begStart, begStop, endFromLast1 - 1, endFromLast2 - 1, endFromLast2 - 1))\n";
    pyBody = pyBody + "    cur['y'] -= 3\n";
    pyBody = pyBody + "    para('The two averaged images were placed side by side and stretched together with a single shared contrast setting (%s%% saturated pixels), so brightness differences between beg and end are preserved. Each acquisition is one page of this PDF, ordered by animal and then acquisition number.' % saturated)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    heading('How mean brightness was calculated')\n";
    pyBody = pyBody + "    para('Mean brightness is the average pixel value (0-255 scale) over the entire averaged image, including the dark border regions, calculated separately for the beg image and the end image. Percent change = (end - beg) / beg x 100. Both values and the percent change are printed in the top right corner of each page.')\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    heading('How shift was calculated')\n";
    pyBody = pyBody + "    para('Shift is the lateral displacement of the preparation (in pixels) between the beg and end images, used as an indicator of recording-plane instability. Each averaged image is cropped to its central region (the outer %d%% of every edge is ignored so static dark borders do not bias the result), mean-subtracted, and zero-padded to a power-of-2 size. The beg image is then cross-correlated with the end image using FFT-based correlation. The correlation peak is located within +/-%d pixels of the center and refined to sub-pixel precision by fitting a parabola through the peak and its neighbors.' % (int(round(cropFrac * 100)), maxShift))\n";
    pyBody = pyBody + "    cur['y'] -= 3\n";
    pyBody = pyBody + "    para('Zero shift is calibrated by auto-correlating the beg image with itself. The reported value is the magnitude of the displacement, sqrt(dx^2 + dy^2). Only x/y movement is measured: a change in imaging depth (z) is not captured, and shifts larger than %d pixels cannot be measured reliably.' % maxShift)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    heading('Acquisitions with more than %s%% increase in mean brightness' % thresh)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    cols = [M + f * (pageW - 2 * M) for f in (0.0, 0.17, 0.30, 0.46, 0.62, 0.80)]\n";
    pyBody = pyBody + "    heads = ['Animal', 'Acq #', 'Mean beg', 'Mean end', '% change', 'Shift (px)']\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def table_header():\n";
    pyBody = pyBody + "        cur['y'] -= 15\n";
    pyBody = pyBody + "        for k in range(len(heads)):\n";
    pyBody = pyBody + "            text(cols[k], cur['y'], heads[k], True, 10)\n";
    pyBody = pyBody + "        cur['ops'].append('0.6 w %.1f %.1f m %.1f %.1f l S' % (M, cur['y'] - 4, pageW - M, cur['y'] - 4))\n";
    pyBody = pyBody + "        cur['y'] -= 4\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    if len(hits) == 0:\n";
    pyBody = pyBody + "        para('None of the %d acquisitions had a mean brightness increase greater than %s%%.' % (len(rows), thresh))\n";
    pyBody = pyBody + "    else:\n";
    pyBody = pyBody + "        para('%d of %d acquisitions are listed.' % (len(hits), len(rows)))\n";
    pyBody = pyBody + "        table_header()\n";
    pyBody = pyBody + "        for r in hits:\n";
    pyBody = pyBody + "            if cur['y'] - 15 < M:\n";
    pyBody = pyBody + "                newpage()\n";
    pyBody = pyBody + "                para('Acquisitions with more than %s%% increase in mean brightness (continued)' % thresh, 10, True)\n";
    pyBody = pyBody + "                table_header()\n";
    pyBody = pyBody + "            cur['y'] -= 14\n";
    pyBody = pyBody + "            vals = [r[0], '%d' % r[1], '%.1f' % r[2], '%.1f' % r[3], '%+.1f' % r[4], '%.1f' % r[5]]\n";
    pyBody = pyBody + "            for k in range(len(vals)):\n";
    pyBody = pyBody + "                text(cols[k], cur['y'], vals[k], False, 10)\n";
    pyBody = pyBody + "    newpage()\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    # ---------- write the PDF ----------\n";
    pyBody = pyBody + "    f = open(out_path, 'wb')\n";
    pyBody = pyBody + "    state = {'pos': 0}\n";
    pyBody = pyBody + "    offsets = {}\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def put(b):\n";
    pyBody = pyBody + "        f.write(b)\n";
    pyBody = pyBody + "        state['pos'] += len(b)\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def begin_obj(num):\n";
    pyBody = pyBody + "        offsets[num] = state['pos']\n";
    pyBody = pyBody + "        put(enc('%d 0 obj\\n' % num))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    ids = {'next': 5}\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    def alloc():\n";
    pyBody = pyBody + "        n = ids['next']\n";
    pyBody = pyBody + "        ids['next'] += 1\n";
    pyBody = pyBody + "        return n\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    page_ids = []\n";
    pyBody = pyBody + "    put(enc('%PDF-1.4\\n'))\n";
    pyBody = pyBody + "    begin_obj(1)\n";
    pyBody = pyBody + "    put(enc('<< /Type /Catalog /Pages 2 0 R >>\\nendobj\\n'))\n";
    pyBody = pyBody + "    begin_obj(3)\n";
    pyBody = pyBody + "    put(enc('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\\nendobj\\n'))\n";
    pyBody = pyBody + "    begin_obj(4)\n";
    pyBody = pyBody + "    put(enc('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>\\nendobj\\n'))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    for ops in pages:\n";
    pyBody = pyBody + "        content = '\\n'.join(ops)\n";
    pyBody = pyBody + "        pg = alloc()\n";
    pyBody = pyBody + "        ct = alloc()\n";
    pyBody = pyBody + "        page_ids.append(pg)\n";
    pyBody = pyBody + "        begin_obj(pg)\n";
    pyBody = pyBody + "        put(enc('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents %d 0 R >>\\nendobj\\n' % (pageW, pageH, ct)))\n";
    pyBody = pyBody + "        begin_obj(ct)\n";
    pyBody = pyBody + "        put(enc('<< /Length %d >>\\nstream\\n%s\\nendstream\\nendobj\\n' % (len(content), content)))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    for i in range(len(files)):\n";
    pyBody = pyBody + "        fh = open(files[i], 'rb')\n";
    pyBody = pyBody + "        data = bytearray(fh.read())\n";
    pyBody = pyBody + "        fh.close()\n";
    pyBody = pyBody + "        w, h, comps = jpeg_info(data)\n";
    pyBody = pyBody + "        cs = '/DeviceGray' if comps == 1 else '/DeviceRGB'\n";
    pyBody = pyBody + "        pg = alloc()\n";
    pyBody = pyBody + "        ct = alloc()\n";
    pyBody = pyBody + "        im = alloc()\n";
    pyBody = pyBody + "        page_ids.append(pg)\n";
    pyBody = pyBody + "        begin_obj(pg)\n";
    pyBody = pyBody + "        put(enc('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << /XObject << /Im0 %d 0 R >> >> /Contents %d 0 R >>\\nendobj\\n' % (w, h, im, ct)))\n";
    pyBody = pyBody + "        content = 'q %d 0 0 %d 0 0 cm /Im0 Do Q' % (w, h)\n";
    pyBody = pyBody + "        begin_obj(ct)\n";
    pyBody = pyBody + "        put(enc('<< /Length %d >>\\nstream\\n%s\\nendstream\\nendobj\\n' % (len(content), content)))\n";
    pyBody = pyBody + "        begin_obj(im)\n";
    pyBody = pyBody + "        put(enc('<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace %s /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>\\nstream\\n' % (w, h, cs, len(data))))\n";
    pyBody = pyBody + "        put(bytes(data))\n";
    pyBody = pyBody + "        put(enc('\\nendstream\\nendobj\\n'))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    begin_obj(2)\n";
    pyBody = pyBody + "    kids = ' '.join(['%d 0 R' % p for p in page_ids])\n";
    pyBody = pyBody + "    put(enc('<< /Type /Pages /Kids [%s] /Count %d >>\\nendobj\\n' % (kids, len(page_ids))))\n";
    pyBody = pyBody + "\n";
    pyBody = pyBody + "    n_obj = ids['next'] - 1\n";
    pyBody = pyBody + "    xref_pos = state['pos']\n";
    pyBody = pyBody + "    put(enc('xref\\n0 %d\\n' % (n_obj + 1)))\n";
    pyBody = pyBody + "    put(enc('0000000000 65535 f \\n'))\n";
    pyBody = pyBody + "    for k in range(1, n_obj + 1):\n";
    pyBody = pyBody + "        put(enc('%010d 00000 n \\n' % offsets[k]))\n";
    pyBody = pyBody + "    put(enc('trailer\\n<< /Size %d /Root 1 0 R >>\\nstartxref\\n%d\\n%%%%EOF\\n' % (n_obj + 1, xref_pos)))\n";
    pyBody = pyBody + "    f.close()\n";
    pyBody = pyBody + "    print('PDF written: ' + out_path)\n";
    pyBody = pyBody + "except Exception:\n";
    pyBody = pyBody + "    print('PDF creation failed:\\n' + traceback.format_exc())\n";
    eval("python", pyBody);
}

setBatchMode(false);
print("Finished. Processed " + count + " file(s).");


// ================= helper functions =================

// Shift (pixels) between two images, from FFT cross-correlation.
// The zero-shift position is calibrated by auto-correlating the first image,
// so no assumptions about where the correlation origin lands.
function measureShift(t1, t2) {
    selectImage(t1);
    w = getWidth();
    h = getHeight();
    mx = round(w * cropFrac);
    my = round(h * cropFrac);
    cw = w - 2 * mx;
    ch = h - 2 * my;
    s = 64;                                       // FFT needs power-of-2 size, with room for the shift
    while (s < maxOf(cw, ch) + maxShift + 2) s = s * 2;

    prepForCorr(t1, "tmpA", mx, my, cw, ch, s);
    prepForCorr(t2, "tmpB", mx, my, cw, ch, s);

    run("FD Math...", "image1=tmpA operation=Correlate image2=tmpA result=corrAA do");
    findPeak("corrAA");
    ax = peakX;
    ay = peakY;

    run("FD Math...", "image1=tmpA operation=Correlate image2=tmpB result=corrAB do");
    findPeak("corrAB");
    cx = peakX;
    cy = peakY;

    close("corrAA");
    close("corrAB");
    close("tmpA");
    close("tmpB");
    return sqrt((cx - ax) * (cx - ax) + (cy - ay) * (cy - ay));
}

// Crop to the central region, 32-bit, subtract the mean, zero-pad to s x s
function prepForCorr(src, newTitle, mx, my, cw, ch, s) {
    selectImage(src);
    run("Duplicate...", "title=" + newTitle);
    makeRectangle(mx, my, cw, ch);
    run("Crop");
    run("32-bit");
    getStatistics(area, mean);
    run("Subtract...", "value=" + mean);
    run("Canvas Size...", "width=" + s + " height=" + s + " position=Center zero");
}

// Find the correlation peak near the image center, refined to sub-pixel with a parabola fit
function findPeak(title) {
    selectImage(title);
    cxm = getWidth() / 2;
    cym = getHeight() / 2;
    best = -1e30;
    bx = cxm;
    by = cym;
    for (y = cym - maxShift; y <= cym + maxShift; y++) {
        for (x = cxm - maxShift; x <= cxm + maxShift; x++) {
            v = getPixel(x, y);
            if (v > best) {
                best = v;
                bx = x;
                by = y;
            }
        }
    }
    peakX = bx + subPix(getPixel(bx - 1, by), best, getPixel(bx + 1, by));
    peakY = by + subPix(getPixel(bx, by - 1), best, getPixel(bx, by + 1));
}

function subPix(l, c, r) {
    d = l - 2 * c + r;
    if (d == 0) return 0;
    return 0.5 * (l - r) / d;
}
