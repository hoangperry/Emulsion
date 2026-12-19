import SwiftUI

struct ScanSheet: View {
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing:14) {
            HStack {
                Text("GT-X900   /   V700").font(.headline).tracking(2)
                Spacer()
                Button("Đóng"){s.scanning=false}.keyboardShortcut(.cancelAction)
            }
            Text("Đặt phim trực tiếp trên kính, chừa vùng hiệu chuẩn. Đóng Epson Scan 2 trước khi quét.")
            Toggle("Tạm thoát Epson Scanner Monitor khi quét, sau đó mở lại",isOn:$s.releaseMonitor)
            if let image = s.board {
                let factor = min(560/Double(image.width),380/Double(image.height))
                let mm = 25.4/150
                let scale = factor/mm
                let size = CGSize(width:Double(image.width)*factor,height:Double(image.height)*factor)
                picture(image).frame(width:size.width,height:size.height)
                    .overlay(alignment:.topLeading) {
                        Rectangle().stroke(amber,lineWidth:2)
                            .frame(width:s.region.width*scale,height:s.region.height*scale)
                            .offset(x:s.region.minX*scale,y:s.region.minY*scale)
                    }.gesture(DragGesture(minimumDistance:2).onChanged { drag in
                        let rect = CGRect(origin:drag.startLocation,size:drag.translation).standardized.intersection(CGRect(origin:.zero,size:size))
                        if !rect.isEmpty { s.region = rect.applying(.init(scaleX:1/scale,y:1/scale)) }
                    })
                Text(String(format:"Kéo chọn một dải phim   ·   %.1f × %.1f mm",s.region.width,s.region.height))
            } else {
                Image(systemName:"scanner").font(.system(size:60)).foregroundStyle(amber).frame(height:160)
            }
            if let error = s.error { Text(error).foregroundStyle(amber).textSelection(.enabled) }
            HStack {
                Button("Xem trước 150 dpi"){s.error=nil;s.capture(preview:true)}
                Picker("Độ phân giải",selection:$s.dpi){
                    ForEach([1200,2400,3200],id:\.self){ Text("\($0) dpi").tag($0) }
                }.fixedSize()
                let pixels = s.region.width*s.region.height*pow(Double(s.dpi)/25.4,2)
                Button("Quét TIFF 48-bit"){s.error=nil;s.capture(preview:false)}
                    .buttonStyle(.borderedProminent).disabled(pixels < 1000 || pixels > Double(RasterIO.pixelLimit-1_000_000))
            }
            if s.region.width*s.region.height*pow(Double(s.dpi)/25.4,2) > Double(RasterIO.pixelLimit-1_000_000) {
                Text("Thu nhỏ vùng quét hoặc giảm dpi để ảnh vừa bộ nhớ.")
            }
        }.frame(width:650).padding(24).disabled(s.job != nil).overlay{Busy(s:s)}
            .interactiveDismissDisabled(s.job != nil)
            .onDisappear { s.error=nil }
    }
}
