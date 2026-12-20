# Emulsion

Emulsion is a native macOS app for scanning 35 mm film with the **Epson Perfection V700 Photo (GT-X900)**. Scan a strip over USB or open an existing TIFF. Emulsion straightens the strip, detects frames, and converts color negatives to positives. Adjust each frame and export the whole strip as 16-bit TIFFs, JPEGs or both.

**[Download Emulsion 0.8.1](https://github.com/hoangperry/Emulsion/releases/tag/v0.8.1)** for macOS 14 or later. Choose [Apple silicon (ARM64)](https://github.com/hoangperry/Emulsion/releases/download/v0.8.1/Emulsion-0.8.1-arm64.zip), [Intel](https://github.com/hoangperry/Emulsion/releases/download/v0.8.1/Emulsion-0.8.1-x86_64.zip) or [Universal](https://github.com/hoangperry/Emulsion/releases/download/v0.8.1/Emulsion-0.8.1-universal.zip). The builds run natively, use ad-hoc signatures and have no Apple notarization. [macOS may block the first launch](https://support.apple.com/en-us/102445).

## From negative to contact sheet

| Scanned edges · negative | Edited frames · positive |
| --- | --- |
| [![Kodak Pro 100 frames 4 through 8 with the original mask, perforations and edge codes](examples/negative.jpg)](examples/negative.jpg) | [![The same five frames on black strips with frame numbers and the film stock](examples/filmstrip.jpg)](examples/filmstrip.jpg) |

Both prints show **KODAK PRO 100** frames **4–8** as they lie on the strip. The café and park stay sideways. On the left, the letters, numbers, barcodes and perforations come from the scan. On the right, Emulsion reconstructs the borders from the details in [Contact Sheet](#reuse-a-look-or-make-a-contact-sheet).

| Fit scans · reconstructed edges | Full roll · 40 positions |
| --- | --- |
| [![Negative contact sheet with soft edge lettering printed on the measured film base](examples/film-base.jpg)](examples/film-base.jpg) | [![Full roll with the five scanned frames in slots 4–8 and 35 empty spaces](examples/full-roll.jpg)](examples/full-roll.jpg) |

The same five scans appear in both layouts. *Fit scans* leaves out unused space. *Full roll* puts the frames in their numbered positions, with six per row and four on the last strip. The empty slots show the film base on a negative and black on a positive. You can [assemble one roll from several TIFFs](#assemble-a-roll-from-multiple-scans) as you scan.

## Auto color and manual adjustments

These five frames come from **one 48-bit V700 negative scan** under raised ANR glass at 2,400 dpi, using *Transparency Unit*, focus 89 and brightness −1. Both columns use only that TIFF. No lab scan, reference profile or color match was used.

| Strip Auto | Strip Auto with manual adjustments |
| --- | --- |
| ![Café with the original automatic balance](examples/auto-01.jpg) | ![Café with warmer wood and lighter shadows under the balcony](examples/manual-01.jpg) |
| ![Park path and trees with automatic balance](examples/auto-02.jpg) | ![Park path with less magenta and brighter foliage in the shade](examples/manual-02.jpg) |

**01 · Café** — Look at the floor beneath the balcony. Lifting the midtones brings out the tables, and a small shift toward red and yellow warms the café lights.

**02 · Park** — A shift toward green reduces the magenta cast on the path. A higher midtone setting opens up the shade beneath the trees.

<details>
<summary>See frames 03–05 · Gallery, street and sculpture garden</summary>

| Strip Auto | Strip Auto with manual adjustments |
| --- | --- |
| ![Gallery and trees with automatic balance](examples/auto-03.jpg) | ![Gallery with a warmer roof and slightly lower exposure](examples/manual-03.jpg) |
| ![City street with automatic balance](examples/auto-04.jpg) | ![Street with cooler glass and brighter shadows](examples/manual-04.jpg) |
| ![Sculpture garden with automatic balance](examples/auto-05.jpg) | ![Sculpture garden with brighter greens and a cooler sky](examples/manual-05.jpg) |

</details>

### Try the edits

Download any preset below and choose *Profiles → Film Presets… → Import JSON…*. Apply it to a color negative. Emulsion calculates the balance from your strip and adds the preset adjustments. The result depends on your film and lighting.

| Preset | Exposure | Contrast | Saturation | Cyan | Magenta | Yellow | Midtone |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Strip Auto | 0.00 | 1.00 | 1.00 | 0.00 | 0.00 | 0.00 | 1.00 |
| [01 · Café](examples/manual-01.preset.json) | 0.04 | 0.97 | 1.10 | -0.03 | -0.03 | 0.06 | 1.07 |
| [02 · Park](examples/manual-02.preset.json) | 0.02 | 0.97 | 1.18 | 0.01 | -0.06 | 0.05 | 1.14 |
| [03 · Gallery](examples/manual-03.preset.json) | -0.06 | 0.98 | 1.09 | -0.04 | -0.04 | 0.04 | 1.10 |
| [04 · Street](examples/manual-04.preset.json) | 0.01 | 0.98 | 1.14 | 0.02 | -0.05 | -0.03 | 1.10 |
| [05 · Sculpture garden](examples/manual-05.preset.json) | 0.02 | 0.98 | 1.13 | 0.04 | -0.05 | -0.04 | 1.15 |

Both columns use the same orientation, crop and sharpening (0.50 at 1 px). Frames 03–05 have 50 pixels trimmed from the top to remove a yellow edge. The previews are sRGB JPEGs resized to 1,080 pixels on the long side.

**How Strip Auto works.** Following [Sasha’s OptiScan 135 editor notes](https://github.com/sasha-nordiclab/optiscan135/blob/main/docs/editor.md), Emulsion estimates a shared color balance across the strip and adjusts tone for each frame. It samples the interiors of complete frames, aligns the red and blue density curves to green, then sets black, white and midtone levels per frame. This helps a green park and a warm interior retain different lighting. A strip dominated by one color can still fool the estimate. Absolute color accuracy has not been measured with a calibrated target.

[Edit and export](#edit-and-export) · [Raised ANR tests](#raised-anr-glass-tests) · [Focus sweep](#focus-on-raised-film) · [V850 holder tests](#v850-holder-tests) · [Earlier scanner comparisons](#comparing-the-v700-with-the-frontier-sp-3000)

## Build and run

Use the globe in the toolbar to choose *System Default*, *English*, or *Tiếng Việt*. The default follows your Mac’s first preferred language, using Vietnamese when it’s first and English otherwise. Emulsion remembers your choice. This guide uses the English labels.

To build from source, you need **macOS 14 or later** and **Xcode with Swift 6**. On Apple silicon, run these commands in Terminal.

```sh
git clone https://github.com/hoangperry/Emulsion.git
cd Emulsion
make arm64
open .build/arm64/Emulsion.app
```

On an **Intel Mac**, replace the last two commands with `make intel` and `open .build/intel/Emulsion.app`. To build for both architectures, run `make universal` and open `.build/universal/Emulsion.app`. Emulsion requires native execution and does not run under Rosetta. The Intel build has been cross-compiled and its architecture verified. Testing on Intel hardware is still pending.

**Already have a scan?** Use **⌘O** (*Open Image*) and skip to [Edit and export](#edit-and-export). No scanner or SANE installation is required. Emulsion treats TIFFs as negatives by default. For a positive TIFF, turn off *Invert Negative*. JPEG, PNG and HEIC/HEIF files open as single positive images. For backlit captures, choose *Tools → Camera Negative* instead.

## Scan over USB

**Release builds include a native USB helper.** Emulsion runs `scanimage` as a separate process with the `epson2` backend. No Homebrew installation is needed for these builds. If you build from source without the helper, Emulsion looks for a native `brew install sane-backends` installation. Some builds omit infrared capture.

<details>
<summary>Build the bundled scanner helper from source</summary>

Extract the [matching scanner source archive](https://github.com/hoangperry/Emulsion/releases/download/v0.8.1/Emulsion-0.8.1-scanner-source.zip). It includes SANE Backends 1.4.0, libusb 1.0.30, their licenses and the [build script](config/build-scanner.sh). From the Emulsion repository, point the first argument at the directory containing both upstream archives.

```sh
bash config/build-scanner.sh "/absolute/path/to/scanner-source" "$PWD/.build/scanner"
make arm64 SCANNER_DIR=.build/scanner
```

Substitute `intel` or `universal` for `arm64` as needed. The script checks both archives, enables the infrared mode in `epson2` and builds both architectures offline. The helper stores the IR channel as a grayscale image. Emulsion requests 16 bits per sample.

</details>

Open *Scan Film* and choose the mount before previewing. For film raised above the scanner bed under loose anti-Newton ring (ANR) glass, [start with *ANR · TU*](#raised-anr-glass-tests). Center the film and check both ends in the narrower preview.

| Film Mount | When to use it | SANE source / focus | Initial resolution / TIFF Brightness |
| --- | --- | --- | --- |
| *ANR · 8×10* | You need the wider scan area | `TPU8x10` / 64 | 1,200 dpi / *Default* |
| *ANR · TU* | Raised film under loose ANR glass | `Transparency Unit` / 89 | 2,400 dpi / −1 |
| *V850 Holder* | Film in the holder, with the feet set by hand to [notch 2](#holder-height) | `Transparency Unit` / 89 | 2,400 dpi / −1 |

1. **Position the film.** Keep the calibration area at the top of the bed clear of film, glass and the holder. Quit Epson Scan 2. If the USB device is busy and the option appears, select *Quit Epson Scanner Monitor and leave it off*.
2. **Preview the bed.** Select *Quick · 75* and click *Scan Preview*. Switch to *Detailed · 150* if you have trouble seeing the edges. Choose a strip from *Detected Strips* or drag to define a region. Include clear film base between frames for color sampling.
3. **Check resolution and brightness.** Use 1,200 dpi for a quick strip check or [2,400 dpi for a final scan](#choosing-a-resolution). If the red channel clips, check the calibration area and try −1 before −2. Return toward *Default* if dense areas lose detail. *TIFF Brightness* affects capture only, so the preview won’t reflect the change.
4. **Capture the negative.** Click *Scan TIFF* to scan the selected area and choose a new filename. For multiple strips, *Scan … Detected Strips* saves each detected region as a separate TIFF and ignores manual changes to the amber rectangle. Keep the original 48-bit RGB TIFFs so you can revisit the conversion.

*Save Area* and *Use Saved Area* work separately for each mount. Switching mounts clears the preview and loads that mount’s saved calibration or initial settings. Preview again whenever the film, glass or holder moves.

## Scan and convert full film borders

1. Place a 35 mm strip under ANR glass with both rows of perforations visible. The V850 holder covers the edges, so the option is disabled for that mount.
2. In **Scan Film**, center the selection on the picture and enable **Include 35 mm film edges**. Emulsion allows 38 mm across the strip to fit the film and a small margin. Check the highlighted area and any clipping warning before a single scan, batch or paired capture. With a tilted strip, neighboring scan rectangles may overlap slightly to retain all four corners.
3. For an existing negative TIFF, choose **Film Conversion → Keep Full Film Border**. Use **Sync** to copy that choice to checked frames. When both rows are detected, Emulsion renders the film edges and measures exposure, color and detail inside the picture. The histogram also excludes the rails. If detection is uncertain, the app keeps the current crop, samples its center and shows a warning. Include the edges in the crop in that case.

**Scanned edges** in Contact Sheet works independently of individual exports. On a positive, Emulsion uses the light transmitted through the actual perforations to keep them visible against the dark film base. The frame numbers and DX markings below come from the scan.

[![Positive print with the original Kodak lettering and perforations](examples/full-border.jpg)](examples/full-border.jpg)

## Proof and calibrate before a final scan

**Scan Film → Proof Sheet** uses the last 75 or 150 dpi bed preview. Choose all detected strips or the current rectangle, then split into frames or keep strips together. Switch between negative and positive, turn the proof 180° or adjust positive exposure. **Save Sheet JPEG** includes the whole proof. Click the frames you want as 48-bit TIFFs and start the scan from the sheet. Leave the film in place until the last pass finishes. A preview is useful for selecting pictures, but its pixels cannot show final focus.

[![Preview Contact Sheet with six regions detected from a 150 dpi bed scan](examples/preview-sheet.png)](examples/preview-sheet.png)

**Scan Film → Calibrate** compares raw green-channel edge widths, clipping and usable tonal range. Select a region with sharp detail and light and dark tones near its center. Emulsion tests up to 20 × 12 mm there at 2,400 dpi. A focus sweep tries 64, 76, 89, 104, 114 and 124. A separate brightness sweep compares 0, −1 and −2. **Choose TIFFs** inspects saved scans without the scanner. The nine-zone map flags uneven detail and the ring check looks for concentric color bands. Inspect these warnings at 1:1. Smooth subjects and scene geometry can also trigger them.

[![Emulsion comparing six focus settings from a saved V700 sweep](examples/calibration.png)](examples/calibration.png)

**Apply & Save** remembers focus and brightness separately for ANR · 8×10, ANR · TU and the V850 holder on the GT-X900 model. The holder notch is a manual record. Adjust all feet yourself, with 0 highest and 4 lowest on the holder tested here. These are capture settings. Color profiling against an IT8 target is outside this calibration.

On the saved [raised ANR sweep](#focus-on-raised-film), the automatic check kept **89**. The smallest measured width was 7.13 px at 114 versus 7.36 px at 89. That 3.1% difference falls below the 5% threshold for switching. This quick screen samples each scan independently. The matched-edge experiment below compares the same features across passes.

## Read the film and inspect frames

- **Tools → Film Edges** reads visible film markings on the Mac. Include the perforations and both complete edges of the strip. With the V850 holder selected, Emulsion skips automatic reading. On eligible multi-frame negatives it checks DX barcodes, frame sequence and repeated lettering before filling an untouched label. A single frame with both edges can provide a suggestion. Confirm it before applying it. Review the edge crop, stock, format, direction, DX code and first frame. Use **Apply Label** to correct them. A barcode alone cannot tell you the camera, lens or development lab.
- **Tools → Camera Negative** accepts backlit JPEG, PNG, HEIC/HEIF, TIFF and camera RAW files supported by macOS. Keep the film flat and the light even. The system decoder opens supported RAW files up to 512 MiB within the image size limit. Choose this command for a JPEG negative so Emulsion knows to invert it.
- **Tools → Film Loupe** (⌘L) inspects the corrected frame or the original negative at 2×, 4× or 8×. Hover to follow detail and use the arrow keys to change frames. For frames over 32 megapixels the loupe renders a preview up to 5,600 px on its long edge.
- **Tools → Frame Quality & Dust** shows possible dust, bright or dark clipping, soft detail, partial crops and colored borders. Check suspected marks before correcting them. Fine grain can look like dust. **Protect Film Grain** limits sharpening on fine texture. The dust map alone leaves the original image untouched.
- **Tools → Film Library** saves rolls locally with date, film stock, camera, lens, ISO and lab. Add a strip to remember its file location, crops, edits, numbering and frame selection. Update it after further edits. The library checks the original RAW bytes or the decoded pixels of other formats before restoring edits. A strip can belong to one roll at a time. Keep the original files in place and back them up separately. Removing an entry leaves the scan on disk.

[![Frame Quality Check showing possible dust spots and a yellow border on a V700 scan](examples/quality.png)](examples/quality.png)

### Merge two scans or clean with infrared

In **Scan Film**, preview the film, select a small area and open **Multi-Pass…**. Keep the film stationary until the last pass finishes. Each completed pass stays in the folder you chose, even if you cancel a later pass.

| Capture mode | Files saved | When to use it |
| --- | --- | --- |
| **Two Brightness Levels** | A and B | Check whether a second RGB scan can recover clipped channel samples. |
| **RGB + IR** | A and IR | Inspect dust on infrared-transparent film. |
| **2 RGB + IR** | A, B and IR | Align and merge both RGB scans, then clean the merged image using the IR channel. |

**Infrared capture is experimental.** Use *ANR · TU* or *V850 Holder* and film that transmits infrared. Conventional silver-based black-and-white negatives are unsuitable. Emulsion checks for an active infrared mode before starting an RGB pass. The IR pass uses brightness −2 independently of the RGB levels. Driver brightness can be a digital adjustment. Changing it does not guarantee different optical exposure times or an increase in dynamic range.

**Working from saved files?** Open **Tools → Merge Scans / IR Cleaning…** and select *Merge*, *IR Clean* or *Merge + IR*. Use same-size 16-bit RGB TIFFs, including scans made at different exposures if available. Emulsion searches for translations of up to 24 px per axis between RGB scans. Supply an 8- or 16-bit grayscale IR TIFF already aligned to the first RGB scan, with the same dimensions.

**Inspect before saving.** Compare *Original*, *Merged* and *Result* in combined mode. In *Repairs*, magenta marks changed pixels. Click the ring to zoom to the first repair. Check *IR Channel* and adjust *Sensitivity* if needed. *Protect film edges* limits repairs to detected exposures or, when boundaries are uncertain, the middle two thirds of each axis. Dimmed areas are protected. Save a new 16-bit RGB TIFF to preserve the originals.

## Edit and export

Multi-frame scans open on the **Light Table**. Choose three, four or six frames per row. Click a photo to edit it, or click the mark beneath it to include it in a batch. Switching frames preserves your selection.

![Emulsion showing the gallery frame, film navigator, histogram and manual color controls](examples/editor.jpg)

Press **⌘1** for the Light Table, **⌘2** for Image, **⌘3** for Color, **⌘4** for Tone and **⌘5** for Filmstrip. In the editor, **⌘[** and **⌘]** move between frames. **⌘I** hides or shows the inspector. Click a changed slider’s reset arrow to restore that setting.

1. **Check framing.** In *Filmstrip*, select a frame and drag to redraw its crop. Use *Add* to draw a missed frame. To sample the film base, choose *Sample Base* and click between frames, avoiding lettering and sprocket holes.
2. **Choose a starting point.** New negative TIFFs start in *Strip Auto*. Switch to *Per Frame* for an individual estimate. Older recipes and presets without a mode retain their original conversion.
3. **Fine-tune the result.** Compare variants in *Color* and *Tone*, then adjust the sliders. Choose *Whole Image* or limit the color edits to *Shadows*, *Midtones* or *Highlights*. Open *16-bit Levels* for the black point, white point and midtone.
4. **Return to Auto.** Click *Auto Color* for this frame or *Selected* beside it for the checked color negatives. This resets color and levels while keeping the crop, orientation, sampled film base and sharpening. Use *Undo Auto Color* before making another edit. Positive and monochrome frames are skipped.
5. **Check detail.** In *Image*, use *1:1* to see one source pixel per display pixel and scroll to inspect focus. It works on crops up to 32 MP. *Fit*, *2×* and *4×* use the preview.
6. **Save the strip.** Press **⌘S** to save frame boundaries, edits and export selections as a JSON recipe. To resume, open the original TIFF and choose *Recipe → Load from JSON…*.
7. **Export.** Use *Full Frames Only* to skip incomplete frames, then *Export → Selected (n) · TIFF + JPEG* to get both files in a single pass. For a single format, choose 16-bit TIFF or JPEG for the current frame, selection or entire strip. Full-size exports retain valid source DPI.

### Add a white frame to individual photos

In **Image (⌘2) → Film Conversion**, turn on **SP-3000 White Frame**. Click **Sync** to copy the choice to the checked photos. The setting starts off and is saved in the strip recipe. The preview and individual JPEG and TIFF exports gain a narrow white edge. The source file, color measurements and contact sheets stay unchanged.

The simulation follows the slightly tilted edges, shallow side notches and warm transition observed on three SP-3000 scans. Correlated variations in width and fine grain give the edge texture. Repeated exports use the same pattern. The border sits outside the crop, so the dimensions grow and the original graded pixels are preserved before JPEG compression.

[![V700 positive with an optional simulated white frame](examples/white-frame.jpg)](examples/white-frame.jpg)

### Reuse a look or make a contact sheet

**To reuse adjustments on another strip**, open *Profiles → Film Presets…*. Start from *Current Edit*, try *Neutral*, *Soft Sun*, *Vivid* or *Monochrome*, or choose *Import JSON…*. Check *Film input* and the before-and-after preview, then apply to *Current Frame* or *Selected*. Each frame keeps its crop, orientation and film base sample. Use *Export New JSON…* to save the preset under a new filename. Load strip recipes through *Recipe* and reusable presets through *Profiles*.

**To print a roll**, press **⌘P** or choose *Profiles → Contact Sheet…*. Choose *All* or *Selected* and enter a title. *Filmstrip* keeps a consistent scale from row to row, with a shorter strip at the end when needed. The simulated full-frame strip uses a 1.3 mm gap between exposures, based on the five-frame scan above. On simulated positive strips, the film name and frame numbers have soft edges and appear slightly brighter than the DX barcode. *Classic* arranges the photos with captions.

- **Fit scans** sizes the page to the chosen frames. **Full roll · 40** reserves places for full frames 1–40. For half frames, choose *Fit scans*. Set *First frame* to the number on the first exposure of the strip, even when you select only part of it. Ascending starts at the top left with 1. Descending starts there with 40. If any selected number falls outside the roll, change the starting number or use *Fit scans*.
- **Positive** keeps negative scans in strip orientation in both *Fit scans* and *Full roll*. The sheet ignores 90° edits made to individual photos. Choose *Rotate photos 180°* to turn the pictures without changing their order or numbering. Individual image exports retain your edits.
- **Scanned edges** preserves the entire exposure and both photographed edges for negative or positive filmstrip prints. It appears when both rows of perforations can be verified for every selected negative. Check for details outside the edited crop before sharing. Use *Reverse strip* if the lettering reads backward.
- **Reconstructed edges** appear when *Scanned edges* is off. Enter *Film stock* and *First frame*, then check the numbering direction. If the first frame is 4 and you select the first, third and fifth pictures, the sheet shows 4, 6 and 8. Emulsion prints a two-track barcode only when a valid DX code and a representable number are available. The [KS-1870 perforations](https://pub.smpte.org/latest/st56/st0056-2005_stable2015.pdf#page=3) have straight sides and rounded corners, eight per edge for a full frame and four for a half frame. The negative border uses the sampled film base, gaps between exposures or an estimate from the strip. It falls back to neutral if no base is available. A † marks negatives simulated from positive images.

Save the preview as a 3,600-pixel-wide sRGB JPEG at 300 dpi. Choose *Export JPEG…* for *Fit scans* or *Classic*. In *Full roll*, use *Export strip JPEG…* for the current strip alone.

#### Assemble a roll from multiple scans

1. Open the first TIFF, press **⌘P** and select *Filmstrip → Full roll · 40*. Set *First frame* and *Numbering* from the film edge. Choose *Positive* or *Negative* and check the preview.
2. Click *Add strip to roll*. The counter shows how many of the 40 positions are filled. Close the sheet, open the next TIFF and press **⌘P** again.
3. Set the new strip’s starting number. Use *Reverse strip* if the strip runs the other way. Add it and switch between *Current strip* and *Roll* to check placement. The first strip sets the reading direction of the page. Emulsion rejects duplicate positions, different film stock names and incompatible print or edge settings.
4. In *Roll*, choose *Export roll JPEG…* **before quitting**. The roll keeps small previews in memory for this session only. To replace a strip after editing, remove it with the minus button and add it again. Removing the last strip clears the roll. Your TIFFs stay untouched.

**Name individual files by film number.** Choose *Export → Set numbers in Contact Sheet…*, check the range, then turn on *Export → Use film numbers*. Selecting the first, third and fifth frames of a strip starting at 4 gives files numbered `04`, `06` and `08`. TIFF and JPEG pairs share the same number. Filenames accept 00–99 and an optional A suffix. Half frames advance in half steps, for example `04`, `04A`, `05`. Use *Fit scans* for half frames. Opening a new scan resets this option to the default strip order.

## Comparing the V700 with the Frontier SP-3000

These earlier tests document focus, resolution and reference matching. Their lab images and fitted settings are separate from the [0.4 color examples](#auto-color-and-manual-adjustments).

<details>
<summary>Historical comparison · Auto, Match Lab Scan and the original lab JPEGs</summary>

| Emulsion · Auto | Emulsion · Matched to lab scan | Fujifilm Frontier SP-3000 |
| --- | --- | --- |
| ![Automatic conversion of the atrium negative](examples/frame-01-auto.jpg) | ![The atrium after matching the lab reference](examples/frame-01-match.jpg) | ![Frontier lab scan of the atrium](examples/frame-01-fuji.jpg) |

Both Emulsion images come from the same Epson Scan 2 TIFF. The middle image uses the JPEG on the right to estimate orientation, exposure, contrast, saturation, and color balance. This comparison shows how closely Emulsion can match a reference. Absolute color accuracy has yet to be measured with a calibrated target.

<details>
<summary>Compare two more frames from the same strip</summary>

| Emulsion · Auto | Emulsion · Matched to lab scan | Fujifilm Frontier SP-3000 |
| --- | --- | --- |
| ![Frame 2, automatic conversion](examples/frame-02-auto.jpg) | ![Frame 2, reference match](examples/frame-02-match.jpg) | ![Frame 2, Frontier scan](examples/frame-02-fuji.jpg) |
| ![Frame 3, automatic conversion](examples/frame-03-auto.jpg) | ![Frame 3, reference match](examples/frame-03-match.jpg) | ![Frame 3, Frontier scan](examples/frame-03-fuji.jpg) |

The images are rotated to the same orientation. Framing differs slightly between scanners.

</details>

To reproduce the earlier matching workflow, choose *Recipe → Match Lab Scan…* and supply a scan of the same frame. This optional command opens *Lab Scan*. Use *Undo Match* to go back.

</details>

**For raised ANR, start with *ANR · TU*, focus 89 and 2,400 dpi.** The [full café frame](#matching-detail-on-the-cafe-frame) shows how much sharpening changes the result. The SP-3000 still showed finer lines in the grating. On the café crop, raised ANR glass with `Transparency Unit` (TU) and the V850 holder were both close to the lab. Raised ANR on `TPU8x10` was visibly softer.

![The same area on the lab scan and three V700 captures. The chair backs and circular light are softest in the raised ANR capture on TPU8x10.](examples/sp3000-counter.png)

The first column comes from the **original lab JPEG**. The two raised ANR scans cover a 20 × 12 mm patch after the glass was flipped. The last column is a crop from a full frame. The Epson patches use a fixed conversion from frame 02 in the holder, with dust removal and sharpening off. They appear darker under the same conversion, so compare the outlines as well as the brightness.

### Detail on finished images

The table shows **median change in edge width relative to the lab**, measured at the same scene locations. Positive values mean broader, softer transitions. We measured the converted JPEGs here. The [mount tests](#raised-anr-glass-tests) use the original 16-bit green channel instead.

| Render | 01 · Atrium | 02 · Café | 02 · Counter only |
| --- | ---: | ---: | ---: |
| Shared edges selected on the lab image | 417 | 481 | 232 |
| Epson Scan 2 · 1,200 dpi · matched | +82.0% | +76.8% | — |
| Raised ANR · 2,400 dpi · 8×10 / 64 | +95.2% | +81.6% | +55.5% |
| Raised ANR · 2,400 dpi · TU / 89 | — | — | −2.4% |
| V850 notch 1 · 2,400 dpi · TU / 89 | +9.3% | +4.0% | — |
| V850 notch 1 · 3,200 dpi · TU / 89 | +6.7% | +2.4% | — |
| V850 notch 2 · 2,400 dpi · TU / 89 | +7.6% | +2.8% | −1.6% |

The full-frame and counter columns use different sets of edges. Selecting edges on the V850 notch 2 scan instead moved its full-frame results to +3.1% and −1.0%. Small differences can change sign. These measurements include grain, processing and compression, and cannot establish which scanner has higher optical resolution.

[See aligned detail crops](examples/sp3000-detail.png) · [Download the edge measurements, including both sets of reference points](examples/sp3000-edges.csv)

### Color on three negatives

We paired frames 01, 02 and 03 with lab JPEGs 000006, 000041 and 000042. The table reports **median ΔE76** on the common interior of each frame. A lower value means that particular render looks closer in color and lightness to the lab JPEG. The matched versions use those same references for fitting. This measures the fit to those JPEGs. Absolute accuracy requires an independent color chart. We have no lab reference for frames 04–06.

| Render | 01 · Atrium | 02 · Café | 03 · Park |
| --- | ---: | ---: | ---: |
| Epson Scan 2 · 1,200 dpi · Auto | 9.16 | 6.51 | 6.21 |
| Same TIFF · Match Lab Scan | **3.80** | **3.14** | 5.94 |
| ANR pass 04 · 1,200 dpi · matched | 4.28 | 3.91 | 5.44 |
| Raised ANR · 2,400 dpi · 8×10 / 64 | 6.16 | 6.95 | — |
| V850 notch 2 · 2,400 dpi · TU / 89 | 3.91 | 4.00 | — |
| Raised ANR · TU / 89 · 2,400 dpi · Match Lab Scan | — | 3.21 | — |
| Same TIFF · [café preset](#matching-detail-on-the-cafe-frame) | — | 2.87 | — |
| Raised ANR · TU / 89 · 3,200 dpi · adjusted tone, sharpening off | — | 2.74 | — |

On frames 01 and 02 the **holder renders** were darker through the midtones by 9.4 and 10.8 levels on a 0–255 scale. Median HSV saturation was about 11 and 9 percentage points higher than the lab. The holder renders reused the conversion settings from ANR pass 04. For closer color, match the actual scan and frame instead of carrying the settings across mounts.

<details>
<summary>All passes, reference images and measurement method</summary>

[Compare three frames side by side](examples/sp3000-color.png) · [Download all color measurements](examples/sp3000.csv)

- `sp` is the Frontier JPEG. `auto` and `fit` share the original Epson Scan 2 capture. `low` and `minus` are the 600 dpi checks. `first` and `repeat` are separate 1,200 dpi USB captures. `anr1` through `anr4` are the four 1,200 dpi ANR passes.
- `glass12` uses the first two frames of `anr4` as a shorter strip. `glass24` and `glass32` are the 2,400 and 3,200 dpi captures. `short` is the partial focus 89 test on frame 01.
- `tray0`, `tray1`, `tray2` and `tray4` are the four V850 heights on TU at 2,400 dpi. `tray1g` uses 8×10 and `tray1hi` uses TU at 3,200 dpi.
- `focus-*` denotes notch 0 tests. `glass-*` and `tu-*` are the initial raised ANR patches. `raised-*` denotes the recentered patches after flipping the glass. The seven `sweep-*` patches use TU after the flip. Suffixes identify focus values and repeats.
- `anrtu24` and `anrtu32` are lab-matched full café scans on TU at 2,400 and 3,200 dpi. `tone24` and `tone32` include the exposure and midtone changes below. `soft24`, `final24` and `crisp24` add 1 px sharpening to `tone24` at 0.30, 0.40 and 0.50.
- `sh1` through `sh5` use the original `anrtu24` match with amount/radius pairs of 0.50/1, 0.25/2, 0.50/2, 0.75/2 and 0.30/3 px. Renders of the same TU café capture share the alignment of the original match.

We aligned each render to the upright lab JPEG using SIFT features and a robust affine fit. Each row uses one of three regions, the frame interior, railing or counter. Compare rows within the same frame and region. We smoothed sRGB values at a scale of 7 lab pixels (Gaussian σ), sampled every fourth lab pixel, then measured CIELAB distance. Midtone differences use the central half of lab luma values, with the lab subtracted from the Epson render.

For detail, we sampled 10–90% luma transitions across high-contrast edges without the color smoothing step. We kept transitions measurable in every render within a column, measured widths in lab pixel units and took the median of per-edge changes. The edge CSV identifies the image used to choose the sites in the `anchor` column. Compare rows within the same frame, region and anchor. The `radius_one` rows correspond to the 1 px sharpening test.

</details>

## Choosing a resolution

**For these two 35 mm frames on our GT-X900, we chose 2,400 dpi.** At 3,200 dpi, the TIFFs were 78% larger and measured edges narrowed by less than 1% with either mount. With the V850 holder, 2,400 dpi saved 70 seconds per pair of frames.

| Mount | Resolution | Scan time | Strip TIFF | First frame after cropping |
| --- | ---: | ---: | ---: | ---: |
| Loose ANR glass | 2,400 dpi | 200.5 s | 215 MiB | 3,396 × 2,178 px |
| Loose ANR glass | 3,200 dpi | 282.6 s | 383 MiB | 4,528 × 2,904 px |
| V850 holder, notch 1 | 2,400 dpi | 119.0 s | 136.4 MiB | 3,391 × 2,178 px |
| V850 holder, notch 1 | 3,200 dpi | 189.2 s | 242.8 MiB | 4,519 × 2,908 px |

Compare times **within each mount**. The loose glass scans covered 52 × 81 mm using `TPU8x10` and focus 64. The holder scans covered 34.7 × 77.1 mm using `Transparency Unit` and focus 89. Times include writing the 48-bit RGB TIFF. At 3,200 dpi, edges narrowed by a median of 0.36% under loose glass (758 matched sites) and 0.67% in the holder (706 sites).

## Raised ANR glass tests

**Changing the scan source made the biggest difference with raised film.** Our 8×10 setup used 2–3 mm of rubber supporting 2–3 mm of clear glass, with the film on that glass and a loose ANR sheet on top. We haven’t tested film directly on the scanner platen. The *8×10* label identifies the wider scan area.

We left the film in place for five passes at 2,400 dpi. Across [169 shared edges in the original green channel](examples/anr-focus.csv), switching from `TPU8x10` to `Transparency Unit` narrowed edges by a median of **34.2% at focus 64** and **35.2% at focus 89**. Changing focus within either source gave a median change under 0.3%, similar to repeating the first scan. We calculated percentages at each edge before taking the median, so they can differ from the ratios of the widths below.

![The railing and light fixture have clearer edges with Transparency Unit at both focus settings.](examples/anr-focus.png)

| SANE source | Focus | Median edge width |
| --- | ---: | ---: |
| `TPU8x10` | 64 | 120.1 µm |
| `TPU8x10` | 89 | 123.0 µm |
| `Transparency Unit` | 89 | 80.9 µm |
| `Transparency Unit` | 64 | 81.2 µm |
| `TPU8x10` (repeat) | 64 | 122.3 µm |

**After flipping the ANR glass and recentering the film**, we compared 171 shared edges. The median change in width was under 0.1% with `Transparency Unit` at 89 and +4.5% with `TPU8x10` at 64. The film shifted, so we can’t isolate the effect of glass orientation. We didn’t measure Newton rings.

**With the same source and focus** (`Transparency Unit`, 89), the V850 holder at notch 2 produced edges 2.0% wider than the recentered ANR setup and 2.6% wider than the original setup across 175 shared sites. This small difference on one patch gives little reason to favor either mount for sharpness alone.

### Focus on raised film

**Keep focus 89 on this setup.** We tried six settings on the same 20 × 12 mm café detail after flipping the top glass. We kept the film in place and used `Transparency Unit`, 2,400 dpi, 48-bit RGB, brightness −1 and no color correction. We repeated 89 at the end to check scan-to-scan variation.

| Pass | Focus command | Time | Median change in edge width |
| ---: | ---: | ---: | ---: |
| 1 | 89 | 53.22 s | −0.19% |
| 2 | 76 | 40.58 s | +0.45% |
| 3 | 104 | 40.72 s | +0.38% |
| 4 | 64 | 40.78 s | +0.01% |
| 5 | 124 | 40.68 s | +0.08% |
| 6 | 114 | 40.68 s | +0.54% |
| 7 | 89 | 40.68 s | +0.19% |

At each of [177 edges](examples/raised-focus.csv), we used the mean width of the two 89 passes as the baseline. The CSV gives pixel coordinates in pass 1 and raw green-channel widths in µm. Positive changes mean softer edges. Selecting edges on pass 7 instead gave 184 sites and the same conclusion. None of the other commands narrowed the median transition.

The first pass included a lamp warm-up retry and produced a brighter positive. Excluding that pass and comparing the other five settings with pass 7 gave **+0.09% to +0.54%** across 190 common edges. That is too little to establish an optimum on one patch. The driver logged each requested value, but we could not measure lens travel.

[Compare all seven passes with the SP-3000 in color](examples/raised-focus.png)

### Matching detail on the cafe frame

We scanned a 34.7 × 40 mm area at **TU / 89**. The 2,400 dpi TIFF took **82.68 s** (70.6 MiB). The 3,200 dpi TIFF took **119.42 s** (125.9 MiB). Across [373 edges on the negative](examples/raised-dpi.csv), 3,200 dpi narrowed transitions by **0.77%** overall and **0.53%** at the outer 172 sites. We marked sites outside the central 70% of either crop dimension as outer.

[Compare the two resolutions and a lightly sharpened 2,400 dpi render](examples/raised-cafe.png)

For the finished image, we used *Match Lab Scan* with JPEG 000041, reduced *Exposure* by 0.15 and set *Midtone* to 0.84. We then changed only *Sharpening* on the same 2,400 dpi capture.

![SP-3000 and three V700 renders of the café, showing the chairs, light fixture and table at a sharpening radius of one pixel.](examples/raised-sharpening.png)

| Amount at 1 px radius | 440 edges selected on the SP-3000 | 413 edges selected on the V700 |
| --- | ---: | ---: |
| Off | +4.77% | +0.29% |
| 0.30 | +1.87% | −2.71% |
| 0.40 | +1.40% | −3.71% |
| 0.50 | +0.19% | −4.90% |

Both columns show median changes in rendered edge width **relative to the SP-3000**. At 0.50 the lab-selected edges came closest. On Epson-selected edges, the unsharpened version was closest. Sharpening increases local contrast and can emphasize grain. These results do not establish equal optical detail.

[Download the 0.50 café preset](examples/raised-cafe.preset.json) and open it through *Profiles → Film Presets… → Import JSON…*. It includes the color settings for this negative. For another frame, start with its own color adjustment and try *Amount* 0.40–0.50 at *Radius* 1 px on the full-size export. The preset leaves scanner settings unchanged.

## V850 holder tests

**Our starting point is the V850 glass holder at notch 2 (middle), 2,400 dpi, `Transparency Unit`, focus 89, 48-bit RGB and brightness −1.** The two frames took 120 seconds. This is a starting point for this scanner and strip. We have not measured notch 3.

We first compared resolutions under loose ANR glass and tried changing focus alone. At notch 1 we compared two source and focus combinations, then repeated the resolution test. We moved the holder to 2, 4 and finally 0, where we ran four short passes without moving the film.

At notch 1, moving from `TPU8x10` with focus 64 to `Transparency Unit` with focus 89 narrowed edges by 39.6%. Look at the fine grating below the handrail in the top row.

![GT-X900 scans at 2,400 dpi. The grating is clearest with the holder and Transparency Unit at focus 89. The four holder heights show much smaller differences around the round table.](examples/v850-test.png)

### Mount and scanner settings

| Mount | SANE source | Focus | Median edge width at 435 shared sites |
| --- | --- | ---: | ---: |
| Loose ANR glass | `TPU8x10` | 64 | 127.9 µm |
| V850 holder, notch 1 | `TPU8x10` | 64 | 131.1 µm |
| V850 holder, notch 1 | `Transparency Unit` | 89 | 80.5 µm |

The last setup also narrowed edges by 38.2% relative to loose glass on `TPU8x10`. That comparison changed the mount, source and focus together. The [raised ANR retest](#raised-anr-glass-tests) compares the two mounts with identical scanner settings. In an earlier test under loose glass, changing focus alone from 64 to 89 narrowed edges by just 0.21% across 113 sites.

[SANE epson2 1.4.0 accepts integers from 0 to 254](https://gitlab.com/sane-project/backends/-/blob/1.4.0/backend/epson2.c#L295). Its [two reference positions](https://gitlab.com/sane-project/backends/-/blob/1.4.0/backend/epson2.h#L73-87) are 64 for the glass and 89 for 2.5 mm above it. The driver reported 64 before each short pass and logged each requested setting. That establishes which commands were sent. It does not show how far the optics moved or how many positions the GT-X900 can resolve. Adjust the holder height by hand.

### Holder height

We numbered the five positions from **0 (highest) to 4 (lowest)**. We kept `Transparency Unit`, focus 89, 2,400 dpi and the scan area fixed. We matched 577 sites across all four scans, starting from notch 1. Positive values mean a wider, softer edge than at notch 2.

| Notch | Height | Scan time | Median change vs. notch 2 | Sites with a wider edge than notch 2 |
| ---: | --- | ---: | ---: | ---: |
| 0 | Highest | 122.68 s | +2.21% | 63% |
| 1 | One step above middle | 119.00 s | +1.47% | 60% |
| 2 | Middle | 119.98 s | Reference | — |
| 4 | Lowest | 120.69 s | +2.53% | 66% |

**Notch 2 had a small lead.** Starting the matching process from notch 0 or 2 gave the same ranking. We made one full pass per height on one GT-X900. We have yet to test notch 3. Try a detailed area on your own strip before scanning a full roll.

### Focus at a fixed height

At notch 0 we scanned the same 20 × 12 mm area four times at 2,400 dpi using `Transparency Unit`. We kept the film in place and compared 251 shared edges against the first pass.

| Pass | Focus | Scan time | Median change in edge width | Median absolute change |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 89 | 37.78 s | Reference | — |
| 2 | 64 | 37.43 s | −0.16% | 2.97% |
| 3 | 76 | 37.43 s | +0.41% | 3.21% |
| 4 | 89 | 37.33 s | +0.05% | 3.30% |

Changing the focus command alone showed no clear benefit on this patch. Individual edges varied about as much between the two passes at 89 as they did after changing the setting. We kept 89 as the holder baseline.

<details>
<summary>How we measured sharpness</summary>

We captured the negatives as positive film with brightness −1 and color correction off. We aligned the scans using image features, then measured the 10–90% intensity transition across each edge in the original green channel before sharpening or dust removal. We used the requested dpi to convert pixel distances to micrometers on film. Narrower transitions indicate crisper edges.

Each comparison uses only sites shared by its scans. We calculated the percentage change at each site and took the median, so the percentages can differ from the ratio of the displayed medians. These scene measurements include the camera, film and scanner. They cannot establish the scanner’s absolute optical resolution or color accuracy.

</details>

## Development

On an M4 Pro, Emulsion 0.2 straightened the strip, detected frames, and corrected column brightness in **47.6–49.3 ms**, compared with **280.2–283.3 ms** in 0.1. These are per-file medians over seven runs after one warm-up on each of two 23.7 MP TIFFs. This measurement excludes USB scanning, file loading, and thumbnail generation.

Run `make test` for the test suite and code coverage. Tests that require private scans are skipped when those files are unavailable. Install SwiftLint with `brew install swiftlint`, then run `make lint` to check formatting and style. See the [Makefile](Makefile) for all build targets.

Emulsion 0.8.1 passed **258 tests in 32 suites** on Apple silicon with the scan fixtures available. Line coverage in `Sources/Emulsion` was 86.93% (14,900 of 17,140). Lint reported no violations. All three bundles passed architecture and ad-hoc signature checks. The Intel build was cross-compiled and still needs testing on Intel hardware.

We replayed three saved V700 previews at 75 and 150 dpi. Each produced six regions. The last region was partial on both loose-glass scans and complete on the V850 holder scan. On the 2,400 dpi strip, the edge reader identified **KODAK PRO 100**, DX **96-15**, reversed order and a starting frame of **04**. Nine valid barcodes and four matching frame numbers supported the reading. Two repeat scans of the same area aligned within one pixel, with no clipped samples to recover.

We also captured a live 150 dpi preview and a 2,400 dpi 48-bit RGB TIFF of frame 4 using native ARM64 `scanimage`. Emulsion read **KODAK PRO 100** and DX **96-15** from that single negative. Auto Color rendered 3,296 × 3,591 pixels with the film edges and 2,194 × 3,389 without. All **7,435,466** overlapping picture pixels matched across all three channels before JPEG encoding.

**Live multi-pass test on the GT-X900.** A native ARM64 test harness ran the app’s capture and processing code with the bundled helper on a 16 × 16 mm café crop at 2,400 dpi (*ANR · TU*, focus 89). RGB A at −1 took 46.3 s, RGB B at 0 took 45.9 s and IR at −2 took 64.1 s. All three TIFFs measured 1,512 × 1,512 pixels at 16 bits per channel. RGB alignment measured (0, 0) px. No clipped RGB samples needed replacement. Normal sensitivity with edge protection changed 15 pixels. This counts pixels, not individual dust particles.

In a separate IR exposure check on the same area, 97.18% of IR samples clipped at default brightness and none clipped at −2. A previous three-file test repaired 12 pixels. These observations are specific to this scanner and film. The full interactive scan workflow, live calibration sweeps and real camera RAW import still need verification.

On the five 2,400 dpi scans above, splitting frames 4–8 into groups of three and two produced the same sheet as adding all five together for Auto, Manual and Negative. All ten full-resolution Auto and Manual JPEGs retained their original pixels and DPI when exported by film number. Fitting the scanned edges to the page corrected up to 1.54% of aspect ratio distortion in the previous full-roll layout.

For a 6× reduction, we compared each proof pixel with the mean of the corresponding 6×6 block of the developed 16-bit image. With sharpening and dust correction off, mean absolute channel error fell from 3.67–4.47 to below 0.002 on a 0–255 scale across the five frames. This measures thumbnail resampling before JPEG compression. It says nothing about scanner focus or color accuracy.
