<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="examples/emulsion-dark.svg">
    <img src="examples/emulsion.svg" width="248" alt="Emulsion">
  </picture>
</h1>

[![Buy me a coffee on Ko-fi](https://img.shields.io/badge/Buy_me_a_coffee-FFDD00?style=for-the-badge&logo=kofi&logoColor=23211F)](https://ko-fi.com/hoangperry)

Scan 35 mm, 120 and sheet film on a Mac with the **Epson Perfection V700 Photo (GT-X900)**. Proof the bed, choose the pictures to capture, balance a roll of color negatives and export numbered 16-bit TIFFs and JPEGs. You can also work from existing scans or camera files.

**[Download Emulsion for Mac](https://github.com/hoangperry/Emulsion/releases/latest/download/Emulsion.dmg)** · One installer for Apple silicon and Intel · macOS 14 or later

[Quick start](#quick-start) · [Compare software](#epson-scan-2-and-silverfast-8) · [Film formats](#film-formats) · [Scanning](#scan-a-strip) · [Color](#automatic-and-manual-color) · [Export](#save-and-export) · [Borders](#film-edges-and-white-frames) · [Contact sheets](#contact-sheets) · [Infrared](#multi-pass-and-infrared) · [V700 tests](#v700-tests) · [SP-3000 comparison](#frontier-sp-3000-comparison) · [Build](#build-from-source) · [Support](#support) · [License](#license)

![Emulsion showing the gallery frame, film navigator, histogram and manual color controls](examples/editor.jpg)

## Quick start

<img align="right" src="examples/emulsion-icon.png" width="112" alt="Emulsion app icon with frame 06 in a paper slide mount">

1. Open **[Emulsion.dmg](https://github.com/hoangperry/Emulsion/releases/latest/download/Emulsion.dmg)** and drag **Emulsion** to **Applications**.
2. Eject the disk image. Open **Emulsion** from **Applications**.
3. Connect the V700 by USB and choose **Scan Film**, or press **⌘O** to open an image. The globe switches between *System Default*, *English* and *Tiếng Việt*.

The app includes the scanner software and USB library. You do not need Epson Scan, Homebrew, Xcode, Rosetta or Terminal. The app and its scanner helper run natively on your Mac.

**First launch.** Apple has notarized Emulsion 0.9.2 for Apple silicon and Intel, including the Universal build. Emulsion and its scanner helper are signed with the Developer ID of Hoang Truong. The notarization ticket is attached to the app. If you downloaded the earlier ad-hoc build, replace it with a fresh copy from [GitHub Releases](https://github.com/hoangperry/Emulsion/releases/tag/v0.9.2). If macOS reports damage or an unknown developer, verify the download before opening it.

<details>
<summary>Alternative downloads and checksums for 0.9.2</summary>

The same app is available as a ZIP for [Apple silicon](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/Emulsion-0.9.2-arm64.zip), [Intel](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/Emulsion-0.9.2-x86_64.zip) or [both](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/Emulsion-0.9.2-universal.zip). Unzip and move Emulsion to Applications. [SHA-256 checksums](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/SHA256SUMS.txt) cover the [0.9.2 disk image](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/Emulsion.dmg) and all ZIPs.

</details>

| What you have | Where to start |
| --- | --- |
| Film on the V700 | Open **Scan Film**, choose a [format](#film-formats) and mount and [preview the bed](#scan-a-strip). |
| A negative TIFF | Press **⌘O** and set *Film Format* in the file picker. Check the detected frames in *Light Table*, then [review the conversion](#automatic-and-manual-color). |
| A positive image | Press **⌘O**. Turn off *Invert Negative* for a positive TIFF. JPEG, PNG and HEIC/HEIF open as single positives. |
| A backlit camera capture | Choose **Tools → Camera Negative** for JPEG, PNG, HEIC/HEIF, TIFF or macOS-supported camera RAW. Use flat film and even lighting. RAW files must fit the image size limit and be at most 512 MiB. |

You can work from files without a scanner. To try a look on your own negative, [download a preset](#try-the-five-edits) and import it in *Profiles → Film Presets…*.

## Epson Scan 2 and SilverFast 8

For a quick film scan, **Epson Scan 2** lets you choose the film type and adjust the preview before saving. **Emulsion** keeps the negative so you can revisit the color of a whole roll without rescanning. **SilverFast 8** offers film profiles and, in selected editions, Multi-Exposure and IT8 calibration.

| Task | Emulsion | Epson Scan 2 on Mac | SilverFast 8 |
| --- | --- | --- | --- |
| Select frames | Preview the bed, detect strips and pick frames from a [proof sheet](#proof-and-calibration). | Use thumbnail previews or draw a selection in Normal preview. | Detect frames automatically. Ai Studio can save custom frame sets. |
| Convert negatives | [Strip Auto and Roll Auto](#automatic-and-manual-color) learn from your film. Fine-tune individual frames. | Choose the film type in Photo Mode and adjust the image before scanning. | Choose a NegaFix film profile. Ai Studio also supports custom profiles. |
| Keep a master | Save a 48-bit RGB negative TIFF and export 16-bit-per-channel positives. | Save a TIFF at the highest bit depth your driver offers. | All three editions offer 48-bit raw scans. Ai Studio also outputs processed 48-bit images. |
| Remove dust | Capture a separate [infrared pass](#multi-pass-and-infrared) and inspect the repaired pixels. | The V700 driver for macOS Catalina and later omits Digital ICE. | SRDx uses software. iSRD uses infrared on supported scanners. |
| Combine passes | Merge two driver brightness settings to recover clipped samples. A change in optical exposure is unverified. | Epson’s guide lists no multi-exposure control. | SE Plus and Ai Studio offer Multi-Exposure on supported scanners. |

The [V700 tests](#v700-tests) compare settings on one scanner. We haven’t scanned the same frame in all three apps under controlled conditions, so there’s no three-way ranking for speed, color or sharpness.

See [Epson’s V700 driver notes](https://epson.com/Support/Scanners/Perfection-Series/Epson-Perfection-V700-Photo/s/SPT_B11B178011?review-filter=macOS+10.15.x), [Epson Scan 2 Photo Mode on the Expression 12000XL](https://files.support.epson.com/docid/cpd5/cpd53120.pdf#page=49) and the [SilverFast 8 edition chart](https://www.silverfast.com/download/docu/silverfast8versioncomparisonchart_en_2015-04-29.pdf). Epson’s Photo Mode guide illustrates the general workflow. Available controls depend on the scanner and driver.

## Film formats

Choose **Film Format** before previewing the bed or opening a file. For 35 mm, leave *Auto* selected unless you shot panoramas. When a roll contains both sizes, select the appropriate section of the strip for each pass.

| Film | Choose | What Emulsion looks for |
| --- | --- | --- |
| 35 mm | Auto | Standard or half-frame pictures, with optional perforations and edge reading |
| 35 mm panoramic | 65:24 | [XPan-sized 65 × 24 mm exposures](https://www.hasselblad.com/de-de/about/history/xpan/) with optional real edges |
| 120 | 6×6, 6×7, 6×8, 6×9, 6×12 or 6×17 | A nominal 56 mm image width and the gaps between pictures. The guides use lengths of 56, 69, 76, 84, 112 and 168 mm respectively. |
| Sheet film | 4×5″ | One intact image per area. Place a 101.6 × 127 mm guide in either orientation. |
| Sheet film | 8×10″ | One intact image on the 203.2 × 254 mm glass area. Emulsion selects the full-width source automatically. |

**For two 4×5 sheets**, choose *Film Holder* and preview the bed. Use *Place One Frame* and *Swap Axes*, then click the center of the first sheet. Drag to refine the crop and click *Pin Area*. Repeat for the other sheet. Check the cyan outlines and click *Scan 2 Pinned* to save two TIFFs. *Clear Pins* restores the detected regions. Pins last for this preview and format.

**For 8×10**, use the [V700 film area guide](https://files.support.epson.com/pdf/prv7ph/prv7phug.pdf#page=34) and leave the calibration area clear. *Full 8×10″ bed* restores the full rectangle after a crop. IR is unavailable on this source. A full 4×5 at 2,400 dpi or an 8×10 at 1,200 dpi is about 115 MP, or 691 MB of uncompressed RGB data. The app suggests a lower setting when needed to fit memory. Crop a smaller area for a higher-resolution detail scan.

**Check the edges before scanning.** Actual camera gates and holder openings vary. Bed detection looks for the orange mask of a color negative. If a sheet or roll is missed, including on monochrome film, drag the area manually. Keep the whole area if frame gaps are ambiguous and refine crops in Filmstrip. The new formats have been tested with simulated negatives. Our [physical tests](#v700-tests) used 35 mm film in a V700, including a V850 holder. V800 and V850 scanners have not been tested.

## Scan a strip

For 35 mm, **start at 2,400 dpi, focus 89 and TIFF Brightness −1** with raised anti-Newton ring (ANR) glass or a V850 holder. On our V700, switching the scan source made a much larger difference to detail than increasing the resolution to 3,200 dpi. [See the measurements](#v700-tests).

Choose *Film Mount* before previewing. The V850 entry refers to a holder used on the V700. The table shows the initial settings before any saved calibration.

| Film Mount | When to use it | SANE source / focus | Initial resolution / TIFF Brightness |
| --- | --- | --- | --- |
| *ANR · 8×10* | You need the wider scan area | `TPU8x10` / 64 | 1,200 dpi / *Default* |
| *ANR · TU* | Raised film under loose ANR glass | `Transparency Unit` / 89 | 2,400 dpi / −1 |
| *V850 Holder* | Film in the holder, with the feet set by hand to [notch 2](#holder-height) | `Transparency Unit` / 89 | 2,400 dpi / −1 |

1. **Position the film.** Keep the calibration strip at the top of the bed clear of glass, film and the holder. Quit Epson Scan 2. If the USB port is busy, use *Quit Epson Scanner Monitor and leave it off* when offered.
2. **Find the strip.** Choose *Quick · 75* and click *Scan Preview*. Try *Detailed · 150* for faint edges. Pick a region from *Detected Strips* or drag the amber rectangle. Include clear film base between frames.
3. **Decide what to keep.** For visible sprocket holes, enable *Include 35 mm film edges* under ANR glass. For selected pictures across several strips, open [Proof Sheet](#proof-and-calibration).
4. **Check the capture.** Use 1,200 dpi for a quick check. If red clips, check the calibration area and try −1, then −2. Move back toward *Default* if dense areas lose detail. *TIFF Brightness* affects the final capture only.
5. **Save the negative.** Click *Scan TIFF* and choose a new filename. Keep the 48-bit RGB TIFF (16 bits per channel) as your master. *Scan … Detected Strips* saves each detected region separately and ignores manual changes to the amber rectangle.

*Save Area* and *Use Saved Area* remember a region for each mount and film format. Preview again if you move the film or glass.

**If the scanner is missing**, open *Scanner Diagnostics* (stethoscope), choose *Check USB* and follow the suggested fix. *Retry* checks the connection and selected source again. It does not start a capture.

**If a scan stops**, reopen *Scan Film → Resume Roll…*. Scan a fresh preview and reopen the queue. Check the marked areas, confirm alignment and resume. Emulsion verifies completed TIFFs and skips them. Multi-pass work requires a preview before the first capture and a matching preview to resume. If a regular scan began without a preview, alignment must be checked manually. A preview cannot verify pixel-level registration.

Keep the destination folder and drive in place. If the film moved or the destination changed, *Forget Queue…* leaves saved TIFFs in place so you can start a new scan. An interruption before verification may leave an `Emulsion-Pending-…tif` file in that folder. Emulsion repeats unverified work and never overwrites an existing TIFF.

### Proof and calibration

| Pick pictures from a preview | Compare capture settings |
| --- | --- |
| [![Preview Contact Sheet with six regions detected from a 150 dpi bed scan](examples/preview-sheet.png)](examples/preview-sheet.png) | [![Emulsion comparing six focus settings from a saved V700 sweep](examples/calibration.png)](examples/calibration.png) |

**Scan Film → Proof Sheet…** reuses the last 75 or 150 dpi preview. Choose all strips or the current rectangle, keep whole strips or split them into frames, switch between positive and negative, rotate 180° or adjust positive exposure. *Save Sheet JPEG* saves the entire proof. Click the pictures you want to scan as 48-bit TIFFs. Check focus on a high-resolution capture.

**Smart Batch** appears when neighboring selections on one strip fit into fewer scanner passes. Compare the estimated TIFF sizes and pass counts with *Separate*. Smart Batch writes one TIFF per group. Unchecked pictures, different strips and the memory limit break up groups. Keep *Separate* for one TIFF per picture. Sheets always stay separate. These are planned passes, with no measured USB speedup yet.

**Scan Film → Calibrate…** tests a patch up to 20 × 12 mm at 2,400 dpi. Center the selection on fine detail with both light and dark tones. The focus sweep tries 64, 76, 89, 104, 114 and 124. The brightness sweep checks 0, −1 and −2. To work offline, inspect the current TIFF or use *Choose TIFFs…* with up to 12 scans of the same area at the same resolution.

Compare green-channel edge widths, clipping and usable tonal range. Check the nine-zone sharpness map and suspected Newton rings at 1:1. Smooth subjects and repeating patterns can trigger warnings. *Apply & Save* remembers focus and brightness per scanner model and mount. Adjust holder feet by hand. This calibration measures capture quality and does not produce an IT8 color profile.

## Automatic and manual color

New negative TIFFs open in **Strip Auto**. Emulsion estimates a common color balance from the interiors of complete frames, aligns the red and blue density curves to green and sets black, white and midtone levels for each picture. This approach draws on [Sasha’s OptiScan 135 editor notes](https://github.com/sasha-nordiclab/optiscan135/blob/main/docs/editor.md).

**Roll Auto** uses your own negatives. Save at least two strips of one roll in *Tools → Film Library…*. Keep the same film stock, format and input type. Check the complete color frames you want to learn from, update the other strips in the library and choose *Image → Roll Auto*. Emulsion uses the current selection on the open strip and the saved selections on the others. The balance applies to all color negatives on the open strip and keeps individual edits and exposure. Choose *Lock Roll* to reuse the estimate when you opt in on another strip. No lab reference is required.

The five **Kodak Pro 100** frames below came from one 48-bit V700 TIFF under raised ANR glass, using *Transparency Unit*, focus 89, 2,400 dpi and brightness −1. **Both columns use the negative alone.** No reference JPEG, lab match or external color profile was used. Click a picture to see the larger example.

| Strip Auto | Strip Auto with manual adjustments |
| --- | --- |
| [![Café with the original automatic balance](examples/auto-01.jpg)](examples/auto-01.jpg) | [![Café with warmer wood and lighter shadows under the balcony](examples/manual-01.jpg)](examples/manual-01.jpg) |
| [![Park path and trees with automatic balance](examples/auto-02.jpg)](examples/auto-02.jpg) | [![Park path with less magenta and brighter foliage in the shade](examples/manual-02.jpg)](examples/manual-02.jpg) |

**04 · Café** — Look under the balcony. A small midtone lift reveals the tables while a warmer balance brings out the wood and lights.

**05 · Park** — Compare the path and shaded leaves. Shifting toward green reduces the magenta cast on the pavement, and lifting the midtones opens the shadows.

<details>
<summary>Compare frames 06–08 · Gallery, street and sculpture garden</summary>

| Strip Auto | Strip Auto with manual adjustments |
| --- | --- |
| [![Gallery and trees with automatic balance](examples/auto-03.jpg)](examples/auto-03.jpg) | [![Gallery with a warmer roof and slightly lower exposure](examples/manual-03.jpg)](examples/manual-03.jpg) |
| [![City street with automatic balance](examples/auto-04.jpg)](examples/auto-04.jpg) | [![Street with cooler glass and brighter shadows](examples/manual-04.jpg)](examples/manual-04.jpg) |
| [![Sculpture garden with automatic balance](examples/auto-05.jpg)](examples/auto-05.jpg) | [![Sculpture garden with brighter greens and a cooler sky](examples/manual-05.jpg)](examples/manual-05.jpg) |

In **06**, lower exposure preserves the bright façade while a warmer balance changes the roof. **07** uses cooler glass tones and lighter shadows. In **08**, compare the greens against the sky.

</details>

### Try the five edits

Download a JSON preset from the first column. Choose **Profiles → Film Presets… → Import JSON…** and preview it on a color negative. Emulsion calculates the starting balance from your own film before applying the adjustments. The table uses film numbers 04–08. The files use their positions 01–05 on this strip.

| Film frame · preset | Exposure | Contrast | Saturation | Cyan | Magenta | Yellow | Midtone |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Strip Auto | 0.00 | 1.00 | 1.00 | 0.00 | 0.00 | 0.00 | 1.00 |
| [04 · Café](examples/manual-01.preset.json) | 0.04 | 0.97 | 1.10 | -0.03 | -0.03 | 0.06 | 1.07 |
| [05 · Park](examples/manual-02.preset.json) | 0.02 | 0.97 | 1.18 | 0.01 | -0.06 | 0.05 | 1.14 |
| [06 · Gallery](examples/manual-03.preset.json) | -0.06 | 0.98 | 1.09 | -0.04 | -0.04 | 0.04 | 1.10 |
| [07 · Street](examples/manual-04.preset.json) | 0.01 | 0.98 | 1.14 | 0.02 | -0.05 | -0.03 | 1.10 |
| [08 · Sculpture garden](examples/manual-05.preset.json) | 0.02 | 0.98 | 1.13 | 0.04 | -0.05 | -0.04 | 1.15 |

Each pair shares the same orientation, crop and sharpening (0.50 at a 1 px radius). Frames 06–08 have 50 px trimmed from the top in both versions to remove a yellow edge. The examples are sRGB JPEGs at 1,080 px on the long side.

### Refine a frame

1. In **Light Table** (⌘1), choose three, four or six frames per row. Click a picture to edit it. Click the mark beneath a picture to include it in a batch.
2. In **Filmstrip** (⌘5), select a frame and drag to redraw its crop. Use *Add* for a missed frame. With *Sample Base*, click clear film between pictures, away from lettering and perforations.
3. In **Image** (⌘2), try *Per Frame* for an independent estimate when one color dominates the strip. Older recipes and presets without a mode retain their original conversion. We have not measured color accuracy against a calibrated target.
4. Compare variants in **Color** (⌘3) and **Tone** (⌘4). Apply color edits to the whole image, shadows, midtones or highlights. Use *16-bit Levels* for black, white and midtone points. A slider’s reset arrow restores just that setting.
5. Click **Auto Color** for one picture or *Selected* for checked color negatives. This resets color and levels while preserving framing, orientation, film base and sharpening. Use *Undo Auto Color* before your next edit. Positive and monochrome frames are skipped.

Use **⌘[** and **⌘]** to change frames without losing your selection. **⌘I** toggles the inspector.

### Inspect detail and dust

**Image → 1:1** shows one source pixel per display pixel on crops up to 32 MP. *Fit*, *2×* and *4×* use a preview. **Tools → Film Loupe** (⌘L) follows the pointer at 2×, 4× or 8× on the original or corrected image. Use the arrow keys to compare frames. Above 32 MP, the loupe uses a preview up to 5,600 px on its long side.

Under **Fine Adjustments → Sharpening**, turn on *Protect Film Grain* if smooth areas look gritty. [Compare the café wall and chair backs](#sharpening-and-grain) with protection off and on.

**Tools → Frame Quality & Dust** flags soft detail, clipped shadows and highlights, incomplete crops, colored borders and possible dust. Inspect marks before correcting them. Grain can trigger false positives. For compatible film, you can also [inspect an infrared pass](#multi-pass-and-infrared). The suggested pass uses clipped samples in the source image and possible dust near the center. It never starts a scan. Inspect the marked spots and confirm film compatibility first.

<details>
<summary>View the quality report and dust map</summary>

[![Frame Quality Check showing possible dust spots and a yellow border on a V700 scan](examples/quality.png)](examples/quality.png)

</details>

## Save and export

| What you want to keep | Command | What to expect |
| --- | --- | --- |
| The work on this strip | **⌘S** | Save a JSON recipe with film format, frame boundaries, edits and selections. Reopen the original TIFF in the same format and use *Recipe → Load from JSON…*. |
| A look for other scans | **Profiles → Film Presets…** | Choose *Current Edit*, *Neutral*, *Soft Sun*, *Vivid* or *Monochrome*. Check *Film input* for negative or positive, compare the preview and apply to the current or selected frames. *Export New JSON…* saves a reusable preset. |
| A local catalog | **Tools → Film Library** | Store roll date, stock, camera, lens, ISO and lab. Adding a strip records its location, framing, edits, numbering and selection. Update the entry after editing. |
| Finished photographs | **Export** | Choose 16-bit TIFF or JPEG for the current frame, selection or entire strip. *Selected (n) · TIFF + JPEG* writes both formats in one pass. Full-size exports retain valid source DPI. |

Presets carry processing choices such as inversion, color, dust correction and sharpening. Each frame keeps its own crop, orientation, film base and border choices. The library checks RAW file contents or decoded image pixels before restoring edits. A strip belongs to one roll at a time. Removing an entry leaves the original on disk. Keep a separate backup of the source files.

**Batch selection.** Choose *Full Frames Only* to skip incomplete pictures. *Entire Strip* includes unchecked frames. Review files marked `-partial` before sharing.

**Film numbers.** Choose *Export → Set numbers in Contact Sheet…*, check the range and turn on *Export → Use film numbers*. On a strip starting at 4, selecting the first, third and fifth frames gives `04`, `06` and `08`. TIFF and JPEG pairs share a number. Half frames advance through `04`, `04A`, `05`. Filenames accept 00–99 with an optional A. Opening another scan restores strip order.

### Film edges and white frames

| Keep Full Film Border · captured film | SP-3000 White Frame · simulated border |
| --- | --- |
| [![Positive print with the original Kodak lettering and perforations](examples/full-border.jpg)](examples/full-border.jpg) | [![V700 positive with an optional simulated white frame](examples/white-frame.jpg)](examples/white-frame.jpg) |

**Capture the real edges.** Under ANR glass, leave both rows of perforations visible. Center the rectangle on the photograph and enable *Scan Film → Include 35 mm film edges*. The scan covers 38 mm across the strip. Check for clipping before single, batch or multi-pass captures. Tilted strips may require overlapping rectangles. The V850 holder hides the edges, so this option is disabled for that mount.

**Convert a full-width scan.** Enable *Image → Film Conversion → Keep Full Film Border*. With both rows detected, Emulsion keeps the edges in the print and excludes the bright holes and rails from exposure, color, detail and histogram measurements. If detection is uncertain, it keeps the crop, samples the center and warns you. Check that your crop includes the edges.

**Add a white frame.** Enable *Image → Film Conversion → SP-3000 White Frame*. The opening and the amber rim vary gently in width along each edge. Fine marks appear in irregular clusters and fade near the corners. The top edge softens more gradually into shadows than the bottom edge, and the tint fades near highlights. Emulsion adds the frame outside the crop and preserves the graded pixels before JPEG compression. The pattern is repeatable and requires no lab file. The setting starts off and is saved in the recipe.

Use *Sync* to copy either choice to checked photographs. Contact sheets have their own edge controls.

[![The café negative scanned on a Frontier SP-3000 and exported from Emulsion 0.8.3 and 0.8.4. Compare the lower right corner and the texture along the edges.](examples/white-frame-comparison.png)](examples/white-frame-comparison.png)

*The first row shows the lower right corner at 3×. In 0.8.4 the amber tint follows the curve all the way around the corner. The next four rows show the right edge, bottom edge, upper left corner and top edge at 2×. Both V700 exports use Strip Auto. The three Frontier JPEGs informed the border design only.*

[Earlier measurements of edge softness](https://github.com/hoangperry/Emulsion/tree/v0.8.3#film-edges-and-white-frames) · [Side recess comparison](https://github.com/hoangperry/Emulsion/tree/v0.8.2#film-edges-and-white-frames)

## Contact sheets

Use **Profiles → Contact Sheet…** (⌘P) for a finished sheet from edited frames. Choose *All* or *Selected* and enter a title. *Classic* adds captions. *Filmstrip* shows the film at a consistent scale, including a shorter final strip when needed. For a quick index before scanning, use [Proof Sheet](#proof-and-calibration). Panoramas, 120 and sheet film use *Classic* to preserve their proportions without simulated 35 mm perforations.

### Scanned and reconstructed negatives

| Scanned edges · Kodak Pro 100 | Reconstructed edges · same five frames |
| --- | --- |
| [![Kodak Pro 100 frames 4 through 8 with the original mask, perforations and edge codes](examples/negative.jpg)](examples/negative.jpg) | [![Negative contact sheet with soft edge lettering printed on the measured film base](examples/film-base.jpg)](examples/film-base.jpg) |

Look at the gaps between exposures, the lettering and the perforations. Turn on **Scanned edges** to keep the original spacing, mask, markings and entire exposure. Check outside the edited crop before sharing. It requires both rows of perforations on every selected negative. Use *Reverse strip* if the lettering reads backward.

For **reconstructed edges**, turn off *Scanned edges* in *Filmstrip*. Enter the film stock, first frame and numbering direction. The simulated full-frame gap is 1.3 mm. [KS-1870 perforations](https://pub.smpte.org/latest/st56/st0056-2005_stable2015.pdf#page=3) have straight sides and rounded corners, eight per edge for full frames and four for half frames. A two-track barcode requires a valid DX code and an encodable frame number. The simulated negative border uses the sampled base, clear gaps or a strip estimate, with a neutral fallback. A † marks a negative simulated from a positive.

**Read the markings.** Open *Tools → Film Edges* to review the edge crop, stock, format, DX code, direction and first frame. On eligible multi-frame negatives, Emulsion checks the barcodes, sequence and repeated lettering on your Mac before filling an untouched label. Confirm a single-frame suggestion with *Apply Label*. Selecting the V850 holder skips automatic reading.

### Positive strips and full rolls

| Fit scans · edited positives | Full roll · five exposures in positions 04–08 |
| --- | --- |
| [![The same five frames on black strips with frame numbers and the film stock](examples/filmstrip.jpg)](examples/filmstrip.jpg) | [![Full roll with the five scanned frames in slots 4–8 and 35 empty spaces](examples/full-roll.jpg)](examples/full-roll.jpg) |

*Positive* keeps negative scans in strip orientation, ignoring individual 90° edits on the sheet. *Rotate photos 180°* turns pictures without changing their order. Real perforations remain visible on a positive through the light recorded in the holes. Reconstructed positive strips have softly printed names and frame numbers slightly brighter than the DX marks. Individual photo exports keep their own orientation.

- **Fit scans** sizes the page to the chosen pictures. Use this layout for half frames. Set *First frame* from the first exposure on the strip, even if you skip it.
- **Full roll · 40** places full frames in slots 1–40, six per row and four in the last row. Ascending starts at 1, descending at 40. Empty positions show the negative base or black on a positive. For numbers outside the range, use *Fit scans*.

### Assemble a roll from several TIFFs

1. Open the first strip and choose *Filmstrip → Full roll · 40*. Set the film stock, first frame, numbering direction, print and edge options. Click *Add strip to roll*.
2. Open the next TIFF, press **⌘P** and set its first number. Check *Reverse strip* if needed. The first strip sets the page direction. Duplicate positions, different stock names and incompatible settings are rejected.
3. Switch between *Current strip* and *Roll* to check placement. To refresh an edited strip, remove it with the minus button and add it again.
4. **Resume later.** Emulsion saves one assembled 35 mm proof roll locally, including previews, numbering and print settings. *Tools → Resume Proof Roll…* reopens it without the original TIFFs. Choose *Rename…* to change its title or *Delete proof roll…* to remove the saved assembly. Keep your original TIFFs for editing.
5. Choose *Export roll JPEG…* for the assembly, *Export strip JPEG…* for one strip in full-roll mode, or *Export JPEG…* for *Fit scans* and *Classic*. The sheet is a 3,600 px wide sRGB JPEG at 300 dpi.

## Multi-pass and infrared

In *Scan Film*, preview the bed, select a small area and open *Multi-Pass…*. Leave the film in place until the last pass finishes. Completed TIFFs stay in the chosen folder if you cancel a later pass.

| Capture mode | Files saved | When to use it |
| --- | --- | --- |
| **Two Brightness Levels** | A and B | Check whether a second RGB scan can recover clipped channel samples. |
| **RGB + IR** | A and IR | Inspect dust on infrared-transparent film. |
| **2 RGB + IR** | A, B and IR | Align and merge both RGB scans, then clean the merged image using the IR channel. |

If pass A uses *Default*, pass B uses −1. If A uses −1 or −2, B uses *Default*. The merge replaces clipped channel samples where the second pass has usable data. Driver brightness may be digital. These tests do not establish a longer optical exposure or an increase in dynamic range.

**IR is experimental.** Use *ANR · TU* or *V850 Holder* with infrared-transparent film. Conventional silver-based black-and-white negatives are unsuitable. Emulsion checks that the driver offers an active infrared mode before starting RGB. IR uses brightness −2 independently. [See the live test](#infrared-and-merge-results).

<details>
<summary>Merge existing TIFFs or review infrared repairs</summary>

Open **Tools → Merge Scans / IR Cleaning…** and choose *Merge*, *IR Clean* or *Merge + IR*. Use equal-size 16-bit RGB TIFFs with matching DPI when recorded. The app compensates for shifts up to 24 px per axis. Rotation and scale changes require separate alignment.

Supply a same-size, 8- or 16-bit grayscale IR TIFF already registered to the first RGB image. Check *IR Channel* and compare *Original*, *Merged* and *Result*. *Repairs* marks changed pixels in magenta. Click the ring to zoom to the first repair and adjust *Sensitivity*. *Protect film edges* restricts repairs to detected exposures or the middle two thirds of each axis when boundaries are uncertain. Dimmed areas are protected. Choose *Save New TIFF…* to preserve the inputs.

</details>

## V700 tests

These measurements come from one GT-X900 and the film shown here. They answer three different questions. **Scan time** includes writing the TIFF. **Capture sharpness** comes from the original green channel. **Finished image comparisons** include inversion, grading, sharpening and JPEG encoding.

| Decision | Starting point | What we measured |
| --- | --- | --- |
| [Resolution](#resolution-and-scan-time) | 2,400 dpi | 3,200 dpi added about 78% to file size for less than 1% narrower edges. |
| [Raised ANR glass](#raised-anr-glass) | Transparency Unit (TU) | Changing source narrowed transitions by 34–35% at the same focus command. |
| [Software focus](#focus-on-raised-film) | 89 | No repeatable advantage from the other five commands on the café patch. |
| [Holder height](#holder-height) | Notch 2, middle | The other tested heights had 1.47–2.53% wider edges. |
| [IR brightness](#infrared-and-merge-results) | −2 on this negative | Default clipped 97.18% of IR samples in one test. At −2 none clipped. |

**Reading the sharpness tables.** We scanned as positive film with color correction off, aligned the captures and measured the 10–90% intensity transition across shared edges before sharpening or dust removal. Narrower means crisper. We converted widths to micrometers on film using the requested dpi. Percentage changes are medians of individual edge changes, so dividing two table medians can give a different result. These measurements include the camera and film as well as the scanner.

### Resolution and scan time

| Mount | Resolution | Scan time | Strip TIFF | First frame after cropping |
| --- | ---: | ---: | ---: | ---: |
| Loose ANR glass | 2,400 dpi | 200.5 s | 215 MiB | 3,396 × 2,178 px |
| Loose ANR glass | 3,200 dpi | 282.6 s | 383 MiB | 4,528 × 2,904 px |
| V850 holder, notch 1 | 2,400 dpi | 119.0 s | 136.4 MiB | 3,391 × 2,178 px |
| V850 holder, notch 1 | 3,200 dpi | 189.2 s | 242.8 MiB | 4,519 × 2,908 px |

Compare times within a setup because the scan areas differ. The loose glass covered 52 × 81 mm at `TPU8x10` / 64. The holder covered 34.7 × 77.1 mm at TU / 89. At 3,200 dpi the median width fell **0.36%** at 758 loose-glass sites and **0.67%** at 706 holder sites. Choosing 2,400 dpi saved 70 seconds on the holder pair.

We repeated the test on a **single café frame** under raised ANR glass at TU / 89, covering 34.7 × 40 mm. The 2,400 dpi scan took 82.68 s and 70.6 MiB. At 3,200 dpi it took 119.42 s and 125.9 MiB. Transitions narrowed by **0.77%** across 373 sites and **0.53%** at the 172 sites outside the central 70% of either dimension.

[Compare both resolutions and a sharpened 2,400 dpi render](examples/raised-cafe.png) · [Download the measurements](examples/raised-dpi.csv)

### Raised ANR glass

From the scanner bed up, our stack was 2–3 mm of rubber, 2–3 mm of clear glass, film, then a loose ANR sheet. Film directly on the platen remains untested. TU has a narrower scan area, so check both ends of the strip in the preview.

![The railing and light fixture have clearer edges with Transparency Unit at both focus settings.](examples/anr-focus.png)

Across [169 shared edges](examples/anr-focus.csv) at 2,400 dpi, moving from `TPU8x10` to `Transparency Unit` narrowed transitions by **34.2% at 64** and **35.2% at 89**. Changing focus within either source moved the median by less than 0.3%.

<details>
<summary>Five passes with fixed film, then a retest after flipping the glass</summary>

| SANE source | Focus | Median edge width |
| --- | ---: | ---: |
| `TPU8x10` | 64 | 120.1 µm |
| `TPU8x10` | 89 | 123.0 µm |
| `Transparency Unit` | 89 | 80.9 µm |
| `Transparency Unit` | 64 | 81.2 µm |
| `TPU8x10` (repeat) | 64 | 122.3 µm |

After flipping the top glass and recentering the film, the median change across 171 edges was under 0.1% at TU / 89 and +4.5% at 8×10 / 64. Moving the strip confounds the effect of glass orientation. This test did not measure Newton rings.

At TU / 89 across 175 sites, the V850 holder at notch 2 gave edges 2.0% wider than the recentered raised ANR setup and 2.6% wider than the original setup. That small difference on a single patch gives little reason to choose between them on sharpness alone.

</details>

### Focus on raised film

**Is 64–89 the full focus range?** [SANE epson2 1.4.0 accepts 0–254](https://gitlab.com/sane-project/backends/-/blob/1.4.0/backend/epson2.c#L295). The [reference commands](https://gitlab.com/sane-project/backends/-/blob/1.4.0/backend/epson2.h#L73-87) are 64 for the glass and 89 for 2.5 mm above it. The logs confirm the commands sent. Actual lens travel and the number of distinct optical positions remain unknown.

We kept **89**. The app’s quick check sampled each saved TIFF independently and saw 7.13 px at 114 versus 7.36 px at 89. The 3.1% difference fell below the 5% switching threshold. Comparing identical scene features across the same passes gave no clear improvement at 114.

<details>
<summary>Seven passes on the same 20 × 12 mm café patch</summary>

With the top glass flipped and the film stationary, we used TU, 2,400 dpi, 48-bit RGB and brightness −1. The baseline at each of 177 sites was the mean of both passes at 89.

| Pass | Focus command | Time | Median change in edge width |
| ---: | ---: | ---: | ---: |
| 1 | 89 | 53.22 s | −0.19% |
| 2 | 76 | 40.58 s | +0.45% |
| 3 | 104 | 40.72 s | +0.38% |
| 4 | 64 | 40.78 s | +0.01% |
| 5 | 124 | 40.68 s | +0.08% |
| 6 | 114 | 40.68 s | +0.54% |
| 7 | 89 | 40.68 s | +0.19% |

The first pass included a lamp warm-up retry. Excluding it and using the last pass as the baseline gave +0.09% to +0.54% across 190 shared edges. Starting the alignment from pass 7 also gave the same conclusion across 184 sites.

[See all seven passes alongside the lab scan](examples/raised-focus.png) · [Download raw widths and coordinates](examples/raised-focus.csv)

</details>

### Holder height

Adjust all feet together. On our V850 glass holder **0 was highest, 2 was middle and 4 was lowest**. We scanned two frames once at each tested height with TU, focus 89, 2,400 dpi and brightness −1. Across 577 sites, notch 2 had a small lead. The ranking held when matching started from notch 0 or 2. We have not tested notch 3.

| Notch | Height | Scan time | Median change vs. notch 2 | Sites with a wider edge than notch 2 |
| ---: | --- | ---: | ---: | ---: |
| 0 | Highest | 122.68 s | +2.21% | 63% |
| 1 | One step above middle | 119.00 s | +1.47% | 60% |
| 2 | Middle | 119.98 s | Reference | — |
| 4 | Lowest | 120.69 s | +2.53% | 66% |

<details>
<summary>Compare the grating, holder settings and a second focus sweep at notch 0</summary>

![GT-X900 scans at 2,400 dpi. The grating is clearest with the holder and Transparency Unit at focus 89. The four holder heights show much smaller differences around the round table.](examples/v850-test.png)

At notch 1 the move from 8×10 / 64 to TU / 89 narrowed transitions by **39.6%**. Both source and focus changed. The [raised ANR test](#raised-anr-glass) separates those effects.

| Mount | SANE source | Focus | Median edge width at 435 shared sites |
| --- | --- | ---: | ---: |
| Loose ANR glass | `TPU8x10` | 64 | 127.9 µm |
| V850 holder, notch 1 | `TPU8x10` | 64 | 131.1 µm |
| V850 holder, notch 1 | `Transparency Unit` | 89 | 80.5 µm |

At notch 0 we kept the film fixed and scanned a 20 × 12 mm region four times at 2,400 dpi on TU. Across 251 shared sites, individual edges varied about as much between the two passes at 89 as they did after changing the command.

| Pass | Focus | Scan time | Median change in edge width | Median absolute change |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 89 | 37.78 s | Reference | — |
| 2 | 64 | 37.43 s | −0.16% | 2.97% |
| 3 | 76 | 37.43 s | +0.41% | 3.21% |
| 4 | 89 | 37.33 s | +0.05% | 3.30% |

</details>

### Infrared and merge results

The native ARM64 test harness used Emulsion’s capture and processing code with the bundled helper on a 16 × 16 mm café patch at TU / 89 and 2,400 dpi. All three files were 1,512 × 1,512 px at 16 bits per channel.

| Pass | Brightness | Time | Result |
| --- | ---: | ---: | --- |
| RGB A | −1 | 46.3 s | Reference image |
| RGB B | 0 | 45.9 s | Zero shift on both axes. No clipped samples needed replacement. |
| IR | −2 | 64.1 s | Normal sensitivity with edge protection changed 15 pixels. |

A separate exposure check on that patch found **97.18% IR clipping at Default and none at −2**. The repair count measures changed pixels. A single particle can cover many pixels. These scans demonstrate capture and alignment. They do not quantify a dynamic range gain or establish a dust removal rate.

## Frontier SP-3000 comparison

[Compare the finished café and park images](#sharpening-and-grain) or start with the unsharpened crops below.

**Where does the V700 come close?** Look at the chair backs, hanging light and grating. Raised ANR on TU and the V850 holder both preserve much more detail here than raised ANR on 8×10. The SP-3000 still separates finer lines in the grating.

![The same area on the lab scan and three V700 captures. The chair backs and circular light are softest in the raised ANR capture on TPU8x10.](examples/sp3000-counter.png)

The first panel is the original Frontier JPEG. The two raised ANR panels are 20 × 12 mm scans after flipping the glass. The holder panel comes from a full frame. All Epson panels use the same holder conversion with sharpening and dust removal off. This makes the patches darker, so compare outlines as well as brightness.

### Automatic conversion and reference matching

Both Emulsion columns show JPEGs exported from **2,400 dpi, 48-bit RGB TIFFs** captured on the V700 with **Transparency Unit, focus 89**. Select any picture to inspect it at full size. Compare the window grating in the atrium, the café chairs and the lettering on the park sign.

| Emulsion · Strip Auto | Emulsion · Match Lab Scan | Fujifilm Frontier SP-3000 |
| --- | --- | --- |
| [![03 · Atrium, Emulsion Strip Auto](examples/tu89-atrium-auto.jpg)](examples/tu89-atrium-auto.jpg) | [![03 · Atrium, Emulsion Match Lab Scan](examples/tu89-atrium-match.jpg)](examples/tu89-atrium-match.jpg) | [![03 · Atrium, Frontier SP-3000](examples/sp3000-atrium.jpg)](examples/sp3000-atrium.jpg) |
| [![04 · Café, Emulsion Strip Auto](examples/tu89-cafe-auto.jpg)](examples/tu89-cafe-auto.jpg) | [![04 · Café, Emulsion Match Lab Scan](examples/tu89-cafe-match.jpg)](examples/tu89-cafe-match.jpg) | [![04 · Café, Frontier SP-3000](examples/sp3000-cafe.jpg)](examples/sp3000-cafe.jpg) |
| [![05 · Park, Emulsion Strip Auto](examples/tu89-park-auto.jpg)](examples/tu89-park-auto.jpg) | [![05 · Park, Emulsion Match Lab Scan](examples/tu89-park-match.jpg)](examples/tu89-park-match.jpg) | [![05 · Park, Frontier SP-3000](examples/sp3000-park.jpg)](examples/sp3000-park.jpg) |

**03 · Atrium** was scanned in a V850 holder at notch 2. **04 · Café** and **05 · Park** come from the [five-frame strip under raised ANR glass](#automatic-and-manual-color). The numbers are printed on the film. The corresponding Frontier files are `000006`, `000041` and `000042`.

Each row uses the same negative capture and crop for both Emulsion exports, with sharpening and dust removal off. **Strip Auto** balances each strip using the negatives alone. **Match Lab Scan** fits the individual negative to the JPEG on the right. The Frontier scans have slightly different framing. To try it, choose **Recipe → Match Lab Scan…** and open a lab scan of the same photograph. *Undo Match* restores your previous settings.

**Earlier measurements.** The tables below compare separate test runs, including the [original 1,200 dpi Epson Scan 2 examples](examples/Frontier.adoc). Their test IDs **01**, **02** and **03** mean Atrium, Café and Park respectively. The scores belong to those runs.

<details>
<summary>Color and lightness · median ΔE76 on the common frame interior</summary>

Lower numbers mean a closer match to that JPEG. Some renders were fitted to the same JPEG used to score them. This measures agreement with a lab rendering and cannot establish absolute film color accuracy.

| Render | 01 · Atrium | 02 · Café | 03 · Park |
| --- | ---: | ---: | ---: |
| Epson Scan 2 · 1,200 dpi · Auto | 9.16 | 6.51 | 6.21 |
| Same TIFF · Match Lab Scan | 3.80 | 3.14 | 5.94 |
| ANR pass 04 · 1,200 dpi · matched | 4.28 | 3.91 | 5.44 |
| Raised ANR · 2,400 dpi · 8×10 / 64 | 6.16 | 6.95 | — |
| V850 notch 2 · 2,400 dpi · TU / 89 | 3.91 | 4.00 | — |
| Raised ANR · TU / 89 · 2,400 dpi · Match Lab Scan | — | 3.21 | — |
| Same TIFF · [0.50 café preset](#earlier-edge-width-test) | — | 2.87 | — |
| Raised ANR · TU / 89 · 3,200 dpi · adjusted tone, sharpening off | — | 2.74 | — |

Reusing the ANR pass 04 settings on the holder made the atrium and café midtones darker than the lab by 9.4 and 10.8 levels on a 0–255 scale. Saturation rose about 11 and 9 percentage points. If your goal is to match a specific lab image, fit each capture separately.

[Compare aligned color renders](examples/sp3000-color.png) · [Download the color measurements](examples/sp3000.csv)

</details>

<details>
<summary>Finished JPEG detail · median change in edge width relative to the SP-3000</summary>

Positive values mean a broader, softer transition. Each column uses its own set of shared edges. A dash means that the test did not cover that frame or region.

| Render | 01 · Atrium | 02 · Café | 02 · Counter only |
| --- | ---: | ---: | ---: |
| Shared edges selected on the lab image | 417 | 481 | 232 |
| Epson Scan 2 · 1,200 dpi · matched | +82.0% | +76.8% | — |
| Raised ANR · 2,400 dpi · 8×10 / 64 | +95.2% | +81.6% | +55.5% |
| Raised ANR · 2,400 dpi · TU / 89 | — | — | −2.4% |
| V850 notch 1 · 2,400 dpi · TU / 89 | +9.3% | +4.0% | — |
| V850 notch 1 · 3,200 dpi · TU / 89 | +6.7% | +2.4% | — |
| V850 notch 2 · 2,400 dpi · TU / 89 | +7.6% | +2.8% | −1.6% |

Selecting edges on the notch 2 image instead gave +3.1% for the atrium and −1.0% for the café. Small differences can change sign depending on which image supplies the sites. These JPEG results include processing, grain and compression.

[Inspect the aligned detail crops](examples/sp3000-detail.png) · [Download both sets of measurements](examples/sp3000-edges.csv)

</details>

### Sharpening and grain

For these two frames we chose **Amount 2.00**, **Radius 1 px** and **Protect Film Grain on**. Both came from the [same 2,400 dpi strip](#automatic-and-manual-color) under raised ANR glass with *Transparency Unit* and focus 89. We matched each frame’s color to its own Frontier JPEG using *Match Lab Scan* and left dust correction off.

Open either comparison at full size. The bottom row enlarges the café railing and park sign **4×** relative to the pictures above.

| 04 · Café | 05 · Park |
| --- | --- |
| [![V700 and Frontier scan 000041 side by side, with a detail of the chairs and curved railing](examples/tu89-cafe-sharpening.jpg)](examples/tu89-cafe-sharpening.jpg) | [![V700 and Frontier scan 000042 side by side, with a detail of the lettering on the park sign](examples/tu89-park-sharpening.jpg)](examples/tu89-park-sharpening.jpg) |

**Why turn protection on?** At 2.00 with protection off, the chair backs looked crisp, but the gray wall below the railing looked speckled. With protection on, the wall looks smoother and the chair outlines stay distinct. The Frontier wall still looks a little smoother.

[![Café wall and chair crops at the same scale across three columns. From left to right, V700 with grain protection off, V700 with protection on and Frontier SP-3000.](examples/cafe-grain.png)](examples/cafe-grain.png)

<details>
<summary>How we measured texture on the café wall</summary>

At 2.00 and 1 px, grain protection reduced fine-scale brightness variation by **39%** across five patches of this wall. The average fell from **5.63** to **3.43** on a 0–255 scale. With sharpening off it was **2.42**. These values include film grain, wall texture, scanner noise and JPEG compression.

We measured the same five patches in each full-size V700 JPEG (2,192 × 3,388 px) before resizing for the comparisons. For each grayscale patch we subtracted a Gaussian blur (σ = 1.2 px), excluded four pixels on each side and took the standard deviation of the residual. We averaged the five results with equal weight.

[Download patch coordinates and measurements for amounts 0.50–2.00 and the unsharpened baseline](examples/cafe-grain.csv)

</details>

#### Earlier edge width test

This separate test asked which setting came closest to the Frontier’s edge widths. We matched the TU / 89 café capture to `000041`, lowered exposure by 0.15 and set midtone to 0.84. Then we changed only sharpening on the 2,400 dpi image.

![SP-3000 and three V700 renders of the café, showing the chairs, light fixture and table at a sharpening radius of one pixel.](examples/raised-sharpening.png)

| Amount at 1 px radius | 440 edges selected on the SP-3000 | 413 edges selected on the V700 |
| --- | ---: | ---: |
| Off | +4.77% | +0.29% |
| 0.30 | +1.87% | −2.71% |
| 0.40 | +1.40% | −3.71% |
| 0.50 | +0.19% | −4.90% |

Of the four settings tested, **0.50** came closest on lab-selected edges. On V700-selected edges, sharpening off came closest. Inspect both fine detail and smooth areas at 1:1 before applying a setting to an entire roll.

[Download the café preset](examples/raised-cafe.preset.json) for *Profiles → Film Presets… → Import JSON…*. It includes the fitted color for this negative. If you only want to try the sharpening, keep your own color edits and compare amounts 0.40 and 0.50 at a 1 px radius.

<details>
<summary>How to read the comparison CSVs</summary>

We aligned each render to the upright lab JPEG using SIFT features and a robust affine fit. Compare the same frame and region (interior, railing or counter). For color, we smoothed sRGB values with a Gaussian σ of 7 lab pixels, sampled every fourth pixel and measured CIELAB distance. Midtones use the central half of lab luma values, subtracting the lab from the Epson render.

For detail we used unsmoothed 10–90% luma transitions in lab pixels. We kept sites measurable across all renders in the column and took the median of per-edge changes. Compare the same `anchor` image. The `radius_one` rows cover the 1 px test.

- `sp` is the Frontier JPEG. `auto` and `fit` share the original Epson Scan 2 capture. `low` and `minus` are the 600 dpi checks. `first` and `repeat` are separate 1,200 dpi USB captures. `anr1` through `anr4` are the four 1,200 dpi ANR passes.
- `glass12` uses the first two frames of `anr4` as a shorter strip. `glass24` and `glass32` are the 2,400 and 3,200 dpi captures. `short` is the partial focus 89 test on frame 01.
- `tray0`, `tray1`, `tray2` and `tray4` are the four V850 heights on TU at 2,400 dpi. `tray1g` uses 8×10 and `tray1hi` uses TU at 3,200 dpi.
- `focus-*` denotes notch 0 tests. `glass-*` and `tu-*` are the initial raised ANR patches. `raised-*` denotes the recentered patches after flipping the glass. The seven `sweep-*` patches use TU after the flip. Suffixes identify focus values and repeats.
- `anrtu24` and `anrtu32` are lab-matched full café scans on TU at 2,400 and 3,200 dpi. `tone24` and `tone32` include the exposure and midtone changes described above. `soft24`, `final24` and `crisp24` add 1 px sharpening to `tone24` at 0.30, 0.40 and 0.50.
- `sh1` through `sh5` use the original `anrtu24` match with amount/radius pairs of 0.50/1, 0.25/2, 0.50/2, 0.75/2 and 0.30/3 px. Renders of the same TU café capture share the alignment of the original match.

</details>

## Build from source

Use **macOS 14 or later** and **Xcode with Swift 6**. To build and launch on Apple silicon, run the following in Terminal.

```sh
git clone https://github.com/hoangperry/Emulsion.git
cd Emulsion
make arm64
open .build/arm64/Emulsion.app
```

For Intel use `make intel` and `.build/intel/Emulsion.app`. For both architectures use `make universal` and `.build/universal/Emulsion.app`. The Intel binary has been cross-compiled and checked for architecture. Testing on Intel hardware is still pending.

### USB scanner helper

Emulsion runs `scanimage` with the `epson2` backend as a separate native process. The DMG and all app ZIPs include it. A source build without a bundled helper looks for a native Homebrew installation (`brew install sane-backends`). Infrared support varies by build.

Extract the [matching scanner source archive](https://github.com/hoangperry/Emulsion/releases/download/v0.9.2/Emulsion-0.9.2-scanner-source.zip). It includes SANE Backends 1.4.0, libusb 1.0.30, their licenses and the [build script](config/build-scanner.sh). From the Emulsion repository, point the first argument at the directory containing both upstream archives.

```sh
bash config/build-scanner.sh "/absolute/path/to/scanner-source" "$PWD/.build/scanner"
make arm64 SCANNER_DIR=.build/scanner
```

Substitute `intel` or `universal` for `arm64` as needed. The script checks both archives, enables the infrared mode in `epson2` and builds both architectures offline. The helper stores the IR channel as a grayscale image. Emulsion requests 16 bits per sample.

### Package a universal disk image

Only maintainers building a DMG need [dmgbuild](https://pypi.org/project/dmgbuild/1.6.7/). After building the helper above, run these commands in the repository.

```sh
python3 -m venv .build/dmg-tools
.build/dmg-tools/bin/python -m pip install dmgbuild==1.6.7
make dmg SCANNER_DIR=.build/scanner DMGBUILD=.build/dmg-tools/bin/dmgbuild
```

The [packaging script](config/package-dmg.sh) checks the bundle, verifies and mounts the image read-only, then checks the installed layout, signatures, native slices, system library paths and helper startup before writing `.build/Emulsion.dmg`. Local builds use ad-hoc signing. Release builds go through Developer ID signing and Apple notarization before packaging. The DMG contains the stapled app and has no separate signature.

### Verification

Run `make test` for release-mode tests and coverage. Cases that require private scans are skipped when the fixtures are unavailable. Install SwiftLint with `brew install swiftlint`, then run `make lint`. The [Makefile](Makefile) lists the build targets.

<details>
<summary>What we verified with saved scans and the GT-X900</summary>

- **Detection speed.** On an M4 Pro, two 23.7 MP TIFFs took 47.6–49.3 ms in 0.2 and 280.2–283.3 ms in 0.1 for straightening, detection and column correction. These are per-file medians from seven runs after warm-up, excluding USB, loading and thumbnails.
- **Preview detection.** Three saved 75 and 150 dpi previews each yielded six regions. The last was partial under loose glass and complete in the holder.
- **Edge reading.** Nine valid barcodes and four matching numbers identified KODAK PRO 100, DX 96-15, reversed order and starting frame 04. A live 2,400 dpi scan of frame 04 also supplied the stock and DX code.
- **Border isolation.** On that scan the full-border and cropped renders measured 3,296 × 3,591 and 2,194 × 3,389 px. All 7,435,466 overlapping pixels matched in all three channels before JPEG encoding.
- **Roll assembly.** Adding frames 04–08 in groups of three and two matched adding all five together for Auto, Manual and Negative. Film numbering preserved image pixels and DPI on all ten Auto and Manual exports.
- **Proof quality.** With sharpening and dust correction off, a 6× reduction differed from the mean of each 6 × 6 block by less than 0.002 per channel on average (0–255 scale) before JPEG compression.

The [live multi-pass test](#infrared-and-merge-results) used a native harness. A complete interactive scan session, live calibration sweeps and real camera RAW import still need end-to-end verification.

</details>

## Support

If Emulsion helped you get more out of your scanner, you can [buy me a coffee on Ko-fi](https://ko-fi.com/hoangperry). Thanks for supporting the project.

## License

The [MIT License](LICENSE) covers Emulsion’s own Swift code, tests and build files. The SANE patch in the [scanner build script](config/build-scanner.sh) follows SANE’s license. The project name, photographs, sample scans, logos and artwork, including the media in `examples/`, are outside the MIT grant.

From version 0.9.2, each app bundle includes the MIT notice in `Contents/Resources/Licenses/Emulsion-MIT.txt`.

The bundled scanner helper runs as a separate process. It uses [SANE Backends](https://gitlab.com/sane-project/backends) with the `epson2` backend (GPL-2.0) and [libusb](https://github.com/libusb/libusb) (LGPL-2.1-or-later). Each component retains its own license. See the notices in `Contents/Resources/Licenses` and the matching scanner source archive in [GitHub Releases](https://github.com/hoangperry/Emulsion/releases) for the upstream sources, patch and build instructions.

Emulsion is an independent project. Epson does not sponsor or endorse it. Epson and SilverFast product names belong to their respective owners. The app does not bundle Epson Scan or Epson’s proprietary drivers.
