# Emulsion

Emulsion is a native macOS app for scanning 35 mm film with the **Epson Perfection V700 Photo (GT-X900)**. Scan a strip over USB or open an existing TIFF. Emulsion straightens the strip, detects frames, and converts color negatives to positives. Adjust each frame and export the whole strip as 16-bit TIFFs or JPEGs.

**The app interface is currently in Vietnamese.** This guide includes the labels you’ll see on screen.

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

## Build and run

You need **macOS 14 or later** and **Xcode with Swift 6**. On Apple silicon, run these commands in Terminal.

```sh
git clone https://github.com/hoangperry/Emulsion.git
cd Emulsion
make arm64
open .build/arm64/Emulsion.app
```

On an **Intel Mac**, replace the last two commands with `make intel` and `open .build/intel/Emulsion.app`. To build for both architectures, run `make universal` and open `.build/universal/Emulsion.app`. Emulsion requires native execution and does not run under Rosetta. The Intel build has been cross-compiled and its architecture verified. Testing on Intel hardware is still pending.

**Already have a scan?** Open it with **⌘O** (*Mở ảnh*) and skip to [Edit and export](#edit-and-export). No scanner or SANE installation is required. Emulsion treats TIFFs as negatives by default. For a positive TIFF, turn off negative inversion (*Đảo âm bản*). JPEG and PNG files open as single positive images.

## Scan over USB

Install `scanimage` using Homebrew for your Mac’s architecture. On Apple silicon, use ARM Homebrew in `/opt/homebrew`.

```sh
brew install sane-backends
```

1. **Position the film.** Keep the calibration area at the top of the scanner bed clear of film and anti-Newton ring (ANR) glass. Close Epson Scan 2. If the USB device is busy, the option *Thoát Epson Scanner Monitor và để tắt* quits Epson Scanner Monitor and leaves it off.
2. **Preview the bed.** Open *Quét phim*, select *Nhanh · 75*, and click *Quét xem trước*. Switch to *Chi tiết · 150* if the strip edges are hard to see. Select a detected strip or drag to define a region. Include clear film base between frames for color sampling.
3. **Set resolution and brightness.** Start at 1,200 dpi for a quick strip check or [2,400 dpi for a final scan](#choosing-a-resolution). Leave TIFF brightness (*Độ sáng TIFF*) at *Gốc* initially. If the red channel clips, check the calibration area and try −1. Return to *Gốc* if dense areas lose detail. This setting applies only to TIFF capture.
4. **Capture the negative.** Click *Quét TIFF* and choose a new filename. Keep the original 48-bit RGB TIFF so you can revisit the conversion.

To scan the same area again, save it with *Nhớ vùng* and recall it with *Dùng vùng đã lưu*. Preview again if the film or glass moves.

For multiple strips, the batch command scans the dashed green regions into separate TIFFs. To scan a manually adjusted yellow region, use *Quét TIFF*.

## Edit and export

1. **Check framing.** In *Dải phim*, select a frame and drag to adjust its crop. Use *Thêm* to add a missed frame. To sample the film base, select *Hút nền* and click between frames, avoiding lettering and sprocket holes.
2. **Adjust color.** Compare color variants in *So màu* and tonal variants in *So tông*. To match a lab JPEG of the **same frame**, choose *Công thức → Khớp bản lab cùng khung…*. Review the pair in *Bản lab* or undo with *Hoàn tác khớp màu*.
3. **Save edits.** Press **⌘S** to save frame boundaries and adjustments as a JSON recipe alongside the original TIFF. To resume, open that TIFF and choose *Công thức → Nạp từ JSON…*.
4. **Export.** To skip incomplete frames, click *Chỉ khung đủ* and choose *Xuất ảnh → Đã chọn*. The *Cả dải* option exports every frame. Choose 16-bit-per-channel TIFF for further editing or JPEG for sharing.

## Choosing a resolution

**2,400 dpi was the better trade-off on our test strip.** We scanned the same two 35 mm frames once at each setting on a GT-X900 with ANR glass. Both passes covered approximately 52 × 81 mm at the same focus setting and brightness −1. Times include writing the 48-bit RGB negative TIFF.

| Resolution | Two-frame scan time | Strip TIFF | First frame after cropping |
| --- | ---: | ---: | ---: |
| 2,400 dpi | 200.5 s | 215 MiB | 3,396 × 2,178 px |
| 3,200 dpi | 282.6 s | 383 MiB | 4,528 × 2,904 px |

At 3,200 dpi, the scan took 41% longer and the file grew by 78%. For 758 matched edge samples across the two frames, the median change in physical edge width was a decrease of about 0.4%. We measured the 10–90% transition in the original TIFFs’ green channel before sharpening or dust removal.

These results apply to this strip and mounting setup. If the film looks soft, compare a small, detailed area at the same display size before scanning a full roll. Check film flatness and holder height, especially after changing how the film is mounted.

## Development

On an M4 Pro, Emulsion 0.2 straightened the strip, detected frames, and corrected column brightness in **47.6–49.3 ms**, compared with **280.2–283.3 ms** in 0.1. These are per-file medians over seven runs after one warm-up on each of two 23.7 MP TIFFs. This measurement excludes USB scanning, file loading, and thumbnail generation.

Run `make test` for the test suite and code coverage. Tests that require private scans are skipped when those files are unavailable. Install SwiftLint with `brew install swiftlint`, then run `make lint` to check formatting and style. See the [Makefile](Makefile) for all build targets.
