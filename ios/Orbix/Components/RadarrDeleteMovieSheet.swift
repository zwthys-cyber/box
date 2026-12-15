import SwiftUI

struct RadarrDeleteMovieSheet: View {
    let title: String
    let onConfirm: (Bool, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var deleteFiles = false
    @State private var addImportExclusion = false
    @State private var confirmFileDeletion = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(title).font(.headline)
                    Toggle("同时删除视频文件和电影目录", isOn: $deleteFiles)
                    Text(deleteFiles
                         ? "视频文件将从服务器删除，Emby / Infuse 将无法继续播放这些文件。"
                         : "仅从 Radarr 移除记录，服务器上的视频文件会保留。")
                        .font(.footnote).foregroundStyle(deleteFiles ? Color.red : Color.secondary)
                }
                Section {
                    Toggle("防止导入列表重新添加", isOn: $addImportExclusion)
                    Text("只影响 Radarr 导入列表。qBittorrent 的种子任务需要在种子列表中单独管理。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("移除电影")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("移除", role: .destructive) {
                        if deleteFiles { confirmFileDeletion = true } else { finish() }
                    }
                }
            }
            .alert("确认删除服务器上的视频？", isPresented: $confirmFileDeletion) {
                Button("取消", role: .cancel) {}
                Button("删除记录和视频文件", role: .destructive) { finish() }
            } message: {
                Text("将删除《" + title + "》的电影目录和视频文件。此操作无法通过 Orbix 撤销。")
            }
        }
    }

    private func finish() {
        onConfirm(deleteFiles, addImportExclusion)
        dismiss()
    }
}
