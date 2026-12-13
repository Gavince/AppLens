import Foundation
import Metal

struct MacHardware {
    typealias Entry = [String:Any]
    var gpu = "—"
    var cores = "—"
    var metal = "—"
    var memory = "—"
    var drives = "—"
    var displays = [String]()
    var usb = [String]()
    var thunderbolt = [String]()
    var bluetooth = [String]()
    var wifi = "—"
    var ethernet = [String]()
    var failed = false

    static func read() -> Self {
        let raw = Inventory.run("/usr/sbin/system_profiler",[
            "-json","-timeout","8","-detailLevel","basic","SPDisplaysDataType","SPMemoryDataType",
            "SPNVMeDataType","SPUSBDataType","SPThunderboltDataType","SPBluetoothDataType",
            "SPAirPortDataType","SPEthernetDataType"
        ])
        var result = parse(Data(raw.utf8))
        if let device = MTLCreateSystemDefaultDevice() {
            result.metal = device.name + (device.hasUnifiedMemory ? " · 共享内存" : " · 独立显存")
        }
        return result
    }

    static func parse(_ data:Data) -> Self {
        var out = Self()
        guard let root = (try? JSONSerialization.jsonObject(with:data)) as? Entry else {
            out.failed = true
            return out
        }
        func items(_ e:Entry,_ key:String = "_items") -> [Entry] { e[key] as? [Entry] ?? [] }
        func value(_ e:Entry,_ key:String) -> String? {
            if let n = e[key] as? NSNumber { return n.stringValue }
            guard let s = e[key] as? String, !s.isEmpty else { return nil }
            return s
        }
        func joined(_ parts:[String?]) -> String {
            let text = parts.compactMap{$0}.joined(separator:" · ")
            return text.isEmpty ? "—" : text
        }
        func devices(_ rows:[Entry]) -> [String] {
            rows.flatMap { row -> [String] in
                let name = value(row,"device_name_key") ?? value(row,"_name")
                return [name].compactMap{$0} + devices(items(row))
            }
        }
        let graphics = items(root,"SPDisplaysDataType")
        out.gpu = joined(graphics.map { value($0,"sppci_model") ?? value($0,"_name") })
        out.cores = joined(graphics.map { value($0,"sppci_cores") })
        for display in graphics.flatMap({items($0,"spdisplays_ndrvs")}) {
            let resolution = value(display,"_spdisplays_pixels") ?? value(display,"spdisplays_resolution")
            let mode = value(display,"spdisplays_ui_looks_like")
            let hdr = value(display,"spdisplays_hdr")
            out.displays.append(joined([value(display,"_name"),resolution,mode,hdr.map{"HDR " + $0}]))
        }
        if let mem = items(root,"SPMemoryDataType").first {
            let row = items(mem).first ?? mem
            out.memory = joined(["dimm_type","dimm_speed","dimm_manufacturer"].map { value(row,$0) })
        }
        out.drives = joined(items(root,"SPNVMeDataType").flatMap{items($0)}.map { value($0,"device_model") ?? value($0,"_name") })
        out.usb = items(root,"SPUSBDataType").flatMap { devices(items($0)) }
        out.thunderbolt = items(root,"SPThunderboltDataType").flatMap { devices(items($0)) }
        out.ethernet = items(root,"SPEthernetDataType").compactMap { value($0,"_name") }
        out.bluetooth = items(root,"SPBluetoothDataType").flatMap { items($0,"device_connected") }.flatMap { $0.keys }.sorted()
        if let card = items(root,"SPAirPortDataType").flatMap({items($0,"spairport_airport_interfaces")}).first {
            let link = card["spairport_current_network_information"] as? Entry ?? [:]
            out.wifi = joined([value(card,"_name"),value(link,"spairport_network_phymode"),
                value(link,"spairport_network_rate").map{$0 + " Mbps"}])
        }
        return out
    }
}
