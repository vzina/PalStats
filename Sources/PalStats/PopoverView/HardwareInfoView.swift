// 硬件信息：电池（电量/循环次数/健康）+ 传感器（温度/风扇）。
//
// 降级策略（用户确认）：有数据才渲染，不存在就整块隐藏——
// 台式机无电池、Helper 缺失时传感器区块自动消失，绝不显示占位或报错。
import SwiftUI

struct HardwareInfoView: View {
    let snapshot: MetricSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let battery = snapshot.battery {
                Text("电池")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: 12) {
                    Text("\(battery.percent)%\(battery.isCharging ? " · 充电中" : "")")
                    if let cycles = battery.cycleCount {
                        Text("循环 \(cycles) 次")
                    }
                    if let health = battery.healthPercent {
                        Text("健康 \(health)%")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if !snapshot.sensors.isEmpty {
                Text("温度与风扇").font(.system(size: 13, weight: .semibold))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                    ForEach(snapshot.sensors.temperatures + snapshot.sensors.fans, id: \.label) { reading in
                        let fan = reading.unit == "RPM"
                        HStack(spacing: 4) {
                            Image(systemName: fan ? "fanblades" : "thermometer.medium")
                                .frame(width: 14).foregroundStyle(.secondary)
                            Text(reading.label).foregroundStyle(.secondary)
                            Spacer(minLength: 2)
                            Text(fan ? "\(Int(reading.value)) RPM" : String(format: "%.1f°C", reading.value))
                                .monospacedDigit()
                        }.font(.system(size: 12)).lineLimit(1).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
