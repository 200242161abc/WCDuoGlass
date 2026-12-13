//
//  DouyinView.swift
//  抖音模块：状态检测 + 注入插件开关。
//
//  背景：抖音 41.x 的液态玻璃来自注入插件（DouyinGlass.dylib），
//  不是微信那种本地实验缓存，所以本页不写任何实验数据，
//  只在抖音容器里放/删一个 DouyinGlass.off 标记，插件启动时读它决定是否生效。
//

import SwiftUI

@MainActor
final class DouyinModel: ObservableObject {
    @Published var installed = false
    @Published var pluginInstalled = false
    @Published var disabled = false
    @Published var statusText = "尚未检测"
    @Published var log = ""
    @Published var busy = false
    @Published var lastError: String?

    func clearLog() { log = "" }

    func refresh() async {
        busy = true
        defer { busy = false }
        let result: (Bool, Bool, Bool, String) = await Task.detached {
            var diag1: NSString?
            let container = WCDouyinDataContainer(&diag1)
            let found = (container != nil)

            var plugin = false
            var diag2 = ""
            if found {
                var d: NSString?
                plugin = WCDouyinHasPlugin(&d)
                diag2 = d as String? ?? ""
            }

            var off = false
            var diag3 = ""
            if found {
                var d: NSString?
                off = WCDouyinGlassDisabled(&d)
                diag3 = d as String? ?? ""
            }

            let text = [diag1 as String? ?? "", diag2, diag3]
                .filter { !$0.isEmpty }
                .joined(separator: "\n---\n")
            return (found, plugin, off, text)
        }.value

        installed = result.0
        pluginInstalled = result.1
        disabled = result.2
        log = result.3
        lastError = nil
        if !installed {
            statusText = "未检测到抖音"
        } else if !pluginInstalled {
            statusText = "抖音已安装，但没有检测到玻璃插件"
        } else {
            statusText = disabled ? "插件已关闭" : "插件已开启"
        }
    }

    func setDisabled(_ value: Bool) async {
        busy = true
        defer { busy = false }
        let result: (Bool, String) = await Task.detached {
            var diag: NSString?
            let ok = WCDouyinSetGlassDisabled(value, &diag)
            return (ok, diag as String? ?? "")
        }.value
        log = result.1
        if result.0 {
            disabled = value
            statusText = value ? "插件已关闭" : "插件已开启"
            lastError = nil
        } else {
            lastError = "写入失败，详情见下方日志"
        }
    }
}

struct DouyinView: View {
    @StateObject private var model = DouyinModel()

    private struct Card<Content: View>: View {
        let title: String
        let systemImage: String
        @ViewBuilder var content: Content

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Label("抖音的液态玻璃由注入插件提供，本工具的抖音页不写实验缓存，"
                          + "只控制插件是否生效。开启后需要把抖音从后台滑掉重开才会变化。",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))

                    Card(title: "状态", systemImage: "music.note.tv") {
                        Text(model.statusText)
                            .font(.body)
                        Text("抖音：\(model.installed ? "已安装" : "未找到")　"
                             + "插件：\(model.pluginInstalled ? "已注入" : "未检测到")")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let error = model.lastError {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                        Button {
                            Task { await model.refresh() }
                        } label: {
                            Label("重新检测", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.busy)
                        .accessibilityLabel("重新检测抖音")
                    }

                    Card(title: "抖音玻璃开关", systemImage: "switch.2") {
                        Toggle(isOn: Binding(
                            get: { !model.disabled },
                            set: { newValue in
                                Task { await model.setDisabled(!newValue) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.disabled ? "已关闭" : "已开启")
                                    .font(.body)
                                Text(model.disabled
                                     ? "插件启动时读到关闭标记，不接管界面。"
                                     : "插件启动时正常接管，搜索栏与广告落地页会走玻璃材质。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(model.busy || !model.installed)
                        .accessibilityLabel("抖音玻璃开关")

                        Text("原理：在抖音容器的 Documents 下增删 DouyinGlass.off 标记文件，"
                             + "注入的插件每次启动都会先检查它。开关只影响本机当前安装，"
                             + "不区分抖音登录账号。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Card(title: "输出", systemImage: "doc.text") {
                        HStack {
                            Label("日志", systemImage: "text.alignleft")
                                .font(.subheadline)
                            Spacer()
                            if !model.log.isEmpty {
                                ShareLink(item: model.log) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                                Button("清空") { model.clearLog() }
                                    .font(.footnote)
                            }
                        }
                        ScrollView {
                            Text(model.log.isEmpty ? "还没有输出。点「重新检测」开始。" : model.log)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .padding(8)
                        }
                        .frame(minHeight: 160)
                        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if model.busy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("处理中…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("抖音")
            .task { await model.refresh() }
        }
    }
}
