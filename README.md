# iPhone 长截图

将重叠截图或滚动录屏转换为长图。预览可以放大，待确认的接缝可以手动对齐。导出原宽 PNG 前可以裁剪首尾、遮盖隐私。长图超出单张边界时可按顺序分段，草稿保存在本机。

录屏通过控制中心录制，再从系统选择器导入。转换支持竖向视频，所选时长最多 60 秒。截取多个画面时请保持宽度一致，给相邻截图保留一段相同内容。录屏里的跳段会分开显示，可以单独导出已捕获的片段。

## 本地开发

打开 `iPhoneCapture.xcodeproj`，选择 `iPhoneCapture` scheme。最低系统版本是 iOS 18。首次真机运行时，在 Signing & Capabilities 中选择拥有此 Bundle ID 的开发团队。

```sh
swift test -c release
xcodebuild -project iPhoneCapture.xcodeproj -scheme iPhoneCapture -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project iPhoneCapture.xcodeproj -scheme iPhoneCapture -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test
```

测试样本由代码合成，包括有已知位移、固定栏和独立行标记的截图与录屏。视频测试实际使用 AVFoundation 编码和解码，运行环境需要支持 H.264。GitHub Actions 验证拼接、视频处理、本地存储和无签名 iPhone 构建。

[隐私说明](PRIVACY.md)
