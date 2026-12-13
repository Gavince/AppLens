import Foundation

@main struct MacHardwareTests {
    static func main() {
        let sample = """
        {"SPDisplaysDataType":[{"sppci_model":"Test GPU","sppci_cores":"16","spdisplays_ndrvs":[{"_name":"Test screen","_spdisplays_pixels":"1920 x 1080"}]}],
         "SPMemoryDataType":[{"dimm_type":"LPDDR5"}],
         "SPNVMeDataType":[{"_items":[{"device_model":"Test SSD","device_serial":"hidden"}]}],
         "SPUSBDataType":[{"_items":[{"_name":"hub","_items":[{"_name":"mouse"}]}]}]}
        """
        let h = MacHardware.parse(Data(sample.utf8))
        precondition(h.cores == "16" && h.gpu == "Test GPU" && h.displays.first?.contains("1920") == true)
        precondition(h.memory == "LPDDR5" && h.drives == "Test SSD" && h.usb == ["hub","mouse"])
        precondition(MacHardware.parse(Data()).failed)
        precondition(MacHardware.parse(Data("{}".utf8)).cores == "—")
        let q4 = DownloadScenario.parameterPlan(7,bits:4)
        let fp16 = DownloadScenario.parameterPlan(7,bits:16)
        let short = q4.estimate(tokens:8192,fallback:128)
        let long = q4.estimate(tokens:32768,fallback:128)
        precondition(short.cache == 1 && long.cache == 4 && short.high < long.high)
        precondition(q4.weights < fp16.weights && short.low > q4.weights)
        print("Hardware and memory estimates passed")
    }
}
