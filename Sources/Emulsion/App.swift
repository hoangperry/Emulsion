import SwiftUI

@main struct EmulsionApp: App {
    @State private var s = Studio()
    var body: some Scene {
        Window("Emulsion",id:"studio") {
            Workspace(s:s).preferredColorScheme(.dark).tint(amber)
                .frame(minWidth:950,minHeight:620)
                .onOpenURL { s.load($0) }
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps:true)
                    if let input = CommandLine.arguments.dropFirst().first, input.hasPrefix("/") {
                        s.load(URL(fileURLWithPath:input))
                    }
                }
        }.defaultSize(width:1190,height:790)
    }
}
let amber = Color(red:1,green:0.69,blue:0.32)
func picture(_ image:CGImage) -> some View {
    Image(decorative:image,scale:1).resizable().scaledToFit()
}
struct Workspace: View {
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                Image(systemName:"film.stack.fill").foregroundStyle(amber).font(.title2)
                Text("EMULSION").font(.headline).tracking(3)
                Divider().frame(height:18)
                Text(s.source?.lastPathComponent ?? "GT-X900  /  V700").lineLimit(1).foregroundStyle(.secondary)
                Spacer()
                Button("Quét phim",systemImage:"scanner"){s.scanning = true}
                Button("Mở ảnh",systemImage:"folder"){s.open()}.keyboardShortcut("o")
                Menu("Xuất ảnh") {
                    Button("Khung này · TIFF 16-bit"){s.save(all:false,jpeg:false)}
                    Button("Cả dải · TIFF 16-bit"){s.save(all:true,jpeg:false)}
                    Button("Khung này · JPEG"){s.save(all:false,jpeg:true)}
                    Button("Cả dải · JPEG"){s.save(all:true,jpeg:true)}
                }.fixedSize().disabled(s.strip == nil)
            }.padding(16)
            Divider()
            if s.strip != nil {
                HStack(spacing:0) {
                    VStack(spacing:12) {
                        Picker("Bản thử",selection:$s.mode) {
                            Text("Ảnh").tag(0); Text("So màu").tag(1); Text("So tông").tag(2)
                        }.pickerStyle(.segmented).labelsHidden().frame(width:280)
                        viewer.frame(maxWidth:.infinity,maxHeight:.infinity)
                        filmstrip
                    }.padding(14).background(Color(white:0.065))
                    Divider()
                    Inspector(s:s).frame(width:264)
                }
            } else {
                VStack(spacing:20) {
                    Image(systemName:"camera.filters").font(.system(size:58, weight:.light)).foregroundStyle(amber)
                    Text("Phòng tối số").font(.system(size:36,weight:.medium,design:.serif))
                    Text("Mở bản quét âm bản 48-bit hoặc quét trực tiếp một dải phim 35 mm.").foregroundStyle(.secondary)
                    HStack { Button("Mở TIFF…"){s.open()}.buttonStyle(.borderedProminent)
                        Button("Epson GT-X900…"){s.scanning = true} }.controlSize(.large)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(white:0.065))
            }
        }.disabled(s.job != nil).overlay { if !s.scanning { Busy(s:s) } }
        .task(id:s.snapshot){await s.refresh()}
        .sheet(isPresented:$s.scanning){ScanSheet(s:s)}
        .alert("Emulsion",isPresented:Binding(get:{s.error != nil && !s.scanning},set:{if !$0 {s.error=nil}})){
            Button("Đóng",role:.cancel){}
        } message: { Text(s.error ?? "") }
    }

    @ViewBuilder var viewer: some View {
        if s.mode == 0, let image = s.proofs.first {
            picture(image).shadow(radius:8)
        } else if s.mode != 0, s.proofs.count == 7 {
            let variants = Proof.variants(s.adjust,tone:s.mode==2,step:s.step)
            Grid(horizontalSpacing:8,verticalSpacing:8) {
                ForEach(0..<3,id:\.self) { row in
                    GridRow {
                        ForEach(0..<3,id:\.self) { col in
                            let i = [[-1,5,2],[1,0,4],[3,6,-1]][row][col]
                            if i >= 0 {
                                Button { s.adjust = variants[i].1 } label: {
                                    picture(s.proofs[i]).frame(maxWidth:.infinity,maxHeight:.infinity)
                                        .overlay(alignment:.bottom){ Text(variants[i].0).padding(4).background(.black.opacity(0.75)) }
                                        .overlay(Rectangle().stroke(i == 0 ? amber : Color.clear,lineWidth:2))
                                }.buttonStyle(.plain)
                            } else { Color.clear }
                        }
                    }
                }
            }
        } else { ProgressView() }
    }
    var filmstrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing:10) {
                ForEach(s.thumbs.indices,id:\.self) { i in
                    Button { s.index = i } label: {
                        HStack(spacing:6) {
                            picture(s.thumbs[i]).frame(width:54,height:68)
                            VStack { Text(String(format:"%02d",i+1)).monospacedDigit()
                                if s.frames[i].partial { Image(systemName:"exclamationmark.triangle").foregroundStyle(amber) }
                            }
                        }.padding(6).background(.white.opacity(0.04))
                            .overlay(Rectangle().stroke(s.index == i ? amber : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel("Khung \(i+1)")
                }
            }
        }.frame(height:86)
    }
}
struct Busy: View {
    let s:Studio
    var body: some View {
        if s.job != nil {
            VStack { ProgressView(); Text(s.status); Button("Huỷ"){s.job?.cancel()} }
                .padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
        }
    }
}
struct Inspector: View {
    @Bindable var s: Studio
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text("KHUNG  \(s.index+1) / \(s.frames.count)").tracking(1.6).foregroundStyle(amber)
                    Spacer()
                    Button { s.adjust.turns = (s.adjust.turns+1)%4 } label:{Image(systemName:"rotate.right")}.help("Xoay 90°")
                }
                if s.frames[s.index].partial { Text("Khung thiếu một phần").foregroundStyle(amber) }
                Toggle("Đảo âm bản",isOn:$s.adjust.negative)
                Toggle("Lật ngang",isOn:$s.adjust.mirrored)
                Picker("Vùng",selection:$s.adjust.zone){
                    Text("Toàn ảnh").tag(0);Text("Tối").tag(1);Text("Trung").tag(2);Text("Sáng").tag(3)
                }
                if s.mode != 0 { control("Bước so sánh",$s.step,0.02...0.4) }
                Divider()
                control("Phơi sáng",$s.adjust.exposure,-3...3)
                control("Tương phản",$s.adjust.contrast,0.2...2)
                control("Bão hòa",$s.adjust.saturation,0...2)
                Divider()
                control("Đỏ    /    Cyan",$s.adjust.cyan,-1...1)
                control("Lục    /    Magenta",$s.adjust.magenta,-1...1)
                control("Lam    /    Vàng",$s.adjust.yellow,-1...1)
                Toggle("Giảm bụi điểm",isOn:$s.adjust.dust)
                DisclosureGroup("Vùng cắt") { crop }
                Button("Đồng bộ chỉnh màu cả dải") {
                    let a = s.adjust
                    s.edits = s.edits.map { old in var v = a; v.turns = old.turns; v.mirrored = old.mirrored; return v }
                }
                Button("Đặt lại khung") {
                    s.adjust = Adjust()
                    if let original = s.strip { s.frames[s.index] = original.frames[s.index] }
                }
                Text("sRGB  •  Màu ước tính, chưa hiệu chuẩn").font(.caption).foregroundStyle(.secondary)
            }.padding(18)
        }
    }
    @ViewBuilder var crop: some View {
        if let strip = s.strip {
            let i = s.index
            let rect = s.frames[i].rect
            let w = Double(strip.image.width), h = Double(strip.image.height)
            ForEach(0..<4,id:\.self) { k in
                let v = [rect.minX,rect.minY,rect.maxX,rect.maxY][k]
                let lo = [0,0,rect.minX+1,rect.minY+1][k]
                let hi = [rect.maxX-1,rect.maxY-1,w,h][k]
                if hi > lo {
                    control(["Trái","Trên","Phải","Dưới"][k],Binding(get:{v},set:{ n in
                        var edges = [rect.minX,rect.minY,rect.maxX,rect.maxY]
                        edges[k] = n.rounded()
                        s.frames[i].rect = CGRect(x:edges[0],y:edges[1],width:edges[2]-edges[0],height:edges[3]-edges[1])
                    }),Double(lo)...Double(hi))
                }
            }
        }
    }
    func control(_ name:String,_ value:Binding<Double>,_ range:ClosedRange<Double>) -> some View {
        VStack(spacing:2) { HStack { Text(name);Spacer();Text(value.wrappedValue,format:.number.precision(.fractionLength(2))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value:value,in:range){Text(name)}.labelsHidden().controlSize(.small)
        }
    }
}
