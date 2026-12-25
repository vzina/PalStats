// 告警设置：各指标阈值 + 通知开关。
//
// 产品规则：
// - 告警默认全部关闭；
// - 首次开启时温和请求系统通知授权（可拒绝，不强制、不重复弹窗）；
// - 触发行为 = 菜单栏文字变红 + 系统通知（上升沿一次），无阻塞弹窗。
import SwiftUI

struct AlertsSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var notificationDenied = false

    var body: some View {
        Form {
            Section {
                Toggle("启用指标告警", isOn: masterBinding)
                Text("连续 3 次越限时菜单栏标红，获授权后发送一次通知。")
                    .font(.caption).foregroundStyle(.secondary)
                if settings.alertsMasterEnabled && notificationDenied {
                    Text("未获得通知权限。可在系统设置 → 通知中允许 PalStats。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if settings.alertsMasterEnabled {
            Section {
                Toggle("CPU 负载告警", isOn: cpuEnabledBinding)
                if settings.cpuAlertEnabled {
                    thresholdSlider(
                        label: "CPU 阈值",
                        value: bindingForCPUThreshold,
                        range: 50...100,
                        suffix: "%")
                }

                Toggle("内存占用告警", isOn: memoryEnabledBinding)
                if settings.memoryAlertEnabled {
                    thresholdSlider(
                        label: "内存阈值",
                        value: bindingForMemoryThreshold,
                        range: 50...99,
                        suffix: "%")
                }

                if AppCapabilities.canRunHelper {
                    Toggle("CPU 温度告警", isOn: temperatureEnabledBinding)
                }
                if AppCapabilities.canRunHelper && settings.temperatureAlertEnabled {
                    thresholdSlider(
                        label: "温度阈值",
                        value: bindingForTemperatureThreshold,
                        range: 60...100,
                        suffix: "°C")
                    Text("通常每 15 秒读取一次，节能时为 30 秒，无数据时跳过。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Toggle("系统盘剩余空间告警", isOn: $settings.diskAlertEnabled)
                if settings.diskAlertEnabled {
                    HStack {
                        Text("可用空间低于")
                        Spacer()
                        Stepper("\(settings.diskAlertValue)", value: $settings.diskAlertValue,
                                in: 1...(settings.diskAlertUnit == .percent ? 99 : 1000))
                            .monospacedDigit().fixedSize()
                        Picker("单位", selection: $settings.diskAlertUnit) {
                            Text("%").tag(DiskAlertThreshold.Unit.percent)
                            Text("GB").tag(DiskAlertThreshold.Unit.gigabytes)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 90)
                    }
                    Text("通常每分钟检查一次，只计算新的容量读数。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("指标与阈值")
            }
            }
            if AppCapabilities.canReleaseCache { MemoryActionSection() }
        }
        .formStyle(.grouped)
        .padding(.top, 8)
    }

    private func thresholdSlider(label: String, value: Binding<Double>,
                                 range: ClosedRange<Double>, suffix: String) -> some View {
        HStack {
            Text(label).font(.caption)
            Slider(value: value, in: range, step: 1)
            Text(String(format: "%.0f%@", value.wrappedValue, suffix))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    // MARK: Bindings（写入即持久化；首次开启总开关时温和请求通知授权）

    private var masterBinding: Binding<Bool> {
        Binding(
            get: { settings.alertsMasterEnabled },
            set: { newValue in
                settings.setAlertsMasterEnabled(newValue)
                if newValue {
                    NotificationService.shared.requestAuthorizationIfNeeded { granted in
                        notificationDenied = !granted
                    }
                }
            }
        )
    }

    private var cpuEnabledBinding: Binding<Bool> {
        Binding(
            get: { settings.cpuAlertEnabled },
            set: { settings.setCPUAlert(enabled: $0, threshold: settings.cpuAlertThreshold) }
        )
    }

    private var bindingForCPUThreshold: Binding<Double> {
        Binding(
            get: { settings.cpuAlertThreshold },
            set: { settings.setCPUAlert(enabled: settings.cpuAlertEnabled, threshold: $0) }
        )
    }

    private var memoryEnabledBinding: Binding<Bool> {
        Binding(
            get: { settings.memoryAlertEnabled },
            set: { settings.setMemoryAlert(enabled: $0, threshold: settings.memoryAlertThreshold) }
        )
    }

    private var bindingForMemoryThreshold: Binding<Double> {
        Binding(
            get: { settings.memoryAlertThreshold },
            set: { settings.setMemoryAlert(enabled: settings.memoryAlertEnabled, threshold: $0) }
        )
    }

    private var temperatureEnabledBinding: Binding<Bool> {
        Binding(
            get: { settings.temperatureAlertEnabled },
            set: { settings.setTemperatureAlert(enabled: $0, threshold: settings.temperatureAlertThreshold) }
        )
    }

    private var bindingForTemperatureThreshold: Binding<Double> {
        Binding(
            get: { settings.temperatureAlertThreshold },
            set: { settings.setTemperatureAlert(enabled: settings.temperatureAlertEnabled, threshold: $0) }
        )
    }
}
