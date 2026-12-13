import SwiftUI

struct MacInferenceView:View {
    @ObservedObject var monitor:SystemMonitor
    @StateObject private var scenario = DownloadScenario()
    @AppStorage("macContextK") private var context = 8
    private func fmt(_ value:Double) -> String { String(format:"%.1f",value) }

    var body:some View {
        let free = Double(max(0,monitor.memTotal-monitor.memUsed))/InferencePlan.gib
        let ready = monitor.memUsed > 0
        SurfaceCard(padding:18) {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Label("本地推理 · 内存评估",systemImage:"brain.head.profile").font(.headline)
                    Spacer()
                    Text(ready ? "当前物理余量 " + fmt(free) + " GiB" : "等待内存采样").foregroundStyle(T.text2)
                    DownloadPlanner(monitor:monitor)
                }
                HStack(spacing:18) {
                    Picker("精度",selection:$scenario.bits) {
                        ForEach([4,5,8,16],id:\.self) { b in Text(b == 16 ? "FP16" : "Q\(b)") }
                    }.pickerStyle(.segmented).frame(maxWidth:260)
                    Picker("上下文",selection:$context) {
                        ForEach([4,8,16,32,64,128],id:\.self) { k in Text("\(k)K") }
                    }
                    Picker("KV / Token",selection:$scenario.cache) {
                        ForEach([32,64,128,256,512,1024],id:\.self) { k in Text("\(k) KiB") }
                    }
                }
                HStack {
                    Text("参数量").frame(width:60,alignment:.leading)
                    Text("权重").frame(width:70)
                    Text("KV 缓存").frame(width:70)
                    Text("预计总需求 · GiB").frame(maxWidth:.infinity)
                    Text("当前余量").frame(width:88)
                }.foregroundStyle(T.text2)
                ForEach([3,7,14,32,70,120],id:\.self) { size in
                    let plan = DownloadScenario.parameterPlan(Double(size),bits:scenario.bits)
                    let r = plan.estimate(tokens:context*1024,fallback:Double(scenario.cache))
                    let tint = !ready ? T.text2 : free >= r.high ? T.green : free < r.low ? T.red : T.amber
                    Divider()
                    HStack {
                        Text("\(size)B").bold().frame(width:60,alignment:.leading)
                        Text(fmt(plan.weights)).frame(width:70)
                        Text(fmt(r.cache)).frame(width:70)
                        VStack(spacing:4) {
                            Text(fmt(r.low) + " – " + fmt(r.high))
                            ProgressView(value:min(1,r.high/max(0.01,free))).tint(tint).opacity(ready ? 1 : 0)
                        }.frame(maxWidth:.infinity)
                        Text(!ready ? "—" : free >= r.high ? "可容纳" : free < r.low ? "不足" : "吃紧")
                            .foregroundStyle(tint).bold().frame(width:88)
                    }
                }
                Text("单路文本推理估算，单位 GiB。进度条表示需求上限占当前物理余量的比例，超过时显示满格。KV 为示例值，请按模型调整。低于 8 bit 加计 15% 权重开销，另含运行时余量。")
                Text("可容纳仅代表内存估算通过。未验证模型上下文上限、显存、运行速度或微调能力。")
            }.monospacedDigit().font(.callout)
        }
    }
}
